"""Writes tools/brain/vectors/{picker,planner,placement,daily5,day}.json from brain_plan.py (the stage 2 reference).

Run: python tools/brain/make_plan_vectors.py
Re-run only when the stage 2 spec changes on purpose; then the Dart side must pass the new files too.
Every vector carries its fixture (skills, items, states, cards) so the Dart test needs nothing else.
"""

import copy
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import brain_core as bc  # noqa: E402
import brain_plan as bp  # noqa: E402

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vectors")
TODAY = 1100  # brain day (2027-01-05)
BAC_DAY = 1259


def dump(name, obj):
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, name), "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, indent=1, ensure_ascii=False)
        f.write("\n")


def r6(x):
    return None if x is None else round(x, 9)


# ---------------------------------------------------------------- the shared fixture
def fixture():
    skills = [
        {"id": "A", "chapter": "chapter_01", "order": 1, "prereqs": [], "bac_priority": None},
        {"id": "B", "chapter": "chapter_01", "order": 2, "prereqs": ["A"], "bac_priority": None},
        {"id": "C", "chapter": "chapter_01", "order": 3, "prereqs": ["A", "PRE-X"], "bac_priority": "low"},
        {"id": "D", "chapter": "chapter_02", "order": 1, "prereqs": ["B", "C"], "bac_priority": None},
        {"id": "E", "chapter": "chapter_02", "order": 2, "prereqs": [], "bac_priority": "high"},
        {"id": "F", "chapter": "chapter_02", "order": 3, "prereqs": ["E"], "bac_priority": None},
    ]
    items = []
    for s in "ABCDEF":
        for i, d in enumerate((1, 1, 2, 2, 3, 3)):
            items.append({"id": f"{s}/q{i}", "kind": "q", "skill": s, "difficulty": d,
                          "expected_time_s": (15, 25, 40)[d - 1], "mc": {"0": f"MC-{s}-1"} if i % 2 == 0 else {}})
        for i in range(3):
            items.append({"id": f"{s}/c{i}", "kind": "card", "skill": s, "difficulty": 1 + i % 2,
                          "expected_time_s": 12})
    states = {"A": [1.2, 9.0, TODAY - 3], "B": [0.45, 5.0, TODAY - 2], "C": [-0.4, 3.0, TODAY - 1],
              "E": [0.1, 1.0, TODAY - 10]}
    cards = {
        "A/c0": {"id": "A/c0", "s": 6.0, "d": 5.0, "due": TODAY - 1, "last": TODAY - 7, "reps": 3, "lapses": 0},
        "A/c1": {"id": "A/c1", "s": 2.0, "d": 6.0, "due": TODAY, "last": TODAY - 2, "reps": 2, "lapses": 1},
        "A/c2": {"id": "A/c2", "s": 20.0, "d": 4.0, "due": TODAY + 10, "last": TODAY - 10, "reps": 4, "lapses": 0},
        "B/c0": {"id": "B/c0", "s": 1.0, "d": 5.0, "due": TODAY - 3, "last": TODAY - 4, "reps": 1, "lapses": 0},
        "C/c0": {"id": "C/c0", "s": 3.0, "d": 7.0, "due": TODAY + 2, "last": TODAY - 1, "reps": 2, "lapses": 1},
    }
    bac = {"A": {"count": 50, "points": 30.0}, "B": {"count": 10, "points": 6.0}, "C": {"count": 80, "points": 40.0},
           "D": {"count": 5, "points": 2.5}, "E": {"count": 0, "points": 0.0}}
    return {"today": TODAY, "bac_day": BAC_DAY, "skills": skills, "items": items, "states": states, "cards": cards,
            "bac_frequency": bac}


def make_ctx(fx, params=None, speed=1.0, today=None, extra_cards=None):
    """today: another day than the fixture's (bac mode cases); extra_cards: more reviewed cards {id: card}."""
    states = {k: tuple(v) for k, v in copy.deepcopy(fx["states"]).items()}
    cards = copy.deepcopy(fx["cards"])
    cards.update(copy.deepcopy(extra_cards or {}))
    return bp.Ctx(skills=fx["skills"], items=fx["items"], states=states, cards=cards,
                  today=fx["today"] if today is None else today, bac_frequency=fx["bac_frequency"],
                  bac_day=fx["bac_day"], speed=speed, params=params or bp.PARAMS)


def extra_due(prefix=""):
    """8 more cards due yesterday (D, E, F cards): with the fixture's 3 due = 11 due (> 10: review share 0.50)."""
    ids = ["D/c0", "D/c1", "D/c2", "E/c0", "E/c1", "E/c2", "F/c0", "F/c1"]
    return {prefix + i: {"id": prefix + i, "s": 4.0, "d": 5.0, "due": TODAY - 1, "last": TODAY - 5, "reps": 2,
                         "lapses": 0} for i in ids}


def states_out(ctx):
    return {k: [r6(v[0]), v[1], v[2]] for k, v in sorted(ctx.states.items())}


def cards_out(ctx):
    return {k: {"s": r6(c["s"]), "d": r6(c["d"]), "due": c["due"], "last": c["last"], "reps": c["reps"],
                "lapses": c["lapses"]} for k, c in sorted(ctx.cards.items())}


def pick_out(pk):
    return {"item": pk["item"], "kind": pk["kind"], "skill": pk["skill"], "group": pk["group"],
            "reason": pk["reason"], "p": r6(pk["p"]), "bac_weight": r6(pk["bac_weight"]), "hint": pk["hint"],
            "est_s": r6(pk.get("est_s"))}


def run_script(ctx, blocks, finish_s, answers, max_steps=60):
    """answers: list of booleans used in order for questions and cards (then True forever)."""
    ses = bp.Session(ctx, blocks, finish_s)
    steps, k = [], 0
    while len(steps) < max_steps:
        pk = ses.next()
        if pk is None:
            break
        res = {}
        if pk["kind"] in ("question", "card"):
            ok = answers[k] if k < len(answers) else True
            k += 1
            it = ctx.items[pk["item"]]
            res = {"correct": ok, "time_ms": int(it["expected_time_s"] * 1000), "chosen": None if ok else "0"}
            fb = ses.record(pk, correct=ok, time_ms=res["time_ms"], hint_used=pk["hint"], chosen=res["chosen"])
        else:
            fb = ses.record(pk, time_ms=0)
        steps.append({"pick": pick_out(pk), "result": res, "explain": fb.get("explain"),
                      "pulled": fb.get("pulled"), "elapsed": r6(ses.elapsed)})
    return {"steps": steps, "ended": ses.ended, "resting": sorted(ctx.resting), "states": states_out(ctx),
            "cards": cards_out(ctx), "speed": r6(ctx.speed)}


# ---------------------------------------------------------------- picker.json
def picker_vectors():
    fx = fixture()
    ctx = make_ctx(fx)
    basics = {
        "hash31": [{"in": s, "out": bp.hash31(s)} for s in ("", "a", "A/q0|1100", "فهمت", "chapter_02/q_017|1081")],
        "rng": [{"seed": s, "ints": (lambda r: [r.next_int() for _ in range(5)])(bp.Rng(s))}
                for s in (1, 42, bp.hash31("seed"), 2147483646)],
        "prior": r6(ctx.prior),
        "bac_weight": {s: r6(ctx.bac_w(s)) for s in "ABCDEF"},
        "bac_weight_no_date": {s: r6(bp.bac_weight(s, fx["bac_frequency"], None, None, 40.0)) for s in "AC"},
        "ready": ctx.ready_skills(), "weak": ctx.weak_skills(), "due": ctx.due_cards(),
        "learn_skill": ctx.learn_skill(),
        "question_p": {it["id"]: r6(ctx.qp(it)) for it in fx["items"] if it["kind"] == "q" and it["id"].endswith(("q0", "q2", "q4"))},
        "card_p": {c: r6(bp.card_p(ctx.cards[c], ctx.today, ctx.fsrs)) for c in sorted(ctx.cards)},
        "speed_update": [{"speed": s, "time_ms": t, "expected": e, "out": r6(bp.speed_update(s, t, e))}
                         for s, t, e in ((1.0, 15000, 15), (1.0, 60000, 15), (1.4, 2000, 25), (0.8, 30000, None))],
        "explanation_for": [{"item": i, "chosen": ch, "out": bp.explanation_for(ctx.items[i], ch)}
                            for i, ch in (("A/q0", "0"), ("A/q0", "2"), ("A/q1", "0"), ("A/q0", None))],
    }
    sessions = []
    scripts = {
        "mixed_all_right": ([{"kind": "mixed", "budget_s": 600}], 600, []),
        "mixed_struggle": ([{"kind": "mixed", "budget_s": 900}], 900,
                           [True, False, False, False, False, False, True, False, False, True, False, False, False]),
        "short_finish_line": ([{"kind": "mixed", "budget_s": 120}], 120, [True, True, False, True]),
    }
    for name, (blocks, fs, ans) in scripts.items():
        c = make_ctx(fx)
        sessions.append({"name": name, "blocks": blocks, "finish_s": fs, "answers": ans,
                         "out": run_script(c, blocks, fs, ans)})
    # a whole plan session (daily5 + review + learn + practice)
    c = make_ctx(fx)
    d5 = bp.daily5_select([c.items[i] for i in ("A/q2", "B/q2", "C/q0", "D/q0", "E/q4", "F/q0", "B/q4", "C/q2")],
                          c.states, c.today, weak=c.weak_skills(), prior=c.prior, fill=c.daily5_fill())
    plan = bp.build_plan(c, chosen_minutes=10, daily5=d5)
    sessions.append({"name": "plan_10min", "blocks": plan["blocks"], "finish_s": plan["finish_s"],
                     "answers": [True, False, True, True, False, False, True],
                     "out": run_script(c, plan["blocks"], plan["finish_s"], [True, False, True, True, False, False,
                                                                              True])})
    # Again comes back in the NEXT session, never the same one (spec 9.10, advisor 17 Dec)
    c = make_ctx(fx)
    rb = [{"kind": "review", "budget_s": 300}]
    first = run_script(c, rb, 300, [False, True, True, True])
    second = run_script(c, rb, 300, [True, True, True, True])
    # backlog review order (advisor 17 Dec, evening): most forgotten x bac weight first
    c = make_ctx(fx, extra_cards=extra_due())
    fb = [{"kind": "review", "budget_s": 400, "order": "forgotten"}]
    sessions.append({"name": "review_forgotten", "blocks": fb, "finish_s": 400, "answers": [True, False, True],
                     "extra_cards": extra_due(), "out": run_script(c, fb, 400, [True, False, True])})
    again = {"blocks": rb, "finish_s": 300, "answers_first": [False, True, True, True],
             "answers_second": [True, True, True, True], "first": first, "second": second}
    dump("picker.json", {"spec": "BRAIN_V1_SPEC.md sections 8-9", "params": {k: (list(map(list, v)) if k == "shares" else v)
                                                                            for k, v in bp.PARAMS.items()},
                         "fixture": fx, "basics": basics, "sessions": sessions, "again_next_session": again})


# ---------------------------------------------------------------- planner.json
def planner_vectors():
    fx = fixture()
    cases = []
    variants = [
        ("default_15", {"chosen_minutes": 15}, {}),
        ("ten_minutes_slow", {"chosen_minutes": 10}, {"speed": 1.6}),
        ("thirty_with_daily5", {"chosen_minutes": 30, "daily5": ["A/q2", "B/q2", "C/q0", "E/q2", "F/q0"]}, {}),
        ("daily5_done", {"chosen_minutes": 20, "daily5": ["A/q2", "B/q2"], "daily5_done": True}, {}),
        ("short_plan_after_quits", {"chosen_minutes": 15, "history": [
            {"day": TODAY - 6, "done_s": 290, "quit": True}, {"day": TODAY - 3, "done_s": 330, "quit": True},
            {"day": TODAY - 1, "done_s": 900, "quit": False}]}, {}),
        ("not_short_plan_ran_out", {"chosen_minutes": 20, "history": [
            {"day": TODAY - 2, "done_s": 200, "quit": False}, {"day": TODAY - 1, "done_s": 250, "quit": False}]}, {}),
        ("bac_hidden", {"chosen_minutes": 15, "hide_bac": True}, {}),
        ("odd_minutes_and_promise", {"chosen_minutes": 12, "promise": "C"}, {}),
        ("longer_after_quits", {"chosen_minutes": 15, "longer": True, "history": [
            {"day": TODAY - 6, "done_s": 290, "quit": True}, {"day": TODAY - 3, "done_s": 330, "quit": True}]}, {}),
        # backlog first (advisor 17 Dec): the due reviews do not fit in 0.40 x B -> the learn block has no new cards
        ("backlog_no_new_cards", {"chosen_minutes": 15, "history": [{"done_s": 290, "quit": True}] * 3},
         {"speed": 4.0}),
        # advisor 17 Dec (evening): safety valve (0 new cards on the last 3 study days -> 1), review share 0.50
        # with more than 10 due, bac mode (last 2 weeks: no learn block, optional past-paper practice)
        ("backlog_valve_one_card", {"chosen_minutes": 15, "history": [{"done_s": 290, "quit": True, "new": 0}] * 3},
         {"speed": 4.0}),
        ("backlog_valve_closed", {"chosen_minutes": 15, "history": [{"done_s": 290, "quit": True, "new": 0},
                                                                    {"done_s": 290, "quit": True, "new": 2},
                                                                    {"done_s": 290, "quit": True, "new": 0}]},
         {"speed": 4.0}),
        ("many_due_half_budget", {"chosen_minutes": 20}, {"extra_cards": True, "speed": 4.0}),
        ("bac_mode", {"chosen_minutes": 20}, {"today": BAC_DAY - 10}),
        ("bac_mode_first_day", {"chosen_minutes": 15}, {"today": BAC_DAY - 14}),
        ("before_bac_mode", {"chosen_minutes": 15}, {"today": BAC_DAY - 15}),
    ]
    for name, kw, cx in variants:
        ex = extra_due() if cx.get("extra_cards") else None
        c = make_ctx(fx, speed=cx.get("speed", 1.0), today=cx.get("today"), extra_cards=ex)
        plan = bp.build_plan(c, **kw)
        inp = {**kw, "speed": cx.get("speed", 1.0)}
        if "today" in cx:
            inp["today"] = cx["today"]
        if ex:
            inp["extra_cards"] = ex
        cases.append({"name": name, "in": inp, "out": plan})
    pm = []
    for chosen, hist in ((15, []), (15, [{"done_s": 300, "quit": True}] * 3),
                         (20, [{"done_s": 300, "quit": True}, {"done_s": 700, "quit": True}]),
                         (10, [{"done_s": 590, "quit": True}] * 3),
                         (30, [{"done_s": 1000, "quit": True}, {"done_s": 300, "short": True}, {"done_s": 600, "short": True}]),
                         (15, [{"done_s": 300, "quit": True}, {"done_s": 600, "short": True}, {"done_s": 900}])):
        m, s = bp.plan_minutes(chosen, hist)
        pm.append({"chosen": chosen, "history": hist, "minutes": m, "short": s})
    bl = [{"today": t, "bac_day": b, "estimate": e, "hide": h, "out": bp.bac_line(t, b, e, h)}
          for t, b, e, h in ((TODAY, BAC_DAY, True, False), (TODAY, BAC_DAY, False, False), (TODAY, BAC_DAY, True, True),
                             (BAC_DAY - 3, BAC_DAY, True, False), (BAC_DAY + 1, BAC_DAY, True, False),
                             (TODAY, None, True, False), (BAC_DAY - 14, BAC_DAY, True, False),
                             (BAC_DAY - 15, BAC_DAY, True, False), (BAC_DAY - 10, BAC_DAY, True, True))]
    rs = [{"due": n, "out": bp.review_share(n)} for n in (0, 10, 11, 40)]
    vo = [{"history": h, "out": bp.valve_open(h)}
          for h in ([], [{"new": 0}] * 2, [{"new": 0}] * 3, [{"new": 1}, {"new": 0}, {"new": 0}, {"new": 0}],
                    [{"new": 0}, {"new": 0}, {}], [{"new": 0}, {"new": 3}, {"new": 0}])]
    bm = [{"today": t, "bac_day": b, "out": bp.in_bac_mode(t, b)}
          for t, b in ((BAC_DAY - 15, BAC_DAY), (BAC_DAY - 14, BAC_DAY), (BAC_DAY, BAC_DAY), (BAC_DAY + 1, BAC_DAY),
                       (TODAY, None))]
    ex = [{"extras_today": n, "allowed": bp.extra_allowed(n)} for n in (0, 1, 2, 3)]
    lo = [{"today": t, "short": sh, "last_offer_day": l, "out": bp.longer_offer(t, sh, l)}
          for t, sh, l in ((TODAY, True, None), (TODAY, False, None), (TODAY, True, TODAY - 6), (TODAY, True, TODAY - 7),
                           (TODAY, True, TODAY))]
    dl = [{"answers": a, "struggling": st, "rested": r, "out": bp.done_line(a, st, r)}
          for a, st, r in (([True] * 4 + [False] * 4, False, False), ([True] * 3 + [False] * 1, False, False),
                           ([True] * 15 + [False] * 5, False, False), ([True] * 14 + [False] * 6, False, False),
                           ([True] * 10, True, False), ([True] * 10, False, True), ([], False, False))]
    dump("planner.json", {"spec": "BRAIN_V1_SPEC.md section 10", "fixture": fx, "plans": cases, "plan_minutes": pm,
                          "bac_line": bl, "extra_allowed": ex, "extra_blocks": bp.extra_blocks()[0],
                          "longer_offer": lo, "done_line": dl, "done_texts_en": bp.DONE_TEXTS_EN,
                          "review_share": rs, "valve_open": vo, "bac_mode": bm})


# ---------------------------------------------------------------- day.json (spec 10.7: a day across subjects)
BAC_SUBJECTS_OFFICIAL = {  # app_config.bac_subjects as set by backend/sql/61_MOT2_BAC_WEEK.sql and 91_BAC_M_OPEN.sql
    "se": [{"key": "svt", "modules": [3001], "coef": 6}, {"key": "math", "modules": [3004], "coef": 5},
           {"key": "phys", "modules": [3002, 3003], "coef": 5}],
    "m": [{"key": "svt", "modules": [3011], "coef": 2}, {"key": "math", "modules": [3014], "coef": 7},
          {"key": "phys", "modules": [3012, 3013], "coef": 6}],
}


def renamed_fixture(prefix, theta_shift):
    """The shared fixture with every id prefixed (a second module) and its ratings shifted."""
    fx = copy.deepcopy(fixture())
    ren = lambda x: f"{prefix}{x}"  # noqa: E731
    for sk in fx["skills"]:
        sk["id"] = ren(sk["id"])
        sk["prereqs"] = [ren(p) for p in sk["prereqs"]]
    for it in fx["items"]:
        it["id"], it["skill"] = ren(it["id"]), ren(it["skill"])
    fx["states"] = {ren(k): [v[0] + theta_shift, v[1], v[2]] for k, v in fx["states"].items()}
    fx["cards"] = {ren(k): dict(v, id=ren(k)) for k, v in fx["cards"].items()}
    fx["bac_frequency"] = {ren(k): v for k, v in fx["bac_frequency"].items()}
    return fx


def day_vectors():
    fxs = {"m1": fixture(), "m2": renamed_fixture("Y", -0.6), "m3": renamed_fixture("Z", 0.0)}
    fxs["m3"]["states"], fxs["m3"]["cards"] = {}, {}   # a module never started
    coefs = [("m1", 7.0), ("m2", 3.0), ("m3", 3.0)]

    def mods(speed=1.0, today=None, extra=False):
        return [(m, make_ctx(fxs[m], speed=speed, today=today,
                             extra_cards=extra_due({"m1": "", "m2": "Y"}.get(m, "")) if extra and m != "m3" else None), c)
                for m, c in coefs]
    needs = {m: r6(bp.module_need(ctx, c)) for m, ctx, c in mods()}
    focus = []
    for f_s in ({}, {"m1": 1800}, {"m1": 1800, "m2": 600}, {"m1": 600, "m2": 600, "m3": 600}):
        for B in (600, 1800):
            focus.append({"focus_s": f_s, "finish_s": B, "out": bp.choose_focus(mods(), f_s, B)})
    focus.append({"focus_s": {}, "finish_s": 900, "exclude": ["m1"], "out": bp.choose_focus(mods(), {}, 900, ["m1"])})
    days = []
    for name, kw in (("fifteen", {"chosen_minutes": 15}),
                     ("thirty_daily5", {"chosen_minutes": 30, "daily5": [["m2", "YA/q0"], ["m1", "A/q2"],
                                                                          ["m3", "ZE/q0"], ["m1", "B/q2"]]}),
                     ("after_m1_week", {"chosen_minutes": 20, "focus_s": {"m1": 3000, "m2": 200}}),
                     ("short_plan", {"chosen_minutes": 15, "history": [{"done_s": 290, "quit": True}] * 3}),
                     ("backlog_no_new_cards", {"chosen_minutes": 15, "speed": 6.0,
                                               "history": [{"done_s": 290, "quit": True}] * 3}),
                     # advisor 17 Dec (evening)
                     ("thirty_two_focus", {"chosen_minutes": 30, "focus_s": {"m1": 1800, "m2": 300}}),
                     ("backlog_valve_one_card", {"chosen_minutes": 30, "speed": 6.0,
                                                 "history": [{"done_s": 290, "quit": True, "new": 0}] * 3}),
                     ("many_due", {"chosen_minutes": 20, "speed": 4.0, "extra_cards": True}),
                     ("bac_mode", {"chosen_minutes": 30, "today": BAC_DAY - 7})):
        kw2 = dict(kw)
        speed = kw2.pop("speed", 1.0)   # the student's speed (8.3), not a build_day_plan argument
        today = kw2.pop("today", None)  # another day for every module (bac mode)
        extra = kw2.pop("extra_cards", False)  # extra_due() added to m1 (ids as is) and m2 ("Y" ids)
        if "daily5" in kw2:
            kw2["daily5"] = [tuple(x) for x in kw2["daily5"]]
        out = bp.build_day_plan(mods(speed, today, extra), **kw2)
        days.append({"name": name, "in": kw, "out": out, "focus_credit": bp.focus_credit(out)})
    dump("day.json", {"spec": "BRAIN_V1_SPEC.md section 10.7 (advisor 17 Dec)", "fixtures": fxs, "coefs": coefs,
                      "bac_subjects": BAC_SUBJECTS_OFFICIAL,
                      "stream_modules": {k: bp.stream_modules(BAC_SUBJECTS_OFFICIAL, k) for k in ("se", "m", "tm")},
                      "subject_coefs": {k: bp.subject_coefs(BAC_SUBJECTS_OFFICIAL, k) for k in ("se", "m")},
                      "placement_official": {k: bp.placement_allocate(bp.subject_coefs(BAC_SUBJECTS_OFFICIAL, k))
                                             for k in ("se", "m")},
                      "needs": needs, "focus": focus, "days": days,
                      "day_modules": [{"stream": st, "ids": ids, "out": bp.day_modules(BAC_SUBJECTS_OFFICIAL, st, ids)}
                                      for st, ids in (("m", [3011, 3014, 3012, 3013, 3006, 3007]),
                                                      ("se", [3001, 3004, 3002, 3003]), ("tm", [3020, 3021]),
                                                      ("m", []))]})


# ---------------------------------------------------------------- placement.json
def placement_vectors():
    alloc = []
    for coefs in ([("svt", 6), ("phy", 5), ("math", 5), ("ar", 3), ("fr", 2), ("en", 2), ("philo", 2)],
                  [("math", 7), ("phy", 6), ("ar", 3), ("fr", 2)],
                  [("philo", 6), ("ar", 5), ("hg", 4), ("fr", 3), ("en", 3), ("math", 2)],
                  [("a", 2), ("b", 2), ("c", 1)],
                  [("x", 3)]):
        alloc.append({"coefs": coefs, "out": bp.placement_allocate(coefs)})
    bank = {}
    for subj in ("math", "phy", "svt"):
        bank[subj] = [{"id": f"{subj}-{cl}-{d}", "cluster": f"{subj}-{cl}", "skill": f"{subj.upper()}-{cl}",
                       "difficulty": d} for cl in range(4) for d in (1, 2, 3)]
    seqs = []
    for name, ans in (("all_right", [True] * 10), ("all_wrong", [False] * 10),
                      ("mixed", [True, False, True, True, False, True, False, False, True, True])):
        pl = bp.Placement([("svt", 6), ("phy", 5), ("math", 5), ("ar", 3), ("fr", 2)], bank)
        asked = []
        for a in ans:
            q = pl.next()
            if q is None:
                break
            asked.append({"id": q["id"], "subject": q["subject"], "difficulty": q["difficulty"], "correct": a})
            pl.record(q, a)
        seqs.append({"name": name, "answers": ans, "asked": asked, "done": pl.done(), "result": pl.result()})
    pl = bp.Placement([("svt", 6), ("phy", 5), ("math", 5)], bank)
    q = pl.next()
    pl.record(q, True)
    pl.skip()
    seqs.append({"name": "skip_after_one", "answers": [True], "asked": [{"id": q["id"]}], "done": pl.done(),
                 "result": pl.result(), "next_after_skip": pl.next()})
    ap = []
    st0 = {"A": (0.5, 6.0, 1000), "B": (0.2, 1.0, 1000), "C": (-0.3, 3.0, 1000)}
    for theta, recheck in ((0.8, False), (-1.2, False), (0.8, True)):
        st = dict(st0)
        bp.apply_placement(st, ["A", "B", "C", "D"], theta, TODAY, recheck=recheck)
        ap.append({"theta": theta, "recheck": recheck, "in": {k: list(v) for k, v in st0.items()},
                   "out": {k: [r6(v[0]), v[1], v[2]] for k, v in sorted(st.items())}})
    tri = [{"last": l, "today": t, "allowed": bp.recheck_allowed(l, t)}
           for l, t in (((2026, 10), (2026, 12)), ((2026, 10), (2027, 1)), ((2027, 2), (2027, 3)),
                        ((2027, 3), (2027, 4)), (None, (2027, 1)), ((2027, 5), (2027, 9)))]
    dump("placement.json", {"spec": "BRAIN_V1_SPEC.md section 11", "k": bp.PLACEMENT_K, "n": bp.PLACEMENT_N,
                            "allocate": alloc, "bank": bank, "sequences": seqs, "apply": ap, "recheck": tri})


# ---------------------------------------------------------------- daily5.json (+ games, recap, notes)
def daily5_vectors():
    fx = fixture()
    c = make_ctx(fx)
    cand_ids = ["A/q0", "A/q2", "A/q4", "B/q0", "B/q2", "B/q4", "C/q0", "C/q2", "C/q4", "D/q0", "D/q2", "E/q2",
                "E/q4", "F/q0", "F/q4"]
    cands = [c.items[i] for i in cand_ids] + []
    v1 = [{"id": "v1-1", "difficulty": 1}, {"id": "v1-2", "difficulty": 3}, {"id": "v1-3"}]
    cases = []
    fill = c.daily5_fill()
    for name, cs, kw in (("fifteen", cands, {}),
                         ("fifteen_with_fill", cands, {"fill": fill}),
                         ("strict_min_p", cands, {"fill": fill, "min_p": 0.7}),
                         ("v1_items_no_skill", cands[:3] + v1, {}),
                         ("few_candidates", cands[:4], {"fill": fill})):
        out = bp.daily5_select(cs, c.states, c.today, weak=c.weak_skills(),
                               bac_w={s: c.bac_w(s) for s in "ABCDEF"}, prior=c.prior, **kw)
        cases.append({"name": name, "candidates": [x["id"] for x in cs], "extra_items": v1 if "v1" in name else [],
                      "kw": {k: v for k, v in kw.items()}, "out": out})
    games = [{"pool": [x["id"] for x in cands], "out": bp.order_game_pool(cands, c.states, prior=c.prior)}]
    st_after = {"A": (1.3, 10.0, TODAY), "B": (0.2, 5.5, TODAY), "C": (-0.5, 3.5, TODAY), "D": (0.0, 0.5, TODAY)}
    recaps = []
    for ans in ([{"skill": "B", "correct": False}, {"skill": "C", "correct": False}, {"skill": "C", "correct": False},
                 {"skill": "A", "correct": True}],
                [{"skill": "A", "correct": False}, {"skill": "D", "correct": False}, {"correct": True}],
                [{"skill": "B", "correct": True}, {"correct": True}]):
        recaps.append({"answers": ans, "out": bp.recap_line(ans, st_after, ["A", "B", "C", "D"])})
    notes = []
    for name, kw in (
            ("solid_first", {"notes_log": [], "solid_today": ["B"], "mc_history": {}, "stream": "SE"}),
            ("one_per_day", {"notes_log": [(TODAY, "plan_for_stream", "SE")], "solid_today": ["B"], "stream": "SE"}),
            ("struggling", {"notes_log": [], "solid_today": ["B"], "struggling": True, "stream": "SE"}),
            ("mistake_gone", {"notes_log": [(TODAY - 2, "plan_for_stream", "SE")],
                              "mc_history": {"MC-A-1": {"seen": [TODAY - 12, TODAY - 9], "right_since": 4},
                                             "MC-B-1": {"seen": [TODAY - 3], "right_since": 5}}, "stream": "SE"}),
            ("stream_weekly", {"notes_log": [(TODAY - 8, "plan_for_stream", "SE")], "stream": "SE"}),
            ("nothing", {"notes_log": [(TODAY - 1, "plan_for_stream", "SE"), (TODAY - 30, "skill_solid", "B")],
                         "solid_today": ["B"], "stream": "SE"})):
        notes.append({"name": name, "in": kw, "out": bp.pick_note(TODAY, **kw)})
    dump("daily5.json", {"spec": "BRAIN_V1_SPEC.md sections 12-15", "fixture": fx, "fill": fill, "cases": cases,
                         "games": games, "recap_states": {k: list(v) for k, v in st_after.items()}, "recaps": recaps,
                         "notes": notes, "note_texts_en": bp.NOTE_TEXTS_EN})


if __name__ == "__main__":
    picker_vectors()
    planner_vectors()
    placement_vectors()
    daily5_vectors()
    day_vectors()
    print("wrote picker.json, planner.json, placement.json, daily5.json, day.json")
