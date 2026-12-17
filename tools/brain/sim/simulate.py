"""Brain V1 student simulator (design section 6). Python standard library only.

Run:  python tools/brain/sim/simulate.py                      (default: 30 days, 4 kinds x 5 seeds, writes results)
      python tools/brain/sim/simulate.py --set target_p=0.82  (try a parameter; repeatable)
      python tools/brain/sim/simulate.py --module 3014 --no-write --seeds 2
      python tools/brain/sim/simulate.py --stream m --no-write   (a full day across the M stream's subjects)

The brain side is tools/brain/brain_plan.py + brain_core.py (exactly what the app will do). The student side is here:
each simulated student has a hidden true ability per skill and a hidden true memory per card; they answer with
P_true = 1 / (1 + e^-(true - b)), and true ability grows a little with practice.
Graph: tools/brain/sim/data/module_3013.json (real chemistry module, exported by export_graph.py); if missing, a
synthetic graph shaped like it.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import random
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import brain_core as bc  # noqa: E402
import brain_plan as bp  # noqa: E402

DAYS = 30
START_DAY = bc.brain_day(__import__("datetime").date(2027, 1, 3))  # a Sunday in trimester 2
BAC_DAY = bc.brain_day(__import__("datetime").date(2027, 6, 13))   # 2027 bac date: an ESTIMATE

# Design section 6 table. ability = mean true theta; sd = spread per skill; speed = time factor; mem = memory factor.
KINDS = {
    "strong":  {"ability": 1.2, "sd": 0.4, "speed": 0.8, "mem": 1.3, "learn": 1.2, "minutes": 20,
                "days": "daily", "quit_s": None, "more_p": 0.35, "placement": True},
    "average": {"ability": 0.3, "sd": 0.4, "speed": 1.0, "mem": 1.0, "learn": 1.0, "minutes": 15,
                "days": "5/week", "quit_s": None, "more_p": 0.15, "placement": True},
    "weak":    {"ability": -0.4, "sd": 0.4, "speed": 1.4, "mem": 0.8, "learn": 0.8, "minutes": 10,
                "days": "daily", "quit_s": None, "more_p": 0.0, "placement": True},
    "lazy":    {"ability": 0.3, "sd": 0.4, "speed": 1.0, "mem": 1.0, "learn": 1.0, "minutes": 15,
                "days": "2/week", "quit_s": 300, "more_p": 0.0, "placement": False},
}
GAIN = {"right": 0.05, "wrong": 0.03, "hint": 0.05, "worked_example": 0.15, "key_idea": 0.10, "card": 0.02}
GAIN_CAP = 2.0       # true ability never grows more than +2 over its start
DECAY = 0.01         # per day without practice, toward the start value
HINT_HELP = 0.8      # a shown hint makes the item 0.8 easier for the student (the brain assumes 1.0: on purpose)
CHAPTER_DROP = 0.15  # later chapters are a little harder for everyone: -0.15 per chapter, at most -0.45
CHAPTER_DROP_MAX = 3

# app_config.bac_subjects (OFFICIAL stream data: backend/sql/61_MOT2_BAC_WEEK.sql, 91_BAC_M_OPEN.sql). Never from memory.
BAC_SUBJECTS = {
    "se": [{"key": "svt", "modules": [3001], "coef": 6}, {"key": "math", "modules": [3004], "coef": 5},
           {"key": "phys", "modules": [3002, 3003], "coef": 5}],
    "m": [{"key": "svt", "modules": [3011], "coef": 2}, {"key": "math", "modules": [3014], "coef": 7},
          {"key": "phys", "modules": [3012, 3013], "coef": 6}],
}


def studies(kind, d):
    w = KINDS[kind]["days"]
    if w == "daily":
        return True
    if w == "5/week":
        return d % 7 not in (5, 6)
    return d % 7 in (1, 4)  # 2 days a week


# ---------------------------------------------------------------------------
# Graph
# ---------------------------------------------------------------------------


def load_graph(path=None, module=3013):
    path = path or os.path.join(HERE, "data", f"module_{module}.json")
    if os.path.isfile(path):
        g = json.load(open(path, encoding="utf-8"))
        g["synthetic"] = False
        return g
    return synthetic_graph()


def synthetic_graph(seed=7):
    """30 skills, 4 chapters, prerequisites, 3 levels (only used when the real export is missing)."""
    r = random.Random(seed)
    skills, items, bac = [], [], {}
    for ch in range(4):
        for k in range(8 if ch < 2 else 7):
            sid = f"S{ch + 1}-{k + 1:02d}"
            prev = [s["id"] for s in skills]
            pre = r.sample(prev[-6:], min(len(prev[-6:]), r.choice((0, 1, 1, 2)))) if prev else []
            skills.append({"id": sid, "chapter": f"chapter_{ch + 1:02d}", "order": k + 1, "prereqs": pre,
                           "bac_priority": None})
            bac[sid] = {"count": r.randint(0, 100), "points": round(r.uniform(0, 60), 2)}
            for i in range(30):
                d = 1 + i % 3
                items.append({"id": f"{sid}/q{i}", "kind": "q", "skill": sid, "difficulty": d,
                              "expected_time_s": [15, 30, 60][d - 1], "mc": {"0": f"MC-{sid}"}})
            for i in range(4):
                items.append({"id": f"{sid}/c{i}", "kind": "card", "skill": sid, "difficulty": 1 + i % 2,
                              "expected_time_s": 12})
    pl = [{"id": f"pl{i}", "cluster": f"cl{i // 3}", "skill": skills[i]["id"], "difficulty": 1 + i % 3}
          for i in range(30)]
    return {"source": "SYNTHETIC", "module": 0, "subject": "synthetic", "skills": skills, "items": items,
            "bac_frequency": bac, "placement": pl, "synthetic": True}


# ---------------------------------------------------------------------------
# One simulated student
# ---------------------------------------------------------------------------


class Student:
    def __init__(self, kind, graph, seed, shift=0.0, tag="", guess_tf=False):
        self.kind = kind
        self.k = KINDS[kind]
        self.r = random.Random(f"{kind}:{seed}{tag}")
        self.guess_tf = guess_tf  # True: a true/false question is right by chance half the time (P = 0.5 + 0.5 P)
        self.base = {}
        for i, s in enumerate(graph["skills"]):
            ch = int(s["chapter"][-2:]) - 1 if s["chapter"][-2:].isdigit() else 0
            self.base[s["id"]] = (self.k["ability"] + shift + self.r.gauss(0, self.k["sd"])
                                  - CHAPTER_DROP * min(ch, CHAPTER_DROP_MAX))
        self.true = dict(self.base)
        self.practiced = {}
        self.mem = {}  # card id -> true FSRS-like card
        self.fsrs = bc.Fsrs()

    def p_question(self, item, hint):
        b = bp.item_b(item) - (HINT_HELP if hint else 0.0)
        p = bc.p_success(self.true[item["skill"]], b)
        return 0.5 + 0.5 * p if (self.guess_tf and item.get("tf")) else p

    def gain(self, skill, what, day):
        g = self.k["learn"] * GAIN[what] * max(0.0, 1.0 - (self.true[skill] - self.base[skill]) / GAIN_CAP)
        self.true[skill] += g
        self.practiced[skill] = day

    def decay(self, day):
        for s in self.true:
            if self.practiced.get(s, -99) < day:
                self.true[s] -= DECAY * (self.true[s] - self.base[s])

    def time_ms(self, item, correct):
        e = item.get("expected_time_s") or 30
        t = e * self.k["speed"] * math.exp(self.r.gauss(0, 0.25)) * (1.0 if correct else 1.25)
        return int(min(600.0, t) * 1000)

    def answer(self, pick, item, day):
        """Returns (correct, time_ms, chosen option)."""
        kind = pick["kind"]
        if kind == "question":
            p = self.p_question(item, pick.get("hint"))
            ok = self.r.random() < p
            chosen = None
            if not ok:
                mcs = sorted((item.get("mc") or {}).keys())
                chosen = self.r.choice(mcs) if mcs and self.r.random() < 0.7 else "x"
            self.gain(item["skill"], "hint" if pick.get("hint") and ok else ("right" if ok else "wrong"), day)
            return ok, self.time_ms(item, ok), chosen
        # card
        cid = item["id"]
        tc = self.mem.get(cid)
        if tc is None:
            p = 0.55 + 0.4 * bc.p_success(self.true[item["skill"]], bp.item_b(item))
        else:
            t = max(0, day - tc["last"])
            p = self.fsrs.retrievability(t, tc["s"]) if t > 0 else 0.97
        ok = self.r.random() < p
        new, _ = self.fsrs.review(tc, bc.GOOD if ok else bc.AGAIN, day, card_id=cid)
        if tc is None or new["s"] > tc["s"]:
            new["s"] *= self.k["mem"]
        self.mem[cid] = new
        self.gain(item["skill"], "card", day)
        return ok, self.time_ms(item, ok), None


# ---------------------------------------------------------------------------
# Run
# ---------------------------------------------------------------------------


def new_day(d):
    return {"day": d + 1, "studied": False, "answers": 0, "right": 0, "minutes": 0.0, "triples": 0,
            "plan_min": None, "short": False, "overrun_s": None, "notes": None, "review_share": None,
            "ladder": 0, "rests": 0, "safe": 0, "solid_new": [], "explain_mc": 0, "explain_generic": 0,
            "reviews": 0, "done_line": None, "focus": None, "focus_s": {}, "extras": 0, "new_cards": 0}


def play(ses, st, ctx, today, day, run_log, mc_hist, quit_left=None):
    """Runs one Session with the simulated student. Returns True when the student quit (lazy: time used up)."""
    while True:
        if quit_left is not None and ses.elapsed >= quit_left and ses.elapsed < ses.finish_s:
            return True
        pk = ses.next()
        if pk is None:
            return False
        item = ctx.items.get(pk["item"])
        if pk["kind"] in ("question", "card"):
            ok, tms, chosen = st.answer(pk, item, today)
            fb = ses.record(pk, correct=ok, time_ms=tms, hint_used=pk.get("hint", False),
                            source="daily5" if pk["group"] == "daily5" else "plan", chosen=chosen)
            if fb.get("explain"):
                if fb["explain"]["kind"] == "misconception":
                    day["explain_mc"] += 1
                    h = mc_hist.setdefault(fb["explain"]["misconception"], {"seen": [], "right_since": 0})
                    h["seen"].append(today)
                    h["right_since"] = 0
                else:
                    day["explain_generic"] += 1
            elif ok and pk["kind"] == "question":
                for mc in set((item.get("mc") or {}).values()):
                    if mc in mc_hist:
                        mc_hist[mc]["right_since"] += 1
            day["answers"] += 1
            day["right"] += 1 if ok else 0
            day["reviews"] += 1 if pk["kind"] == "card" else 0
            day["new_cards"] += 1 if pk["reason"] == "learn: new card" else 0
            run_log.append(ok)
            if pk.get("safe"):
                day["safe"] += 1
        else:
            ses.record(pk, time_ms=0)
            if pk["kind"] in ("worked_example", "key_idea"):
                st.gain(pk["skill"], pk["kind"], today)


def end_of_session(ses, day):
    day["ladder"] += ses.ladder_events
    day["rests"] += sum(1 for e in ses.log if e.get("kind") == "rest")


def triples(run_log):
    run, trip = 0, 0
    for ok in run_log:
        run = 0 if ok else run + 1
        if run == 3:
            trip += 1
    return trip


def end_of_day(day, today, mods, bac_day):
    """mods: [(states, cards, student, skill_ids)]. Measures over all modules."""
    cap = bac_day - bc.BAC_CAP_DAYS
    day["backlog"] = sum(1 for _, cards, _, _ in mods for c in cards.values() if c["due"] <= today)
    day["cards_known"] = sum(len(cards) for _, cards, _, _ in mods)
    day["due_after_cap"] = sum(1 for _, cards, _, _ in mods for c in cards.values() if c["due"] > cap)
    # cards whose last review is older than the spread window (= not seen in the last 7 weeks before the bac)
    day["not_seen_window"] = sum(1 for _, cards, _, _ in mods for c in cards.values()
                                 if c["last"] < cap - bc.BAC_SPREAD_DAYS + 1)
    lv, n, started_err, solid, gtp, tsum, tn = 0, 0, [], 0, 0, 0.0, 0
    started_n = 0
    for states, _, st, skill_ids in mods:
        for s in skill_ids:
            L = bc.LEVEL_RANK[bp.level_of(states, s)]
            lv += L
            n += 1
            solid += L == 3
            gtp += L >= 2
            if s in states and states[s][1] >= 2:
                started_n += 1
                started_err.append(abs(states[s][0] - st.true[s]))
        tsum += sum(st.true.values())
        tn += len(st.true)
    day["level_index"] = lv / (3.0 * n)
    day["started"] = started_n
    day["solid"] = solid
    day["getting_there_plus"] = gtp
    day["true_mean"] = tsum / tn
    day["est_err"] = (sum(started_err) / len(started_err)) if started_err else None


def finish_run(out, mods):
    cal = {}
    for states, _, st, skill_ids in mods:
        for s in skill_ids:
            cal.setdefault(bp.level_of(states, s), []).append(bc.p_success(st.true[s], 0.0))
    out["level_true_p_medium"] = {k: sum(v) / len(v) for k, v in cal.items()}
    out["max_interval"] = max([c["due"] - c["last"] for _, cards, _, _ in mods for c in cards.values()] or [0])
    return out


def run_student(kind, graph, seed, params, days=DAYS, start_day=START_DAY, bac_day=BAC_DAY, guess_tf=False):
    st = Student(kind, graph, seed, guess_tf=guess_tf)
    kp = KINDS[kind]
    states, cards, last_seen = {}, {}, {}
    speed = 1.0
    history, notes_log, mc_hist = [], [], {}
    server = random.Random(f"server:{seed}")
    q_items = [it for it in graph["items"] if it["kind"] == "q"]
    skill_ids = [s["id"] for s in graph["skills"]]
    out = {"kind": kind, "seed": seed, "days": [], "sessions": [], "grades": {1: 0, 2: 0, 3: 0, 4: 0}}
    promise = None
    first_day = None        # the student's first plan day (d5_hint_first_days trial)
    mods = [(states, cards, st, skill_ids)]

    # placement (day 0, before the first plan) - lazy skips it ("Skip, I'll start normally")
    if kp["placement"] and graph.get("placement"):
        pl = bp.Placement([(graph["subject"], 3)], {graph["subject"]: graph["placement"]})
        while True:
            q = pl.next()
            if q is None:
                break
            p = bc.p_success(st.true.get(q["skill"], kp["ability"]), bc.b_from_difficulty(q.get("difficulty")))
            pl.record(q, st.r.random() < p)
        res = pl.result()
        if graph["subject"] in res:
            bp.apply_placement(states, skill_ids, res[graph["subject"]], start_day)
        out["placement_theta"] = res.get(graph["subject"])

    for d in range(days):
        today = start_day + d
        st.decay(today)
        if first_day is None and studies(kind, d):
            first_day = today
        ctx = bp.Ctx(skills=graph["skills"], items=graph["items"], states=states, cards=cards, today=today,
                     bac_frequency=graph["bac_frequency"], bac_day=bac_day, item_last_seen=last_seen,
                     resting=set(), speed=speed, params=params, first_day=first_day)
        cands = server.sample(q_items, 15)  # the server's 15 Daily 5 candidates for the stream
        day = new_day(d)
        if studies(kind, d):
            day["studied"] = True
            levels_before = {s: bp.level_of(states, s) for s in skill_ids}
            d5 = bp.daily5_select(cands, states, today, weak=ctx.weak_skills(),
                                  bac_w={s: ctx.bac_w(s) for s in skill_ids}, prior=ctx.prior,
                                  fill=ctx.daily5_fill())
            plan = bp.build_plan(ctx, chosen_minutes=kp["minutes"], history=history, daily5=d5,
                                 bac_is_estimate=True, promise=promise)
            promise = None
            day["plan_min"], day["short"] = plan["minutes"], plan["short"]
            rv = sum(b["budget_s"] for b in plan["blocks"] if b["kind"] == "review")
            day["review_share"] = rv / plan["finish_s"]
            sessions = [bp.Session(ctx, plan["blocks"], plan["finish_s"])]
            extras, total_elapsed, run_log, day_quit, si = 0, 0.0, [], False, 0
            while si < len(sessions):
                ses = sessions[si]
                q_left = (kp["quit_s"] - total_elapsed) if kp["quit_s"] else None
                quit_early = play(ses, st, ctx, today, day, run_log, mc_hist, q_left)
                day_quit = day_quit or quit_early
                total_elapsed += ses.elapsed
                end_of_session(ses, day)
                if ses.mode == "plan":
                    day["overrun_s"] = ses.elapsed - ses.finish_s
                # "a bit more": only when the plan reached its end and the student taps it (max 2 a day)
                if not quit_early and ses.ended in ("finish_line", "plan_done") and bp.extra_allowed(extras, params) \
                        and st.r.random() < kp["more_p"]:
                    extras += 1
                    blocks, fs = bp.extra_blocks(params)
                    sessions.append(bp.Session(ctx, blocks, fs, mode="extra"))
                    out["sessions"].append({"day": d + 1, "extra": True})
                si += 1
            for ses in sessions[1:]:
                day["overrun_s"] = max(day["overrun_s"] or -1e9, ses.elapsed - ses.finish_s)
            day["triples"] = triples(run_log)
            day["minutes"] = total_elapsed / 60.0
            history.append({"day": today, "done_s": total_elapsed, "quit": day_quit, "short": plan["short"],
                            "new": day["new_cards"]})
            day["extras"] = extras
            day["solid_new"] = [s for s in skill_ids if bp.level_of(states, s) == "solid"
                                and levels_before[s] != "solid"]
            last = sessions[-1]
            day["done_line"] = bp.done_line(run_log, last.struggling(), day["rests"] > 0)["key"]
            note = bp.pick_note(today, notes_log=notes_log, solid_today=day["solid_new"], mc_history=mc_hist,
                                struggling=last.struggling(), stream="SE")
            if note:
                notes_log.append((today, note["key"], note["param"]))
                day["notes"] = note["key"]
            speed = ctx.speed
        end_of_day(day, today, mods, bac_day)
        out["days"].append(day)
    return finish_run(out, mods)


def load_stream(stream, bac_subjects=None, extra_modules=()):
    """[(module, graph, coef share, subject)] of a stream, in stream order (official app_config.bac_subjects), then
    extra_modules (stream modules without an official coefficient: weight 1, bp.day_modules)."""
    out = []
    for m, subj, coef in bp.day_modules(bac_subjects or BAC_SUBJECTS, stream, extra_modules):
        out.append((m, load_graph(module=m), coef, subj))
    return out


def run_stream_student(kind, stream_mods, seed, params, days=DAYS, start_day=START_DAY, bac_day=BAC_DAY,
                       bac_subjects=None, stream="m", stream_prior_on=True):
    """A full day across the stream's subjects (spec 10.7): Daily 5 from all subjects, due reviews of every module,
    then the focus module chosen by bac coefficient, weak skills and due reviews; 'a bit more' = the next focus."""
    kp = KINDS[kind]
    subj_rng = random.Random(f"{kind}:{seed}:subjects")
    shifts = {}
    M = {}
    for m, g, coef, subj in stream_mods:
        if subj not in shifts:
            shifts[subj] = subj_rng.gauss(0, 0.3)   # some subjects suit a student better than others
        st = Student(kind, g, seed, shift=shifts[subj], tag=f":{m}")
        M[m] = {"g": g, "coef": coef, "subj": subj, "st": st, "states": {}, "cards": {}, "seen": {},
                "skills": [s["id"] for s in g["skills"]],
                "q": [it for it in g["items"] if it["kind"] == "q"]}
    order = [m for m, _, _, _ in stream_mods]
    mods_m = [(M[m]["states"], M[m]["cards"], M[m]["st"], M[m]["skills"]) for m in order]
    speed = 1.0
    history, notes_log, mc_hist = [], [], {}
    focus_log = []          # (day, module, seconds)
    server = random.Random(f"server:{seed}:{stream}")
    out = {"kind": kind, "seed": seed, "days": [], "sessions": [], "grades": {1: 0, 2: 0, 3: 0, 4: 0}}
    rnd_quit = kp["quit_s"]
    first_day = None        # the student's first plan day (d5_hint_first_days trial)

    # placement: only subjects with coefficient >= 3 (official coefficients); svt (2) starts from the prior
    if kp["placement"]:
        coefs = bp.subject_coefs(bac_subjects or BAC_SUBJECTS, stream)
        bank = {}
        owner = {}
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
                bp.apply_placement(M[m]["states"], M[m]["skills"], res[M[m]["subj"]], start_day)
        out["placement_theta"] = res
    for d in range(days):
        today = start_day + d
        day = new_day(d)
        ctxs = {}
        sprior = bp.stream_prior([M[m]["states"] for m in order]) if stream_prior_on else 0.0
        if first_day is None and studies(kind, d):
            first_day = today
        for m in order:
            M[m]["st"].decay(today)
            g = M[m]["g"]
            ctxs[m] = bp.Ctx(skills=g["skills"], items=g["items"], states=M[m]["states"], cards=M[m]["cards"],
                             today=today, bac_frequency=g["bac_frequency"], bac_day=bac_day,
                             item_last_seen=M[m]["seen"], resting=set(), speed=speed, params=params,
                             prior_fallback=sprior, first_day=first_day)
        mods = [(m, ctxs[m], M[m]["coef"]) for m in order]
        # server: 15 Daily 5 candidates of the stream, subjects weighted by coefficient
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
        if studies(kind, d):
            day["studied"] = True
            levels_before = {(m, s): bp.level_of(M[m]["states"], s) for m in order for s in M[m]["skills"]}
            f7 = {}
            last_days = sorted({dd for dd, _, _ in focus_log})[-bp.DAY_WINDOW:]   # the last 14 plans (study days)
            for dd, m, sec in focus_log:
                if dd in last_days:
                    f7[m] = f7.get(m, 0.0) + sec
            merged = {}
            weak, bw = [], {}
            for m in order:
                merged.update(M[m]["states"])
                weak += ctxs[m].weak_skills()
                bw.update({s: ctxs[m].bac_w(s) for s in M[m]["skills"]})
            prior = bp.student_prior(merged, [s for m in order for s in M[m]["skills"]], sprior)
            focus0 = bp.choose_focus(mods, f7, kp["minutes"] * 60)
            fill = [dict(x, id=f"{focus0}|{x['id']}") for x in ctxs[focus0].daily5_fill()] if focus0 else []
            fmin = params.get("d5_focus_min", 0)
            fids = ()
            if fmin and focus0 is not None:
                # (c) trial: the day's focus module(s) (2 when the plan is >= 30 min, as build_day_plan does)
                fmods = {focus0}
                if kp["minutes"] >= bp.TWO_FOCUS_MINUTES:
                    f2 = bp.choose_focus(mods, dict(f7, **{focus0: f7.get(focus0, 0.0) + kp["minutes"] * 30}),
                                         kp["minutes"] * 30, exclude=[focus0])
                    if f2 is not None:
                        fmods.add(f2)
                fids = {c["id"] for c in cands if int(c["id"].split("|", 1)[0]) in fmods}
            d5 = bp.daily5_select(cands, merged, today, weak=weak, bac_w=bw, prior=prior, fill=fill,
                                  min_p=params["daily5_min_p"], focus_ids=fids, focus_min=fmin)
            d5 = [(int(x.split("|", 1)[0]), x.split("|", 1)[1]) for x in d5]
            plan = bp.build_day_plan(mods, chosen_minutes=kp["minutes"], history=history, daily5=d5,
                                     focus_s=f7, params=params)
            day["plan_min"], day["short"] = plan["minutes"], plan["short"]
            day["focus"] = plan["focus"]
            B = plan["finish_s"]
            rv = sum(b["budget_s"] for sg in plan["segments"] for b in sg["blocks"] if b["kind"] == "review")
            day["review_share"] = rv / B
            elapsed, run_log, day_quit, last_ses = 0.0, [], False, None
            segs = plan["segments"]
            for i, sg in enumerate(segs):
                m = sg["module"]
                ctxs[m].speed = speed
                ses = bp.day_session(ctxs[m], sg, elapsed, B, last=(i == len(segs) - 1), carry=run_log)
                q_left = (rnd_quit - elapsed) if rnd_quit else None
                quit_early = play(ses, M[m]["st"], ctxs[m], today, day, run_log, mc_hist, q_left)
                speed = ctxs[m].speed
                elapsed += ses.elapsed
                end_of_session(ses, day)
                last_ses = ses
                if sg.get("focus"):
                    day["focus_s"][m] = day["focus_s"].get(m, 0.0) + ses.elapsed
                if quit_early:
                    day_quit = True
                    break
                if ses.ended == "finish_line" or elapsed >= B:
                    break
            day["overrun_s"] = elapsed - B
            extras = 0
            extra_focus = []
            total = elapsed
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
                    play(ses, M[fm]["st"], ctxs[fm], today, day, run_log, mc_hist)
                    speed = ctxs[fm].speed
                    total += ses.elapsed
                    end_of_session(ses, day)
                    last_ses = ses
                    day["focus_s"][fm] = day["focus_s"].get(fm, 0.0) + ses.elapsed
                    day["overrun_s"] = max(day["overrun_s"], ses.elapsed - fs)
            # focus credit (spec 10.7): the plan's finish line for the day's focus module, + 5 min per 'bit more'
            # (planned time, not time done: a student who stops early still rotates through the subjects)
            for mm, sec in bp.focus_credit(plan).items():    # 1 or 2 focus modules (>= 30 min plans)
                focus_log.append((today, mm, sec))
            for mm in extra_focus:
                focus_log.append((today, mm, params["extra_minutes"] * 60))
            day["extras"] = extras
            day["triples"] = triples(run_log)
            day["minutes"] = total / 60.0
            history.append({"day": today, "done_s": total, "quit": day_quit, "short": plan["short"],
                            "new": day["new_cards"]})
            day["solid_new"] = [s for m in order for s in M[m]["skills"]
                                if bp.level_of(M[m]["states"], s) == "solid" and levels_before[(m, s)] != "solid"]
            strug = last_ses.struggling() if last_ses else False
            day["done_line"] = bp.done_line(run_log, strug, day["rests"] > 0)["key"]
            note = bp.pick_note(today, notes_log=notes_log, solid_today=day["solid_new"], mc_history=mc_hist,
                                struggling=strug, stream=stream.upper())
            if note:
                notes_log.append((today, note["key"], note["param"]))
                day["notes"] = note["key"]
        end_of_day(day, today, mods_m, bac_day)
        out["days"].append(day)
    out["coef"] = {m: M[m]["coef"] for m in order}
    return finish_run(out, mods_m)


def grade_counter_patch(counter):
    """Counts FSRS grades given by the brain (for stage 1 question 4)."""
    orig = bc.grade_from_answer

    def wrapped(*a, **k):
        g = orig(*a, **k)
        counter[g] = counter.get(g, 0) + 1
        return g
    bc.grade_from_answer = wrapped
    return orig


def run_all(params, seeds=5, days=DAYS, graph=None, stream=None, extra_modules=(), **kw):
    """One module (graph) or a whole stream (stream = "m" / "se": a full day across its subjects)."""
    smods = load_stream(stream, extra_modules=extra_modules) if stream else None
    graph = graph or (None if stream else load_graph())
    res = {}
    for kind in KINDS:
        grades = {}
        orig = grade_counter_patch(grades)
        try:
            if stream:
                res[kind] = [run_stream_student(kind, smods, s, params, days, stream=stream, **kw)
                             for s in range(seeds)]
            else:
                res[kind] = [run_student(kind, graph, s, params, days, **kw) for s in range(seeds)]
        finally:
            bc.grade_from_answer = orig
        res[kind][0]["grades_all_seeds"] = grades
    if stream:
        graph = {"source": f"stream {stream.upper()}: " + ", ".join(f"{m} {subj} (coef {c:g})"
                                                                    for m, _, c, subj in smods),
                 "skills": [s for _, g, _, _ in smods for s in g["skills"]],
                 "items": [i for _, g, _, _ in smods for i in g["items"]], "modules": [m for m, _, _, _ in smods]}
    return graph, res


class no_bac_cap:
    """with no_bac_cap(): the brain schedules without the bac cap (for the comparison run only)."""

    def __enter__(self):
        self.orig = bc.bac_cap_due
        bc.bac_cap_due = lambda cid, due, today, bac_day: due
        return self

    def __exit__(self, *a):
        bc.bac_cap_due = self.orig


# ---------------------------------------------------------------------------
# Pass rules (design section 6)
# ---------------------------------------------------------------------------


def evaluate(res):
    rules = {}
    for kind, runs in res.items():
        r = {}
        ans = sum(d["answers"] for x in runs for d in x["days"])
        right = sum(d["right"] for x in runs for d in x["days"])
        succ = right / ans if ans else 0
        per_seed = [sum(d["right"] for d in x["days"]) / max(1, sum(d["answers"] for d in x["days"])) for x in runs]
        r["success_80_90"] = {"pass": 0.80 <= succ <= 0.90, "value": succ, "seeds": per_seed}
        rises = [x["days"][-1]["level_index"] > x["days"][0]["level_index"]
                 and x["days"][-1]["true_mean"] > x["days"][0]["true_mean"] for x in runs]
        r["mastery_rises"] = {"pass": all(rises),
                              "value": (sum(x["days"][0]["level_index"] for x in runs) / len(runs),
                                        sum(x["days"][-1]["level_index"] for x in runs) / len(runs))}
        over = max((d["overrun_s"] for x in runs for d in x["days"] if d["overrun_s"] is not None), default=0)
        r["finish_line_5min"] = {"pass": over <= 300, "value": over}
        # backlog = reviewed cards due and not done at the end of a day. "Does not grow without end": the mean of
        # the LAST 7 days is at most max(10 cards, 2 x the mean of days 10-16). 10 cards = about 2-3 minutes.
        bl_ok, bl_vals = True, []
        n_days = len(runs[0]["days"])
        for x in runs:
            mid = sum(d["backlog"] for d in x["days"][9:16]) / 7.0
            end = sum(d["backlog"] for d in x["days"][n_days - 7:]) / 7.0
            bl_vals.append((mid, end))
            if end > max(10.0, 2.0 * mid):
                bl_ok = False
        r["backlog_bounded"] = {"pass": bl_ok, "value": bl_vals}
        if kind == "weak":
            bad_days = sum(1 for x in runs for d in x["days"] if d["triples"] > 1)
            low = [(x["seed"], d["day"], d["right"] / d["answers"]) for x in runs for d in x["days"]
                   if d["answers"] >= 5 and d["right"] / d["answers"] < 0.75]
            r["weak_triples_max1_day"] = {"pass": bad_days == 0, "value": bad_days}
            # "never under 75 %" is measured per 7 days (advisor 17 Dec: a 10-minute day has only ~13 answers).
            # The per-day count is kept as information only (no pass / fail).
            r["weak_days_below_75_info"] = {"info": True, "value": len(low),
                                            "worst": min([x[2] for x in low] or [1]),
                                            "days_total": sum(1 for x in runs for d in x["days"] if d["answers"] >= 5)}
            wk = []
            for x in runs:
                for w0 in range(0, len(x["days"]) - 6):
                    ds = x["days"][w0:w0 + 7]
                    a = sum(d["answers"] for d in ds)
                    if a:
                        wk.append(sum(d["right"] for d in ds) / a)
            r["weak_never_below_75_week"] = {"pass": min(wk) >= 0.75, "value": min(wk),
                                             "windows_below": sum(1 for x in wk if x < 0.75), "windows": len(wk)}
        if kind == "lazy":
            pm = [d["plan_min"] for x in runs for d in x["days"] if d["plan_min"] is not None]
            later = [d["plan_min"] for x in runs for d in x["days"][7:] if d["plan_min"] is not None]
            rs = max(d["review_share"] for x in runs for d in x["days"] if d["review_share"] is not None)
            r["lazy_shorter_not_punished"] = {
                "pass": bool(later) and max(later) < KINDS["lazy"]["minutes"] and max(pm) <= KINDS["lazy"]["minutes"]
                and rs <= 0.40 + 1e-9,
                "value": {"plan_min_first": pm[:3], "plan_min_after_wk1": sorted(set(later)), "max_review_share": rs}}
        rules[kind] = r
    return rules


def daily_table(runs):
    """Per-day means over seeds."""
    rows = []
    for i in range(len(runs[0]["days"])):
        ds = [x["days"][i] for x in runs]
        st = [d for d in ds if d["studied"]]
        a = sum(d["answers"] for d in st)
        rows.append({
            "day": i + 1, "studied": len(st),
            "success": (sum(d["right"] for d in st) / a) if a else None,
            "minutes": (sum(d["minutes"] for d in st) / len(st)) if st else None,
            "plan_min": (sum(d["plan_min"] for d in st) / len(st)) if st else None,
            "answers": (a / len(st)) if st else None,
            "backlog": sum(d["backlog"] for d in ds) / len(ds),
            "cards": sum(d["cards_known"] for d in ds) / len(ds),
            "level_index": sum(d["level_index"] for d in ds) / len(ds),
            "solid": sum(d["solid"] for d in ds) / len(ds),
            "gt_plus": sum(d["getting_there_plus"] for d in ds) / len(ds),
            "true_mean": sum(d["true_mean"] for d in ds) / len(ds),
            "triples": sum(d["triples"] for d in st),
            "ladder": sum(d["ladder"] for d in st), "rests": sum(d["rests"] for d in st),
            "notes": sum(1 for d in st if d["notes"]),
        })
    return rows


def summary(res):
    out = {}
    for kind, runs in res.items():
        n_days = sum(1 for x in runs for d in x["days"] if d["studied"])
        out[kind] = {
            "study_days_per_seed": n_days / len(runs),
            "notes_per_study_day": sum(1 for x in runs for d in x["days"] if d["notes"]) / max(1, n_days),
            "note_kinds": sorted({d["notes"] for x in runs for d in x["days"] if d["notes"]}),
            "ladder_starts": sum(d["ladder"] for x in runs for d in x["days"]) / len(runs),
            "rests": sum(d["rests"] for x in runs for d in x["days"]) / len(runs),
            "safe_items": sum(d["safe"] for x in runs for d in x["days"]) / len(runs),
            "extras": sum(d.get("extras", 0) for x in runs for d in x["days"]) / len(runs),
            "max_extras_day": max(d.get("extras", 0) for x in runs for d in x["days"]),
            "explain_mc_share": (lambda m, g: m / (m + g) if m + g else None)(
                sum(d["explain_mc"] for x in runs for d in x["days"]),
                sum(d["explain_generic"] for x in runs for d in x["days"])),
            "grades": runs[0].get("grades_all_seeds"),
            "level_true_p_medium": {lv: sum(x["level_true_p_medium"].get(lv, 0) for x in runs
                                            if lv in x["level_true_p_medium"]) /
                                    max(1, sum(1 for x in runs if lv in x["level_true_p_medium"]))
                                    for lv in bc.LEVELS},
            "max_interval_days": max(x["max_interval"] for x in runs),
            "placement_theta": [x.get("placement_theta") for x in runs],
            "est_err_day30": sum(x["days"][-1]["est_err"] or 0 for x in runs) / len(runs),
            "calm_share": sum(1 for x in runs for d in x["days"] if d.get("done_line") == "done_calm") / max(1, n_days),
        }
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, default=5)
    ap.add_argument("--days", type=int, default=DAYS)
    ap.add_argument("--set", action="append", default=[], help="param=value (python literal)")
    ap.add_argument("--no-write", action="store_true")
    ap.add_argument("--out", default=os.path.join(HERE, "results.json"))
    ap.add_argument("--module", type=int, default=3013)
    ap.add_argument("--stream", default=None, help="m or se: a full day across the stream's subjects")
    ap.add_argument("--extra-modules", default="", help="full day: stream modules without official coef, e.g. 3006")
    ap.add_argument("--set-k-min", type=float, default=None, help="try another Elo K floor (brain_core.K_MIN)")
    ap.add_argument("--guess-tf", action="store_true", help="true/false right by chance half the time")
    ap.add_argument("--no-placement", action="store_true", help="no student takes the placement (philosophy)")
    a = ap.parse_args()
    if a.set_k_min is not None:
        bc.K_MIN = a.set_k_min
    if a.no_placement:
        for v in KINDS.values():
            v["placement"] = False
    params = dict(bp.PARAMS)
    for kv in a.set:
        k, v = kv.split("=", 1)
        params[k] = json.loads(v) if k != "shares" else eval(v)  # noqa: S307 (local tuning only)
    t0 = time.time()
    kw = {"guess_tf": True} if a.guess_tf and not a.stream else {}
    extra = tuple(int(x) for x in a.extra_modules.split(",") if x.strip())
    graph, res = run_all(params, a.seeds, a.days, graph=None if a.stream else load_graph(module=a.module),
                         stream=a.stream, extra_modules=extra, **kw)
    rules = evaluate(res)
    secs = time.time() - t0
    print(f"graph: {graph['source']}  ({len(graph['skills'])} skills, {len(graph['items'])} items)  {secs:.1f}s")
    for kind, r in rules.items():
        print(kind.ljust(8), "  ".join(f"{k}={'PASS' if v['pass'] else 'FAIL'}" for k, v in r.items() if "pass" in v))
        print(" " * 8, f"success={r['success_80_90']['value']:.3f} seeds={[round(x, 3) for x in r['success_80_90']['seeds']]}"
              f" mastery={tuple(round(x, 3) for x in r['mastery_rises']['value'])}"
              f" overrun={r['finish_line_5min']['value']:.0f}s backlog={[(round(m), round(e)) for m, e in r['backlog_bounded']['value']]}")
        if kind == "weak":
            print(" " * 8, "triples>1 days:", r["weak_triples_max1_day"]["value"], " days<75% (info):",
                  r["weak_days_below_75_info"]["value"], "/", r["weak_days_below_75_info"]["days_total"],
                  " worst 7 days", round(r["weak_never_below_75_week"]["value"], 3))
        if kind == "lazy":
            print(" " * 8, r["lazy_shorter_not_punished"]["value"])
    if not a.no_write:
        doc = {"params": {k: (list(v) if isinstance(v, tuple) else v) for k, v in params.items()},
               "graph": graph["source"], "seeds": a.seeds, "days": a.days, "seconds": round(secs, 1),
               "rules": rules, "summary": summary(res),
               "daily": {k: daily_table(v) for k, v in res.items()}}
        with open(a.out, "w", encoding="utf-8", newline="\n") as f:
            json.dump(doc, f, indent=1, default=str)
        print("wrote", a.out)


if __name__ == "__main__":
    main()
