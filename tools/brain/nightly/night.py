"""Brain V1 stage 4: ONE night of the nightly job, on in-memory data (no I/O).

    out = run_night(inp, rules=DEFAULT_RULES)

The live job (run.py) and the simulator both call this. Students are known only by their anonymous id.

inp (dict):
  night      'YYYY-MM-DD'  the date the job runs (Algeria); events up to the day before are used
  events     [raw event dict + 'anon']   any days; only the last 60 days before `night` are used
  students   [{anon, params: dict|None, cards: [{m: module_id, mem: packed base64}]}]   brain-on students
  notif      [{day: 'YYYY-MM-DD' | brain day, kind, variant, sent, opened}]   anonymous daily totals
  switches   {model: 'shadow'|'auto'|'off'} = brain_settings.stage4_models (None / missing = 'shadow')
  prev       the previous night's summary (out['summary']) or None
  calib_prev {module_id: calib file dict} = last night's public files (only matters when calibration is live)

out (dict):
  summary    one brain_nightly_runs row (no ids, < 16 KB)
  params     {anon: params dict}   only students whose params CHANGED (personal FSRS w, gentle flag)
  hints      {anon: hint dict}     every brain-on student (<= 1 KB each; rules_v1 ignores it until stage 3 is on)
  calib      {module_id: file dict} files to publish at v2/brain/calib/<module>.json (only live / reverted)
  settings   dict to publish at v2/brain/settings.json (model states only)
"""

from __future__ import annotations

import json
from datetime import date

import brain_core as bc

from . import models as md
from .models import DEFAULT_RULES, Rules

MODELS = ("calibration", "fsrs", "bandit", "dropout")
SWITCHES = ("shadow", "auto", "off")
WINDOW_DAYS = 60
HINT_MAX_BYTES = 1000      # table allows 1024
PARAMS_MAX_BYTES = 2000    # table allows 2048
SUMMARY_MAX_BYTES = 16000  # table allows 16384
HINT_LEAD_MIN = 20         # hint m = usual study START minus 20 min (advisor 19 Dec: the push comes before it)
HINT_MIN_MINUTE = 7 * 60   # night quiet rule: nothing before 07:00 ...
HINT_MAX_MINUTE = 1304     # ... and no study push after 21:44 (night quiet 22:00 - study_latest_before_night 15 - 1)


def _day(x):
    if isinstance(x, int):
        return x
    return bc.brain_day(date.fromisoformat(str(x)[:10]))


def _iso(day: int) -> str:
    return date.fromordinal(bc.DAY_EPOCH.toordinal() + day).isoformat()


def _size(obj) -> int:
    return len(json.dumps(obj, separators=(",", ":"), ensure_ascii=False).encode("utf-8"))


def _valid_w(w):
    return (isinstance(w, list) and len(w) == 21 and all(isinstance(x, (int, float)) for x in w)
            and all(lo <= x <= hi for x, (lo, hi) in zip(w, md.FSRS_BOUNDS)))


def _next_state(prev_m, sw):
    """Switch rules. Returns (state, reverted?)."""
    st = (prev_m or {}).get("state", "shadow")
    if sw == "off":
        return "off", st == "live"
    if st == "undone":
        return ("undone", False) if sw == "auto" else ("shadow", False)
    if st == "off":
        return "shadow", False
    if st == "live" and sw != "auto":
        return "shadow", True
    return st, False


def due_count(cards, today: int) -> int:
    n = 0
    for c in cards or []:
        try:
            n += sum(1 for k in bc.unpack_cards(c["mem"]) if k["due"] <= today)
        except (KeyError, TypeError, ValueError, IndexError):
            continue
    return n


def run_night(inp, rules: Rules = DEFAULT_RULES):
    night = str(inp["night"])[:10]
    D = _day(night)
    last = D - 1
    prev = inp.get("prev") or {}
    prev_models = prev.get("models") or {}
    switches = inp.get("switches") or {}

    events = []
    for raw in inp.get("events") or []:
        e = raw if isinstance(raw, dict) and raw.get("_n") == 1 else md.normalise(raw)  # digest = normalised
        if e is not None and last - WINDOW_DAYS + 1 <= e["day"] <= last:
            events.append(e)
    students = inp.get("students") or []
    params_prev = {s["anon"]: dict(s.get("params") or {}) for s in students}

    # -- switch rules + automatic undo -------------------------------------------------------------------------
    st, reverted, info = {}, set(), {}
    for m in MODELS:
        sw = switches.get(m, "shadow")
        sw = sw if sw in SWITCHES else "shadow"
        state, rev = _next_state(prev_models.get(m), sw)
        st[m] = state
        pm = prev_models.get(m) or {}
        info[m] = {"switch": sw, "streak": int(pm.get("streak", 0) or 0), "live_since": pm.get("live_since"),
                   "undone_at": pm.get("undone_at")}
        if state != "live":
            info[m]["live_since"] = None
        if state == "shadow" and pm.get("state") == "undone":
            info[m]["undone_at"] = None
        if rev:
            reverted.add(m)

    metrics = md.safety_metrics(events, last)
    undo_check = md.undo_check(metrics, rules)   # 'ok' or why there is no undo decision tonight (logged)
    why = md.undo_reason(metrics, rules)
    undone = []
    if why:
        for m in MODELS:
            ls = info[m]["live_since"]
            if st[m] == "live" and ls and D - _day(ls) < rules.undo_recent_nights:
                st[m] = "undone"
                info[m].update(undone_at=night, live_since=None, streak=0)
                reverted.add(m)
                undone.append(m)

    # -- the models ----------------------------------------------------------------------------------------------
    res = {}

    def decide(m, beat):
        """beat: True / False / None (no score). Updates streak, maybe goes live. Returns True when tonight's
        values may be applied (live AND beat tonight)."""
        if st[m] in ("off", "undone"):
            info[m]["streak"] = 0
            return False
        info[m]["streak"] = info[m]["streak"] + 1 if beat else 0
        if (st[m] == "shadow" and info[m]["switch"] == "auto" and info[m]["streak"] >= rules.live_after_nights
                and not why):  # never go live on a night with a success / retention drop
            st[m] = "live"
            info[m]["live_since"] = night
        return st[m] == "live" and bool(beat)

    # 1. calibration
    calib_prev = {int(k): v for k, v in (inp.get("calib_prev") or {}).items()}
    cur_b = {}
    if st["calibration"] == "live":
        for mod, f in calib_prev.items():
            for it, row in ((f or {}).get("items") or {}).items():
                try:
                    cur_b[(mod, str(it))] = (float(row["b"]), float(row["b0"]))
                except (KeyError, TypeError, ValueError):
                    continue
    cal = None
    if st["calibration"] != "off":
        cal = md.calibration(events, cur_b, rules)
        sc = cal["score"]
        beat = None if sc is None else sc["new"] < sc["cur"] - 1e-9
        # HARD BLOCK (advisor 20 Dec): a night counts as a win only when the converge test passes, so calibration
        # can never go live without it (whatever the switch and the streak) ...
        if beat and not cal["converge"]:
            beat = False
        res["calibration"] = {"eligible": cal["eligible"], "movable": cal["movable"], "score": sc, "beat": beat,
                              "converge": cal["converge"], "blocked": cal["converge_why"],
                              "limit_hits": cal["limit_hits"], "moved": 0}
        # ... and a live calibration that fails it goes back to shadow tonight (files emptied, streak 0)
        if st["calibration"] == "live" and not cal["converge"]:
            st["calibration"] = "shadow"
            info["calibration"].update(live_since=None, streak=0)
            reverted.add("calibration")
            cur_b = {}
        apply_cal = decide("calibration", beat)
    else:
        apply_cal = False
        res["calibration"] = {"eligible": 0, "movable": 0, "score": None, "beat": None, "converge": False,
                              "blocked": "off", "limit_hits": 0, "moved": 0}

    calib_modules = sorted(set(int(x) for x in (prev.get("calib_modules") or [])) | set(calib_prev))
    calib_out = {}
    if "calibration" in reverted:
        for mod in calib_modules:
            calib_out[mod] = {"v": 1, "module": mod, "night": night, "state": st["calibration"], "items": {}}
    elif st["calibration"] == "live":
        counts = {}
        for (mod, it), lst in md.first_answers(events).items():
            counts[(mod, it)] = len(lst)
        files = {mod: {"v": 1, "module": mod, "night": night, "state": "live",
                       "items": dict(((calib_prev.get(mod) or {}).get("items") or {}))} for mod in calib_modules}
        moved = 0
        if apply_cal:
            for (mod, it), (b_new, b0) in sorted(cal["apply"].items()):
                f = files.setdefault(mod, {"v": 1, "module": mod, "night": night, "state": "live", "items": {}})
                old = cur_b.get((mod, it), (b0, b0))[0]
                if abs(b_new - old) > 1e-9:
                    moved += 1
                f["items"][it] = {"b": b_new, "b0": b0, "n": counts.get((mod, it), 0)}
        res["calibration"]["moved"] = moved
        calib_out = files
        calib_modules = sorted(set(calib_modules) | set(files))

    # 2. personal FSRS
    logs = md.review_logs(events) if st["fsrs"] != "off" else {}
    fsrs_res, new_sum, cur_sum, n_sc, hits = {}, 0.0, 0.0, 0, 0
    for s in students:
        a = s["anon"]
        if a not in logs:
            continue
        w_now = params_prev[a].get("w") if st["fsrs"] == "live" else None
        w_now = list(w_now) if _valid_w(w_now) else list(bc.FSRS6_DEFAULT_W)
        r = md.personal_fsrs(logs[a], w_now, rules)
        if r is None:
            continue
        fsrs_res[a] = (r, w_now)
        hits += r["limit_hits"]
        if r["score"]:
            new_sum += r["score"]["new"]
            cur_sum += r["score"]["cur"]
            n_sc += 1
    sc = {"new": round(new_sum / n_sc, 6), "cur": round(cur_sum / n_sc, 6), "n": n_sc} if n_sc else None
    beat = None if sc is None else sc["new"] < sc["cur"] - 1e-12
    res["fsrs"] = {"eligible": len(fsrs_res), "score": sc, "beat": beat, "limit_hits": hits, "moved": 0}
    apply_fsrs = decide("fsrs", beat) if st["fsrs"] != "off" else False

    # 3. bandit
    notif = []
    for r in inp.get("notif") or []:
        try:
            notif.append(dict(r, day=_day(r["day"])))
        except (KeyError, TypeError, ValueError):
            continue
    w_bandit_prev = prev.get("bandit") if st["bandit"] == "live" else None
    w_bandit_prev = w_bandit_prev if isinstance(w_bandit_prev, dict) else {}
    bres = md.bandit(notif, w_bandit_prev, D, rules) if st["bandit"] != "off" else {"kinds": {}, "eligible": 0}
    scored = [k for k in bres["kinds"].values() if k["score"]]
    sc = ({"new": round(sum(k["score"]["new"] * k["score"]["n"] for k in scored) / sum(k["score"]["n"] for k in scored), 5),
           "cur": round(sum(k["score"]["cur"] * k["score"]["n"] for k in scored) / sum(k["score"]["n"] for k in scored), 5),
           "n": sum(k["score"]["n"] for k in scored)} if scored and sum(k["score"]["n"] for k in scored) else None)
    beat = None if sc is None else sc["new"] > sc["cur"] + 1e-9
    res["bandit"] = {"eligible": bres["eligible"], "score": sc, "beat": beat,
                     "limit_hits": sum(1 for k in bres["kinds"].values() if k["limit_hit"]), "moved": 0}
    apply_bandit = decide("bandit", beat) if st["bandit"] != "off" else False
    bandit_live = {}
    if st["bandit"] == "live":
        bandit_live = {k: dict(v) for k, v in w_bandit_prev.items()}
        if apply_bandit:
            for kind, k in bres["kinds"].items():
                if bandit_live.get(kind) != k["apply"]:
                    res["bandit"]["moved"] += 1
                bandit_live[kind] = k["apply"]

    # 4. dropout
    act = md.activity(events)
    dres = md.dropout(act, last, rules) if st["dropout"] != "off" else {"eligible": 0, "coef": None, "risk": {}, "score": None}
    sc = dres["score"]
    beat = None if sc is None else sc["new"] < sc["cur"] - 1e-9
    res["dropout"] = {"eligible": dres["eligible"], "score": sc, "beat": beat, "limit_hits": 0, "moved": 0}
    decide("dropout", beat) if st["dropout"] != "off" else None

    # -- per-student outputs -------------------------------------------------------------------------------------
    params_out, hints_out = {}, {}
    gentle_on = 0
    first_min = {}   # (anon, day) -> first answer / review minute of that day (the study START)
    for e in events:
        if e["day"] >= last - 13 and e["kind"] in ("answer", "review"):
            k = (e["anon"], e["day"])
            if k not in first_min or e["minute"] < first_min[k]:
                first_min[k] = e["minute"]
    minutes = {}
    for (a, _d), mnt in sorted(first_min.items()):
        minutes.setdefault(a, []).append(mnt)
    for s in students:
        a = s["anon"]
        p_old = params_prev[a]
        p = dict(p_old)
        p["v"] = 1
        # FSRS
        if "fsrs" in reverted or st["fsrs"] != "live":
            p.pop("w", None)
        elif apply_fsrs and a in fsrs_res:
            r, w_now = fsrs_res[a]
            if r["apply"] != w_now:
                res["fsrs"]["moved"] += 1
            p["w"] = r["apply"]
        # gentle flag (dropout)
        if st["dropout"] == "live":
            want = dres["risk"].get(a, 0.0) >= rules.gentle_risk
            g = md.gentle_next(p_old, want, D, rules)
            if g["gentle"] != bool(p_old.get("gentle")):
                res["dropout"]["moved"] += 1
            for k2, v2 in g.items():
                if v2 is None:
                    p.pop(k2, None)
                else:
                    p[k2] = v2
            if not p.get("gentle"):
                p.pop("gentle", None)
        else:
            for k2 in ("gentle", "gs"):
                p.pop(k2, None)
            if p.get("gu") is not None and D > p["gu"]:
                p.pop("gu", None)
        gentle_on += 1 if p.get("gentle") else 0
        if _size(p) > PARAMS_MAX_BYTES:
            p = {"v": 1}
        old_norm = dict(p_old)
        old_norm.setdefault("v", 1)
        if p != old_norm and not (p == {"v": 1} and not p_old):
            params_out[a] = p

        # notification hint (usual study minute, due cards today, idle days; gentle + weights only when live)
        mins = sorted(minutes.get(a, ()))
        h = {}
        if mins:   # median over days of the day's first minute, minus 20 min, inside the all-day quiet rules
            h["m"] = md.clamp(mins[len(mins) // 2] - HINT_LEAD_MIN, HINT_MIN_MINUTE, HINT_MAX_MINUTE)
        h["due"] = due_count(s.get("cards"), D)
        if a in act:
            h["idle"] = max(0, last - act[a]["last"])
        if st["dropout"] == "live":
            h["gentle"] = bool(p.get("gentle"))
        if bandit_live:
            h["w"] = {v: w for kind in sorted(bandit_live) for v, w in sorted(bandit_live[kind].items())}
            if _size(h) > HINT_MAX_BYTES:
                h.pop("w")
        hints_out[a] = h

    # -- summary + settings ---------------------------------------------------------------------------------------
    models_sum = {}
    for m in MODELS:
        r = res[m]
        models_sum[m] = {"state": st[m], "switch": info[m]["switch"], "streak": info[m]["streak"],
                         "live_since": info[m]["live_since"], "undone_at": info[m]["undone_at"],
                         "eligible": r["eligible"], "beat": r["beat"], "score": r["score"], "moved": r["moved"],
                         "limit_hits": r["limit_hits"]}
    models_sum["calibration"]["converge"] = res["calibration"]["converge"]
    models_sum["calibration"]["blocked"] = res["calibration"]["blocked"]
    if st["dropout"] == "live":
        models_sum["dropout"]["gentle_on"] = gentle_on
    counts = {k: sum(1 for m in MODELS if st[m] == k) for k in ("shadow", "live", "undone", "off")}
    summary = {
        "v": 1, "night": night, "students": len(students), "events": len(events),
        "active": len(act), "models": models_sum, "metrics": metrics,
        "undo": {"fired": bool(undone), "why": why if undone else None, "drop_seen": why, "models": undone,
                 "check": undo_check},
        "reverted": sorted(reverted), "calib_modules": calib_modules,
        "writes": {"params": len(params_out), "hints": len(hints_out), "calib_files": len(calib_out)},
        "line": {"shadow": counts["shadow"], "live": counts["live"], "undone": counts["undone"],
                 "off": counts["off"], "undo": 1 if undone else 0, "students": len(students)},
    }
    if bandit_live:
        summary["bandit"] = bandit_live
    if _size(summary) > SUMMARY_MAX_BYTES:  # never expected; keep the run row valid
        summary.pop("bandit", None)
        summary["calib_modules"] = calib_modules[:200]
    settings = {"v": 1, "night": night, "models": {m: st[m] for m in MODELS},
                "calib_modules": calib_modules if st["calibration"] == "live" else []}
    return {"summary": summary, "params": params_out, "hints": hints_out, "calib": calib_out, "settings": settings}


class NightLoop:
    """Keeps the state between nights for the simulator / tests (what R2, Supabase and the CDN keep in real life).

        loop = NightLoop(switches={'calibration': 'auto'})
        out = loop.night('2027-01-10', new_events, cards={anon: [...]}, notif=[...])
    """

    def __init__(self, rules: Rules = DEFAULT_RULES, switches=None):
        self.rules = rules
        self.switches = dict(switches or {})
        self.events, self.notif = [], []
        self.prev, self.calib, self.params = None, {}, {}
        self.history = []

    def night(self, night, new_events=(), cards=None, notif=(), anons=None):
        self.events.extend(new_events)
        self.notif.extend(notif)
        D = _day(night)
        lo = D - WINDOW_DAYS
        keep = []
        for e in self.events:
            n = e if (isinstance(e, dict) and e.get("_n") == 1) else md.normalise(e)   # digest events are normalised
            if n is not None and n["day"] >= lo:
                keep.append(e)
        self.events = keep
        self.notif = [r for r in self.notif if _day(r["day"]) >= lo]
        cards = cards or {}
        ids = set(anons) if anons is not None else ({e["anon"] for e in self.events} | set(self.params) | set(cards))
        students = [{"anon": a, "params": self.params.get(a), "cards": cards.get(a, [])} for a in sorted(ids)]
        out = run_night({"night": night, "events": self.events, "students": students, "notif": self.notif,
                         "switches": self.switches, "prev": self.prev, "calib_prev": self.calib}, self.rules)
        self.prev = out["summary"]
        self.calib.update(out["calib"])
        self.params.update(out["params"])
        self.history.append(out)
        return out
