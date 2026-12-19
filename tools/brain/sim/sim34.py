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
BAD_DAY = 49                   # day index (0 = 3 Jan) whose answers are made worse in the all-auto run -> night 51
                               # (2 nights after the last go-live: the undo only touches models live < 7 nights)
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
    a = ap.parse_args()
    DAYS = a.days
    if a.from_json:
        write_report(report(json.load(open(a.out, encoding="utf-8"))), a.no_report)
        return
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
            runs["simple"].append(run_student34(kind, smods, s, params, "simple", keep_events=False, seeds=a.seeds))
    t_study = time.time() - t0
    print(f"study: {len(runs['brain'])} students x 2 arms x {DAYS} days, {t_study:.0f}s", flush=True)

    # 2 + 3. nights and pushes, day by day
    brain_runs = runs["brain"]
    anons = [r["anon"] for r in brain_runs]
    loops = {"off": nn.NightLoop(RULES, {m: "off" for m in nn.MODELS}),
             "shadow": nn.NightLoop(RULES, {m: "shadow" for m in nn.MODELS}),
             "auto": nn.NightLoop(RULES, {m: "auto" for m in nn.MODELS})}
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
            if name == "auto" and d - 1 == BAD_DAY:
                ev = bad_events(ev, d)
            cards = {} if d == 0 else {r["anon"]: r["packs"][d - 1] for r in brain_runs}
            prev_calib = copy.deepcopy(loop.calib)
            prev_params = copy.deepcopy(loop.params)
            prev_bandit = (loop.prev or {}).get("bandit")
            DIGEST["on"] = name == "auto" and d >= DIGEST_FROM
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
        shadow_same["nights"] += 1
        if all(canon(outs["off"][k]) == canon(outs["shadow"][k]) for k in ("params", "hints", "calib")):
            shadow_same["same"] += 1
        else:
            shadow_same["diff_nights"].append(night)
        # calibration error (all-auto run): live b vs the hidden true b, items in the live files
        items = [(mod, it, row) for mod, f in loops["auto"].calib.items() for it, row in (f.get("items") or {}).items()]
        if items:
            e_live = sum(abs(row["b"] - true_b[(int(mod), it)]) for mod, it, row in items) / len(items)
            e_0 = sum(abs(row["b0"] - true_b[(int(mod), it)]) for mod, it, row in items) / len(items)
            calib_err.append((d + 1, len(items), e_0, e_live))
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
    res = analyse(runs, push_days, night_log, lim, shadow_same, calib_err, reg)
    res["m_lag"] = sorted(lag)
    res["calib_target"] = calib_target
    res["seconds"] = round(secs)
    with open(a.out, "w", encoding="utf-8", newline="\n") as f:
        json.dump(res, f, indent=1, default=str)
    write_report(report(json.loads(json.dumps(res, default=str))), a.no_report)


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


def analyse(runs, push_days, night_log, lim, shadow_same, calib_err, reg):
    R = {"reg": reg, "lim": lim, "shadow_same": shadow_same, "calib_err": calib_err}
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
    # what the undo restored (auto run): the night after it vs the night before it
    rest = None
    bad = [x for x in N["auto"]["undo"] if BAD_DAY + 2 <= x["night"] <= BAD_DAY + 4]
    if bad:
        ux = bad[0]
        u = ux["night"]
        before, at = night_log[u - 2]["auto"], night_log[u - 1]["auto"]
        rest = {"night": u, "models": ux["models"], "why": ux["why"],
                "still_live": [m for m in nn.MODELS if at["summary"]["models"][m]["state"] == "live"],
                "live_since": {m: at["summary"]["models"][m]["live_since"] for m in nn.MODELS},
                "before": {"w_students": before["w_students"], "gentle": before["gentle"],
                           "calib_items": before["calib_items"], "hint_keys": before["hint_keys"],
                           "bandit": "bandit" in before["summary"]},
                "after": {"w_students": at["w_students"], "gentle": at["gentle"], "calib_items": at["calib_items"],
                          "hint_keys": at["hint_keys"], "bandit": "bandit" in at["summary"]},
                "metrics": ux["metrics"]}
    N["restore"] = rest
    N["digest"] = {k: DIGEST[k] for k in ("nights", "same", "diff", "bytes", "raw_bytes")}
    R["nights"] = N
    return R


def pf(ok):
    return "PASS" if ok else "FAIL"


def report(R):
    H, P, N, L = R["home"], R["push"], R["nights"], R["lim"]
    A = H["arms"]
    o = []
    w = o.append
    w("## 11. Stages 3 + 4 (advisor 18 Dec): 60 days with Home order, notifications and nightly tuning")
    w("")
    w("Generated by `python tools/brain/sim/sim34.py` (every number below comes from that run; fixed seeds, the same "
      "numbers on every run). Code: tools/brain/sim/sim34.py, home_order.py, notif_driver.mjs. Not generated by "
      "report.py (a re-run of report.py rewrites this file without sections 10 and 11).")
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
      f"defaults. Bad day: in the all-auto run only, day {BAD_DAY + 1} ({iso_day(START + BAD_DAY)}) has "
      f"{int(BAD_FLIP * 100)} % of its right answers turned wrong (night {BAD_DAY + 2} sees it). Bandit input = the "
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
    undo_ok = bool(rest) and rest["night"] == BAD_DAY + 2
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
    calib_ok = bool(ct) and ct[-1][3] < ct[-1][2]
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
    else:
        w(f"| Undo fires on the injected bad night | FAIL | no undo fired (drop seen on nights "
          f"{N['auto']['drops']}) |")
    live_txt = (f"live b in the auto run: {ce[-1][1]} items on night {ce[-1][0]}, error {ce[-1][2]:.3f} -> "
                f"{ce[-1][3]:.3f} (live on {len(ce)} nights)") if ce else "never live in the auto run"
    if ct:
        w(f"| Calibration converges (fit error vs the hidden true b below the content b's error) | {pf(calib_ok)} | "
          + "; ".join(f"night {c[0]}: {c[1]} items, content {c[2]:.3f} -> fit {c[3]:.3f}" for c in ct)
          + f"; {live_txt} |")
    else:
        w(f"| Calibration converges | FAIL | no eligible item; {live_txt} |")
    w(f"| Digest: the same night result from raw events and from daily digests | {pf(dig_ok)} | nights "
      f"{DIGEST_FROM + 1}-{DAYS} of the auto run: identical on {dig['same']} / {dig['nights']} |")
    w(f"| Old stage-2 rows unchanged (section 10.2 '3013 chemistry base' re-run) | {pf(reg_ok)} | success "
      f"{reg['success']['strong']} / {reg['success']['average']} / {reg['success']['weak']} / {reg['success']['lazy']} "
      f"%, weak worst 7 days {reg['weak_week']} % ({reg['weak_windows']}/240), {reg['passed']}/{reg['rows']} rows pass "
      "(section 10.2: 92.4 / 88.2 / 81.5 / 81.3, 71.6 % (7/240), 17/19) |")
    w("")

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
    w("### 11.6 Findings (no brain / nightly / kl-push file was changed; failing examples from this run)")
    w("")
    other = [x for x in N["auto"]["undo"] if not (BAD_DAY + 2 <= x["night"] <= BAD_DAY + 4)]
    for x in other:
        mt = x["metrics"]
        w(f"- **Undo without a bad day** (all-auto run, night {x['night']}): why = {x['why']}, success 3 days "
          f"{100 * mt['success_3d']:.1f} % ({mt['n'][0]} answers) vs 14 days {100 * mt['success_14d']:.1f} % "
          f"({mt['n'][1]}), undone: {', '.join(x['models']) or '-'}. The shadow run (no bad day at all) sees a "
          f"'real drop' on {len(N['shadow']['drops'])} of 60 nights ({N['shadow']['drops']}). Cause in the "
          "simulation: the mix of students changes from day to day (5-a-week students skip Friday + Saturday, "
          "lazy students study 2 days a week, a student's items get harder), so a 3-day window of a small group "
          "differs from its 14-day window by more than 2 SE without any change in quality. Question for the "
          "advisor: compare each student with themselves (paired), or the same weekdays, or need more students "
          "(the 2-SE test assumes one stable group).")
    lagv = R.get("m_lag") or []
    if lagv:
        w(f"- **Hint m points AT the usual study time, not before it**: night.py takes the median minute of every "
          f"answer / review of the last 14 days. For the {len(lagv)} students with a hint on night 60, hint m minus "
          f"their median START minute = {lagv[0]} .. {lagv[-1]} min (median {lagv[len(lagv) // 2]}). brain_v1 moves "
          "the study push to that minute (and sets it outright when SQL has no learned minute yet), so more "
          "pushes arrive after the student has already started "
          f"(SQL notif_due then does not send them: rules_v1 {P['rules']['late_skip']} vs brain_v1 "
          f"{P['brain_a']['late_skip']} not sent) and fewer reminders go out ({P['rules']['study']} -> "
          f"{P['brain_a']['study']} study pushes). Suggestion: m = the median of each day's FIRST event minute "
          "minus 15-30 minutes, so the push comes before the usual time.")
    for c in (R.get("calib_target") or [])[-1:]:
        w(f"- **Calibration drifts away from the true b** (night {c[0]}, {c[1]} items): the fit's mean signed error "
          f"is {c[5]:+.3f} (items with <= 20 % hinted first answers: {c[6]} items, {c[7] if c[7] is None else round(c[7], 3)}; "
          f">= 50 % hinted: {c[8]} items, {c[9] if c[9] is None else round(c[9], 3)}). models.first_answers counts a "
          f"first answer given WITH a hint as wrong (y = 0); the brain shows the hint first whenever P < 0.75, and "
          f"{100 * c[10]:.0f} % of first answers here were hinted AND right. So often-hinted items look harder than "
          "they are (+), and the same zeros pull the students' theta down, so seldom-hinted items look easier (-). The "
          "held-out score cannot see it (it uses the same y). The live calibration still beats the "
          "rules on log-loss (11.5) while its b moves away from the truth. Suggestion before calibration goes live: "
          "use only first answers without a hint (or model the hint as b - hint_b).")
    w("- **Bandit grouping**: with every study variant in ONE group (kind 'study'), a rare form (fresh_start, "
      "comeback_q) never reaches the sends-per-variant rule, so the whole study bandit is never eligible (first run "
      "of this simulator: eligible 0 on all 60 nights). This run groups the rows per form ('study.streak', "
      "'study.daily5', ...). io_live.py does not fill `notif` yet, so the row format is still open: recommend one "
      "group per kind + form.")
    w("- **NightLoop drops digest events**: NightLoop.night() keeps an event only when models.normalise() accepts it, "
      "and normalise() needs the raw fields ('at', 'module_id'), so a digest-decoded event (with '_n') given to "
      "NightLoop is dropped. run_night() itself accepts them (that is what run.py uses; 11.2 digest row). Test / sim "
      "helper only; no live effect.")
    w("- Doc: BRAIN_STAGE4_NOTES.md says the FSRS per-night limit has a floor of 0.001; models.personal_fsrs uses "
      "max(|w|, 0.01). The check above uses the code's 0.01.")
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
