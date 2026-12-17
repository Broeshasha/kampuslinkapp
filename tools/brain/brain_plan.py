"""Fhemt Brain V1, stage 2: picker, daily planner, placement, personal Daily 5, game order, recap and notes.

Spec: docs/claude/BRAIN_V1_SPEC.md "Stage 2" (sections 8-17). Python reference; the Dart side follows the same spec
and the shared vectors tools/brain/vectors/{picker,planner,placement,daily5}.json.
Standard library only. Pure: no clock, no network. Randomness only through Rng (Park-Miller) or hash31, so Dart and
Python give the same picks.
"""

from __future__ import annotations

import math

import brain_core as bc

# ---------------------------------------------------------------------------
# Parameters (spec section 8). The simulator may tune these; every change is written in the spec.
# ---------------------------------------------------------------------------

PARAMS = {
    "target_p": 0.85,            # picker aims at this chance of success
    "easy_p": 0.95,              # ladder "easier item" and the safe item aim here
    "shares": (("review", 0.40), ("ready", 0.30), ("weak", 0.30)),
    "repeat_skill_factor": 0.5,  # skill priority x 0.5 for each pick of that skill already in this session
    "ready_rank_factor": 0.85,   # ready skill priority x 0.85^rank (curriculum order)
    "overhead_s": 4,             # feedback screen per item
    "key_idea_s": 20,
    "worked_example_s": 60,
    "grace_s": 120,              # never START an item that would end more than 2 min after the finish line
    "new_cards_min": 2,          # new cards per learn block = max(2, minutes // 3)
    "safe_after_misses": 2,      # after 2 misses in a row (any skill) the next item is a safe one
    "hint_below_p": 0.75,        # a question whose P is still under this (target - 0.10) gets its hint first
    "hint_b": 1.0,               # a hint shown first by the brain = the item counts 1.0 easier (b - 1) for the meter
    "floor_p": 0.60,             # never pick an item whose P as shown (with its hint when it gets one) is under this
    "fallback_floor_p": 0.50,    # "easiest available" (nothing reachable): still never under 50 % as shown
    "ladder_misses": 2,          # 2 misses in a row on one skill start the struggle ladder
    "videos": False,             # video slot hidden until videos exist (design 10.11)
    "daily5_min_p": 0.5,         # a Daily 5 candidate under 50 % for this student is replaced by an own item
    "short_plan_fraction": 0.6,  # short plan when the median of the last 3 sessions < 60 % of the chosen minutes
    "extra_minutes": 5,
    "extra_max_per_day": 2,
    # Simulator trials (round 3, advisor 17 Dec evening). DEFAULT OFF; not in the Dart port until adopted.
    "d5_hint_first_days": 0,     # (b) > 0: in the student's first N days (from the first plan), Daily 5 questions
    "d5_hint_first_n": 4,        #     of a skill with n < d5_hint_first_n get the hint first (b - hint_b, normal score)
    "d5_focus_min": 0,           # (c) > 0: at least this many of the full-day Daily 5 from the day's focus module(s)
}

GROUPS = ("review", "ready", "weak")
MINUTE_CHOICES = (10, 15, 20, 30)
DEFAULT_MINUTES = 15

# ---------------------------------------------------------------------------
# Deterministic randomness (spec 8.1)
# ---------------------------------------------------------------------------

M31 = bc.M31
hash31 = bc.hash31  # spec 8.1 (lives in brain_core: the bac cap spread uses it too)


class Rng:
    """Park-Miller 'minimal standard' (x = x * 48271 mod 2^31-1). Products stay < 2^47: exact on every platform."""

    def __init__(self, seed: int):
        self.x = seed % M31 or 1

    def next_int(self) -> int:
        self.x = (self.x * 48271) % M31
        return self.x

    def next_float(self) -> float:  # in (0, 1)
        return self.next_int() / M31

    def below(self, n: int) -> int:
        return int(self.next_float() * n)


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------


def rnd(x: float, digits: int) -> float:
    """Half-up rounding to `digits` decimals: floor(x * 10^d + 0.5) / 10^d (spec 8.1). Never Python's round()."""
    m = 10 ** digits
    return math.floor(x * m + 0.5) / m


def item_b(item) -> float:
    b = item.get("b")
    return float(b) if b is not None else bc.b_from_difficulty(item.get("difficulty"))


def state_of(states, skill):
    st = states.get(skill)
    return (st[0], st[1]) if st else (0.0, 0.0)


def level_of(states, skill):
    th, n = state_of(states, skill)
    return bc.skill_level(th, n)


def card_p(card, today, fsrs) -> float:
    """Chance of recall of a reviewed card today = FSRS retrievability."""
    t = max(0, today - card["last"])
    return fsrs.retrievability(t, card["s"]) if t > 0 else 1.0


def question_p(item, states, prior=0.0) -> float:
    """P for a question. A skill with no rating at all uses the student's prior (spec 9.1), else theta 0."""
    st = states.get(item.get("skill"))
    th = st[0] if st else prior
    return bc.p_success(th, item_b(item))


def student_prior(states, skill_ids, fallback=0.0):
    """Spec 9.1: mean theta of the module's skills with n >= 2, when there are at least 3 of them; else the
    fallback: 0, or in a day across subjects the student's stream prior (spec 10.7: the same mean over the rated
    skills of ALL the stream's modules)."""
    th = [states[s][0] for s in skill_ids if s in states and states[s][1] >= 2]
    return sum(th) / len(th) if len(th) >= 3 else fallback


def est_seconds(item, speed, params=PARAMS) -> float:
    e = item.get("expected_time_s") or bc.DEFAULT_EXPECTED_TIME_S
    return e * speed + params["overhead_s"]


def bac_norm(bac_frequency) -> float:
    return max([v.get("points", 0) for v in bac_frequency.values()] or [0])


def weeks_left(today, bac_day):
    if bac_day is None:
        return None
    return (bac_day - today) / 7.0


def bac_weight(skill, bac_frequency, bac_priority, wl, norm) -> float:
    """Spec 9.2: 0.5 + f x urgency + priority bonus (>= 0.25). f = bac points / the module's max points (0..1)."""
    pts = (bac_frequency.get(skill) or {}).get("points", 0)
    f = pts / norm if norm > 0 else 0.0
    urgency = 1.0 if wl is None else 1.0 + min(1.0, max(0.0, (16.0 - wl) / 16.0))
    # bac_priority is text (learn_skills.bac_priority; today only "low" / "normal" on TM chapters, else null)
    prio = {"high": 0.3, "low": -0.25}.get(bac_priority, 0.0)
    return 0.5 + f * urgency + prio


def speed_update(speed, time_ms, expected_time_s) -> float:
    """Spec 10.2: the student's own speed (time / expected), slow moving average, start 1.0."""
    e = expected_time_s if expected_time_s and expected_time_s > 0 else bc.DEFAULT_EXPECTED_TIME_S
    r = min(3.0, max(0.3, (time_ms / 1000.0) / e))
    return 0.9 * speed + 0.1 * r


# ---------------------------------------------------------------------------
# Brain context: everything the picker reads (spec 9.1)
# ---------------------------------------------------------------------------


class Ctx:
    """The phone's brain view of ONE module for today. Mutated by Session.record (Elo + FSRS)."""

    def __init__(self, *, skills, items, states, cards, today, bac_frequency=None, bac_day=None,
                 item_last_seen=None, resting=None, speed=1.0, fsrs=None, params=None, prior_fallback=0.0,
                 first_day=None):
        self.first_day = first_day                     # the student's first plan day (only for d5_hint_first_days)
        self.skills = list(skills)                     # [{id, chapter, order, prereqs, bac_priority}] curriculum order
        self.skill_ids = [s["id"] for s in self.skills]
        self.skill_info = {s["id"]: s for s in self.skills}
        self.known = set(self.skill_ids)
        self.rank = {s: i for i, s in enumerate(self.skill_ids)}
        self.items = {it["id"]: it for it in items}
        self.questions = {}                            # skill -> [question items] (id order)
        self.card_items = {}                           # skill -> [card items]
        for it in sorted(items, key=lambda x: x["id"]):
            (self.card_items if it["kind"] == "card" else self.questions).setdefault(it["skill"], []).append(it)
        self.states = states                           # {skill: (theta, n, last_day)}
        self.cards = cards                             # {card_id: fsrs card dict} reviewed cards only
        self.today = today
        self.bac_frequency = bac_frequency or {}
        self.norm = bac_norm(self.bac_frequency)
        self.bac_day = bac_day
        self.item_last_seen = item_last_seen if item_last_seen is not None else {}
        self.resting = resting if resting is not None else set()   # skills resting today (ladder end)
        self.speed = speed
        self.fsrs = fsrs or bc.Fsrs()
        self.params = params or PARAMS
        self.prior = student_prior(states, self.skill_ids, prior_fallback)   # fixed for the day

    def qp(self, item):
        return question_p(item, self.states, self.prior)

    def qp_shown(self, item):
        """P as the student meets the item: with its hint (b - hint_b) when P < hint_below_p (spec 9.9)."""
        p = self.qp(item)
        if p >= self.params["hint_below_p"]:
            return p
        st = self.states.get(item.get("skill"))
        return bc.p_success(st[0] if st else self.prior, item_b(item) - self.params["hint_b"])

    def reachable(self, item):
        return self.qp_shown(item) >= self.params["floor_p"]

    def bac_w(self, skill):
        info = self.skill_info.get(skill, {})
        return bac_weight(skill, self.bac_frequency, info.get("bac_priority"), weeks_left(self.today, self.bac_day),
                          self.norm)

    def ready_skills(self):
        """Ready group (spec 9.3): ready to learn and still 'new' (n < 2), not resting, has questions."""
        out = []
        for s in self.skill_ids:
            if s in self.resting or not self.questions.get(s):
                continue
            if level_of(self.states, s) != "new":
                continue
            if bc.is_ready(self.skill_info[s].get("prereqs") or [], self.states, self.known):
                out.append(s)
        return out

    def weak_skills(self):
        """Weak group: started skills (level learning / getting there), not resting."""
        return [s for s in self.skill_ids if s not in self.resting and self.questions.get(s)
                and level_of(self.states, s) in ("learning", "getting_there")]

    def due_cards(self):
        """Review group: reviewed cards due today or earlier, skill not resting. Sorted by id."""
        out = []
        for cid in sorted(self.cards):
            c = self.cards[cid]
            it = self.items.get(cid)
            if c["due"] <= self.today and (it is None or it.get("skill") not in self.resting):
                out.append(cid)
        return out

    def learn_skill(self):
        """The learn block's skill (spec 10.1): ready, not solid, not resting, and new (n < 2) or with unseen cards.
        Best ready-group priority (bac weight x 0.85^rank in curriculum order)."""
        cands = []
        for s in self.skill_ids:
            if s in self.resting or not self.questions.get(s) or level_of(self.states, s) == "solid":
                continue
            if level_of(self.states, s) != "new" and not self.new_cards(s):
                continue
            if bc.is_ready(self.skill_info[s].get("prereqs") or [], self.states, self.known):
                cands.append(s)
        return _skill_priority(self, "ready", cands, {})

    def daily5_fill(self, n=5):
        """Own items for Daily 5 slots: due cards (P closest to target), then one question per weak skill (closest
        to target, skills by weak priority). Each: {id, kind, p}."""
        T = self.params["target_p"]
        out = []
        due = sorted(self.due_cards(), key=lambda c: (rnd(abs(card_p(self.cards[c], self.today, self.fsrs) - T), 12), c))
        for c in due[:n]:
            out.append({"id": c, "kind": "card", "p": card_p(self.cards[c], self.today, self.fsrs)})
        picks = {}
        weak = self.weak_skills()
        while len(out) < n and weak:
            s = _skill_priority(self, "weak", weak, picks)
            got = _closest(self, self.questions.get(s, []), T, {o["id"] for o in out}, self.qp)
            picks[s] = picks.get(s, 0) + 1
            if got:
                out.append({"id": got[0]["id"], "kind": "question", "p": got[1]})
            if picks[s] > 1:
                weak = [w for w in weak if w != s]
        return out

    def new_cards(self, skill):
        return [it for it in self.card_items.get(skill, []) if it["id"] not in self.cards]


# ---------------------------------------------------------------------------
# Picker (spec 9)
# ---------------------------------------------------------------------------


def _skill_priority(ctx, group, skills, skill_picks):
    """Spec 9.4: the skill to work on inside a group. Returns the best skill or None."""
    rf, kf = ctx.params["repeat_skill_factor"], ctx.params["ready_rank_factor"]
    best, best_key = None, None
    for rank, s in enumerate(skills):  # skills come in curriculum order
        if group == "ready":
            pr = ctx.bac_w(s) * kf ** rank
        else:
            th, _ = state_of(ctx.states, s)
            pr = ctx.bac_w(s) * (1.5 - bc.p_success(th, 0.0))

        pr *= rf ** skill_picks.get(s, 0)
        key = (-pr, ctx.rank[s])
        if best_key is None or key < best_key:
            best, best_key = s, key
    return best


def _closest(ctx, items, target, used, p_of):
    """Spec 9.5: the item with P closest to target; ties: never/oldest seen first, then hash31(id|day), then id."""
    best, best_key = None, None
    for it in items:
        if it["id"] in used:
            continue
        p = p_of(it)
        seen = ctx.item_last_seen.get(it["id"], -1)
        key = (rnd(abs(p - target), 12), seen, hash31(f"{it['id']}|{ctx.today}"), it["id"])
        if best_key is None or key < best_key:
            best, best_key = (it, p), key
    return best


def _most_forgotten(ctx, items, used):
    """Backlog review order: the largest (1 - P) x bac weight first; ties: id."""
    best, best_key = None, None
    for it in items:
        if it["id"] in used:
            continue
        p = card_p(ctx.cards[it["id"]], ctx.today, ctx.fsrs)
        key = (-rnd((1.0 - p) * ctx.bac_w(it["skill"]), 12), it["id"])
        if best_key is None or key < best_key:
            best, best_key = (it, p), key
    return best


def _pick(item, kind, group, reason, p, ctx, hint=False):
    skill = item["skill"] if item else None
    return {"item": item["id"] if item else None, "kind": kind, "skill": skill, "group": group, "reason": reason,
            "p": rnd(p, 6) if p is not None else None,
            "bac_weight": rnd(ctx.bac_w(skill), 6) if skill else None, "hint": hint}


class Session:
    """One study session (a plan or 'a bit more'). Spec 9 + 10.4.

    blocks: [{"kind": daily5|review|learn|practice|mixed, "budget_s": n, "items": [...]?, "skill": s?}]
    """

    def __init__(self, ctx: Ctx, blocks, finish_s, mode="plan", carry=()):
        self.ctx = ctx
        self.carry = [bool(x) for x in carry]   # last answers of the day's previous segment (spec 10.7): safe item
        self.blocks = [dict(b) for b in blocks]
        self.finish_s = finish_s
        self.mode = mode
        self.elapsed = 0.0
        self.block_i = 0
        self.block_spent = 0.0
        self.used = set()
        self.log = []            # answered picks with results
        self.skill_picks = {}
        self.group_counts = {g: 0 for g in GROUPS}
        self.ladder = {}         # skill -> {"misses": n, "step": 0..}
        self.pending = None      # a ladder pick that must come next
        self.queue = []          # learn block queue (key idea + new cards)
        self.ended = None        # reason when the session is over
        self.ladder_events = 0
        self._start_block()

    # -- blocks -------------------------------------------------------------
    def _start_block(self):
        self.block_spent = 0.0
        self.queue = []
        while self.block_i < len(self.blocks):
            b = self.blocks[self.block_i]
            if b["kind"] == "daily5":
                self.queue = [("d5", i) for i in b.get("items", [])]
            elif b["kind"] == "learn":
                s = b["skill"]
                self.queue = [("key_idea", s)] + [("new_card", c) for c in b.get("new_cards", [])]
            return

    def _next_block(self):
        self.block_i += 1
        self._start_block()

    def _block(self):
        return self.blocks[self.block_i] if self.block_i < len(self.blocks) else None

    # -- the next item --------------------------------------------------------
    def next(self):
        """Returns the next pick dict, or None when the session is over (self.ended says why)."""
        if self.ended:
            return None
        ctx, prm = self.ctx, self.ctx.params
        if self.elapsed >= self.finish_s:
            self.ended = "finish_line"
            return None
        pk = self._ladder_pick() or self._safe_pick()
        while pk is None:
            b = self._block()
            if b is None:
                self.ended = "plan_done"
                return None
            if self.block_spent >= b["budget_s"] and not self.queue:
                self._next_block()
                continue
            pk = self._block_pick(b)
            if pk is None:
                self._next_block()
        if pk["kind"] == "question" and not pk["hint"] and pk["p"] is not None and pk["p"] < prm["hint_below_p"]:
            pk["hint"] = True
            pk["reason"] += " + hint first"
        hd = prm.get("d5_hint_first_days", 0)
        if (hd and pk["kind"] == "question" and pk["group"] == "daily5" and not pk["hint"]
                and ctx.first_day is not None and ctx.today - ctx.first_day < hd
                and state_of(ctx.states, pk["skill"])[1] < prm.get("d5_hint_first_n", 4)):
            pk["hint"] = True    # (b) trial: first weeks, a Daily 5 question of a barely rated skill
            pk["reason"] += " + hint first (first weeks)"
        est = self._est(pk)
        if self.elapsed + est > self.finish_s + prm["grace_s"]:
            self.ended = "finish_line"
            return None
        pk["est_s"] = rnd(est, 3)
        return pk

    def _est(self, pk):
        prm = self.ctx.params
        if pk["kind"] == "worked_example":
            return prm["worked_example_s"]
        if pk["kind"] == "key_idea":
            return prm["key_idea_s"]
        if pk["kind"] == "video":
            return 90
        return est_seconds(self.ctx.items[pk["item"]], self.ctx.speed, prm)

    def _block_pick(self, b):
        ctx = self.ctx
        while self.queue:
            kind, ref = self.queue.pop(0)
            if kind == "key_idea":
                if ref in ctx.resting:
                    continue
                return {"item": f"key:{ref}", "kind": "key_idea", "skill": ref, "group": "learn",
                        "reason": "learn: key idea", "p": None, "bac_weight": rnd(ctx.bac_w(ref), 6), "hint": False}
            it = ctx.items.get(ref)
            if it is None or ref in self.used or it["skill"] in ctx.resting:
                continue
            if kind == "new_card":
                if ref in ctx.cards:
                    continue
                return _pick(it, "card", "learn", "learn: new card", ctx.qp(it), ctx)
            if it["kind"] == "card":
                if ref not in ctx.cards:
                    continue
                return _pick(it, "card", "daily5", "daily 5: own due review", card_p(ctx.cards[ref], ctx.today, ctx.fsrs), ctx)
            return _pick(it, "question", "daily5", "daily 5", ctx.qp(it), ctx)
        kind = b["kind"]
        if kind == "daily5":
            return None
        if kind == "review":
            return self._group_pick("review", forgotten=b.get("order") == "forgotten")
        if kind == "learn":
            s = b["skill"]
            if s in ctx.resting:
                return None
            return self._skill_item(s, "learn", "learn: ready skill") or self._easiest_pick([s])
        if kind == "practice":  # ready and weak skills, equal shares (deficit rule), the recap promise first
            pr = b.get("promise")
            if pr and not self.skill_picks.get(pr) and pr not in ctx.resting and pr in ctx.weak_skills():
                pk = self._skill_item(pr, "weak", "weak skill (recap promise)")
                if pk:
                    return pk
            first = "ready" if self.group_counts["ready"] < self.group_counts["weak"] else "weak"
            second = "weak" if first == "ready" else "ready"
            return (self._group_pick(first) or self._group_pick(second) or self._group_pick("review")
                    or self._easiest_pick(ctx.ready_skills() + ctx.weak_skills()))
        # mixed: deficit rule over the shares (spec 9.3)
        return self._mixed_pick() or self._easiest_pick(ctx.ready_skills() + ctx.weak_skills())

    def _easiest_pick(self, skills):
        """Spec 9.5: nothing reachable (every item under the floor): the easiest unused question of these skills
        (highest P, then curriculum order, then id) whose P as shown is >= 0.5; else None (the session ends)."""
        ctx = self.ctx
        best = None
        for s in skills:
            if s in ctx.resting:
                continue
            for q in ctx.questions.get(s, []):
                if q["id"] in self.used or ctx.qp_shown(q) < ctx.params["fallback_floor_p"]:
                    continue
                key = (-rnd(ctx.qp(q), 12), ctx.rank[s], q["id"])
                if best is None or key < best[0]:
                    best = (key, q)
        if best is None:
            return None
        return _pick(best[1], "question", "easiest", "easiest available", ctx.qp(best[1]), ctx)

    def _mixed_pick(self):
        shares = dict(self.ctx.params["shares"])
        n = sum(self.group_counts.values()) + 1
        order = sorted(GROUPS, key=lambda g: (-(shares[g] * n - self.group_counts[g]), GROUPS.index(g)))
        for g in order:
            pk = self._group_pick(g)
            if pk:
                return pk
        return None

    def _group_pick(self, group, forgotten=False):
        ctx = self.ctx
        T = ctx.params["target_p"]
        if group == "review":
            items = [ctx.items[c] for c in ctx.due_cards() if c in ctx.items]
            if forgotten:   # backlog: the most forgotten x highest bac weight first (advisor 17 Dec, evening)
                got = _most_forgotten(ctx, items, self.used)
            else:
                got = _closest(ctx, items, T, self.used, lambda it: card_p(ctx.cards[it["id"]], ctx.today, ctx.fsrs))
            if not got:
                return None
            return _pick(got[0], "card", "review", "due review", got[1], ctx)
        skills = ctx.ready_skills() if group == "ready" else ctx.weak_skills()
        skills = [s for s in skills
                  if any(q["id"] not in self.used and ctx.reachable(q) for q in ctx.questions.get(s, []))]
        s = _skill_priority(ctx, group, skills, self.skill_picks)
        if s is None:
            return None
        return self._skill_item(s, group, "ready skill" if group == "ready" else "weak skill")

    def _skill_item(self, skill, group, reason, target=None, hint=False):
        ctx = self.ctx
        T = target if target is not None else ctx.params["target_p"]
        items = [q for q in ctx.questions.get(skill, []) if ctx.reachable(q)]
        got = _closest(ctx, items, T, self.used, lambda it: ctx.qp(it))
        if not got:
            return None
        return _pick(got[0], "question", group, reason, got[1], ctx, hint=hint)

    # -- struggle ladder (spec 9.6) ---------------------------------------------
    def _ladder_pick(self):
        if self.pending:
            pk, self.pending = self.pending, None
            return pk
        return None

    def _plan_ladder(self, skill, last_b):
        """Called after a miss on a question of `skill` (ladder state already updated)."""
        ctx, prm = self.ctx, self.ctx.params
        lad = self.ladder[skill]
        while True:
            step = lad["step"]
            if step == 0:
                return
            if step == 1:  # an easier item: lower b than the missed one if possible, aim at easy_p
                cands = [q for q in ctx.questions.get(skill, []) if item_b(q) < last_b]
                got = _closest(ctx, cands, prm["easy_p"], self.used, lambda it: ctx.qp(it))
                if got:
                    self.pending = _pick(got[0], "question", "ladder", "ladder: easier item", got[1], ctx)
                    self.ladder_events += 1
                    return
                lad["step"] = 2
                continue
            if step == 2:  # an item no harder than the missed one, now with its hint shown first
                cands = [q for q in ctx.questions.get(skill, []) if item_b(q) <= last_b]
                got = _closest(ctx, cands, prm["easy_p"], self.used, lambda it: ctx.qp(it))
                if got:
                    self.pending = _pick(got[0], "question", "ladder", "ladder: hint", got[1], ctx, hint=True)
                    return
                lad["step"] = 3
                continue
            if step == 3:
                self.pending = {"item": f"we:{skill}", "kind": "worked_example", "skill": skill, "group": "ladder",
                                "reason": "ladder: worked example", "p": None,
                                "bac_weight": rnd(ctx.bac_w(skill), 6), "hint": False}
                return
            if step == 4:
                if prm["videos"]:
                    self.pending = {"item": f"video:{skill}", "kind": "video", "skill": skill, "group": "ladder",
                                    "reason": "ladder: video", "p": None, "bac_weight": rnd(ctx.bac_w(skill), 6),
                                    "hint": False}
                    return
                lad["step"] = 5
                continue
            # step 5: the skill rests today ("We'll come back to this tomorrow")
            ctx.resting.add(skill)
            self.log.append({"kind": "rest", "skill": skill})
            lad["step"] = 0
            return

    def _safe_pick(self):
        """Spec 9.7: after 2 misses in a row (any skills), the next item is the safest available."""
        ctx, prm = self.ctx, self.ctx.params
        k = prm["safe_after_misses"]
        answered = self.carry + [e["correct"] for e in self.log if e.get("correct") is not None]
        if len(answered) < k or any(answered[-k:]):
            return None

        best = None
        for cid in ctx.due_cards():
            if cid in self.used or cid not in ctx.items:
                continue
            p = card_p(ctx.cards[cid], ctx.today, ctx.fsrs)
            key = (-rnd(p, 12), cid)
            if best is None or key < best[0]:
                best = (key, ctx.items[cid], "card", p)
        for s in ctx.skill_ids:
            if s in ctx.resting or level_of(ctx.states, s) == "new":
                continue
            for q in ctx.questions.get(s, []):
                if q["id"] in self.used:
                    continue
                p = ctx.qp(q)
                key = (-rnd(p, 12), q["id"])
                if best is None or key < best[0]:
                    best = (key, q, "question", p)
        if best is None:
            return None
        pk = _pick(best[1], best[2], "safe", "safe item after 2 misses", best[3], ctx)
        pk["safe"] = True
        return pk

    # -- results ----------------------------------------------------------------
    def record(self, pick, *, correct=None, time_ms=0, hint_used=False, source="plan", chosen=None):
        """Applies one result: Elo for questions, FSRS for cards, ladder, time. Returns a feedback dict."""
        ctx = self.ctx
        kind = pick["kind"]
        spent = (time_ms or 0) / 1000.0
        if kind in ("question", "card"):
            spent += ctx.params["overhead_s"]
        elif kind == "worked_example":
            spent = max(spent, ctx.params["worked_example_s"])
        elif kind == "key_idea":
            spent = max(spent, ctx.params["key_idea_s"])
        elif kind == "video":
            spent = max(spent, 90)
        self.elapsed += spent
        if pick.get("group") not in ("ladder", "safe"):
            self.block_spent += spent
        fb = {"explain": None}
        skill = pick.get("skill")
        if kind in ("question", "card"):
            self.used.add(pick["item"])
            ctx.item_last_seen[pick["item"]] = ctx.today
            if pick["group"] in GROUPS:
                self.group_counts[pick["group"]] += 1
            self.skill_picks[skill] = self.skill_picks.get(skill, 0) + 1
        entry = {"item": pick["item"], "kind": kind, "skill": skill, "group": pick["group"], "reason": pick["reason"],
                 "p": pick.get("p"), "correct": correct if kind in ("question", "card") else None,
                 "hint": hint_used, "safe": pick.get("safe", False), "time_ms": time_ms}
        self.log.append(entry)
        it = ctx.items.get(pick["item"])
        if kind == "question":
            th, n = state_of(ctx.states, skill)
            if pick.get("hint"):  # hint shown first by the brain: an easier item, normal score (spec 9.9)
                b_used, score = item_b(it) - ctx.params["hint_b"], (1.0 if correct else 0.0)
            else:  # stage 1 rule: a hint the student opened = score 0.5
                b_used, score = item_b(it), bc.answer_score(correct, hint_used)
            th2, n2 = bc.elo_update(th, n, b_used, score, bc.source_weight(source))
            ctx.states[skill] = (th2, n2, ctx.today)
            if not correct:
                fb["explain"] = explanation_for(it, chosen)
                pulled = bc.pull_skill_cards([ctx.cards[c] for c in sorted(ctx.cards)],
                                             {c: ctx.items[c]["skill"] for c in ctx.cards if c in ctx.items},
                                             skill, ctx.today)
                fb["pulled"] = pulled
            self._ladder_after(skill, correct, it)
            ctx.speed = speed_update(ctx.speed, time_ms, it.get("expected_time_s"))
        elif kind == "card":
            level = level_of(ctx.states, skill)
            g = bc.grade_from_answer(correct, False, time_ms, it.get("expected_time_s"), level)
            # Again: due today, but never twice in one session (self.used): it comes back in the NEXT session
            # (a "bit more" the same day, or tomorrow's plan). Advisor 17 Dec. Others: bac cap + spread (3.2).
            new, ivl = ctx.fsrs.review(ctx.cards.get(pick["item"]), g, ctx.today, card_id=pick["item"],
                                       bac_day=ctx.bac_day)
            ctx.cards[pick["item"]] = new
            ctx.speed = speed_update(ctx.speed, time_ms, it.get("expected_time_s"))
        elif kind == "worked_example":
            lad = self.ladder.setdefault(skill, {"misses": 0, "step": 0})
            lad["step"] = 4
            self._plan_ladder(skill, 0.0)
        elif kind == "video":
            lad = self.ladder.setdefault(skill, {"misses": 0, "step": 0})
            lad["step"] = 5
            self._plan_ladder(skill, 0.0)
        return fb

    def _ladder_after(self, skill, correct, item):
        lad = self.ladder.setdefault(skill, {"misses": 0, "step": 0})
        if correct:
            lad["misses"], lad["step"] = 0, 0
            return
        lad["misses"] += 1
        if lad["step"] > 0:
            lad["step"] += 1
        elif lad["misses"] >= self.ctx.params["ladder_misses"]:
            lad["step"] = 1
        if lad["step"] > 0:
            self._plan_ladder(skill, item_b(item))

    def struggling(self) -> bool:
        """For notes (spec 15): a ladder is open, a skill rested, or 2 of the last 3 answers were misses."""
        if any(l["step"] > 0 for l in self.ladder.values()) or any(e.get("kind") == "rest" for e in self.log):
            return True
        ans = [e["correct"] for e in self.log if e.get("correct") is not None][-3:]
        return ans.count(False) >= 2


def explanation_for(item, chosen):
    """Spec 9.8: a wrong choice that matches a known misconception shows that explanation."""
    if item is None or chosen is None:
        return {"kind": "generic", "misconception": None}
    mc = (item.get("mc") or {}).get(str(chosen))
    return {"kind": "misconception", "misconception": mc} if mc else {"kind": "generic", "misconception": None}


# ---------------------------------------------------------------------------
# Daily 5 (spec 12) and solo game order (spec 13)
# ---------------------------------------------------------------------------


def daily5_select(candidates, states, today, *, weak=(), bac_w=None, n=5, max_per_skill=2, target=None, prior=0.0,
                  min_p=None, fill=(), focus_ids=(), focus_min=0):
    """Picks n of the day's candidates (normally 15). Returns ids, easiest first.

    candidates: [{id, skill?, difficulty?, b?}] in the file's order. Items without a skill use the prior.
    Candidates with P under min_p (0.5) are never picked; their slots go to `fill` (the student's own due
    reviews, then own weak-skill questions: Ctx.daily5_fill), in that order. Design 3.11 "plus due reviews".
    """
    T = target if target is not None else PARAMS["target_p"]
    mp = PARAMS["daily5_min_p"] if min_p is None else min_p
    weak = set(weak)
    scored = []
    for c in candidates:
        s = c.get("skill")
        p = question_p(c, states, prior) if s else bc.p_success(prior, item_b(c))
        if p < mp:
            continue
        bonus = (0.05 if s in weak else 0.0) + (0.03 * min(1.0, (bac_w or {}).get(s, 0.0) / 2.0) if s else 0.0)
        scored.append((rnd(abs(p - T) - bonus, 12), hash31(f"{c['id']}|{today}"), c["id"], s, p))
    scored.sort()
    chosen, per = [], {}
    if focus_min > 0:
        # (c) trial (PARAMS d5_focus_min, default 0 = off): first at least focus_min of the day's focus module(s):
        # focus candidates in score order, then `fill` (the focus module's own items) when there are too few.
        fset = set(focus_ids)
        for _, _, cid, s, p in scored:
            if len(chosen) >= min(n, focus_min):
                break
            if cid in fset and not (s and per.get(s, 0) >= max_per_skill):
                chosen.append((p, cid))
                if s:
                    per[s] = per.get(s, 0) + 1
        have = {c for _, c in chosen}
        for f in fill:
            if len(chosen) >= min(n, focus_min):
                break
            if f["id"] not in have:
                chosen.append((f["p"], f["id"]))
                have.add(f["id"])
    for _, _, cid, s, p in scored:
        if focus_min > 0 and any(cid == c for _, c in chosen):
            continue
        if len(chosen) == n:
            break
        if s and per.get(s, 0) >= max_per_skill:
            continue
        chosen.append((p, cid))
        if s:
            per[s] = per.get(s, 0) + 1
    if len(chosen) < n:  # relax the per-skill cap
        have = {c for _, c in chosen}
        for _, _, cid, s, p in scored:
            if len(chosen) == n:
                break
            if cid not in have:
                chosen.append((p, cid))
                have.add(cid)
    have = {c for _, c in chosen}
    for f in fill:  # own items for the slots no candidate could fill
        if len(chosen) == n:
            break
        if f["id"] not in have:
            chosen.append((f["p"], f["id"]))
            have.add(f["id"])
    chosen.sort(key=lambda x: (-rnd(x[0], 12), x[1]))
    return [c for _, c in chosen]


def daily5_fallback(candidates, n=5):
    """Brain off / old logic: the file's first n (the shared Daily 5)."""
    return [c["id"] for c in candidates[:n]]


def order_game_pool(pool, states, target=None, prior=0.0):
    """Solo levels: the level's question pool ordered by closeness to 85 % for this student, then id."""
    T = target if target is not None else PARAMS["target_p"]
    return [c["id"] for c in sorted(pool, key=lambda c: (rnd(abs(question_p(c, states, prior) - T), 12), c["id"]))]


# ---------------------------------------------------------------------------
# Daily planner (spec 10)
# ---------------------------------------------------------------------------


def plan_minutes(chosen, history, params=PARAMS):
    """Spec 10.3: chosen minutes, or a shorter plan when the last 3 sessions were much shorter.

    history: [{"day", "done_s", "quit", "short"}] of the last sessions (most recent last). quit = the student
    stopped before the plan ended (a plan that ran out of work is not a quit); short = that day's plan was a short
    plan. Quits and short plans count; a "bit more" makes done_s (and so the next plan) longer again.
    Returns (minutes, short: bool).
    """
    chosen = chosen if chosen in MINUTE_CHOICES else DEFAULT_MINUTES
    last = [h["done_s"] for h in history[-3:] if h.get("quit") or h.get("short")]
    if len(last) < 2:
        return chosen, False
    med = sorted(last)[(len(last) - 1) // 2]  # lower median of the last 2-3 sessions
    if med >= params["short_plan_fraction"] * chosen * 60:
        return chosen, False
    m = max(5, 5 * bc.round_half_up(med / 300.0))
    return min(m, chosen), m < chosen


BAC_MODE_DAYS = 14        # advisor 17 Dec (evening): the last 2 weeks (from bac day - 14) = bac mode
REVIEW_SHARE = 0.40       # due reviews take at most 0.40 x B ...
REVIEW_SHARE_MANY = 0.50  # ... 0.50 x B when more than 10 cards are due (advisor 17 Dec, evening)
REVIEW_MANY_DUE = 10
VALVE_DAYS = 3            # backlog safety valve: 0 new cards on the last 3 study days -> 1 new card per plan
TWO_FOCUS_MINUTES = 30    # a full-day plan of 30 minutes or more has 2 focus modules
DEFAULT_COEF = 1.0        # a stream module without an official coefficient: weight 1 (never 0)


def in_bac_mode(today, bac_day):
    """Advisor 17 Dec (evening): bac mode = the last 2 weeks (bac day - 14 .. bac day): reviews + Daily 5 + optional
    past-paper practice, no new cards, no learn block."""
    return bac_day is not None and bac_day - BAC_MODE_DAYS <= today <= bac_day


def review_share(due_count):
    return REVIEW_SHARE_MANY if due_count > REVIEW_MANY_DUE else REVIEW_SHARE


def valve_open(history):
    """Backlog safety valve (advisor 17 Dec, evening): the student learned 0 new cards on each of the last 3 study
    days (history entries carry "new" = new cards learned that day; an entry without it does not count)."""
    last = list(history)[-VALVE_DAYS:]
    return len(last) == VALVE_DAYS and all(h.get("new", 1) == 0 for h in last)


def new_card_count(minutes, backlog, history, params=PARAMS, split=1):
    """New cards for a learn block: max(2, minutes // 3) (split over 2 focus modules: max(2, minutes // 6));
    none while the due reviews do not fit (backlog first), except 1 when the safety valve is open."""
    if backlog:
        return 1 if valve_open(history) else 0
    return max(params["new_cards_min"], minutes // (3 * split))


def bac_line(today, bac_day, is_estimate, hide):
    """Spec 10.6: the plan card's calm bac line, in weeks. None when hidden or past. In bac mode: a calm line with no
    number (no countdown pressure, advisor 17 Dec evening); still hideable."""
    if hide or bac_day is None or bac_day < today:
        return None
    if in_bac_mode(today, bac_day):
        return {"key": "bac_mode", "estimate": bool(is_estimate)}
    weeks = bc.round_half_up((bac_day - today) / 7.0)
    return {"key": "bac_weeks", "weeks": weeks, "estimate": bool(is_estimate)}


def longer_offer(today, short, last_offer_day):
    """Spec 10.3 (advisor 17 Dec): a short plan may show ONE optional, dismissable "Make it longer" tap, at most
    once per 7 days (shown = tapped or dismissed: the phone stores that day). Never any wording about stopping early."""
    return bool(short) and (last_offer_day is None or today - last_offer_day >= 7)


def build_plan(ctx: Ctx, *, chosen_minutes=DEFAULT_MINUTES, history=(), daily5=None, daily5_done=False,
               bac_is_estimate=True, hide_bac=False, promise=None, longer=False):
    """Spec 10.1-10.5. Returns {"minutes", "short", "finish_s", "blocks", "bac"}.

    daily5: the day's personal Daily 5 ids (from daily5_select) or None.
    promise: a skill the fair-game recap promised for today (goes first in the practice block).
    longer: the student tapped "Make it longer" today: the chosen minutes, no short plan.
    """
    prm = ctx.params
    minutes, short = plan_minutes(chosen_minutes, [] if longer else list(history), prm)
    B = minutes * 60
    blocks = []
    used_s = 0.0
    if daily5 and not daily5_done:
        est = sum(est_seconds(ctx.items[i], ctx.speed, prm) for i in daily5 if i in ctx.items)
        est = min(est, 0.5 * B)
        blocks.append({"kind": "daily5", "budget_s": rnd(est, 3), "items": list(daily5)})
        used_s += est
    bac_mode = in_bac_mode(ctx.today, ctx.bac_day)
    due = ctx.due_cards()
    due_est = sum(est_seconds(ctx.items[c], ctx.speed, prm) for c in due if c in ctx.items)
    rev = min(due_est, review_share(len(due)) * B, max(0.0, B - used_s))
    backlog = due_est > rev + 1e-9
    if rev > 0:
        b = {"kind": "review", "budget_s": rnd(rev, 3), "due": len(due)}
        if backlog:
            b["order"] = "forgotten"   # backlog: most forgotten x bac weight first (advisor 17 Dec, evening)
        blocks.append(b)
        used_s += rev
    s = None if bac_mode else ctx.learn_skill()
    if s is not None:
        learn = min(0.30 * B, max(0.0, B - used_s))
        if learn >= 60:
            # no new cards while the due reviews do not fit in today's review block (backlog first, safety valve)
            k = new_card_count(minutes, backlog, history, prm)
            blocks.append({"kind": "learn", "budget_s": rnd(learn, 3), "skill": s,
                           "new_cards": [c["id"] for c in ctx.new_cards(s)][:k]})
            used_s += learn
    rest = B - used_s
    if rest >= 60:
        b = {"kind": "practice", "budget_s": rnd(rest, 3), "optional": True, "promise": promise}
        if bac_mode:
            b["past_paper"] = True     # bac mode: the optional practice offers a past bac paper
        blocks.append(b)
    out = {"minutes": minutes, "short": short, "finish_s": B, "blocks": blocks,
           "bac": bac_line(ctx.today, ctx.bac_day, bac_is_estimate, hide_bac)}
    if bac_mode:
        out["bac_mode"] = True
    return out


DONE_TEXTS_EN = {  # English source; ar/fr NEED NATIVE CHECK. Never a score, a number, guilt or a comparison.
    "done": "Done for today.",
    "done_calm": "Done for today. Some of this was hard, and you kept going. Tomorrow's plan picks up from here.",
}


def done_line(answers_today, struggling=False, rested_today=False):
    """Spec 10.4 (advisor 17 Dec): the "Done for today" line. On a bad day (at least 5 answers today and under 75 %
    right, or the session ended in a struggle, or a skill rested today) a calm, kind line instead. Never a score.
    answers_today: [correct booleans] of all of today's sessions."""
    n = len(answers_today)
    bad = (n >= 5 and sum(1 for a in answers_today if a) < 0.75 * n) or struggling or rested_today
    return {"key": "done_calm" if bad else "done"}


def extra_allowed(extras_today, params=PARAMS):
    """'A bit more' (spec 10.5): 5 minutes, at most 2 per day, only when the student taps it."""
    return extras_today < params["extra_max_per_day"]


def extra_blocks(params=PARAMS):
    s = params["extra_minutes"] * 60
    return [{"kind": "mixed", "budget_s": s}], s


# ---------------------------------------------------------------------------
# A day across subjects (spec 10.7, advisor 17 Dec)
# ---------------------------------------------------------------------------

DAY_WEAK_BONUS = 0.5     # need x (1 + 0.5 x min(1, weak skills / 5) + ...)
DAY_WEAK_FULL = 5
DAY_DUE_BONUS = 0.25     # ... + 0.25 x min(1, due cards / 10))
DAY_DUE_FULL = 10
DAY_WINDOW = 14          # focus credit is balanced over the student's last 14 plans (study days, not calendar days;
                         # 7 starved SVT (share 13 %): a module needs share x window >= ~1 plan to ever win)


def stream_prior(module_states):
    """Spec 10.7: the student's prior for a module without 3 rated skills = the mean theta of the rated skills
    (n >= 2) of all the stream's modules (at least 3 of them), else 0. module_states: [states dict per module]."""
    th = [v[0] for st in module_states for v in st.values() if v[1] >= 2]
    return sum(th) / len(th) if len(th) >= 3 else 0.0


def stream_modules(bac_subjects, stream):
    """app_config.bac_subjects (the OFFICIAL stream data, e.g. {"m": [{"key", "modules", "coef"}]}) -> the stream's
    modules in stream order: [(module_id, subject_key, coef share)]. A subject with k modules gives each module
    coef / k (physics 3012 + chemistry 3013 = one bac subject)."""
    out = []
    for sub in bac_subjects.get(stream, []):
        mods = sub.get("modules") or []
        for m in mods:
            out.append((m, sub["key"], float(sub.get("coef") or 1) / len(mods)))
    return out


def day_modules(bac_subjects, stream, stream_module_ids=()):
    """The full day's modules (advisor 17 Dec, evening): the official ones (stream_modules) in stream order, then
    every other module of the student's stream with weight DEFAULT_COEF (1, never 0, so no subject vanishes until
    its official coefficient is in): [(module_id, subject_key, coef)]. A module without an official subject is its
    own subject, key "m<id>"."""
    out = stream_modules(bac_subjects, stream)
    have = {m for m, _, _ in out}
    for m in stream_module_ids:
        if m not in have:
            out.append((m, f"m{m}", DEFAULT_COEF))
            have.add(m)
    return out


def subject_coefs(bac_subjects, stream):
    """[(subject_key, coef)] in stream order, for placement_allocate (spec 11)."""
    return [(sub["key"], float(sub.get("coef") or 1)) for sub in bac_subjects.get(stream, [])]


def module_need(ctx, coef):
    """How much today's plan wants this module: coef x (1 + 0.5 x min(1, (weak + ready) / 5) + 0.25 x min(1, due / 10)).
    Weak skills AND skills ready to learn both count as work: counting weak skills alone made the studied modules
    grow their own need (practice makes skills 'weak' before 'solid') and starved a module never started (sim, round 2).
    0 when the module has no work (no learn skill, no weak or ready skill, nothing due)."""
    weak, ready, due = len(ctx.weak_skills()), len(ctx.ready_skills()), len(ctx.due_cards())
    if not weak and not ready and not due and ctx.learn_skill() is None:
        return 0.0
    return coef * (1.0 + DAY_WEAK_BONUS * min(1.0, (weak + ready) / DAY_WEAK_FULL)
                   + DAY_DUE_BONUS * min(1.0, due / DAY_DUE_FULL))


def choose_focus(mods, focus_s, finish_s, exclude=()):
    """The day's focus module (learn + practice blocks). mods: [(module, ctx, coef)] in stream order; focus_s:
    {module: focus credit of the student's last 14 plans (study days; calendar days would make a 2-days-a-week student
    see only 2 subjects)}; credit = the plan's finish line (seconds) on each day the module was the focus + 300 s per
    'bit more' on it: PLANNED time, so a student who stops early still rotates. Each module's target share = need / sum(need);
    the focus = the largest deficit share x (sum focus_s + finish_s) - focus_s[m]; ties: stream order.
    Returns the module id or None (no module has work)."""
    needs = [(m, module_need(ctx, c)) for m, ctx, c in mods if m not in exclude]
    total = sum(n for _, n in needs)
    if total <= 0:
        return None
    pool = sum(focus_s.get(m, 0.0) for m, _, _ in mods) + finish_s
    best, best_key = None, None
    for i, (m, n) in enumerate(needs):
        if n <= 0:
            continue
        key = (-rnd(n / total * pool - focus_s.get(m, 0.0), 6), i)
        if best_key is None or key < best_key:
            best, best_key = m, key
    return best


def build_day_plan(mods, *, chosen_minutes=DEFAULT_MINUTES, history=(), daily5=None, daily5_done=False,
                   focus_s=None, promise=None, longer=False, params=PARAMS):
    """Spec 10.7: one plan across the stream's modules. mods: [(module, ctx, coef)] in stream order.

    daily5: [(module, item id)] (the personal stream Daily 5, easiest first). Returns {"minutes", "short",
    "finish_s", "focus", "segments": [{"module", "blocks"}]}: run in order, each segment as a Session of its module
    with the time left (day_session). Segments: Daily 5 items (grouped by module, first appearance), then due
    reviews of EVERY module (0.40 x B together, shared by due time), then the focus module's learn + practice.
    """
    minutes, short = plan_minutes(chosen_minutes, [] if longer else list(history), params)
    B = minutes * 60
    ctxs = {m: ctx for m, ctx, _ in mods}
    segs, used_s = [], 0.0
    if daily5 and not daily5_done:
        est_all = sum(est_seconds(ctxs[m].items[i], ctxs[m].speed, params) for m, i in daily5 if i in ctxs[m].items)
        scale = min(1.0, 0.5 * B / est_all) if est_all > 0 else 1.0
        order = []
        for m, _ in daily5:
            if m not in order:
                order.append(m)
        for m in order:
            ids = [i for mm, i in daily5 if mm == m]
            est = sum(est_seconds(ctxs[m].items[i], ctxs[m].speed, params) for i in ids if i in ctxs[m].items)
            segs.append({"module": m, "blocks": [{"kind": "daily5", "budget_s": rnd(est * scale, 3), "items": ids}]})
            used_s += est * scale
    first = mods[0][1] if mods else None
    bac_mode = first is not None and in_bac_mode(first.today, first.bac_day)
    due_est, due_n = {}, 0
    for m, ctx, _ in mods:
        e = sum(est_seconds(ctx.items[c], ctx.speed, params) for c in ctx.due_cards() if c in ctx.items)
        if e > 0:
            due_est[m] = e
        due_n += len(ctx.due_cards())
    tot = sum(due_est.values())
    rev = min(tot, review_share(due_n) * B, max(0.0, B - used_s))
    backlog = tot > rev + 1e-9
    if rev > 0:
        for m, _, _ in mods:
            if m in due_est:
                # rounded DOWN to 3 decimals so the review blocks together never exceed the review share x B
                b = {"kind": "review", "budget_s": math.floor(rev * due_est[m] / tot * 1000) / 1000,
                     "due": len(ctxs[m].due_cards())}
                if backlog:
                    b["order"] = "forgotten"
                segs.append({"module": m, "blocks": [b]})
        used_s += rev
    # 1 focus module; 2 when the plan is 30 minutes or more (advisor 17 Dec, evening). Each of 2 gets half the
    # focus credit (B / 2), half the learn share (0.15 x B) and half of the rest as optional practice.
    n_focus = 2 if minutes >= TWO_FOCUS_MINUTES else 1
    fs = dict(focus_s or {})
    focuses = []
    for _ in range(n_focus):
        f = choose_focus(mods, fs, B / n_focus, exclude=focuses)
        if f is None:
            break
        focuses.append(f)
        fs[f] = fs.get(f, 0.0) + B / n_focus
    learned = []     # (segment blocks, module) in focus order
    for i, f in enumerate(focuses):
        ctx = ctxs[f]
        blocks = []
        s = None if bac_mode else ctx.learn_skill()
        if s is not None:
            learn = min(0.30 * B / len(focuses), max(0.0, B - used_s))
            if learn >= 60:
                # no new cards while the stream's due reviews do not fit (backlog first; safety valve: 1 card)
                k = new_card_count(minutes, backlog, history, params, split=len(focuses))
                if backlog and i > 0:
                    k = 0      # the valve gives ONE new card per plan, to the first focus module
                blocks.append({"kind": "learn", "budget_s": rnd(learn, 3), "skill": s,
                               "new_cards": [c["id"] for c in ctx.new_cards(s)][:k]})
                used_s += learn
        learned.append((f, blocks))
    rest = B - used_s
    for i, (f, blocks) in enumerate(learned):
        ctx = ctxs[f]
        part = rest / len(learned) if i < len(learned) - 1 else rest - rest / len(learned) * (len(learned) - 1)
        if part >= 60:
            b = {"kind": "practice", "budget_s": rnd(part, 3), "optional": True,
                 "promise": promise if promise in ctx.skill_info else None}
            if bac_mode:
                b["past_paper"] = True
            blocks.append(b)
        if blocks:
            segs.append({"module": f, "blocks": blocks, "focus": True})
    out = {"minutes": minutes, "short": short, "finish_s": B, "focus": focuses[0] if focuses else None,
           "segments": segs}
    if len(focuses) > 1:
        out["focus2"] = focuses[1]
    if bac_mode:
        out["bac_mode"] = True
    return out


def focus_credit(plan):
    """The day's focus credit (spec 10.7): the finish line split over the plan's focus modules: {module: seconds}."""
    fs = [f for f in (plan.get("focus"), plan.get("focus2")) if f is not None]
    return {f: plan["finish_s"] / len(fs) for f in fs}


def day_session(ctx, segment, elapsed_s, finish_s, last=False, carry=()):
    """A Session for one segment of the day plan, with the day's time left as its finish line. The LAST segment's
    last block gets all the time left (unused time of earlier segments flows to it). carry = the day's last answers
    so far (right / wrong): 2 misses at the end of one segment still give a safe item first in the next (9.7)."""
    left = max(0.0, finish_s - elapsed_s)
    blocks = [dict(b) for b in segment["blocks"]]
    if last and blocks:
        other = sum(b["budget_s"] for b in blocks[:-1])
        blocks[-1]["budget_s"] = rnd(max(blocks[-1]["budget_s"], left - other), 3)
    return Session(ctx, blocks, left, carry=list(carry)[-PARAMS["safe_after_misses"]:])


# ---------------------------------------------------------------------------
# Placement (spec 11)
# ---------------------------------------------------------------------------

PLACEMENT_N = 10
PLACEMENT_K = 0.6
PLACEMENT_THETA = 2.5     # clamp while answering
PLACEMENT_SHRINK = 0.7    # result = 0.7 x theta (10 answers are little evidence), then clamped to +-1.5
PLACEMENT_RESULT_MAX = 1.5


PLACEMENT_MAIN_COEF = 3


def placement_allocate(coefs, n=PLACEMENT_N, main_coef=PLACEMENT_MAIN_COEF):
    """coefs: [(subject, bac coefficient)] in the stream's order. Only the MAIN subjects (coefficient >= 3; all
    subjects when none reaches 3). Largest remainder; every main subject >= 1 when n allows.

    Returns {subject: count}. Ties: bigger remainder, then the input order.
    """
    coefs = [(s, c) for s, c in coefs if c > 0]
    if any(c >= main_coef for _, c in coefs):
        coefs = [(s, c) for s, c in coefs if c >= main_coef]
    if not coefs:
        return {}
    total = sum(c for _, c in coefs)
    base = {s: int(math.floor(n * c / total)) for s, c in coefs}
    if n >= len(coefs):
        for s, _ in coefs:
            base[s] = max(1, base[s])
    left = n - sum(base.values())
    rema = sorted(((-(n * c / total - math.floor(n * c / total)), i, s) for i, (s, c) in enumerate(coefs)))
    i = 0
    while left > 0:
        base[rema[i % len(rema)][2]] += 1
        left -= 1
        i += 1
    while left < 0:  # minimum-1 pushed us over: take back from the biggest allocations (last in order first)
        s = max(reversed(coefs), key=lambda x: base[x[0]])[0]
        base[s] -= 1
        left += 1
    return base


class Placement:
    """Adaptive 10-question placement (spec 11). bank: {subject: [{id, cluster, skill, difficulty}]}"""

    def __init__(self, coefs, bank, n=PLACEMENT_N):
        self.order = [s for s, c in coefs if c > 0 and bank.get(s)]
        self.alloc = placement_allocate([(s, c) for s, c in coefs if s in self.order], n)
        self.bank = bank
        self.level = {s: 2 for s in self.order}
        self.theta = {s: 0.0 for s in self.order}
        self.asked = {s: [] for s in self.order}
        self.used = set()
        self.skipped = False

    def done(self):
        return self.skipped or all(len(self.asked[s]) >= self.alloc.get(s, 0) for s in self.order)

    def next(self):
        if self.done():
            return None
        # the subject with the biggest share still to ask (then the stream order)
        best = None
        for i, s in enumerate(self.order):
            a = self.alloc.get(s, 0)
            if a == 0 or len(self.asked[s]) >= a:
                continue
            key = (-((a - len(self.asked[s])) / a), i)
            if best is None or key < best[0]:
                best = (key, s)
        s = best[1]
        lv = self.level[s]
        clusters_used = {}
        for q in self.asked[s]:
            clusters_used[q["cluster"]] = clusters_used.get(q["cluster"], 0) + 1
        cand = [q for q in self.bank[s] if q["id"] not in self.used]
        if not cand:
            self.asked[s].extend([{"cluster": None}] * (self.alloc[s] - len(self.asked[s])))
            return self.next()
        # closest level (lower first on a tie), least used cluster, then bank order
        q = min(cand, key=lambda q: (abs((q.get("difficulty") or 2) - lv), (q.get("difficulty") or 2) > lv,
                                     clusters_used.get(q["cluster"], 0), self.bank[s].index(q)))
        return {"subject": s, **q}

    def record(self, q, correct):
        s = q["subject"]
        self.used.add(q["id"])
        self.asked[s].append({"cluster": q["cluster"], "id": q["id"], "correct": bool(correct)})
        b = bc.b_from_difficulty(q.get("difficulty"))
        th = self.theta[s] + PLACEMENT_K * ((1.0 if correct else 0.0) - bc.p_success(self.theta[s], b))
        self.theta[s] = max(-PLACEMENT_THETA, min(PLACEMENT_THETA, th))
        self.level[s] = min(3, self.level[s] + 1) if correct else max(1, self.level[s] - 1)

    def skip(self):
        self.skipped = True

    def result(self):
        """{subject: start theta} for subjects with at least one answer (4 decimals)."""
        out = {}
        for s in self.order:
            if any(a.get("id") for a in self.asked[s]):
                th = max(-PLACEMENT_RESULT_MAX, min(PLACEMENT_RESULT_MAX, PLACEMENT_SHRINK * self.theta[s]))
                out[s] = bc.round_half_up(th * 10000) / 10000.0
        return out


def apply_placement(states, skills, theta, today, recheck=False):
    """Every skill of the subject without real data (n < 2) starts at theta with weight n = 1.

    recheck (trimester): skills with n < 4 move halfway to the new theta; n is kept (at least 1).
    """
    for s in skills:
        th, n = state_of(states, s)
        if not recheck:
            if n < 2:
                states[s] = (theta, 1.0, today)
        elif n < 4:
            states[s] = (0.5 * th + 0.5 * theta, max(n, 1.0), today)
    return states


def trimester_of(year, month):
    """School trimester id: Sep-Dec = T1 of that school year, Jan-Mar = T2, Apr-Aug = T3."""
    if month >= 9:
        return (year, 1)
    return (year - 1, 2) if month <= 3 else (year - 1, 3)


def recheck_allowed(last_ym, today_ym):
    """The optional re-check: once per trimester (a new trimester since the last placement)."""
    if last_ym is None:
        return False
    return trimester_of(*today_ym) != trimester_of(*last_ym)


# ---------------------------------------------------------------------------
# Fair-game recap (spec 14) and "knows me" notes (spec 15)
# ---------------------------------------------------------------------------


def recap_line(answers, states_after, skill_order=None):
    """One kind line right after Night Battle / a challenge.

    answers: [{skill?, correct}]. Returns {"key": "recap", "right": x, "total": n, "skill": s or None}.
    skill = the most-missed skill that the plan will really pick (weak after the half-weight update); ties: order.
    """
    right = sum(1 for a in answers if a.get("correct"))
    miss = {}
    for a in answers:
        if not a.get("correct") and a.get("skill"):
            miss[a["skill"]] = miss.get(a["skill"], 0) + 1
    order = {s: i for i, s in enumerate(skill_order or sorted(miss))}
    skill = None
    for s in sorted(miss, key=lambda s: (-miss[s], order.get(s, 1 << 30), s)):
        if level_of(states_after, s) in ("learning", "getting_there"):
            skill = s
            break
    return {"key": "recap", "right": right, "total": len(answers), "skill": skill}


NOTE_KEYS = ("skill_solid", "mistake_gone", "plan_for_stream")
NOTE_TEXTS_EN = {  # English source; ar/fr NEED NATIVE CHECK. Never a countdown, a number of days, or a comparison.
    "skill_solid": "You've got {skill} now.",
    "mistake_gone": "That mistake about {topic} hasn't come back for a week.",
    "plan_for_stream": "Your plan is built for {stream}.",
}


def pick_note(today, *, notes_log, solid_today=(), mc_history=None, struggling=False, stream=None):
    """At most one note a day, never during a struggle. notes_log: [(day, key, param)].

    mc_history: {misconception: {"seen": [days], "right_since": n}}.
    Returns {"key", "param"} or None.
    """
    if struggling or any(d == today for d, _, _ in notes_log):
        return None
    recent = {(k, p) for d, k, p in notes_log if today - d < 7}
    for s in solid_today:
        if ("skill_solid", s) not in recent and not any(k == "skill_solid" and p == s for _, k, p in notes_log):
            return {"key": "skill_solid", "param": s}
    for mc in sorted(mc_history or {}):
        h = mc_history[mc]
        seen = h.get("seen", [])
        if len(seen) >= 2 and today - max(seen) >= 7 and h.get("right_since", 0) >= 3 \
                and not any(k == "mistake_gone" and p == mc for _, k, p in notes_log):
            return {"key": "mistake_gone", "param": mc}
    if stream and not any(k == "plan_for_stream" for d, k, _ in notes_log if today - d < 7):
        return {"key": "plan_for_stream", "param": stream}
    return None
