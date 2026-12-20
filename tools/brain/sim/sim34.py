"""Brain stages 3 + 4 simulator (advisor 18 + 19 Dec): 60 days with the Home order, notifications and nightly tuning.

Run:  python tools/brain/sim/sim34.py                 (writes section 11 of docs/claude/BRAIN_SIM_REPORT.md)
      python tools/brain/sim/sim34.py --no-report     (console only)

Everything is simulated (no real student, no real id). Fixed seeds: the same numbers on every run.
1. Home order (3a): home_order.py mirrors SimpleRulesRanker + BrainShelfRanker. Each study day the simulated student
   opens Home once before the plan; "review before you forget" is opened with a position-based chance.
   Two arms per student (same seeds): simple order vs brain order.
2. Notifications (3b): notif_driver.mjs runs the REAL kl-push planners (node) for every day and student, in modes
   rules_v1, shadow, brain_v1 (+ hints of the all-shadow and of the all-auto nights).
3. Nightly tuning (4): nightly.NightLoop on the brain arm's raw events, 60 nights, switches all off / all shadow /
   all auto; one bad day injected in the auto run; part of the window also run through the daily digest.
Stdlib + node only. Never touches app code, brain_core / brain_plan, nightly/*.py or kl-push files.
"""

from __future__ import annotations

import argparse
import copy
import hashlib
import json
import os
import subprocess
import sys
import time
from datetime import date, datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
BRAIN = os.path.dirname(HERE)
ROOT = os.path.dirname(os.path.dirname(BRAIN))
sys.path.insert(0, HERE)
sys.path.insert(0, BRAIN)
import brain_core as bc  # noqa: E402
import brain_plan as bp  # noqa: E402
import simulate as sm  # noqa: E402
import home_order as ho  # noqa: E402
from nightly import models as md  # noqa: E402
from nightly import night as nn  # noqa: E402
from nightly import digest as dg  # noqa: E402

DAYS = 60
SEEDS = 5                      # per kind -> 20 simulated students
START = sm.START_DAY           # Sunday 3 Jan 2027
ITEM_SD = 0.5                  # hidden true b = content b + N(0, 0.5) per question (what calibration should find)
REVIEW_SHELF_S = 180           # "review before you forget" opened: a 3-minute review of due cards, most forgotten first
OPEN_TOP, OPEN_DECAY = 0.5, 0.8   # P(open the review shelf at slot k) = 0.5 x 0.8^(k-1) (hero = slot 0)
# Bad day (all-auto run only): the undo only touches models that went live in the last 7 nights, so the bad day is
# put right after the first go-live from night 40 on: the first day b of the next 5 on which >= 30 students are in
# both paired windows (computed from the study days), else the day after; no go-live by night 52 -> day 53.
BAD_FROM_NIGHT = 40
BAD_FALLBACK = 52
BAD_FLIP = 0.5                 # half of that day's right answers become wrong (a broken content release)
DIGEST_FROM = 40               # nights 41..60 of the all-auto run are also run from digests and compared
MOD_SUBJ = {3011: "svt", 3014: "math", 3012: "phys", 3013: "phys"}
NB_SUBJ = {0: "math", 1: None, 2: "phys", 3: None, 5: "math", 6: "phys"}   # python weekday (Mon 0) -> NB subject, stream M
USUAL = (16 * 60 + 30, 17 * 60 + 30, 18 * 60 + 45, 20 * 60 + 15, 21 * 60 + 10)

# small simulation: lower DATA rules only (models.Rules never changes the limits)
RULES = md.Rules(calib_min_first=8, fsrs_min_reviews=250, bandit_min_sends=15, dropout_min_students=10)
M31 = 2147483647


def u01(*parts):
    """A uniform number from a hash (sha256: hash31 changes only its low digits when the last character changes)."""
    return int(hashlib.sha256("|".join(str(p) for p in parts).encode()).hexdigest()[:13], 16) / float(16 ** 13)


def iso_day(day):
    return (bc.DAY_EPOCH + timedelta(days=day)).isoformat()


def at_iso(day, seconds):
    t = datetime(2024, 1, 1, tzinfo=timezone.utc) + timedelta(days=day, seconds=int(seconds) - 3600)
    return t.strftime("%Y-%m-%dT%H:%M:%S.000Z")


def item_offset(module, item_id):
    import random as _r
    return _r.Random(f"b|{module}|{item_id}").gauss(0.0, ITEM_SD)


ANON_SALT = "sim34a"   # with "sim34" none of the 20 ids falls in the nightly 1-in-5 hold-out (dropout never scored)
QUIT = {"strong": 28, "average": 32, "weak": 36, "lazy": 40}   # the kind's last seed stops studying from this day


def anon_of(kind, seed):
    return hashlib.sha256(f"{ANON_SALT}|{kind}|{seed}".encode()).hexdigest()[:32]


def studies34(kind, seed, d, seeds):
    if seed == seeds - 1 and d >= QUIT[kind] - 1:
        return False
    return sm.studies(kind, d)


# ---------------------------------------------------------------------------------------------------------------
# 1. Study + Home order (one simulated student, one arm)
# ---------------------------------------------------------------------------------------------------------------


class SimStudent(sm.Student):
    """simulate.Student + a hidden true b per question + the raw events the app uploads."""

    def __init__(self, kind, graph, seed, shift, tag, module, cards, shared):
        super().__init__(kind, graph, seed, shift=shift, tag=tag)
        self.module, self.cards_ref, self.shared = module, cards, shared
        self.cid = {it["id"]: module * 10000 + i + 1
                    for i, it in enumerate(sorted((x for x in graph["items"] if x["kind"] == "card"),
                                                  key=lambda x: x["id"]))}

    def p_question(self, item, hint):
        b = bp.item_b(item) + item_offset(self.module, item["id"]) - (sm.HINT_HELP if hint else 0.0)
        return bc.p_success(self.true[item["skill"]], b)

    def answer(self, pick, item, day):
        sh = self.shared
        c = self.cards_ref.get(item["id"]) if pick["kind"] == "card" else None
        if c is not None and c["due"] <= day:
            sh["due_done"] += 1
        ok, tms, chosen = super().answer(pick, item, day)
        if sh["events"] is not None:
            card = pick["kind"] == "card"
            sh["events"].append({
                "anon": sh["anon"], "kind": "review" if card else "answer",
                "item": str(self.cid[item["id"]]) if card else item["id"], "module_id": self.module,
                "difficulty": item.get("difficulty"), "time_ms": tms, "correct": bool(ok),
                "hint_used": bool(pick.get("hint")), "source": "daily5" if pick["group"] == "daily5" else "plan",
                "at": at_iso(day, sh["clock"]), "tz": 60})
        sh["clock"] += tms / 1000.0
        return ok, tms, chosen


def shelves_for(day, focus_subj, nb_tonight, studied_yesterday, has_cards):
    s = [{"id": "hero", "kind": "hero", "subject": focus_subj}]
    if nb_tonight:
        s.append({"id": "nb_tonight", "kind": "event", "subject": NB_SUBJ.get(date.fromordinal(
            bc.DAY_EPOCH.toordinal() + day).weekday())})
    s += [{"id": "quick_picks", "kind": "quickPicks", "subject": None},
          {"id": "two_min_cards", "kind": "tallCards", "subject": None},
          {"id": "fix_mistakes", "kind": "listRows", "subject": None}]
    if studied_yesterday:
        s.append({"id": "continue", "kind": "continueRow", "subject": None})
    s += [{"id": f"ready:{x}", "kind": "readyToLearn", "subject": x} for x in ("svt", "math", "phys")]
    if has_cards:
        s.append({"id": "review_soon", "kind": "reviewSoon", "subject": None})
    s += [{"id": "your_subjects", "kind": "progress", "subject": None},
          {"id": "bac_papers", "kind": "bacPapers", "subject": None},
          {"id": "your_channels", "kind": "channels", "subject": None},
          {"id": "friends_league", "kind": "friendsLeague", "subject": None}]
    return s


def nb_tonight(day):
    wd = date.fromordinal(bc.DAY_EPOCH.toordinal() + day).weekday()   # Mon 0 .. Sun 6
    return wd != 4                                                     # no Night Battle on Friday


def run_student34(kind, smods, seed, params, arm, keep_events, seeds=SEEDS):
    """run_stream_student (simulate.py) + Home opened before the plan + raw events + packed cards per day."""
    kp = sm.KINDS[kind]
    anon = anon_of(kind, seed)
    shared = {"anon": anon, "events": None, "clock": 0.0, "due_done": 0}
    subj_rng = __import__("random").Random(f"{kind}:{seed}:subjects")
    shifts, M = {}, {}
    for m, g, coef, subj in smods:
        if subj not in shifts:
            shifts[subj] = subj_rng.gauss(0, 0.3)
        cards = {}
        st = SimStudent(kind, g, seed, shifts[subj], f":{m}", m, cards, shared)
        M[m] = {"g": g, "coef": coef, "subj": subj, "st": st, "states": {}, "cards": cards, "seen": {},
                "skills": [s["id"] for s in g["skills"]], "q": [it for it in g["items"] if it["kind"] == "q"]}
    order = [m for m, _, _, _ in smods]
    mods_m = [(M[m]["states"], M[m]["cards"], M[m]["st"], M[m]["skills"]) for m in order]
    speed = 1.0
    history, notes_log, mc_hist, focus_log = [], [], {}, []
    server = __import__("random").Random(f"server:{seed}:m")
    usual = USUAL[int(u01("usual", kind, seed) * len(USUAL))]
    out = {"kind": kind, "seed": seed, "anon": anon, "usual": usual, "days": [], "events": [], "packs": []}
    if kp["placement"]:
        coefs = bp.subject_coefs(sm.BAC_SUBJECTS, "m")
        bank, owner = {}, {}
        for m in order:
            for q in M[m]["g"].get("placement", []):
                bank.setdefault(M[m]["subj"], []).append(q)
                owner[q["id"]] = m
        pl = bp.Placement(coefs, bank)
        while True:
            q = pl.next()
            if q is None:
                break
            st = M[owner[q["id"]]]["st"]
            p = bc.p_success(st.true.get(q["skill"], kp["ability"]), bc.b_from_difficulty(q.get("difficulty")))
            pl.record(q, st.r.random() < p)
        res = pl.result()
        for m in order:
            if M[m]["subj"] in res:
                bp.apply_placement(M[m]["states"], M[m]["skills"], res[M[m]["subj"]], START)
    last_study = None
    for d in range(DAYS):
        today = START + d
        day = sm.new_day(d)
        day.update(due_done=0, home=None, review_open=False, review_s=0.0, minute=None)
        shared["due_done"] = 0
        shared["events"] = [] if keep_events else None
        ctxs = {}
        sprior = bp.stream_prior([M[m]["states"] for m in order])
        for m in order:
            M[m]["st"].decay(today)
            g = M[m]["g"]
            ctxs[m] = bp.Ctx(skills=g["skills"], items=g["items"], states=M[m]["states"], cards=M[m]["cards"],
                             today=today, bac_frequency=g["bac_frequency"], bac_day=sm.BAC_DAY,
                             item_last_seen=M[m]["seen"], resting=set(), speed=speed, params=params,
                             prior_fallback=sprior)
        mods = [(m, ctxs[m], M[m]["coef"]) for m in order]
        cands = []
        tot = sum(M[m]["coef"] for m in order)
        for _ in range(15):
            x, m = server.random() * tot, order[-1]
            for mm in order:
                x -= M[mm]["coef"]
                if x < 0:
                    m = mm
                    break
            it = server.choice(M[m]["q"])
            cands.append(dict(it, id=f"{m}|{it['id']}"))
        if studies34(kind, seed, d, seeds):
            day["studied"] = True
            minute = max(7 * 60, min(21 * 60 + 50, usual + int((u01("min", kind, seed, d) - 0.5) * 60)))
            day["minute"] = minute
            shared["clock"] = minute * 60.0
            levels_before = {(m, s): bp.level_of(M[m]["states"], s) for m in order for s in M[m]["skills"]}
            f7 = {}
            last_days = sorted({dd for dd, _, _ in focus_log})[-bp.DAY_WINDOW:]
            for dd, m, sec in focus_log:
                if dd in last_days:
                    f7[m] = f7.get(m, 0.0) + sec
            # --- Home, opened once before the plan (stage 3a) --------------------------------------------------
            due = sum(len(ctxs[m].due_cards()) for m in order)
            weak_mod = {m: M[m]["coef"] * (len(ctxs[m].weak_skills()) + len(ctxs[m].ready_skills())) for m in order}
            weak_subj = []
            for m in sorted((m for m in order if weak_mod[m] > 0), key=lambda m: (-weak_mod[m], m)):
                if MOD_SUBJ[m] not in weak_subj:
                    weak_subj.append(MOD_SUBJ[m])
            focus0 = bp.choose_focus(mods, f7, kp["minutes"] * 60)
            shelves = shelves_for(today, MOD_SUBJ.get(focus0), nb_tonight(today), last_study == today - 1,
                                  any(M[m]["cards"] for m in order))
            evening = minute >= 17 * 60
            simple = ho.simple_rank(shelves, evening)
            brain, which = ho.brain_rank(shelves, evening, due, weak_subj)
            shown = brain if arm == "brain" else simple
            ids = [s["id"] for s in shown]
            rpos = ids.index("review_soon") if "review_soon" in ids else None
            day["home"] = {"simple": [s["id"] for s in simple], "brain": [s["id"] for s in brain], "which": which,
                           "evening": evening, "due": due, "weak": weak_subj, "rpos": rpos}
            if due > 0 and rpos is not None and u01("open", kind, seed, d) < OPEN_TOP * OPEN_DECAY ** (rpos - 1):
                day["review_open"] = True
                left = float(REVIEW_SHELF_S)
                for m in order:
                    if left <= 0 or not ctxs[m].due_cards():
                        continue
                    ctxs[m].speed = speed
                    ses = bp.Session(ctxs[m], [{"kind": "review", "budget_s": left, "order": "forgotten"}], left,
                                     mode="extra")
                    sm.play(ses, M[m]["st"], ctxs[m], today, day, [], mc_hist)
                    speed = ctxs[m].speed
                    left -= ses.elapsed
                    day["review_s"] += ses.elapsed
            # --- the plan (exactly simulate.run_stream_student) ------------------------------------------------
            merged, weak, bw = {}, [], {}
            for m in order:
                merged.update(M[m]["states"])
                weak += ctxs[m].weak_skills()
                bw.update({s: ctxs[m].bac_w(s) for s in M[m]["skills"]})
            prior = bp.student_prior(merged, [s for m in order for s in M[m]["skills"]], sprior)
            focus0 = bp.choose_focus(mods, f7, kp["minutes"] * 60)
            fill = [dict(x, id=f"{focus0}|{x['id']}") for x in ctxs[focus0].daily5_fill()] if focus0 else []
            d5 = bp.daily5_select(cands, merged, today, weak=weak, bac_w=bw, prior=prior, fill=fill,
                                  min_p=params["daily5_min_p"])
            d5 = [(int(x.split("|", 1)[0]), x.split("|", 1)[1]) for x in d5]
            plan = bp.build_day_plan(mods, chosen_minutes=kp["minutes"], history=history, daily5=d5, focus_s=f7,
                                     params=params)
            day["plan_min"], day["short"] = plan["minutes"], plan["short"]
            B = plan["finish_s"]
            elapsed, run_log, day_quit = 0.0, [], False
            for i, sg in enumerate(plan["segments"]):
                m = sg["module"]
                ctxs[m].speed = speed
                ses = bp.day_session(ctxs[m], sg, elapsed, B, last=(i == len(plan["segments"]) - 1), carry=run_log)
                q_left = (kp["quit_s"] - elapsed) if kp["quit_s"] else None
                quit_early = sm.play(ses, M[m]["st"], ctxs[m], today, day, run_log, mc_hist, q_left)
                speed = ctxs[m].speed
                elapsed += ses.elapsed
                sm.end_of_session(ses, day)
                if quit_early:
                    day_quit = True
                    break
                if ses.ended == "finish_line" or elapsed >= B:
                    break
            total = elapsed
            extras, extra_focus = 0, []
            if not day_quit:
                while bp.extra_allowed(extras, params) and M[order[0]]["st"].r.random() < kp["more_p"]:
                    f7b = dict(f7)
                    for mm, sec in list(bp.focus_credit(plan).items()) + \
                            [(x, params["extra_minutes"] * 60) for x in extra_focus]:
                        f7b[mm] = f7b.get(mm, 0.0) + sec
                    fm = bp.choose_focus(mods, f7b, params["extra_minutes"] * 60)
                    if fm is None:
                        break
                    extras += 1
                    extra_focus.append(fm)
                    blocks, fs = bp.extra_blocks(params)
                    ctxs[fm].speed = speed
                    ses = bp.Session(ctxs[fm], blocks, fs, mode="extra", carry=run_log[-2:])
                    sm.play(ses, M[fm]["st"], ctxs[fm], today, day, run_log, mc_hist)
                    speed = ctxs[fm].speed
                    total += ses.elapsed
            for mm, sec in bp.focus_credit(plan).items():
                focus_log.append((today, mm, sec))
            for mm in extra_focus:
                focus_log.append((today, mm, params["extra_minutes"] * 60))
            day["minutes"] = (total + day["review_s"]) / 60.0
            history.append({"day": today, "done_s": total, "quit": day_quit, "short": plan["short"],
                            "new": day["new_cards"]})
            day["solid_new"] = [s for m in order for s in M[m]["skills"]
                                if bp.level_of(M[m]["states"], s) == "solid" and levels_before[(m, s)] != "solid"]
            last_study = today
        day["due_done"] = shared["due_done"]
        sm.end_of_day(day, today, mods_m, sm.BAC_DAY)
        out["days"].append(day)
        if keep_events:
            out["events"].append(shared["events"])
            packs = []
            for m in order:
                st = M[m]["st"]
                lst = [dict(c, id=st.cid[cid], due=min(c["due"], 65535), last=min(c["last"], 65535))
                       for cid, c in M[m]["cards"].items()]
                if lst:
                    packs.append({"m": m, "mem": bc.pack_cards(lst)})
            out["packs"].append(packs)
    out["true_b"] = {}
    return out


# ---------------------------------------------------------------------------------------------------------------
# 2. Notifications: the node driver (real kl-push planners)
# ---------------------------------------------------------------------------------------------------------------


class Node:
    def __init__(self):
        self.p = subprocess.Popen(["node", os.path.join(HERE, "notif_driver.mjs")], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True, encoding="utf-8", cwd=ROOT)

    def day(self, req):
        self.p.stdin.write(json.dumps(req, separators=(",", ":")) + "\n")
        self.p.stdin.flush()
        line = self.p.stdout.readline()
        if not line:
            raise RuntimeError("notif_driver.mjs stopped")
        return json.loads(line)

    def close(self):
        self.p.stdin.close()
        self.p.wait(timeout=30)


def planner_facts(runs, d):
    """What SQL notif_plan_inputs would say about each simulated student on the morning of day d (before studying)."""
    out = []
    for r in runs:
        days = r["days"]
        past = [i for i in range(d) if days[i]["studied"]]
        last = past[-1] if past else None
        streak = 0
        i = d - 1
        while i >= 0 and days[i]["studied"]:
            streak += 1
            i -= 1
        ema = None
        mins = [days[i]["minute"] for i in past]
        if len(mins) >= 3:   # assumption: SQL learns an average study minute after 3 study days (EMA, alpha 0.3)
            e = float(mins[0])
            for x in mins[1:]:
                e = 0.7 * e + 0.3 * x
            ema = int(round(e))
        chosen = (r["usual"] // 15) * 15 if u01("chosen", r["anon"]) < 0.25 else None
        out.append({"u": r["anon"], "chosen": chosen, "ema": ema,
                    "days_inactive": (d - last) if last is not None else 1, "streak": streak,
                    "did_d5": bool(past), "nb_sub": u01("nb", r["anon"]) < 0.5, "bell": u01("bell", r["anon"]) < 0.5,
                    "studies": bool(days[d]["studied"]), "minute": days[d]["minute"]})
    return out


# ---------------------------------------------------------------------------------------------------------------
# 3. Nightly tuning
# ---------------------------------------------------------------------------------------------------------------


def bad_events(events, salt):
    out = []
    for k, e in enumerate(events):
        if e["kind"] == "answer" and e["correct"] and u01("bad", salt, k) < BAD_FLIP:
            e = dict(e, correct=False)
        out.append(e)
    return out


def paired_present(runs, last):
    """Students who studied in the 3 days up to `last` AND on one of those weekdays in the 14 days before
    (what models.safety_metrics pairs), from the study days of the simulation."""
    n = 0
    for r in runs:
        rec = {i % 7 for i in range(max(0, last - 2), last + 1) if i < len(r["days"]) and r["days"][i]["studied"]}
        lev = {i % 7 for i in range(max(0, last - 16), max(0, last - 2)) if r["days"][i]["studied"]}
        n += bool(rec & lev)
    return n


def choose_bad_day(runs, d, need):
    for b in range(d, d + 5):
        if b < DAYS and paired_present(runs, b) >= need:
            return b
    return d + 1


def canon(x):
    return json.dumps(x, sort_keys=True, separators=(",", ":"), default=str)


DIGEST = {"on": False, "nights": 0, "same": 0, "diff": [], "bytes": 0, "raw_bytes": 0}
_orig_run_night = nn.run_night


def _run_night_with_digest(inp, rules=md.DEFAULT_RULES):
    out = _orig_run_night(inp, rules)
    if DIGEST["on"]:
        by_day = {}
        for raw in inp["events"]:
            e = md.normalise(raw)
            if e is not None:
                by_day.setdefault(e["day"], []).append(e)
        evs = []
        for day in sorted(by_day):
            blob = dg.encode(iso_day(day), by_day[day], 1)
            DIGEST["bytes"] += len(blob)
            got = dg.decode(blob, iso_day(day))
            evs.extend(got[0])
        DIGEST["raw_bytes"] += sum(len(canon(e)) + 1 for e in inp["events"])
        out2 = _orig_run_night(dict(inp, events=evs), rules)
        DIGEST["nights"] += 1
        if canon(out) == canon(out2):
            DIGEST["same"] += 1
        else:
            DIGEST["diff"].append(inp["night"])
    return out


nn.run_night = _run_night_with_digest   # NightLoop.night calls the module's run_night


def check_limits(prev_calib, calib, prev_params, params, prev_bandit, bandit, reverted, rules, lim):
    """Per-night and total limits of models.Rules. lim collects counts."""
    # calibration
    for mod, f in calib.items():
        for it, row in (f.get("items") or {}).items():
            b, b0 = row["b"], row["b0"]
            lim["calib_checked"] += 1
            if abs(b - b0) > rules.calib_total + 1e-6:
                lim["calib_total_over"] += 1
            pf = (prev_calib.get(mod) or {}).get("items") or {}
            old = pf[it]["b"] if it in pf else b0
            if "calibration" not in reverted and abs(b - old) > rules.calib_step + 1e-6:
                lim["calib_step_over"] += 1
            lim["calib_max_step"] = max(lim["calib_max_step"], abs(b - old))
    # personal FSRS
    for a, p in params.items():
        w = p.get("w")
        if not w:
            continue
        w_old = (prev_params.get(a) or {}).get("w") or list(bc.FSRS6_DEFAULT_W)
        for i, (x, y) in enumerate(zip(w, w_old)):
            lim["fsrs_checked"] += 1
            lo, hi = md.FSRS_BOUNDS[i]
            if not (lo - 1e-9 <= x <= hi + 1e-9):
                lim["fsrs_bounds_out"] += 1
            if "fsrs" not in reverted and abs(x - y) > rules.fsrs_step * max(abs(y), 0.01) + 1e-6:
                lim["fsrs_step_over"] += 1
    # bandit
    for kind, ws in (bandit or {}).items():
        old = (prev_bandit or {}).get(kind) or {v: 1.0 / len(ws) for v in ws}
        lim["bandit_checked"] += 1
        if abs(sum(ws.values()) - 1.0) > 0.002:
            lim["bandit_sum_off"] += 1
        for v, x in ws.items():
            if x < rules.bandit_floor - 1e-4:
                lim["bandit_floor_under"] += 1
            if abs(x - old.get(v, x)) > rules.bandit_step + 1e-4:
                lim["bandit_step_over"] += 1
            lim["bandit_max_step"] = max(lim["bandit_max_step"], abs(x - old.get(v, x)))


def new_lim():
    return {k: 0 for k in ("calib_checked", "calib_total_over", "calib_step_over", "fsrs_checked", "fsrs_bounds_out",
                           "fsrs_step_over", "bandit_checked", "bandit_sum_off", "bandit_floor_under",
                           "bandit_step_over", "gentle_over")} | {"calib_max_step": 0.0, "bandit_max_step": 0.0,
                                                                   "gentle_max_run": 0}


# ---------------------------------------------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------------------------------------------


def stage2_regression():
    """Section 10.2 baseline row '3013 chemistry base' (10 students per kind, 30 days): must give the same numbers."""
    graph, res = sm.run_all(dict(bp.PARAMS), seeds=10, days=30, graph=sm.load_graph(module=3013))
    ev = sm.evaluate(res)
    rows = sum(1 for k in ev.values() for v in k.values() if "pass" in v)
    passed = sum(1 for k in ev.values() for v in k.values() if v.get("pass"))
    return {"success": {k: round(100 * ev[k]["success_80_90"]["value"], 1) for k in ev},
            "weak_week": round(100 * ev["weak"]["weak_never_below_75_week"]["value"], 1),
            "weak_windows": ev["weak"]["weak_never_below_75_week"]["windows_below"],
            "rows": rows, "passed": passed}


def main():
    global DAYS
    ap = argparse.ArgumentParser()
    ap.add_argument("--no-report", action="store_true")
    ap.add_argument("--seeds", type=int, default=SEEDS)
    ap.add_argument("--days", type=int, default=DAYS)
    ap.add_argument("--skip-reg", action="store_true")
    ap.add_argument("--from-json", action="store_true", help="only rewrite section 11 from --out (no new run)")
    ap.add_argument("--out", default=os.path.join(HERE, "results34.json"))
    ap.add_argument("--undo-only", action="store_true", help="only the all-auto nights (the undo row), no report")
    ap.add_argument("--undo-json", default=os.path.join(HERE, "results34_undo40.json"))
    a = ap.parse_args()
    DAYS = a.days
    if a.from_json:
        write_report(report(load_with_undo(a.out, a.undo_json)), a.no_report)
        return
    undo_only = a.undo_only
    t0 = time.time()
    params = dict(bp.PARAMS)
    smods = sm.load_stream("m")
    true_b = {}
    for m, g, _, _ in smods:
        for it in g["items"]:
            if it["kind"] == "q":
                true_b[(m, it["id"])] = bp.item_b(it) + item_offset(m, it["id"])

    # 1. study, both arms
    runs = {"simple": [], "brain": []}
    for kind in sm.KINDS:
        for s in range(a.seeds):
            runs["brain"].append(run_student34(kind, smods, s, params, "brain", keep_events=True, seeds=a.seeds))
            if not undo_only:
                runs["simple"].append(run_student34(kind, smods, s, params, "simple", keep_events=False,
                                                    seeds=a.seeds))
    t_study = time.time() - t0
    print(f"study: {len(runs['brain'])} students x 2 arms x {DAYS} days, {t_study:.0f}s", flush=True)

    # 2 + 3. nights and pushes, day by day
    brain_runs = runs["brain"]
    anons = [r["anon"] for r in brain_runs]
    loops = {"off": nn.NightLoop(RULES, {m: "off" for m in nn.MODELS}),
             "shadow": nn.NightLoop(RULES, {m: "shadow" for m in nn.MODELS}),
             "auto": nn.NightLoop(RULES, {m: "auto" for m in nn.MODELS})}
    if undo_only:
        loops = {"auto": loops["auto"]}
    bad_day = None
    bad_note = None
    node = Node()
    notif_rows = {k: [] for k in loops}
    push_days = []
    shadow_same = {"nights": 0, "same": 0, "diff_nights": []}
    lim = {k: new_lim() for k in ("shadow", "auto")}
    gentle_run = {}
    night_log = []
    calib_err = []
    calib_target = []
    for d in range(DAYS):
        night = iso_day(START + d)
        outs = {}
        for name, loop in loops.items():
            ev = [] if d == 0 else [e for r in brain_runs for e in r["events"][d - 1]]
            if name == "auto" and bad_day is not None and d - 1 == bad_day:
                ev = bad_events(ev, d)
            cards = {} if d == 0 else {r["anon"]: r["packs"][d - 1] for r in brain_runs}
            prev_calib = copy.deepcopy(loop.calib)
            prev_params = copy.deepcopy(loop.params)
            prev_bandit = (loop.prev or {}).get("bandit")
            DIGEST["on"] = name == "auto" and d >= DIGEST_FROM and not undo_only
            out = loop.night(night, ev, cards=cards, notif=notif_rows[name][d - 1] if d else [], anons=anons)
            DIGEST["on"] = False
            outs[name] = out
            if name in lim:
                check_limits(prev_calib, loop.calib, prev_params, out["params"], prev_bandit,
                             out["summary"].get("bandit"), set(out["summary"]["reverted"]), RULES, lim[name])
                for an in anons:
                    g = bool((loop.params.get(an) or {}).get("gentle"))
                    key = (name, an)
                    gentle_run[key] = gentle_run.get(key, 0) + 1 if g else 0
                    lim[name]["gentle_max_run"] = max(lim[name]["gentle_max_run"], gentle_run[key])
                    if gentle_run[key] > RULES.gentle_max_days:
                        lim[name]["gentle_over"] += 1
        if bad_day is None and d + 1 >= BAD_FROM_NIGHT:
            went = [m for m, x in outs["auto"]["summary"]["models"].items() if x["live_since"] == night]
            if went:
                bad_day = choose_bad_day(brain_runs, d, RULES.undo_min_students)
                bad_note = {"after_live": went, "live_night": d + 1, "bad_day": bad_day,
                            "paired_expected": paired_present(brain_runs, bad_day)}
            elif d + 1 == BAD_FALLBACK:
                bad_day = d + 1
                bad_note = {"after_live": [], "live_night": None, "bad_day": bad_day,
                            "paired_expected": paired_present(brain_runs, bad_day)}
        items = [(mod, it, row) for mod, f in loops["auto"].calib.items() for it, row in (f.get("items") or {}).items()]
        if items:   # live b of the all-auto run vs the hidden true b (only nights with a live calibration file)
            e_live = sum(abs(row["b"] - true_b[(int(mod), it)]) for mod, it, row in items) / len(items)
            e_0 = sum(abs(row["b0"] - true_b[(int(mod), it)]) for mod, it, row in items) / len(items)
            calib_err.append((d + 1, len(items), e_0, e_live))
        if undo_only:
            night_log.append({"auto": {"summary": outs["auto"]["summary"],
                                       "w_students": sum(1 for p in loops["auto"].params.values() if p.get("w")),
                                       "gentle": sum(1 for p in loops["auto"].params.values() if p.get("gentle")),
                                       "hint_keys": sorted({kk for h in outs["auto"]["hints"].values() for kk in h}),
                                       "calib_items": sum(len(f.get("items") or {}) for f in loops["auto"].calib.values())}})
            resp = node.day({"day": night, "students": planner_facts(brain_runs, d),
                             "hints_a": outs["auto"]["hints"], "hints_b": outs["auto"]["hints"]})
            notif_rows["auto"].append([dict(v, day=night) for v in resp["modes"]["brain_b"]["variants"]])
            if d % 10 == 9:
                print(f"night {d + 1}/{DAYS} {time.time() - t0:.0f}s", flush=True)
            continue
        shadow_same["nights"] += 1
        if all(canon(outs["off"][k]) == canon(outs["shadow"][k]) for k in ("params", "hints", "calib")):
            shadow_same["same"] += 1
        else:
            shadow_same["diff_nights"].append(night)
        night_log.append({k: {"summary": outs[k]["summary"], "n_params": len(loops[k].params),
                              "w_students": sum(1 for p in loops[k].params.values() if p.get("w")),
                              "gentle": sum(1 for p in loops[k].params.values() if p.get("gentle")),
                              "hint_keys": sorted({kk for h in outs[k]["hints"].values() for kk in h}),
                              "calib_items": sum(len(f.get("items") or {}) for f in loops[k].calib.values())}
                          for k in ("shadow", "auto")})
        resp = node.day({"day": night, "students": planner_facts(brain_runs, d),
                         "hints_a": outs["shadow"]["hints"], "hints_b": outs["auto"]["hints"]})
        push_days.append(resp)
        day_iso = night
        for name in loops:
            mode = "brain_b" if name == "auto" else "rules"
            notif_rows[name].append([dict(v, day=day_iso) for v in resp["modes"][mode]["variants"]])
        if d + 1 in (20, 40, 60) or d == DAYS - 1:
            evs = [e for e in (md.normalise(x) for x in loops["shadow"].events) if e is not None]
            evs = [e for e in evs if e["day"] < START + d]
            cal = md.calibration(evs, {}, RULES)
            if cal["target"]:
                ks = sorted(cal["target"])
                first = {}
                for e in evs:
                    if e["kind"] == "answer" and e["correct"] is not None:
                        kk = (e["module"], e["item"], e["anon"])
                        if kk not in first or e["ts"] < first[kk][0]:
                            first[kk] = (e["ts"], e["hint"], e["correct"])
                hs = {}
                for (mo, it, _a), (_t, hnt, ok) in first.items():
                    x = hs.setdefault((mo, it), [0, 0, 0])
                    x[0] += 1
                    x[1] += 1 if hnt else 0
                    x[2] += 1 if (hnt and ok) else 0
                lo = [k for k in ks if hs[k][1] / hs[k][0] <= 0.2]
                hi = [k for k in ks if hs[k][1] / hs[k][0] >= 0.5]
                bias = lambda kk: (sum(cal["target"][k] - true_b[k] for k in kk) / len(kk)) if kk else None  # noqa
                calib_target.append((d + 1, len(ks),
                                     sum(abs(cal["apply"][k][1] - true_b[k]) for k in ks) / len(ks),
                                     sum(abs(cal["target"][k] - true_b[k]) for k in ks) / len(ks),
                                     sum(abs(cal["apply"][k][0] - true_b[k]) for k in ks) / len(ks),
                                     bias(ks), len(lo), bias(lo), len(hi), bias(hi),
                                     sum(hs[k][2] for k in ks) / max(1, sum(hs[k][0] for k in ks))))
        if d % 10 == 9:
            print(f"night {d + 1}/{DAYS} {time.time() - t0:.0f}s", flush=True)
    node.close()
    if undo_only:
        res = {"seeds": a.seeds, "students": len(brain_runs), "bad": bad_note, "calib_err": calib_err,
               "calib_gate": calib_gate(night_log),
               "nights": undo_summary(night_log, bad_day), "seconds": round(time.time() - t0)}
        with open(a.undo_json, "w", encoding="utf-8", newline="\n") as f:
            json.dump(res, f, indent=1, default=str)
        print(json.dumps(res, indent=1, default=str)[:3000])
        return
    lag = []   # hint m (median minute of the last 14 days' answers / reviews) - median study START minute
    for r in brain_runs:
        h = outs["shadow"]["hints"].get(r["anon"]) or {}
        st = sorted(dd["minute"] for dd in r["days"][-14:] if dd["studied"])
        if "m" in h and st:
            lag.append(h["m"] - st[len(st) // 2])
    t_nights = time.time() - t0 - t_study
    reg = stage2_regression() if not a.skip_reg else {"success": {k: 0 for k in sm.KINDS}, "weak_week": 0, "weak_windows": 0, "rows": 0, "passed": 0}
    secs = time.time() - t0
    print(f"nights + pushes {t_nights:.0f}s; total {secs:.0f}s", flush=True)
    res = analyse(runs, push_days, night_log, lim, shadow_same, calib_err, reg, bad_day)
    res["bad"] = bad_note
    res["calib_gate"] = calib_gate(night_log)
    res["m_lag"] = sorted(lag)
    res["calib_target"] = calib_target
    res["seconds"] = round(secs)
    with open(a.out, "w", encoding="utf-8", newline="\n") as f:
        json.dump(res, f, indent=1, default=str)
    write_report(report(load_with_undo(a.out, a.undo_json)), a.no_report)


def load_with_undo(path, undo_path):
    R = json.load(open(path, encoding="utf-8"))
    if os.path.isfile(undo_path):
        R["undo40"] = json.load(open(undo_path, encoding="utf-8"))
    return R


def calib_gate(night_log, name="auto"):
    """Calibration converge gate per night (advisor 20 Dec): blocked reasons, nights live, nights passing."""
    why, live, passed = {}, 0, 0
    for x in night_log:
        c = x[name]["summary"]["models"]["calibration"]
        b = c.get("blocked") or "passed"
        why[b] = why.get(b, 0) + 1
        live += c["state"] == "live"
        passed += bool(c.get("converge"))
    return {"why": why, "live_nights": live, "passed": passed}


def undo_summary(night_log, bad_day, name="auto"):
    """The undo facts of one run: go-live / undo events, the undo check per night, what the bad-night undo restored."""
    trans, prev = [], {m: "shadow" for m in nn.MODELS}
    checks = {}
    for i, x in enumerate(night_log):
        sm_ = x[name]["summary"]
        c = sm_["undo"].get("check")
        checks[c] = checks.get(c, 0) + 1
        for m in nn.MODELS:
            ms = sm_["models"][m]
            if ms["state"] != prev[m]:
                trans.append({"night": i + 1, "model": m, "from": prev[m], "to": ms["state"], "streak": ms["streak"],
                              "switch": ms["switch"]})
            prev[m] = ms["state"]
    undo = [{"night": i + 1, "why": x[name]["summary"]["undo"]["why"], "models": x[name]["summary"]["undo"]["models"],
             "metrics": x[name]["summary"]["metrics"]} for i, x in enumerate(night_log)
            if x[name]["summary"]["undo"]["fired"]]
    drops = [i + 1 for i, x in enumerate(night_log) if x[name]["summary"]["undo"]["drop_seen"]]
    drop_metrics = {i + 1: x[name]["summary"]["metrics"] for i, x in enumerate(night_log)
                    if x[name]["summary"]["undo"]["drop_seen"]}
    rest = None
    bad = [x for x in undo if bad_day is not None and bad_day + 2 <= x["night"] <= bad_day + 4]
    if bad:
        ux = bad[0]
        u = ux["night"]
        before, at = night_log[u - 2][name], night_log[u - 1][name]
        rest = {"night": u, "models": ux["models"], "why": ux["why"],
                "still_live": [m for m in nn.MODELS if at["summary"]["models"][m]["state"] == "live"],
                "live_since": {m: at["summary"]["models"][m]["live_since"] for m in nn.MODELS},
                "before": {"w_students": before["w_students"], "gentle": before["gentle"],
                           "calib_items": before["calib_items"], "hint_keys": before["hint_keys"],
                           "bandit": "bandit" in before["summary"]},
                "after": {"w_students": at["w_students"], "gentle": at["gentle"], "calib_items": at["calib_items"],
                          "hint_keys": at["hint_keys"], "bandit": "bandit" in at["summary"]},
                "metrics": ux["metrics"]}
    bad_metrics = None
    if bad_day is not None and bad_day + 2 <= len(night_log):
        bad_metrics = night_log[bad_day + 1][name]["summary"]["metrics"]
        bad_metrics = dict(bad_metrics, check=night_log[bad_day + 1][name]["summary"]["undo"].get("check"))
    other = [x for x in undo if not (bad_day is not None and bad_day + 2 <= x["night"] <= bad_day + 4)]
    return {"trans": trans, "undo": undo, "drops": drops, "drop_metrics": drop_metrics, "checks": checks,
            "restore": rest, "other": other,
            "bad_metrics": bad_metrics}


def write_report(text, no_report):
    print(text)
    if not no_report:
        path = os.path.join(ROOT, "docs", "claude", "BRAIN_SIM_REPORT.md")
        old = open(path, encoding="utf-8").read()
        cut = old.find("\n## 11. ")
        if cut >= 0:
            old = old[:cut].rstrip("\n") + "\n"
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(old.rstrip("\n") + "\n\n\n" + text)
        print("wrote", path)


# ---------------------------------------------------------------------------------------------------------------
# analysis + report
# ---------------------------------------------------------------------------------------------------------------


def analyse(runs, push_days, night_log, lim, shadow_same, calib_err, reg, bad_day=None):
    R = {"reg": reg, "lim": lim, "shadow_same": shadow_same, "calib_err": calib_err, "bad_day": bad_day}
    # --- Home
    h = {"days": 0, "hero_first": 0, "max_move": 0, "evening_days": 0, "nb_pinned": 0, "nb_evening": 0,
         "which": {}, "lift_days": 0, "review_pos": {"simple": [], "brain": []}}
    for r in runs["brain"]:
        for dd in r["days"]:
            x = dd["home"]
            if not x:
                continue
            h["days"] += 1
            h["which"][x["which"]] = h["which"].get(x["which"], 0) + 1
            h["hero_first"] += x["simple"][0] == "hero" and x["brain"][0] == "hero"
            mv = max(abs(x["brain"].index(s) - i) for i, s in enumerate(x["simple"]))
            h["max_move"] = max(h["max_move"], mv)
            if x["evening"] and "nb_tonight" in x["simple"]:
                h["nb_evening"] += 1
                h["nb_pinned"] += x["simple"].index("nb_tonight") == x["brain"].index("nb_tonight")
            if "review_soon" in x["simple"]:
                h["review_pos"]["simple"].append(x["simple"].index("review_soon"))
                h["review_pos"]["brain"].append(x["brain"].index("review_soon"))
                h["lift_days"] += x["due"] > 0
    arms = {}
    for arm in ("simple", "brain"):
        rs = runs[arm]
        n = len(rs)
        arms[arm] = {
            "opens": sum(1 for r in rs for dd in r["days"] if dd["review_open"]),
            "due_done": sum(dd["due_done"] for r in rs for dd in r["days"]),
            "backlog_mean": sum(dd["backlog"] for r in rs for dd in r["days"]) / (n * DAYS),
            "backlog_last7": sum(dd["backlog"] for r in rs for dd in r["days"][-7:]) / (n * 7),
            "backlog_max": max(dd["backlog"] for r in rs for dd in r["days"]),
            "review_min": sum(dd["review_s"] for r in rs for dd in r["days"]) / 60.0 / n,
            "answers": sum(dd["answers"] for r in rs for dd in r["days"]),
            "success": sum(dd["right"] for r in rs for dd in r["days"]) / max(1, sum(dd["answers"] for r in rs for dd in r["days"])),
            "level_end": sum(r["days"][-1]["level_index"] for r in rs) / n,
            "per_kind": {k: {"due_done": sum(dd["due_done"] for r in rs if r["kind"] == k for dd in r["days"]),
                             "backlog_last7": sum(dd["backlog"] for r in rs if r["kind"] == k for dd in r["days"][-7:])
                             / (7 * sum(1 for r in rs if r["kind"] == k)),
                             "opens": sum(1 for r in rs if r["kind"] == k for dd in r["days"] if dd["review_open"])}
                         for k in sm.KINDS},
        }
    h["arms"] = arms
    daily = []
    for i in range(DAYS):
        row = {"day": i + 1}
        for arm in ("simple", "brain"):
            rs = runs[arm]
            row[arm] = {"due_done": sum(r["days"][i]["due_done"] for r in rs),
                        "backlog": sum(r["days"][i]["backlog"] for r in rs) / len(rs),
                        "opens": sum(1 for r in rs if r["days"][i]["review_open"])}
        for mode in ("rules", "brain_b"):
            per = push_days[i]["modes"][mode]["per"]
            row[mode] = {"sends": sum(len(p["sends"]) for p in per.values()),
                         "opens": sum(1 for p in per.values() for s in p["sends"] if s["opened"])}
        daily.append(row)
    R["home"], R["daily"] = h, daily
    # --- pushes
    P = {}
    for mode in ("rules", "shadow", "brain_a", "brain_b"):
        c = {}
        for pdx in push_days:
            for k, v in pdx["modes"][mode]["checks"].items():
                c[k] = max(c.get(k, 0), v) if k == "moved_max" else c.get(k, 0) + v
        per_all = [p for pdx in push_days for p in pdx["modes"][mode]["per"].values()]
        c["student_days"] = len(per_all)
        c["sends"] = sum(len(p["sends"]) for p in per_all)
        c["unasked"] = sum(p["unasked"] for p in per_all)
        c["max_unasked"] = max(p["unasked"] for p in per_all)
        c["study"] = sum(1 for p in per_all for s in p["sends"] if s["kind"] == "study")
        c["study_opened"] = sum(1 for p in per_all for s in p["sends"] if s["kind"] == "study" and s["opened"])
        c["late_skip"] = sum(p.get("late_skip", 0) for p in per_all)
        c["nb_rows"] = sum(1 for p in per_all for s in p["sends"] if s["kind"] == "nb")
        c["vw_sends"] = sum(1 for p in per_all for s in p["sends"] if s.get("vw"))
        c["paused"] = sum(1 for p in per_all if any(x in ("study:backoff_paused", "study:backoff_stopped")
                                                    for x in p["skips"]))
        c["alerts"] = sum(len(pdx["modes"][mode]["alerts"]) for pdx in push_days)
        P[mode] = c
    diff = {}
    for pdx in push_days:
        for k, v in (pdx["modes"]["shadow"]["diff"] or {}).items():
            diff[k] = diff.get(k, 0) + v
    same_sends = sum(1 for pdx in push_days
                     if canon(pdx["modes"]["shadow"]["per"]) == canon(pdx["modes"]["rules"]["per"]))
    P["shadow_diff"], P["shadow_same_days"] = diff, same_sends
    R["push"] = P
    # --- nights
    N = {}
    for name in ("shadow", "auto"):
        trans, live_ok, live_bad, states = [], 0, 0, {}
        prev_state = {m: "shadow" for m in nn.MODELS}
        for i, x in enumerate(night_log):
            sm_ = x[name]["summary"]
            for m in nn.MODELS:
                ms = sm_["models"][m]
                if ms["state"] != prev_state[m]:
                    trans.append({"night": i + 1, "model": m, "from": prev_state[m], "to": ms["state"],
                                  "streak": ms["streak"], "switch": ms["switch"]})
                    if ms["state"] == "live":
                        if ms["switch"] == "auto" and ms["streak"] >= RULES.live_after_nights and not sm_["undo"]["drop_seen"]:
                            live_ok += 1
                        else:
                            live_bad += 1
                prev_state[m] = ms["state"]
                states.setdefault(m, {}).setdefault(ms["state"], 0)
                states[m][ms["state"]] += 1
        undo = [{"night": i + 1, "why": x[name]["summary"]["undo"]["why"], "models": x[name]["summary"]["undo"]["models"],
                 "metrics": x[name]["summary"]["metrics"]} for i, x in enumerate(night_log)
                if x[name]["summary"]["undo"]["fired"]]
        drops = [i + 1 for i, x in enumerate(night_log) if x[name]["summary"]["undo"]["drop_seen"]]
        elig = {m: max(x[name]["summary"]["models"][m]["eligible"] for x in night_log) for m in nn.MODELS}
        beats = {m: sum(1 for x in night_log if x[name]["summary"]["models"][m]["beat"]) for m in nn.MODELS}
        scored = {m: sum(1 for x in night_log if x[name]["summary"]["models"][m]["beat"] is not None) for m in nn.MODELS}
        N[name] = {"trans": trans, "live_ok": live_ok, "live_bad": live_bad, "states": states, "undo": undo,
                   "drops": drops, "eligible_max": elig, "beats": beats, "scored": scored,
                   "w_students": [x[name]["w_students"] for x in night_log],
                   "gentle": [x[name]["gentle"] for x in night_log],
                   "calib_items": [x[name]["calib_items"] for x in night_log],
                   "hint_keys": sorted({k for x in night_log for k in x[name]["hint_keys"]}),
                   "events_last": night_log[-1][name]["summary"]["events"]}
    U = {name: undo_summary(night_log, bad_day if name == "auto" else None, name) for name in ("shadow", "auto")}
    rest = U["auto"]["restore"]
    N["undo_facts"] = U
    N["restore"] = rest
    N["digest"] = {k: DIGEST[k] for k in ("nights", "same", "diff", "bytes", "raw_bytes")}
    R["nights"] = N
    return R


def pf(ok):
    return "PASS" if ok else "FAIL"


OLD_PF = {   # first run (commit cf9cdd5, tools/brain/sim/results34_v1.json), before the advisor's 19 Dec fixes
    "notif": ("PASS", "0 rules broken"), "move": ("PASS", "1816 moves, 0 over 30"), "home": ("PASS", "820 opens"),
    "shadow": ("PASS", "60 / 60 nights"), "limits": ("PASS", "0 over"),
    "live": ("PASS", "3 go-lives, all streak >= 7 + auto"),
    "undo20": ("PASS", "night 51: dropout undone (unpaired test, any group size)"),
    "undo40": ("-", "not run"),
    "calib": ("FAIL", "night 60: content 0.406 -> fit 0.546"),
    "digest": ("PASS", "20 / 20 nights"), "reg": ("PASS", "92.4 / 88.2 / 81.5 / 81.3, 17/19"),
    "false_undo": ("FAIL (finding)", "undo on night 39 without a bad day; 8 drop nights in the shadow run"),
    "m_before": ("FAIL (finding)", "hint m - start minute -14 .. 14 (median 5)"),
    "bandit": ("FAIL (finding)", "io_live gave no notif rows (SQL 171 reads only rows > 90 days old)"),
}


OLD_PF["early40"] = ("-", "not run")
PF_19DEC = {   # 19 Dec night run (commit 03c3354): paired undo, unhinted calibration, hint m - 20, bandit per form
    "notif": ("PASS", "0 rules broken"), "move": ("PASS", "1884 moves, 0 over 30"), "home": ("PASS", "820 opens"),
    "shadow": ("PASS", "60 / 60 nights"), "limits": ("PASS", "0 over"), "live": ("PASS", "4 go-lives, 0 bad"),
    "undo20": ("NO DECISION (by rule)", "16 paired students < 30"),
    "undo40": ("PASS", "night 52: dropout undone, 36 paired students"),
    "early40": ("FAIL", "real drop seen on 6 nights without a bad day (11, 12, 34, 38, 39, 40)"),
    "calib": ("FAIL", "fit 0.439 -> 0.435, but live b 0.424 -> 0.564 (drifts)"),
    "digest": ("PASS", "20 / 20 nights"), "reg": ("PASS", "92.4 / 88.2 / 81.5 / 81.3, 17/19"),
    "false_undo": ("PASS", "0 undo, 0 drop nights (20 students)"),
    "m_before": ("PASS", "-37 .. -16 (median -20)"), "bandit": ("PASS", "eligible up to 3 groups"),
}
PF_ORDER = ("notif", "move", "home", "shadow", "limits", "live", "undo20", "undo40", "false_undo", "early40",
            "calib", "digest", "reg", "m_before", "bandit")


def calib_verdict(ce, gate):
    """Advisor 20 Dec: calibration must either converge or stay blocked - never a live b that drifts away from the
    hidden true b. ce = [(night, items, content error, live error)] on nights with live files."""
    drift = [c for c in ce if c[3] > c[2] + 1e-9]
    if drift:
        return "FAIL", (f"live b further from the true b than the content b on {len(drift)} nights (first: night "
                        f"{drift[0][0]}, {drift[0][2]:.3f} -> {drift[0][3]:.3f})")
    why = ", ".join(f"{k} {v}" for k, v in sorted((gate or {}).get("why", {}).items()))
    if ce:
        return "PASS (converges)", (f"live on {len(ce)} nights, never drifted; night {ce[-1][0]}: {ce[-1][1]} items, "
                                    f"content {ce[-1][2]:.3f} -> live {ce[-1][3]:.3f}; gate per night: {why}")
    return "PASS (stays blocked)", f"never live; gate per night: {why}"


def undo40_row(U):
    if not U:
        return "-", "not run"
    n = U["nights"]
    rest, bm, b = n.get("restore"), n.get("bad_metrics") or {}, U.get("bad") or {}
    if not b or b.get("bad_day") is None:
        return "FAIL", "no go-live, no bad day"
    bd = b["bad_day"]
    ok = bool(rest) and rest["night"] == bd + 2 and bool(rest["models"])
    if rest:
        for m in rest["models"]:
            ok &= {"fsrs": rest["after"]["w_students"] == 0, "calibration": rest["after"]["calib_items"] == 0,
                   "bandit": not rest["after"]["bandit"], "dropout": rest["after"]["gentle"] == 0}[m]
    txt = (f"{U['students']} students (all-auto nights): " + (
        f"night {rest['night']} undone {', '.join(rest['models'])} (why {rest['why']}; paired students "
        f"{rest['metrics']['students'][0]}, success 3 days {100 * rest['metrics']['success_3d']:.1f} % vs paired 14 days "
        f"{100 * rest['metrics']['success_14d']:.1f} %, events {rest['metrics']['n'][0]} / {rest['metrics']['n'][1]}); "
        f"before -> after: personal w {rest['before']['w_students']} -> {rest['after']['w_students']}, calibrated items "
        f"{rest['before']['calib_items']} -> {rest['after']['calib_items']}, gentle {rest['before']['gentle']} -> "
        f"{rest['after']['gentle']}, bandit {'yes' if rest['before']['bandit'] else 'no'} -> "
        f"{'yes' if rest['after']['bandit'] else 'no'}" if rest else
        f"bad night {bd + 2}: no undo (check {bm.get('check')}, paired students "
        f"{(bm.get('students') or ['?'])[0]})")
        + f"; bad day after the go-live of {', '.join(b.get('after_live') or []) or '-'} on night {b.get('live_night')}"
        + f"; other undo nights {len(n['other'])}; drop seen before the bad day on nights "
        + (", ".join(str(x) for x in n["drops"] if x < bd + 2) or "none")
        + " (no model live < 7 nights then, so nothing undone); nights by check: "
        + ", ".join(f"{k} {v}" for k, v in sorted(n["checks"].items())))
    return ("PASS" if ok else "FAIL"), txt


def report(R):
    H, P, N, L = R["home"], R["push"], R["nights"], R["lim"]
    A = H["arms"]
    o = []
    w = o.append
    bad_day = R.get("bad_day")
    bnote = R.get("bad") or {}
    U40 = R.get("undo40")
    w("## 11. Stages 3 + 4 (advisor 18 Dec): 60 days with Home order, notifications and nightly tuning")
    w("")
    w("Generated by `python tools/brain/sim/sim34.py` (every number below comes from that run; fixed seeds, the same "
      "numbers on every run). Code: tools/brain/sim/sim34.py, home_order.py, notif_driver.mjs. Not generated by "
      "report.py (a re-run of report.py rewrites this file without sections 10 and 11).")
    w("")
    w("### 11.0 Changes since the first run (advisor decisions 19 Dec night)")
    w("")
    w("**20 Dec (advisor answers Q1 + Q2), now:**")
    w("")
    w(f"- Q1 calibration: (a) an item's b moves only with >= {md.CALIB_MIN_MOVE} UNHINTED first answers (hard "
      "constant, not lowerable by the simulator); (b) step = sign(D) x max(0, |D| - SE), capped at 0.15, D = fitted b "
      "- live b, SE = 1 / sqrt(1 + sum p(1-p)) over the item's training answers (prior + Fisher information): a "
      "change inside one SE does not move the item; (c) HARD BLOCK: a night counts as a win only when the converge "
      f"test passes: >= {md.CONVERGE_MIN_TEST} held-out unhinted first answers AND tonight's b beats the CONTENT b "
      f"by >= {md.CONVERGE_MARGIN} log-loss per held-out answer AND the live b is not worse than the content b on "
      "the same answers. A live calibration that fails it goes back to shadow that night (files emptied). Why: the "
      "held-out answers were never seen by the fit, and the comparison is against the fixed content b (not "
      "yesterday's live b), so slow drift cannot ratchet night after night.")
    w("- Q2 undo: residual = observed - predicted success for the same answers. Prediction for an answer = "
      "p(theta, content b0), theta = the student's own fit over their 14-day level window, separately for answers "
      "with and without a hint (the brain shows the hint when its P is low, so they are two different tests; < 5 "
      "answers in one condition = the student's overall theta); "
      "for a review = FSRS-6 retrievability with the default weights. Paired per student on the same weekdays, "
      ">= 30 students; the residual drop must be > 3 points AND > 2 SE AND >= 50 events.")
    w("- Simulator: notif_driver imports the real kl-push planner, so it now includes kl-push commit 5d4a16c (a brain "
      "hint minute in a blocked time moves EARLIER first). The 40-student variant also reports calibration.")
    w("")
    w("**19 Dec night:** code changes in tools/brain/nightly (the live job) - then the same 20 students, 60 days and "
      "seeds were re-run:")
    w("")
    w("1. Calibration (models.first_answers): only first answers WITHOUT a hint count; a hinted first answer is "
      "dropped (it was counted wrong before). Same rows feed the fit and the held-out score.")
    w(f"2. Undo (models.safety_metrics / undo_check): each student is compared with themself on the same weekdays "
      f"(3-day window vs the 14 days before, weekdays that appear in both), and the test only counts with >= "
      f"{RULES.undo_min_students} students in both windows; otherwise no undo decision that night (logged as "
      "summary.undo.check = too_few_students). The > 3 points AND > 2 SE AND >= 50 events rules stay on top.")
    w("3. Hint m (night.py): median over the last 14 days of each day's FIRST event minute, minus 20 min, clamped "
      "to 07:00-21:44 (the latest study minute in kl-push). The per-day window clamp (school, Maghrib, Ramadan) "
      "stays in kl-push (see 11.6).")
    w("4. Bandit: one group per kind + form (models.bandit_group: 'study.streak', 'study.daily5', ...); io_live "
      "fills `notif` from the new SQL 175 brain_nightly_notif (live send log kl_notif_sends; NOT run on "
      "production), with the old brain_nightly_config notif as fallback.")
    w("5. NightLoop accepts digest-decoded events ('_n': 1); BRAIN_STAGE4_NOTES: FSRS step floor 0.01 (as the code).")
    w(f"6. Simulator: the bad day is no longer fixed at day 50; it is put right after the first go-live from night "
      f"{BAD_FROM_NIGHT} (the undo only touches models live < 7 nights), on a day with >= {RULES.undo_min_students} "
      "paired students when one comes in the next 5 days. 40-student variant (10 per kind, all-auto nights only) for "
      "the undo row.")
    w("")
    w("| Rule | First run (18 Dec) | | 19 Dec night | | Now (20 Dec) | |")
    w("|---|---|---|---|---|---|---|")
    PF_SLOT = len(o)
    w("")
    w("### 11.1 What was simulated")
    w("")
    w(f"- {SEEDS} simulated students per kind (strong / average / weak / lazy = {4 * SEEDS} students, labelled "
      f"simulated, anonymous ids), the full stream M day (3011 SVT, 3014 maths, 3012 + 3013 physical sciences), "
      f"{DAYS} days from Sunday 3 Jan 2027 (includes Yennayer and the estimated Ramadan from 8 Feb). Same kinds and "
      "the same brain (brain_core + brain_plan) as sections 2-3. The last student of each kind stops using the app "
      f"(day {QUIT['strong']} strong, {QUIT['average']} average, {QUIT['weak']} weak, {QUIT['lazy']} lazy): the "
      "dropout model needs people who leave.")
    w(f"- New on the student side (this section only): each question has a hidden true b = content b + N(0, "
      f"{ITEM_SD}) (what calibration should find); each student has a usual study minute (16:30 / 17:30 / 18:45 / "
      "20:15 / 21:10, +-30 min a day); the app's raw events (answer / review, with 'anon') are written per day.")
    w(f"- **Home (3a)**: home_order.py mirrors SimpleRulesRanker and BrainShelfRanker rule by rule. Shelves: hero, "
      "tonight's Night Battle (not Friday), quick picks, 2-minute cards, fix your mistakes, continue (studied "
      "yesterday), 3 'ready to learn' subject shelves (SVT, maths, physics), review before you forget, your subjects, "
      "bac papers, channels (nothing unread), friends. Signals as the phone: due cards today, weak subjects = (weak + "
      "ready skills) x coefficient per module. Evening = the student's open minute >= 17:00.")
    w(f"- **Home open model** (stated, simple): the student opens Home once per study day before the plan and always "
      f"opens the plan card (slot 0 in both orders). 'Review before you forget' (only when >= 1 card is due) is opened "
      f"with P = {OPEN_TOP} x {OPEN_DECAY}^(slot - 1); opened = a {REVIEW_SHELF_S // 60}-minute review of due cards "
      "(most forgotten first) before the plan. Two arms per student with the same random numbers: simple order vs "
      "brain order. Pushes do not change whether a student studies (study days come from the kind).")
    w("- **Pushes (3b)**: notif_driver.mjs imports the REAL kl-push planner.js (rules_v1, nextBackoff), "
      "brain_planner.js (brain_v1, planDiff, hintedStudent) and variants.js (pickTexts at send time). Windows / Night "
      "Battle = the same rules as notif_day_sim.mjs (calendar, Maghrib, Ramadan). Modes: rules_v1; shadow (rules_v1 "
      "sends, brain plan diffed); brain_v1 with the all-shadow nights' hints (m / due / idle); brain_v1 with the "
      "all-auto nights' hints (+ gentle / w once live). Each mode keeps its own back-off and recent variants.")
    w("- Planner inputs (assumptions): 25 % chose a study time; SQL's learned minute = EMA (0.3) of the study minutes "
      "after 3 study days; 50 % subscribe to Night Battle; 50 % have a channel bell; SQL gives no `due` (the hint's "
      "is used).")
    w("- **Push open model** (stated, simple): a study push is opened with P = 0.40 when the student studies that day "
      "within 60 min after it, 0.15 when they study at another time, 0.05 on a day without study; times a hidden "
      "appeal per variant (0.6-1.4, what the bandit should find). 'Studied within 2 h' feeds nextBackoff. Channels: "
      "0.2.")
    w(f"- **Nights (4)**: nightly.NightLoop on the brain arm's events, 60 nights (night k reads days < k), "
      "3 runs: every model off, every model shadow, every model auto. Data rules lowered for "
      f"{4 * SEEDS} students (models.Rules: first answers {RULES.calib_min_first}, reviews {RULES.fsrs_min_reviews}, "
      f"sends per variant {RULES.bandit_min_sends}, students {RULES.dropout_min_students}); the LIMITS are the "
      f"defaults; undo needs {RULES.undo_min_students} paired students. Bad day: in the all-auto run only, "
      + (f"day {bad_day + 1} ({iso_day(START + bad_day)}) has {int(BAD_FLIP * 100)} % of its right answers turned "
         f"wrong (night {bad_day + 2} sees it; chosen after the go-live of {', '.join(bnote.get('after_live') or []) or '-'} "
         f"on night {bnote.get('live_night')}; {bnote.get('paired_expected')} students in both paired windows)"
         if bad_day is not None else "none (no go-live)") + ". Bandit input = the "
      "day's sends / opens per study variant (rules_v1 sends for off / shadow, brain_v1 sends for auto).")
    w("")

    # ---------------- pass / fail
    rp, ba, bb, sh = P["rules"], P["brain_a"], P["brain_b"], P["shadow"]
    notif_ok = all(x["quiet"] == 0 and x["unasked_over"] == 0 and x["nb_wrong"] == 0 and x["nb_gap"] == 0
                   for x in (rp, ba, bb, sh)) and ba["added"] == 0 and bb["added"] == 0
    home_ok = H["hero_first"] == H["days"] and H["max_move"] <= 3 and H["nb_pinned"] == H["nb_evening"]
    ss = R["shadow_same"]
    shadow_ok = ss["same"] == ss["nights"] and P["shadow_same_days"] == len(R["daily"]) and \
        N["shadow"]["live_ok"] + N["shadow"]["live_bad"] == 0 and ba["added"] == 0
    lim_ok = all(L[k][x] == 0 for k in L for x in ("calib_total_over", "calib_step_over", "fsrs_bounds_out",
                                                    "fsrs_step_over", "bandit_sum_off", "bandit_floor_under",
                                                    "bandit_step_over", "gentle_over"))
    live_ok = N["auto"]["live_bad"] == 0 and N["shadow"]["live_ok"] + N["shadow"]["live_bad"] == 0 and \
        N["auto"]["live_ok"] > 0
    rest = N["restore"]
    UF = N["undo_facts"]["auto"]
    bm = UF.get("bad_metrics") or {}
    undo_no_decision = bm.get("check") == "too_few_students" and not rest
    undo_ok = bool(rest) and bad_day is not None and rest["night"] == bad_day + 2
    if rest:
        for m in rest["models"]:
            if m == "fsrs":
                undo_ok &= rest["after"]["w_students"] == 0
            if m == "calibration":
                undo_ok &= rest["after"]["calib_items"] == 0
            if m == "bandit":
                undo_ok &= not rest["after"]["bandit"] and "w" not in rest["after"]["hint_keys"]
            if m == "dropout":
                undo_ok &= rest["after"]["gentle"] == 0
        undo_ok &= bool(rest["models"])
    ce = R["calib_err"]
    ct = R.get("calib_target") or []
    # converges = the fit on the last night is closer to the hidden true b than the content b, AND the live b of the
    # all-auto run (what phones would get) is not further from the truth than the content b
    calib_v, calib_txt = calib_verdict(ce, R.get("calib_gate"))
    calib_ok = calib_v.startswith("PASS")
    calib_live_ok = calib_ok
    reg = R["reg"]
    reg_ok = reg["success"] == {"strong": 92.4, "average": 88.2, "weak": 81.5, "lazy": 81.3} and \
        reg["weak_week"] == 71.6 and reg["weak_windows"] == 7 and reg["passed"] == 17
    dig = N["digest"]
    dig_ok = dig["nights"] > 0 and dig["same"] == dig["nights"]
    w("### 11.2 Pass / fail")
    w("")
    w("| Rule | Result | Numbers |")
    w("|---|---|---|")
    w(f"| Notification rules never broken (unasked <= 2 a day, 0 in quiet time, NB exact, study >= 20 min from NB, "
      f"no extra rows from brain_v1) | {pf(notif_ok)} | {rp['student_days']} student-days per mode; max unasked "
      f"rules_v1 {rp['max_unasked']} / brain_v1 {bb['max_unasked']}; quiet-time sends {rp['quiet']} / {sh['quiet']} / "
      f"{ba['quiet']} / {bb['quiet']} (rules / shadow / brain shadow-hints / brain auto-hints); NB wrong "
      f"{rp['nb_wrong'] + bb['nb_wrong'] + ba['nb_wrong']}; study near NB {rp['nb_gap'] + ba['nb_gap'] + bb['nb_gap']}; "
      f"rows added by brain_v1 {ba['added']} + {bb['added']} |")
    w(f"| Learned minute moved <= 30 min a day (MOVE_MAX_MIN) | {pf(ba['ema_move_over'] + bb['ema_move_over'] == 0)} | "
      f"{ba['ema_moves'] + bb['ema_moves']} moves, {ba['ema_move_over'] + bb['ema_move_over']} over 30 min; "
      f"{ba['ema_set'] + bb['ema_set']} first-time sets (no learned minute yet: the hint gives it) |")
    w(f"| Home order: hero first, no shelf moved > 3 slots, evening Night Battle pinned | {pf(home_ok)} | "
      f"{H['days']} Home opens; hero first {H['hero_first']} / {H['days']}; largest move {H['max_move']} slots; "
      f"NB pinned {H['nb_pinned']} / {H['nb_evening']} evening NB days; rule set used: "
      + ", ".join(f"{k} {v}" for k, v in sorted(H["which"].items())) + " |")
    w(f"| Shadow changes nothing (all-shadow vs all-off: params, hints, calibration files; shadow push mode sends = "
      f"rules_v1; brain_v1 with shadow hints adds nothing; never live) | {pf(shadow_ok)} | identical on "
      f"{ss['same']} / {ss['nights']} nights; shadow sends = rules_v1 sends on {P['shadow_same_days']} / "
      f"{len(R['daily'])} days; hint keys in the shadow run: {', '.join(N['shadow']['hint_keys'])} |")
    w(f"| Limits never exceeded over 60 nights (models.Rules per-night + total) | {pf(lim_ok)} | auto run: b checks "
      f"{L['auto']['calib_checked']} (largest night step {L['auto']['calib_max_step']:.3f}, limit 0.15; over total "
      f"1.0: {L['auto']['calib_total_over']}); FSRS weight checks {L['auto']['fsrs_checked']} (over 10 %: "
      f"{L['auto']['fsrs_step_over']}, out of bounds {L['auto']['fsrs_bounds_out']}); bandit checks "
      f"{L['auto']['bandit_checked']} (largest step {L['auto']['bandit_max_step']:.3f}, under 10 %: "
      f"{L['auto']['bandit_floor_under']}); gentle longest run {L['auto']['gentle_max_run']} days (limit 7) |")
    w(f"| Live only after 7 winning nights AND switch auto | {pf(live_ok)} | auto run: {N['auto']['live_ok']} go-live "
      f"events, all with streak >= 7 and switch auto, none on a drop night ({N['auto']['live_bad']} bad); shadow "
      f"run: {N['shadow']['live_ok'] + N['shadow']['live_bad']} go-live |")
    if rest:
        mt = rest["metrics"]
        still = ", ".join(f"{m} (since {rest['live_since'][m]})" for m in rest["still_live"]) or "none"
        w(f"| Undo fires on the injected bad night (drop > 3 points AND > 2 SE AND >= 50 events) and restores the "
          f"values | {pf(undo_ok)} | night {rest['night']}: why = {rest['why']}, success 3 days "
          f"{100 * mt['success_3d']:.1f} % vs 14 days {100 * mt['success_14d']:.1f} % (events {mt['n'][0]} / "
          f"{mt['n'][1]}); undone: {', '.join(rest['models'])}; before -> after: students with personal w "
          f"{rest['before']['w_students']} -> {rest['after']['w_students']}, calibrated items "
          f"{rest['before']['calib_items']} -> {rest['after']['calib_items']}, bandit weights "
          f"{'yes' if rest['before']['bandit'] else 'no'} -> {'yes' if rest['after']['bandit'] else 'no'}, gentle on "
          f"{rest['before']['gentle']} -> {rest['after']['gentle']}; still live (went live more than 7 nights before, so not "
          f"undone by design): {still} |")
    elif undo_no_decision:
        w(f"| Undo on the injected bad night ({4 * SEEDS} students) | NO DECISION (by rule) | night "
          f"{bad_day + 2}: only {bm['students'][0]} students in both paired windows (< {RULES.undo_min_students}), "
          f"so no undo decision (logged: check = too_few_students); success 3 days {100 * bm['success_3d']:.1f} % vs "
          f"paired 14 days {100 * bm['success_14d']:.1f} %. Nights by check: "
          + ", ".join(f"{k} {v}" for k, v in sorted(UF["checks"].items())) + " |")
    else:
        w(f"| Undo fires on the injected bad night | FAIL | no undo fired (drop seen on nights "
          f"{N['auto']['drops']}; bad-night check {bm.get('check')}) |")
    u40_ok, u40_txt = undo40_row(U40)
    w(f"| Undo on the injected bad night, 40-student variant | {u40_ok} | {u40_txt} |")
    false_undo = UF["other"]
    sh_drops = N["shadow"]["drops"]
    w(f"| No undo without a bad day (paired test) | {pf(not false_undo and not sh_drops)} | auto run: "
      f"{len(false_undo)} other undo nights; shadow run (no bad day): drop seen on {len(sh_drops)} / 60 nights; "
      "shadow run nights by check: " + ", ".join(f"{k} {v}" for k, v in sorted(N["undo_facts"]["shadow"]["checks"].items()))
      + " |")
    lagv = R.get("m_lag") or []
    lag_med = lagv[len(lagv) // 2] if lagv else None
    w(f"| Hint m comes before the usual start | {pf(bool(lagv) and lag_med < 0)} | " + (
        f"hint m - median start minute over {len(lagv)} students: {lagv[0]} .. {lagv[-1]} min (median {lag_med}); "
        f"study pushes not sent because the student had started: rules_v1 {P['rules']['late_skip']}, brain_v1 "
        f"{P['brain_a']['late_skip']} / {P['brain_b']['late_skip']}" if lagv else "no hint") + " |")
    bel = N["shadow"]["eligible_max"]["bandit"]
    w(f"| Bandit gets data per kind + form | {pf(bel > 0)} | largest eligible group count {bel}; nights scored "
      f"{N['shadow']['scored']['bandit']} |")
    live_txt = (f"live b in the auto run: {ce[-1][1]} items on night {ce[-1][0]}, error {ce[-1][2]:.3f} -> "
                f"{ce[-1][3]:.3f} (live on {len(ce)} nights)") if ce else "never live in the auto run"
    w(f"| Calibration converges or stays blocked, never a drifting live b ({4 * SEEDS} students) | {calib_v} | "
      f"{calib_txt}; shadow-run fit: "
      + ("; ".join(f"night {c[0]}: {c[1]} items, content {c[2]:.3f} -> fit {c[3]:.3f}" for c in ct) or "no item")
      + f"; {live_txt} |")
    c40v, c40t = calib_verdict(U40["calib_err"], U40.get("calib_gate")) if U40 and "calib_err" in U40 else ("-", "not run")
    w(f"| Calibration, 40-student variant | {c40v} | {c40t} |")
    early = [x for x in U40["nights"]["drops"] if x < U40["bad"]["bad_day"] + 2] if U40 and U40.get("bad") else None
    w(f"| No real-drop night without a bad day, 40 students | "
      f"{'-' if early is None else pf(not early)} | "
      + ("not run" if early is None else f"drop seen before the bad day on nights {', '.join(map(str, early)) or 'none'}")
      + " |")
    w(f"| Digest: the same night result from raw events and from daily digests | {pf(dig_ok)} | nights "
      f"{DIGEST_FROM + 1}-{DAYS} of the auto run: identical on {dig['same']} / {dig['nights']} |")
    w(f"| Old stage-2 rows unchanged (section 10.2 '3013 chemistry base' re-run) | {pf(reg_ok)} | success "
      f"{reg['success']['strong']} / {reg['success']['average']} / {reg['success']['weak']} / {reg['success']['lazy']} "
      f"%, weak worst 7 days {reg['weak_week']} % ({reg['weak_windows']}/240), {reg['passed']}/{reg['rows']} rows pass "
      "(section 10.2: 92.4 / 88.2 / 81.5 / 81.3, 71.6 % (7/240), 17/19) |")
    w("")
    c_last = ct[-1] if ct else None
    NEW = {"notif": (pf(notif_ok), "rules broken: 0" if notif_ok else "see 11.2"),
           "move": (pf(ba['ema_move_over'] + bb['ema_move_over'] == 0),
                    f"{ba['ema_moves'] + bb['ema_moves']} moves, {ba['ema_move_over'] + bb['ema_move_over']} over 30"),
           "home": (pf(home_ok), f"{H['days']} opens"), "shadow": (pf(shadow_ok), f"{ss['same']} / {ss['nights']} nights"),
           "limits": (pf(lim_ok), "0 over" if lim_ok else "see 11.2"),
           "live": (pf(live_ok), f"{N['auto']['live_ok']} go-lives, {N['auto']['live_bad']} bad"),
           "undo20": (("PASS" if undo_ok else "NO DECISION (by rule)" if undo_no_decision else "FAIL"),
                      (f"night {rest['night']}: {', '.join(rest['models'])} undone" if rest else
                       f"night {bad_day + 2}: {bm['students'][0]} paired students < {RULES.undo_min_students}"
                       if undo_no_decision else "no undo")),
           "undo40": (u40_ok, (f"night {U40['nights']['restore']['night']}: "
                               f"{', '.join(U40['nights']['restore']['models'])} undone, "
                               f"{U40['nights']['restore']['metrics']['students'][0]} paired students; drop seen "
                               f"without a bad day on {sum(1 for x in U40['nights']['drops'] if x < U40['bad']['bad_day'] + 2)} nights")
                      if U40 and U40["nights"].get("restore") else u40_txt.split(";")[0]),
           "calib": (calib_v + " / 40: " + c40v, (f"20: {calib_txt.split(';')[0]}; 40: {c40t.split(';')[0]}")),
           "early40": ("-" if early is None else pf(not early),
                       "not run" if early is None else f"{len(early)} drop nights before the bad day"),
           "digest": (pf(dig_ok), f"{dig['same']} / {dig['nights']} nights"),
           "reg": (pf(reg_ok), f"{reg['success']['strong']} / {reg['success']['average']} / {reg['success']['weak']} / "
                               f"{reg['success']['lazy']}, {reg['passed']}/{reg['rows']}"),
           "false_undo": (pf(not false_undo and not sh_drops),
                          f"{len(false_undo)} undo without a bad day; {len(sh_drops)} drop nights in the shadow run"),
           "m_before": (pf(bool(lagv) and lag_med < 0),
                        f"hint m - start minute {lagv[0]} .. {lagv[-1]} (median {lag_med})" if lagv else "no hint"),
           "bandit": (pf(bel > 0), f"eligible up to {bel} groups (rows per kind + form)")}
    labels = {"notif": "Notification rules never broken", "move": "Learned minute moved <= 30 min a day",
              "home": "Home order rules", "shadow": "Shadow changes nothing", "limits": "Limits never exceeded",
              "live": "Live only after 7 winning nights + auto",
              "undo20": f"Undo on the injected bad night ({4 * SEEDS} students)",
              "undo40": "Undo on the injected bad night (40 students)",
              "calib": "Calibration converges or stays blocked (never a drifting live b)",
              "digest": "Digest = raw events", "reg": "Old stage-2 rows unchanged",
              "false_undo": f"No undo / drop night without a bad day ({4 * SEEDS} students)",
              "early40": "No real-drop night without a bad day (40 students)", "m_before": "Hint m before the usual start",
              "bandit": "Bandit gets data per kind + form"}
    o[PF_SLOT:PF_SLOT] = [f"| {labels[k]} | {OLD_PF[k][0]} | {OLD_PF[k][1]} | {PF_19DEC[k][0]} | {PF_19DEC[k][1]} | "
                          f"{NEW[k][0]} | {NEW[k][1]} |" for k in PF_ORDER]

    # ---------------- Home
    w("### 11.3 Home order: simple vs brain")
    w("")
    rps, rpb = H["review_pos"]["simple"], H["review_pos"]["brain"]
    avg = lambda x: sum(x) / len(x) if x else 0  # noqa: E731
    w(f"- 'Review before you forget' slot (mean over Home opens with the shelf): simple {avg(rps):.2f}, brain "
      f"{avg(rpb):.2f} (hero = 0).")
    w("")
    w("| Arm | Review shelf opened | Due reviews done (60 days, all students) | Backlog mean / last 7 days / worst | "
      "Review-shelf minutes per student | Success | Level index day 60 |")
    w("|---|---|---|---|---|---|---|")
    for arm in ("simple", "brain"):
        x = A[arm]
        w(f"| {arm} | {x['opens']} | {x['due_done']} | {x['backlog_mean']:.2f} / {x['backlog_last7']:.2f} / "
          f"{x['backlog_max']} | {x['review_min']:.1f} | {100 * x['success']:.1f} % | {x['level_end']:.3f} |")
    w("")
    w("| Kind | due done simple -> brain | backlog last 7 days simple -> brain | shelf opens simple -> brain |")
    w("|---|---|---|---|")
    for k in sm.KINDS:
        s_, b_ = A["simple"]["per_kind"][k], A["brain"]["per_kind"][k]
        w(f"| {k} | {s_['due_done']} -> {b_['due_done']} | {s_['backlog_last7']:.2f} -> {b_['backlog_last7']:.2f} | "
          f"{s_['opens']} -> {b_['opens']} |")
    w("")

    sa, ba_ = A["simple"], A["brain"]
    w(f"- Read: the brain order moves the review shelf up (slot {avg(rps):.1f} -> {avg(rpb):.1f}), so it is opened "
      f"more ({sa['opens']} -> {ba_['opens']}) and more due reviews are done ({sa['due_done']} -> {ba_['due_done']}, "
      f"{100 * (ba_['due_done'] - sa['due_done']) / max(1, sa['due_done']):+.1f} %). The backlog does NOT fall "
      f"(mean {sa['backlog_mean']:.2f} -> {ba_['backlog_mean']:.2f}), probably because reviews done before the plan leave room for new "
      "cards in the plan (backlog first rule), and the two arms' days drift apart after the first different open. "
      "With this open model the Home order is a small effect; it never broke a hard rule.")
    w("")
    # ---------------- pushes
    w("### 11.4 Notifications")
    w("")
    w("| Mode | Sends | Study pushes | Opened | Open rate | Study push not sent (already studied) | NB rows | Days paused / stopped by back-off | Time moved "
      "(rows, largest) | Kinder form | With variant weights |")
    w("|---|---|---|---|---|---|---|---|---|---|---|")
    names = {"rules": "rules_v1", "shadow": "shadow (sends = rules_v1)", "brain_a": "brain_v1, shadow-night hints",
             "brain_b": "brain_v1, auto-night hints"}
    for mode in ("rules", "shadow", "brain_a", "brain_b"):
        x = P[mode]
        rate = 100 * x["study_opened"] / x["study"] if x["study"] else 0
        w(f"| {names[mode]} | {x['sends']} | {x['study']} | {x['study_opened']} | {rate:.1f} % | {x['late_skip']} | {x['nb_rows']} | "
          f"{x['paused']} | {x['moved_rows']}, {x['moved_max']} min | {x['gentle_form']} | {x['vw_sends']} |")
    d = P["shadow_diff"]
    w("")
    w(f"- Shadow diff (summed over 60 days, the 08:00 line's counts): " + ", ".join(f"{k} {v}" for k, v in d.items())
      + ".")
    w("- Kinder form: the dropout model's gentle flag only changes a study row whose form is streak or comeback_q; "
      "the gentle students here were inactive ones (form comeback, no question stat), so no row changed.")
    w("- 'Time moved' compares the brain row with rules_v1's row of the same student on the same day (same back-off "
      "state). The learned minute moves at most 30 min a day; the sent minute can move more when the window snaps "
      "it past a quiet time (Maghrib, school) - that is rules_v1's own nextAllowed.")
    w(f"- brain_no_extra skips (rows brain_v1 refused because rules_v1 would not plan them): "
      f"{P['brain_a']['brain_no_extra']} + {P['brain_b']['brain_no_extra']}.")
    w("")

    # ---------------- nights
    w("### 11.5 Nightly tuning")
    w("")
    w("| Model | Largest eligible count | Nights scored (shadow run) | Nights it beat the rules | States in the auto run "
      "(nights) |")
    w("|---|---|---|---|---|")
    for m in nn.MODELS:
        st = ", ".join(f"{k} {v}" for k, v in sorted(N["auto"]["states"][m].items()))
        w(f"| {m} | {N['shadow']['eligible_max'][m]} | {N['shadow']['scored'][m]} | {N['shadow']['beats'][m]} | {st} |")
    w("")
    w("Auto run, state changes:")
    w("")
    for t in N["auto"]["trans"]:
        w(f"- night {t['night']}: {t['model']} {t['from']} -> {t['to']} (streak {t['streak']}, switch {t['switch']})")
    if not N["auto"]["trans"]:
        w("- none")
    w("")
    w(f"- Nights where the safety check saw a real drop (auto run): {N['auto']['drops'] or 'none'}; shadow run: "
      f"{N['shadow']['drops'] or 'none'} (the shadow run has no bad day).")
    if ce:
        pts = [c for c in ce if c[0] in (ce[0][0], 20, 30, 40, 44, 45, 50, 60) or c is ce[-1]]
        w("- Calibration error (auto run, live items): " + "; ".join(
            f"night {c[0]}: {c[1]} items, content {c[2]:.3f} -> live {c[3]:.3f}" for c in pts) + ".")
    for c in R.get("calib_target") or []:
        w(f"- Calibration fit on the shadow run's events, night {c[0]}: {c[1]} eligible items; mean error vs the hidden "
          f"true b: content b {c[2]:.3f}, the model's target {c[3]:.3f}, tonight's step (max 0.15 from content) "
          f"{c[4]:.3f}.")
    w(f"- Digest: {dig['nights']} nights re-run from digests, {dig['same']} identical; digest size "
      f"{dig['bytes'] // max(1, dig['nights'])} bytes a night (all days of the window, gzip) vs "
      f"{dig['raw_bytes'] // max(1, dig['nights'])} bytes of raw JSON.")
    w("")

    # ---------------- per day
    # ---------------- findings
    w("### 11.6 Findings after the fixes")
    w("")
    for x in false_undo:
        mt = x["metrics"]
        w(f"- **Undo without a bad day** (all-auto run, night {x['night']}): why = {x['why']}, paired students "
          f"{mt.get('students')}, success 3 days {100 * mt['success_3d']:.1f} % vs 14 days {100 * mt['success_14d']:.1f} %.")
    if not false_undo and not sh_drops:
        w("- The paired test no longer sees a 'real drop' when only the mix of students changes (first run: an undo "
          "on night 39 and 8 drop nights in the shadow run).")
    if undo_no_decision:
        w(f"- **20 students can never reach the >= {RULES.undo_min_students}-student undo rule** (largest paired "
          "group on any night is below 30), so with 20 students the automatic undo never decides; the 40-student "
          "variant shows the undo itself works. Live: the job logs check = too_few_students on those nights.")
    if lagv:
        w(f"- Hint m: median of each day's first event minute minus 20 min; hint m minus the median START minute = "
          f"{lagv[0]} .. {lagv[-1]} min (median {lag_med}); first run -14 .. 14 (median 5). Study pushes not sent "
          f"because the student had already started: rules_v1 {P['rules']['late_skip']}, brain_v1 "
          f"{P['brain_a']['late_skip']} (first run 472 -> 519).")
    if early:
        w(f"- **40 students: the residual test still sees drops without a bad day** on nights "
          f"{', '.join(map(str, early))}. Nothing was undone only because no model had gone live in the 7 nights "
          "before.")
    elif early is not None:
        w("- 40 students: with the residual test no night before the bad day shows a 'real drop' (19 Dec night: "
          "6 nights, from harder content over the weeks); the prediction falls with the content b0.")
    w("- **kl-push change needed (not made; another session owns kl-push)**: studyMinute() snaps a minute that is "
      "not allowed FORWARD (nextAllowed), so a hint m 20 min before a quiet time (e.g. Maghrib, end of school) "
      "is pushed past it, after the usual start. For a minute that comes from the brain hint (or the learned EMA), "
      "try prevAllowed(allowed, m0, m0 - 60) first and only then nextAllowed(allowed, m0, latest). The nightly "
      "job can only clamp to the day-independent range 07:00-21:44; the per-day windows (school, Maghrib, Ramadan) "
      "exist only in SQL notif_day_windows / kl-push.")
    for c in (R.get("calib_target") or [])[-1:]:
        w(f"- Calibration fit (shadow run, night {c[0]}, {c[1]} eligible items, unhinted first answers): mean error "
          f"vs the hidden true b: content {c[2]:.3f} -> fit target {c[3]:.3f}, tonight's step {c[4]:.3f}. "
          f"Verdict {4 * SEEDS} students: {calib_v} ({calib_txt}). 40 students: {c40v} ({c40t}).")
    w("- With 20 students no item can ever reach 30 unhinted first answers (each student answers an item first "
      "once), so calibration can never move or go live there. With 40 students an item needs 30 of the 40 to "
      "answer it first WITHOUT a hint within 60 days; see the 40-student row for whether any did. When none does, "
      "the simulator shows only the 'stays blocked' half; the 'goes live and converges' half is shown by the unit "
      "test world (tools/brain/nightly test SixtyNights: 45 students, 48 items, calibration goes live and every "
      "limit holds, and the live b ends closer to the true b than the content b: mean error 0.381 -> 0.275 when "
      "checked on 20 Dec) - a larger simulator run (e.g. 80 students) was not done (laptop time).")
    w("- Bandit rows: SQL 171 brain_nightly_config fills `notif` from kl_notif_daily_stats, which notif_retention "
      "fills only with send-log rows older than 90 days, so the live job never had bandit data. SQL 175 "
      "brain_nightly_notif (new, NOT run on production; tested on a local Postgres) totals kl_notif_sends per day x "
      "kind x form x variant (sent, opened), counts only, service role only.")
    w("")

    w(f"### 11.7 Key numbers per day (all {4 * SEEDS} simulated students; every 5th day + day 1)")
    w("")
    w("| Day | Due done simple / brain | Backlog (mean) simple / brain | Review shelf opens simple / brain | Pushes "
      "rules_v1 / brain_v1 (auto hints) | Push opens rules_v1 / brain_v1 |")
    w("|---|---|---|---|---|---|")
    for r in R["daily"]:
        if r["day"] == 1 or r["day"] % 5 == 0:
            w(f"| {r['day']} | {r['simple']['due_done']} / {r['brain']['due_done']} | {r['simple']['backlog']:.1f} / "
              f"{r['brain']['backlog']:.1f} | {r['simple']['opens']} / {r['brain']['opens']} | {r['rules']['sends']} / "
              f"{r['brain_b']['sends']} | {r['rules']['opens']} / {r['brain_b']['opens']} |")
    w("")
    return "\n".join(o) + "\n"


if __name__ == "__main__":
    main()
