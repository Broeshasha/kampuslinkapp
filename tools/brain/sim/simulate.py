"""Brain V1 student simulator (design section 6). Python standard library only.

Run:  python tools/brain/sim/simulate.py                      (default: 30 days, 4 kinds x 5 seeds, writes results)
      python tools/brain/sim/simulate.py --set again_gap=6    (try a parameter; repeatable)
      python tools/brain/sim/simulate.py --no-write --seeds 2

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


def load_graph(path=None):
    path = path or os.path.join(HERE, "data", "module_3013.json")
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
    def __init__(self, kind, graph, seed):
        self.kind = kind
        self.k = KINDS[kind]
        self.r = random.Random(f"{kind}:{seed}")
        self.base = {}
        for i, s in enumerate(graph["skills"]):
            ch = int(s["chapter"][-2:]) - 1 if s["chapter"][-2:].isdigit() else 0
            self.base[s["id"]] = self.k["ability"] + self.r.gauss(0, self.k["sd"]) - 0.15 * ch
        self.true = dict(self.base)
        self.practiced = {}
        self.mem = {}  # card id -> true FSRS-like card
        self.fsrs = bc.Fsrs()

    def p_question(self, item, hint):
        b = bp.item_b(item) - (HINT_HELP if hint else 0.0)
        return bc.p_success(self.true[item["skill"]], b)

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


def run_student(kind, graph, seed, params, days=DAYS):
    st = Student(kind, graph, seed)
    kp = KINDS[kind]
    states, cards, last_seen = {}, {}, {}
    speed = 1.0
    history, notes_log, mc_hist = [], [], {}
    server = random.Random(f"server:{seed}")
    q_items = [it for it in graph["items"] if it["kind"] == "q"]
    skill_ids = [s["id"] for s in graph["skills"]]
    out = {"kind": kind, "seed": seed, "days": [], "sessions": [], "grades": {1: 0, 2: 0, 3: 0, 4: 0}}
    promise = None

    # placement (day 0, before the first plan) - lazy skips it ("Skip, I'll start normally")
    if kp["placement"] and graph.get("placement"):
        pl = bp.Placement([(graph["subject"], 1)], {graph["subject"]: graph["placement"]})
        while True:
            q = pl.next()
            if q is None:
                break
            p = bc.p_success(st.true.get(q["skill"], kp["ability"]), bc.b_from_difficulty(q.get("difficulty")))
            pl.record(q, st.r.random() < p)
        res = pl.result()
        if graph["subject"] in res:
            bp.apply_placement(states, skill_ids, res[graph["subject"]], START_DAY)
        out["placement_theta"] = res.get(graph["subject"])

    for d in range(days):
        today = START_DAY + d
        st.decay(today)
        ctx = bp.Ctx(skills=graph["skills"], items=graph["items"], states=states, cards=cards, today=today,
                     bac_frequency=graph["bac_frequency"], bac_day=BAC_DAY, item_last_seen=last_seen,
                     resting=set(), speed=speed, params=params)
        cands = server.sample(q_items, 15)  # the server's 15 Daily 5 candidates for the stream
        day = {"day": d + 1, "studied": False, "answers": 0, "right": 0, "minutes": 0.0, "triples": 0,
               "plan_min": None, "short": False, "overrun_s": None, "notes": None, "review_share": None,
               "ladder": 0, "rests": 0, "safe": 0, "solid_new": [], "explain_mc": 0, "explain_generic": 0}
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
            extras = 0
            total_elapsed = 0.0
            run_log = []
            day_quit = False
            si = 0
            while si < len(sessions):
                ses = sessions[si]
                quit_early = False
                while True:
                    if kp["quit_s"] and total_elapsed + ses.elapsed >= kp["quit_s"] and ses.elapsed < ses.finish_s:
                        quit_early = True
                        break
                    pk = ses.next()
                    if pk is None:
                        break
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
                        run_log.append(ok)
                        if pk.get("safe"):
                            day["safe"] += 1
                    else:
                        ses.record(pk, time_ms=0)
                        if pk["kind"] in ("worked_example", "key_idea"):
                            st.gain(pk["skill"], pk["kind"], today)
                day_quit = day_quit or quit_early
                total_elapsed += ses.elapsed
                day["ladder"] += ses.ladder_events
                day["rests"] += sum(1 for e in ses.log if e.get("kind") == "rest")
                if ses.mode == "plan":
                    over = ses.elapsed - ses.finish_s
                    day["overrun_s"] = over
                # "a bit more": only when the plan reached its end and the student taps it (max 2 a day)
                if not quit_early and ses.ended in ("finish_line", "plan_done") and bp.extra_allowed(extras, params) \
                        and st.r.random() < kp["more_p"]:
                    extras += 1
                    blocks, fs = bp.extra_blocks(params)
                    sessions.append(bp.Session(ctx, blocks, fs, mode="extra"))
                    out["sessions"].append({"day": d + 1, "extra": True})
                si += 1
            for ses in sessions[1:]:
                over = ses.elapsed - ses.finish_s
                day["overrun_s"] = max(day["overrun_s"] or -1e9, over)
            # triples: 3 misses in a row
            run, trip = 0, 0
            for ok in run_log:
                run = 0 if ok else run + 1
                if run == 3:
                    trip += 1
            day["triples"] = trip
            day["minutes"] = total_elapsed / 60.0
            history.append({"day": today, "done_s": total_elapsed, "quit": day_quit,
                            "short": plan["short"]})
            day["extras"] = extras
            day["solid_new"] = [s for s in skill_ids if bp.level_of(states, s) == "solid"
                                and levels_before[s] != "solid"]
            note = bp.pick_note(today, notes_log=notes_log, solid_today=day["solid_new"], mc_history=mc_hist,
                                struggling=sessions[-1].struggling(), stream="SE")
            if note:
                notes_log.append((today, note["key"], note["param"]))
                day["notes"] = note["key"]
            speed = ctx.speed
        # end of day measures
        day["backlog"] = sum(1 for c in cards.values() if c["due"] <= today)
        day["cards_known"] = len(cards)
        day["level_index"] = sum(bc.LEVEL_RANK[bp.level_of(states, s)] for s in skill_ids) / (3.0 * len(skill_ids))
        started = [s for s in skill_ids if s in states and states[s][1] >= 2]
        day["started"] = len(started)
        day["solid"] = sum(1 for s in skill_ids if bp.level_of(states, s) == "solid")
        day["getting_there_plus"] = sum(1 for s in skill_ids if bc.LEVEL_RANK[bp.level_of(states, s)] >= 2)
        day["true_mean"] = sum(st.true.values()) / len(st.true)
        day["est_err"] = (sum(abs(states[s][0] - st.true[s]) for s in started) / len(started)) if started else None
        out["days"].append(day)
    # level calibration evidence (stage 1 question 2): true P on a medium item per shown level
    cal = {}
    for s in skill_ids:
        lv = bp.level_of(states, s)
        cal.setdefault(lv, []).append(bc.p_success(st.true[s], 0.0))
    out["level_true_p_medium"] = {k: sum(v) / len(v) for k, v in cal.items()}
    out["max_interval"] = max([c["due"] - c["last"] for c in cards.values()] or [0])
    return out


def grade_counter_patch(counter):
    """Counts FSRS grades given by the brain (for stage 1 question 4)."""
    orig = bc.grade_from_answer

    def wrapped(*a, **k):
        g = orig(*a, **k)
        counter[g] = counter.get(g, 0) + 1
        return g
    bc.grade_from_answer = wrapped
    return orig


def run_all(params, seeds=5, days=DAYS, graph=None):
    graph = graph or load_graph()
    res = {}
    for kind in KINDS:
        grades = {}
        orig = grade_counter_patch(grades)
        try:
            res[kind] = [run_student(kind, graph, s, params, days) for s in range(seeds)]
        finally:
            bc.grade_from_answer = orig
        res[kind][0]["grades_all_seeds"] = grades
    return graph, res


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
            # "never under 75 %": daily success of every seed (days with >= 5 answers)
            r["weak_never_below_75"] = {"pass": not low, "value": len(low), "worst": min([x[2] for x in low] or [1]),
                                        "days_total": sum(1 for x in runs for d in x["days"] if d["answers"] >= 5)}
            # the same rule on 7-day windows (a 10-minute day has only ~13 answers: one miss = 8 points)
            wk = []
            for x in runs:
                for w0 in range(0, len(x["days"]) - 6):
                    ds = x["days"][w0:w0 + 7]
                    a = sum(d["answers"] for d in ds)
                    if a:
                        wk.append(sum(d["right"] for d in ds) / a)
            r["weak_never_below_75_week"] = {"pass": min(wk) >= 0.75, "value": min(wk)}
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
        }
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, default=5)
    ap.add_argument("--days", type=int, default=DAYS)
    ap.add_argument("--set", action="append", default=[], help="param=value (python literal)")
    ap.add_argument("--no-write", action="store_true")
    ap.add_argument("--out", default=os.path.join(HERE, "results.json"))
    a = ap.parse_args()
    params = dict(bp.PARAMS)
    for kv in a.set:
        k, v = kv.split("=", 1)
        params[k] = json.loads(v) if k != "shares" else eval(v)  # noqa: S307 (local tuning only)
    t0 = time.time()
    graph, res = run_all(params, a.seeds, a.days)
    rules = evaluate(res)
    secs = time.time() - t0
    print(f"graph: {graph['source']}  ({len(graph['skills'])} skills, {len(graph['items'])} items)  {secs:.1f}s")
    for kind, r in rules.items():
        print(kind.ljust(8), "  ".join(f"{k}={'PASS' if v['pass'] else 'FAIL'}" for k, v in r.items()))
        print(" " * 8, f"success={r['success_80_90']['value']:.3f} seeds={[round(x, 3) for x in r['success_80_90']['seeds']]}"
              f" mastery={tuple(round(x, 3) for x in r['mastery_rises']['value'])}"
              f" overrun={r['finish_line_5min']['value']:.0f}s backlog={[(round(m), round(e)) for m, e in r['backlog_bounded']['value']]}")
        if kind == "weak":
            print(" " * 8, "triples>1 days:", r["weak_triples_max1_day"]["value"], " days<75%:",
                  r["weak_never_below_75"]["value"], "/", r["weak_never_below_75"]["days_total"],
                  "worst", round(r["weak_never_below_75"]["worst"], 3))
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
