"""Generated (fake) data for the nightly job: tests, --fake mode, and the simulator. Deterministic per seed.

No real student, no real id: anon ids are hashes of the seed and a counter.
"""

from __future__ import annotations

import hashlib
import random
from datetime import datetime, timedelta, timezone

import brain_core as bc

VARIANTS = {"study": ("study_a_1", "study_b_1", "study_c_1"), "nb": ("nb_a_1", "nb_b_1")}


def iso_at(day: int, minute: int, tz: int = 60) -> str:
    base = datetime(2024, 1, 1, tzinfo=timezone.utc) + timedelta(days=day, minutes=minute - tz)
    return base.strftime("%Y-%m-%dT%H:%M:%S.000Z")


class FakeWorld:
    def __init__(self, seed=1, students=40, modules=(3013, 3014), items=24, start_day=1080, quitters=0.2,
                 reviewers=0, reviews_per_day=0):
        self.rng = random.Random(seed)
        self.start_day = start_day
        self.items = {}
        for m in modules:
            for i in range(items):
                diff = 1 + (i % 3)
                true_b = bc.b_from_difficulty(diff) + self.rng.uniform(-0.8, 0.8)
                self.items[(m, f"q{m}_{i}")] = (diff, true_b)
        self.students = {}
        for k in range(students):
            anon = hashlib.sha256(f"fake|{seed}|{k}".encode()).hexdigest()[:32]
            self.students[anon] = {
                "theta": self.rng.gauss(0.0, 1.0),
                "p_active": self.rng.uniform(0.5, 0.95),
                "minute": self.rng.choice((17 * 60, 18 * 60 + 30, 20 * 60, 21 * 60 + 15)),
                "quit": (start_day + self.rng.randint(5, 50)) if self.rng.random() < quitters else None,
                "reviewer": k < reviewers,
                "cards": {},
            }
        self.reviews_per_day = reviews_per_day
        self.fsrs = bc.Fsrs()
        self.open_rate = {"study_a_1": 0.10, "study_b_1": 0.22, "study_c_1": 0.14, "nb_a_1": 0.30, "nb_b_1": 0.25}

    def day_events(self, day, bad=False):
        """Raw events of one brain day (all students). bad=True: a bad day (much lower success + retention)."""
        out = []
        keys = sorted(self.items)
        for anon in sorted(self.students):
            s = self.students[anon]
            if s["quit"] is not None and day >= s["quit"]:
                continue
            if self.rng.random() > s["p_active"]:
                continue
            minute = s["minute"] + self.rng.randint(-20, 20)
            for _ in range(6):
                m, it = self.rng.choice(keys)
                diff, b = self.items[(m, it)]
                theta = s["theta"] - (1.5 if bad else 0.0)
                ok = self.rng.random() < bc.p_success(theta, b)
                out.append({"anon": anon, "kind": "answer", "item": it, "module_id": m, "difficulty": diff,
                            "time_ms": self.rng.randint(5000, 40000), "correct": ok, "hint_used": False,
                            "source": "plan", "at": iso_at(day, minute), "tz": 60})
            if s["reviewer"]:
                cards = s["cards"]
                due = sorted(c for c, st in cards.items() if st["due"] <= day)[: self.reviews_per_day]
                n_new = max(0, self.reviews_per_day - len(due))
                for k in range(n_new):
                    due.append(len(cards) + k + 1)
                for cid in due:
                    st = cards.get(cid)
                    if st is None:
                        g = bc.GOOD if self.rng.random() < 0.8 else bc.AGAIN
                    else:
                        r = self.fsrs.retrievability(max(1, day - st["last"]), st["s"])
                        if bad:
                            r *= 0.6
                        g = bc.GOOD if self.rng.random() < r else bc.AGAIN
                    new, _ = self.fsrs.review(st, g, day, card_id=cid)
                    cards[cid] = new
                    out.append({"anon": anon, "kind": "review", "item": str(cid), "module_id": 3013, "difficulty": 2,
                                "time_ms": 8000, "correct": g != bc.AGAIN, "hint_used": False, "source": "plan",
                                "at": iso_at(day, minute + 5), "tz": 60})
        return out

    def notif_rows(self, day):
        rows = []
        for kind, names in VARIANTS.items():
            for v in names:
                sent = 60
                opened = sum(1 for _ in range(sent) if self.rng.random() < self.open_rate[v])
                rows.append({"day": day, "kind": kind, "variant": v, "sent": sent, "opened": opened})
        return rows

    def cards_for(self, anon):
        """Packed card memory (the Supabase backup) of one fake student, or []."""
        cards = self.students[anon]["cards"]
        if not cards:
            return []
        lst = [dict(c, id=int(cid), due=min(c["due"], 65535), last=min(c["last"], 65535)) for cid, c in cards.items()]
        return [{"m": 3013, "mem": bc.pack_cards(lst)}]


def nights(world, first_night_day, count, bad_days=(), notif=True):
    """Yields (night 'YYYY-MM-DD', events of the day before, notif rows of the day before)."""
    for k in range(count):
        d = first_night_day + k
        ev = world.day_events(d - 1, bad=(d - 1) in bad_days)
        rows = world.notif_rows(d - 1) if notif else []
        yield (datetime(2024, 1, 1) + timedelta(days=d)).date().isoformat(), ev, rows


def fake_inputs(seed=1, days=45, students=40, **kw):
    """A whole 60-day window for one night (the --fake mode of run.py)."""
    w = FakeWorld(seed=seed, students=students, **kw)
    night = w.start_day + days
    events, notif = [], []
    for d in range(w.start_day, night):
        events.extend(w.day_events(d))
        notif.extend(w.notif_rows(d))
    studs = [{"anon": a, "params": None, "cards": w.cards_for(a)} for a in sorted(w.students)]
    return {"night": (datetime(2024, 1, 1) + timedelta(days=night)).date().isoformat(), "events": events,
            "students": studs, "notif": notif, "switches": None, "prev": None, "calib_prev": {}}


