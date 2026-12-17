"""Writes tools/brain/vectors/*.json from brain_core.py (the reference). Run: python tools/brain/make_vectors.py

Re-run only when the spec changes on purpose; then the Dart tests must pass the new files too.
"""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import brain_core as bc  # noqa: E402

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vectors")


def dump(name, obj):
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, name), "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, indent=1, ensure_ascii=False)
        f.write("\n")


# ---------------------------------------------------------------- elo.json
def elo_vectors():
    single = []
    for theta in (0.0, -1.3, 0.8, 3.9, -3.95):
        for n in (0, 1, 7.5, 40, 200):
            for diff in (1, 2, 3, None):
                for correct, hint in ((True, False), (True, True), (False, False)):
                    for source in ("plan", "night_battle"):
                        b = bc.b_from_difficulty(diff)
                        score = bc.answer_score(correct, hint)
                        w = bc.source_weight(source)
                        t2, n2 = bc.elo_update(theta, n, b, score, w)
                        single.append({
                            "in": {"theta": theta, "n": n, "difficulty": diff, "correct": correct,
                                   "hint": hint, "source": source},
                            "out": {"b": b, "p": bc.p_success(theta, b), "k": bc.k_factor(n), "score": score,
                                    "weight": w, "theta": t2, "n": n2},
                        })
    # sequences: one skill answered many times
    seqs = []
    patterns = {
        "eight_right_medium": [(2, True, False, "plan")] * 8,
        "mixed": [(1, True, False, "plan"), (2, False, False, "plan"), (2, True, True, "reels"),
                  (3, True, False, "night_battle"), (3, False, False, "challenge"), (2, True, False, "daily5"),
                  (1, True, False, "game"), (3, True, False, "plan")],
        "struggling": [(2, False, False, "plan")] * 6 + [(1, True, True, "plan")] * 3,
        "long_run": [((i % 3) + 1, i % 4 != 0, i % 7 == 0, "plan") for i in range(60)],
    }
    for name, steps in patterns.items():
        theta, n = 0.0, 0.0
        out = []
        for diff, correct, hint, source in steps:
            theta, n = bc.elo_update(theta, n, bc.b_from_difficulty(diff), bc.answer_score(correct, hint),
                                     bc.source_weight(source))
            out.append({"difficulty": diff, "correct": correct, "hint": hint, "source": source,
                        "theta": theta, "n": n, "level": bc.skill_level(theta, n)})
        seqs.append({"name": name, "steps": out})
    dump("elo.json", {"spec": "BRAIN_V1_SPEC.md section 1", "single": single, "sequences": seqs})


# ---------------------------------------------------------------- levels.json
def level_vectors():
    levels = []
    for theta in (-4.0, -0.5, 0.0, 0.29999, 0.3, 0.9999, 1.0, 2.5):
        for n in (0, 1, 1.5, 2, 3.5, 4, 7.5, 8, 50):
            levels.append({"theta": theta, "n": n, "level": bc.skill_level(theta, n)})
    states = {"A": (1.2, 9), "B": (0.4, 5), "C": (0.1, 10), "D": (2.0, 1), "E": (-0.2, 3)}
    ready = []
    cases = [
        ([], None), (["A"], None), (["A", "B"], None), (["A", "C"], None), (["D"], None), (["Z"], None),
        (["Z"], ["A", "B", "C", "D", "E"]), (["A", "Z"], ["A", "B"]), (["B", "E"], None), (["E"], ["A"]),
    ]
    for prereqs, known in cases:
        ready.append({"prereqs": prereqs, "known": known,
                      "ready": bc.is_ready(prereqs, states, set(known) if known is not None else None)})
    dump("levels.json", {
        "spec": "BRAIN_V1_SPEC.md section 2", "levels": levels,
        "readiness": {"states": {k: list(v) for k, v in states.items()}, "cases": ready},
    })


# ---------------------------------------------------------------- fsrs.json
def fsrs_vectors():
    f = bc.Fsrs()
    names = {v: k for k, v in bc.GRADE_NAMES.items()}

    def run(start, steps):
        card = start
        out = []
        for day, g in steps:
            r = None
            if card is not None and day - card["last"] >= 1:
                r = f.retrievability(day - card["last"], card["s"])
            card, ivl = f.review(card, g, day, card_id=101)
            out.append({"day": day, "grade": names[g], "r_before": r, "interval": ivl,
                        "box": bc.box_from_interval(ivl), **{k: card[k] for k in ("s", "d", "due", "last", "reps", "lapses")}})
        return out

    A, H, G, E = bc.AGAIN, bc.HARD, bc.GOOD, bc.EASY
    seqs = []
    # The py-fsrs reference test (test_memo_state): Again, then Good x5 at days 0,0,1,4,12,33.
    # py-fsrs expects stability 53.62691 and difficulty 6.3574867 (+-1e-4) at the end.
    seqs.append({"name": "pyfsrs_test_memo_state", "start": None,
                 "reference": {"s": 53.62691, "d": 6.3574867, "tolerance": 1e-4},
                 "steps": run(None, [(0, A), (0, G), (1, G), (4, G), (12, G), (33, G)])})

    def on_due(start_day, grades):
        card, day, out = None, start_day, []
        for g in grades:
            r = None
            if card is not None and day - card["last"] >= 1:
                r = f.retrievability(day - card["last"], card["s"])
            card, ivl = f.review(card, g, day, card_id=101)
            out.append({"day": day, "grade": names[g], "r_before": r, "interval": ivl,
                        "box": bc.box_from_interval(ivl), **{k: card[k] for k in ("s", "d", "due", "last", "reps", "lapses")}})
            day = card["due"]
        return out

    seqs.append({"name": "good_on_due", "start": None, "steps": on_due(700, [G] * 8)})
    seqs.append({"name": "lapses_on_due", "start": None, "steps": on_due(700, [G, G, G, A, A, G, H, G, A, G, E])})
    seqs.append({"name": "easy_on_due", "start": None, "steps": on_due(700, [E] * 5)})
    seqs.append({"name": "hard_on_due", "start": None, "steps": on_due(700, [H] * 6)})
    seqs.append({"name": "first_grade_again", "start": None, "steps": run(None, [(700, A)])})
    seqs.append({"name": "first_grade_hard", "start": None, "steps": run(None, [(700, H)])})
    seqs.append({"name": "first_grade_easy", "start": None, "steps": run(None, [(700, E)])})
    # late and early reviews, same-day repeats
    seqs.append({"name": "late_and_early", "start": None,
                 "steps": run(None, [(700, G), (730, G), (731, H), (731, A), (731, G), (800, A), (900, E)])})
    # starting from a migrated box card
    mig = bc.migrate_box(101, 4, 712, None, today=710)
    seqs.append({"name": "from_box_4", "start": mig, "steps": run(dict(mig), [(712, G), (720, A), (721, G)])})
    mig2 = bc.migrate_box(101, 1, 710, 709, today=710)
    seqs.append({"name": "from_box_1", "start": mig2, "steps": run(dict(mig2), [(710, A), (710, G), (711, G)])})

    grades = []
    for correct in (True, False):
        for hint in (False, True):
            for t in (0, 4000, 5000, 5001, 20000, 60000, 60001, 900000):
                for exp in (10, None, 0, 30):
                    for level in ("learning", "solid"):
                        g = bc.grade_from_answer(correct, hint, t, exp, level)
                        grades.append({"correct": correct, "hint": hint, "time_ms": t, "expected_time_s": exp,
                                       "level": level, "grade": names[g]})

    formulas = []
    for s in (0.001, 0.212, 1.0, 2.3065, 14.0, 365.0):
        for t in (0, 1, 3, 30):
            formulas.append({"t": t, "s": s, "r": f.retrievability(t, s), "interval": f.interval_days(s)})
    dump("fsrs.json", {
        "spec": "BRAIN_V1_SPEC.md section 3", "version": "FSRS-6", "w": list(bc.FSRS6_DEFAULT_W),
        "retention": bc.DESIRED_RETENTION, "max_interval": bc.MAX_INTERVAL, "factor": f.factor,
        "formulas": formulas, "sequences": seqs, "grades": grades,
    })


# ---------------------------------------------------------------- bac_cap.json (advisor 17 Dec)
def bac_cap_vectors():
    f = bc.Fsrs()
    bac = 1259  # 2027-06-13 (an estimate)
    cap = bac - bc.BAC_CAP_DAYS
    cases = []
    for cid in (0, 7, 101, 4000, 250123):
        for today, due in ((1100, 1150), (1100, 1245), (1100, 1246), (1100, 1400), (1150, 1300), (1180, 1300), (1200, 1300),
                           (1209, 1260), (1210, 1260), (1230, 1260),
                           (1243, 1300), (1244, 1300), (1250, 1300), (1100, 1100),
                           # advisor 17 Dec (evening): never a due day after bac - 3 (spread over [bac-13, bac-3])
                           (1230, 1257), (1230, 1256), (1240, 1250), (1250, 1258), (1255, 1270), (1256, 1270),
                           (1257, 1270), (1235, 1300)):
            cases.append({"id": cid, "due": due, "today": today, "bac_day": bac,
                          "out": bc.bac_cap_due(cid, due, today, bac)})
    cases.append({"id": 7, "due": 1400, "today": 1100, "bac_day": None, "out": bc.bac_cap_due(7, 1400, 1100, None)})
    hashes = [{"in": str(i), "out": bc.hash31(str(i))} for i in (0, 7, 101, 4000, 250123)]

    names = {v: k for k, v in bc.GRADE_NAMES.items()}

    def on_due(start_day, grades, cid):
        card, day, out = None, start_day, []
        for g in grades:
            card, ivl = f.review(card, g, day, card_id=cid, bac_day=bac)
            out.append({"day": day, "grade": names[g], "interval": ivl, "box": bc.box_from_interval(ivl),
                        **{k: card[k] for k in ("s", "d", "due", "last", "reps", "lapses")}})
            day = card["due"]
        return out
    G, E, A = bc.GOOD, bc.EASY, bc.AGAIN
    seqs = [{"name": "good_on_due_capped", "id": 101, "steps": on_due(1100, [G] * 8, 101)},
            {"name": "easy_on_due_capped", "id": 4000, "steps": on_due(1080, [E] * 5 + [A, G, G], 4000)}]
    cards = [{"id": 1, "s": 200.0, "d": 5.0, "due": 1400, "last": 1150, "reps": 6, "lapses": 0},
             {"id": 2, "s": 30.0, "d": 5.0, "due": 1190, "last": 1160, "reps": 4, "lapses": 0},
             {"id": 3, "s": 90.0, "d": 4.0, "due": 1250, "last": 1160, "reps": 5, "lapses": 1},
             {"id": 4, "s": 60.0, "d": 6.0, "due": 1245, "last": 1185, "reps": 5, "lapses": 0}]
    after = [dict(c) for c in cards]
    changed = bc.apply_bac_cap(after, 1170, bac)
    dump("bac_cap.json", {"spec": "BRAIN_V1_SPEC.md section 3.2 (advisor 17 Dec)", "cap_days": bc.BAC_CAP_DAYS,
                          "spread_days": bc.BAC_SPREAD_DAYS, "spread_min_days": bc.BAC_SPREAD_MIN_DAYS, "last_due_days": bc.BAC_LAST_DUE_DAYS, "bac_day": bac, "cap_day": cap, "hash31": hashes,
                          "cases": cases, "sequences": seqs,
                          "apply": {"today": 1170, "before": cards, "after": after, "changed": changed}})


# ---------------------------------------------------------------- boxes.json
def box_vectors():
    mig = []
    for box in (0, 1, 2, 3, 4, 5, 9):
        for due, last, reps, lapses in ((720, None, None, None), (None, None, None, None), (705, 700, 12, 3),
                                         (2, None, None, None)):
            mig.append({"in": {"id": 55, "box": box, "due": due, "last": last, "today": 710, "reps": reps,
                               "lapses": lapses},
                        "out": bc.migrate_box(55, box, due, last, 710, reps, lapses)})
    ivl = [{"interval": d, "box": bc.box_from_interval(d)} for d in (-3, 0, 1, 2, 3, 6, 7, 13, 14, 15, 400)]
    cards = [
        {"id": 1, "s": 5.0, "d": 5.0, "due": 720, "last": 710, "reps": 3, "lapses": 0},
        {"id": 2, "s": 5.0, "d": 5.0, "due": 711, "last": 705, "reps": 3, "lapses": 0},
        {"id": 3, "s": 5.0, "d": 5.0, "due": 709, "last": 700, "reps": 3, "lapses": 0},
        {"id": 4, "s": 9.0, "d": 4.0, "due": 730, "last": 710, "reps": 5, "lapses": 1},
        {"id": 5, "s": 2.0, "d": 7.0, "due": 712, "last": 709, "reps": 2, "lapses": 0},
    ]
    skill = {"1": "C3.2", "2": "C3.2", "3": "C3.2", "4": "C3.1", "5": "C3.2"}
    after = [dict(c) for c in cards]
    changed = bc.pull_skill_cards(after, {int(k): v for k, v in skill.items()}, "C3.2", 710)
    dump("boxes.json", {
        "spec": "BRAIN_V1_SPEC.md section 4", "migration": mig, "box_from_interval": ivl,
        "pull_skill": {"today": 710, "missed_skill": "C3.2", "card_skill": skill, "before": cards,
                       "after": after, "changed": changed},
    })


# ---------------------------------------------------------------- card_pack.json
def pack_vectors():
    f = bc.Fsrs()
    cards = []
    ids = [7, 8, 9, 130, 131, 4000, 4001, 250123, 9000000]
    day = 700
    for k, cid in enumerate(ids):
        c = None
        for g in [bc.GOOD, bc.AGAIN, bc.GOOD, bc.HARD, bc.EASY][: (k % 5) + 1]:
            c, _ = f.review(c, g, day + k, card_id=cid)
        cards.append(c)
    cards.append(bc.migrate_box(12, 3, 715, None, 710))
    cards.append({"id": 0, "s": 36500.0, "d": 10.0, "due": 65535, "last": 0, "reps": 300, "lapses": 200})
    shuffled = list(reversed(cards))
    text = bc.pack_cards(shuffled)
    raw_len = len(__import__("base64").b64decode(text))
    empty = bc.pack_cards([])
    dump("card_pack.json", {
        "spec": "BRAIN_V1_SPEC.md section 5", "cards": shuffled, "base64": text, "raw_bytes": raw_len,
        "decoded": bc.unpack_cards(text), "empty_base64": empty,
    })


# ---------------------------------------------------------------- skill_state.json
def skill_state_vectors():
    skills = {"C3.2": (0.73456789, 7.5, 712), "C1.1": (-1.23455, 2, 700), "C2.4": (0.0, 0, 0), "C9.9": (3.99999, 120, 711)}
    extra = {"pl": {"band": "middle"}, "st": {"min": 15}}
    enc = bc.encode_skill_state(skills, extra)
    dump("skill_state.json", {
        "spec": "BRAIN_V1_SPEC.md section 6",
        "in": {"skills": {k: list(v) for k, v in skills.items()}, "extra": extra},
        "encoded": enc,
    })


if __name__ == "__main__":
    elo_vectors()
    level_vectors()
    fsrs_vectors()
    bac_cap_vectors()
    box_vectors()
    pack_vectors()
    skill_state_vectors()
    print("vectors written to", OUT)
