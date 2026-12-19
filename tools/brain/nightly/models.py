"""Brain V1 stage 4: the 4 nightly models (pure, deterministic, standard library only).

Design: docs/claude/BRAIN_STAGE34_DESIGN.md "Stage 4" + BRAIN_V1_DESIGN.md 3.14 / 10.
Every function here takes plain data and returns plain data: no clock, no network, no global random state.
Students are known only by their anonymous id (anon); nothing here ever sees a Supabase user id.

Event (one R2 ndjson line + the anon id from the file path), normalised by `normalise()`:
  {anon, kind, item, module, b0, correct, hint, time_ms, source, ts (epoch s), day (local brain day), minute (local)}
"""

from __future__ import annotations

import math
import random
from dataclasses import dataclass
from datetime import datetime, timezone

import brain_core as bc

# ---------------------------------------------------------------------------
# Rules: switch-on data rules + hard limits (numbers from the design note)
# ---------------------------------------------------------------------------


@dataclass(frozen=True)
class Rules:
    # switch-on data rules
    calib_min_first: int = 30          # first answers per item
    fsrs_min_reviews: int = 1000       # reviews by one student
    bandit_min_sends: int = 200        # sends per variant (every variant of the kind)
    dropout_min_students: int = 500    # students with >= 30 days of history
    dropout_min_days: int = 30
    # shadow -> live
    live_after_nights: int = 7         # beats the current rules this many nights in a row
    # hard limits, per night / total
    calib_step: float = 0.15           # b moves at most 0.15 per night ...
    calib_total: float = 1.0           # ... and at most 1.0 from the content value
    fsrs_step: float = 0.10            # an FSRS weight moves at most 10 % per night (inside FSRS_BOUNDS)
    bandit_step: float = 0.10          # a variant weight moves at most 10 points per night ...
    bandit_floor: float = 0.10         # ... and every allowed variant keeps at least 10 %
    gentle_max_days: int = 7           # the gentle flag is never on more than 7 days in a row ...
    gentle_rest_days: int = 7          # ... then it rests 7 days
    gentle_risk: float = 0.6           # dropout risk that turns the gentle flag on
    # automatic undo
    undo_drop: float = 0.03            # 3 points
    undo_min_events: int = 50          # per window, else no verdict (too little data)
    undo_min_students: int = 30        # students with data in BOTH windows (advisor 19 Dec), else no verdict
    undo_recent_nights: int = 7        # models that went live in the last 7 nights are undone
    # cost caps (GitHub runner time)
    fsrs_max_reviews: int = 3000       # most recent reviews used per student
    fsrs_passes: int = 2
    bandit_draws: int = 2000
    holdout_mod: int = 5               # 1 in 5 (by hash) is held out for the shadow score


DEFAULT_RULES = Rules()

# FSRS-6 parameter bounds (the optimizer never leaves them; same ranges as the reference optimizer's clamps)
FSRS_BOUNDS = (
    (0.001, 100.0), (0.001, 100.0), (0.001, 100.0), (0.001, 100.0),
    (1.0, 10.0), (0.001, 4.0), (0.001, 4.0), (0.001, 0.75), (0.0, 4.5), (0.0, 0.8), (0.001, 3.5),
    (0.001, 5.0), (0.001, 0.25), (0.001, 0.9), (0.0, 4.0), (0.0, 1.0), (1.0, 6.0), (0.0, 2.0), (0.0, 2.0),
    (0.0, 0.8), (0.1, 0.8),
)

ALGERIA_TZ_MIN = 60
EPS = 1e-6


def clamp(x, lo, hi):
    return lo if x < lo else hi if x > hi else x


def held_out(key: str, rules: Rules = DEFAULT_RULES) -> bool:
    """Fixed 1-in-5 split by a stable hash (spec 8.1 hash31), never random."""
    return bc.hash31("holdout|" + key) % rules.holdout_mod == 0


def bce(p: float, y: int) -> float:
    p = clamp(p, EPS, 1.0 - EPS)
    return -math.log(p) if y else -math.log(1.0 - p)


# ---------------------------------------------------------------------------
# Events
# ---------------------------------------------------------------------------

_KINDS = ("answer", "review", "view", "hint", "video")


def _parse_at(at):
    if isinstance(at, (int, float)):
        return float(at) / 1000.0
    if not isinstance(at, str):
        return None
    try:
        return datetime.fromisoformat(at.replace("Z", "+00:00")).astimezone(timezone.utc).timestamp()
    except ValueError:
        return None


def normalise(raw):
    """One raw event dict (with 'anon') -> normalised dict, or None when unusable."""
    if not isinstance(raw, dict):
        return None
    anon, kind = raw.get("anon"), raw.get("kind")
    ts = _parse_at(raw.get("at"))
    mod = raw.get("module_id")
    if not isinstance(anon, str) or kind not in _KINDS or ts is None or not isinstance(mod, int):
        return None
    item = raw.get("item")
    if item is None:
        return None
    tz = raw.get("tz")
    tz = int(tz) if isinstance(tz, (int, float)) and -840 <= tz <= 840 else ALGERIA_TZ_MIN
    local = ts + tz * 60
    day = int(local // 86400) - 19723  # 19723 = days from 1970-01-01 to 2024-01-01 (brain day 0)
    minute = int((local % 86400) // 60)
    diff = raw.get("difficulty")
    b0 = bc.b_from_difficulty(int(round(diff)) if isinstance(diff, (int, float)) else None)
    corr = raw.get("correct")
    return {
        "anon": anon, "kind": kind, "item": str(item), "module": mod, "b0": b0,
        "correct": corr if isinstance(corr, bool) else None, "hint": raw.get("hint_used") is True,
        "time_ms": raw.get("time_ms") if isinstance(raw.get("time_ms"), (int, float)) else 0,
        "source": raw.get("source"), "ts": ts, "day": day, "minute": minute,
    }


# ---------------------------------------------------------------------------
# 1. Item difficulty calibration (Rasch, joint fit with priors)
# ---------------------------------------------------------------------------


def first_answers(events):
    """{(module, item): [(anon, y, b0, ts)]}: each student's FIRST answer to each item (answer events only).
    First answers given with a hint are dropped (they made often-hinted items look harder: simulator section 11)."""
    first = {}
    for e in events:
        if e["kind"] != "answer" or e["correct"] is None:
            continue
        key = (e["module"], e["item"], e["anon"])
        old = first.get(key)
        if old is None or e["ts"] < old[2]:
            first[key] = (1 if e["correct"] else 0, e["b0"], e["ts"], bool(e["hint"]))
    out = {}
    for (m, it, anon), (y, b0, ts, hint) in sorted(first.items()):
        if hint:   # advisor 19 Dec: a first answer WITH a hint is dropped (not counted wrong), fit + held-out score
            continue
        out.setdefault((m, it), []).append((anon, y, b0, ts))
    return out


def fit_rasch(rows, b_prior, iters=25):
    """rows: [(anon, item_key, y)]. b_prior: {item_key: prior mean}. Priors N(0,1) on theta, N(prior,1) on b.
    Alternating one-step Newton updates, fixed iterations: deterministic. Returns (theta, b)."""
    theta, b = {}, dict(b_prior)
    by_anon, by_item = {}, {}
    for anon, it, y in rows:
        theta.setdefault(anon, 0.0)
        by_anon.setdefault(anon, []).append((it, y))
        by_item.setdefault(it, []).append((anon, y))
    for _ in range(iters):
        for anon in sorted(by_anon):
            g, h = -theta[anon], 1.0
            for it, y in by_anon[anon]:
                p = bc.p_success(theta[anon], b[it])
                g += y - p
                h += p * (1 - p)
            theta[anon] = clamp(theta[anon] + g / h, bc.THETA_MIN, bc.THETA_MAX)
        for it in sorted(by_item):
            g, h = -(b[it] - b_prior[it]), 1.0
            for anon, y in by_item[it]:
                p = bc.p_success(theta[anon], b[it])
                g += p - y
                h += p * (1 - p)
            b[it] = clamp(b[it] + g / h, -4.0, 4.0)
    return theta, b


def calibration(events, current_b, rules: Rules = DEFAULT_RULES):
    """current_b: {(module, item): (b_now, b0)} live values from the previous night's files (missing = content b0).

    Returns {eligible, target: {key: b_hat}, apply: {key: (b_new, b0)}, limit_hits, score: {new, cur, n}}.
    apply = tonight's value with the per-night and total limits; the shadow score compares apply vs current
    on the held-out first answers (log-loss, lower is better)."""
    fa = first_answers(events)
    elig = {k: v for k, v in fa.items() if len(v) >= rules.calib_min_first}
    rows, prior, test = [], {}, []
    for k, lst in fa.items():
        b_now = current_b.get(k, (lst[0][2], lst[0][2]))[0]
        prior[k] = b_now
        for anon, y, _b0, _ts in lst:
            (test if (k in elig and held_out(f"{anon}|{k[0]}|{k[1]}", rules)) else rows).append((anon, k, y))
    theta, b_hat = fit_rasch(rows, prior) if rows else ({}, dict(prior))
    apply, hits = {}, 0
    for k in sorted(elig):
        b0 = current_b.get(k, (None, elig[k][0][2]))[1]
        if b0 is None:
            b0 = elig[k][0][2]
        b_now = prior[k]
        step = clamp(b_hat[k] - b_now, -rules.calib_step, rules.calib_step)
        b_new = clamp(b_now + step, b0 - rules.calib_total, b0 + rules.calib_total)
        if abs(b_new - (b_hat[k])) > 1e-9:
            hits += 1
        apply[k] = (round(b_new, 4), b0)
    new = cur = 0.0
    n = 0
    for anon, k, y in test:
        if anon not in theta:
            continue
        new += bce(bc.p_success(theta[anon], apply[k][0]), y)
        cur += bce(bc.p_success(theta[anon], prior[k]), y)
        n += 1
    score = {"new": round(new / n, 5), "cur": round(cur / n, 5), "n": n} if n else None
    return {"eligible": len(elig), "target": {k: b_hat[k] for k in elig}, "apply": apply, "limit_hits": hits,
            "score": score}


# ---------------------------------------------------------------------------
# 2. Personal FSRS (bounded coordinate descent on the 21 weights, deterministic)
# ---------------------------------------------------------------------------


def review_logs(events):
    """{anon: [(ts, day, card, grade)]} sorted by time. Grade from the answer (no level: never Easy)."""
    logs = {}
    for e in events:
        if e["kind"] != "review" or e["correct"] is None:
            continue
        g = bc.grade_from_answer(e["correct"], e["hint"], e["time_ms"], None, "learning")
        logs.setdefault(e["anon"], []).append((e["ts"], e["day"], e["item"], g))
    for v in logs.values():
        v.sort()
    return logs


def fsrs_losses(w, log, split_ts):
    """Replays the log with weights w. Returns (train_loss, n_train, test_loss, n_test): mean log-loss of
    'recalled' (grade > Again) at every review at least 1 day after the card's previous review."""
    try:
        f = bc.Fsrs(w)
    except (ValueError, ZeroDivisionError, OverflowError):
        return math.inf, 0, math.inf, 0
    state = {}
    tr = te = 0.0
    ntr = nte = 0
    try:
        for ts, day, card, g in log:
            st = state.get(card)
            if st is None:
                state[card] = (f.init_stability(g), f.init_difficulty(g), day)
                continue
            s, d, last = st
            t = day - last
            if t >= 1:
                r = f.retrievability(t, s)
                loss = bce(r, 1 if g > bc.AGAIN else 0)
                if ts >= split_ts:
                    te += loss
                    nte += 1
                else:
                    tr += loss
                    ntr += 1
                s2 = f.forget_stability(d, s, r) if g == bc.AGAIN else f.recall_stability(d, s, r, g)
            else:
                s2 = f.short_term_stability(s, g)
            if not math.isfinite(s2):
                return math.inf, 0, math.inf, 0
            state[card] = (max(s2, bc.S_MIN), f.next_difficulty(d, g), day)
    except (ValueError, ZeroDivisionError, OverflowError):
        return math.inf, 0, math.inf, 0
    return (tr / ntr if ntr else math.inf), ntr, (te / nte if nte else math.inf), nte


def personal_fsrs(log, w_now, rules: Rules = DEFAULT_RULES):
    """One student. log: review_logs()[anon]; w_now: live weights (or the defaults).
    Returns None (not enough data) or {apply, target, limit_hits, score: {new, cur, n}}.
    The last 20 % of the reviews (by time) are held out for the shadow score."""
    if len(log) < rules.fsrs_min_reviews:
        return None
    log = log[-rules.fsrs_max_reviews:]
    split_ts = log[int(len(log) * 0.8)][0]
    cur = [float(x) for x in w_now]
    best = fsrs_losses(cur, log, split_ts)[0]
    if not math.isfinite(best):
        return None
    rel = [0.05] * 21
    for _ in range(rules.fsrs_passes):
        for i in range(21):
            lo, hi = FSRS_BOUNDS[i]
            for sign in (1.0, -1.0):
                cand = list(cur)
                cand[i] = clamp(cur[i] + sign * rel[i] * max(abs(cur[i]), 0.01), lo, hi)
                if cand[i] == cur[i]:
                    continue
                loss = fsrs_losses(cand, log, split_ts)[0]
                if loss < best - 1e-12:
                    cur, best = cand, loss
                    break
            else:
                rel[i] /= 2.0
    apply, hits = [], 0
    for i in range(21):
        lo, hi = FSRS_BOUNDS[i]
        lim = rules.fsrs_step * max(abs(w_now[i]), 0.01)
        v = clamp(clamp(cur[i], w_now[i] - lim, w_now[i] + lim), lo, hi)
        if abs(v - cur[i]) > 1e-12:
            hits += 1
        apply.append(round(v, 6))
    _, _, new, n = fsrs_losses(apply, log, split_ts)
    _, _, old, _ = fsrs_losses(list(w_now), log, split_ts)
    score = {"new": round(new, 6), "cur": round(old, 6), "n": n} if n and math.isfinite(new) and math.isfinite(old) else None
    return {"apply": apply, "target": cur, "limit_hits": hits, "score": score}


# ---------------------------------------------------------------------------
# 3. Notification bandit (Beta / Thompson, fixed seed)
# ---------------------------------------------------------------------------


def bandit_group(kind, form, variant):
    """One bandit group per kind + form (advisor 19 Dec), e.g. 'study.streak': a rare form no longer blocks the
    others. The form comes from the row, else from a catalog variant id kind.form.NN; anything else keeps its kind."""
    if form:
        return f"{kind}.{form}"
    parts = str(variant).split(".")
    if len(parts) == 3 and parts[0] == kind and parts[2].isdigit():
        return f"{parts[0]}.{parts[1]}"
    return kind


def bandit(stats, w_now, night_day: int, rules: Rules = DEFAULT_RULES):
    """stats: [{day (brain day), kind, form?, variant, sent, opened}] (anonymous daily totals, sent pushes only),
    grouped per kind + form (bandit_group; the group is called 'kind' below).
    w_now: {kind: {variant: weight}} live weights (missing kind = uniform = rules_v1).
    The last 7 days are held out for the shadow score (opens per send). A kind is eligible when EVERY variant
    seen for it has >= 200 sends in the training days. Returns {kinds: {kind: {apply, target, score}}, eligible}."""
    train, test = {}, {}
    for r in stats:
        try:
            sent, opened = int(r["sent"]), int(r["opened"])
            kind, var, day = str(r["kind"]), str(r["variant"]), int(r["day"])
        except (KeyError, TypeError, ValueError):
            continue
        if not var or sent <= 0:
            continue
        kind = bandit_group(kind, r.get("form"), var)
        box = test if day >= night_day - 7 else train
        a = box.setdefault(kind, {}).setdefault(var, [0, 0])
        a[0] += sent
        a[1] += min(opened, sent)
    out = {}
    for kind in sorted(train):
        arms = train[kind]
        names = sorted(arms)
        if len(names) < 2 or any(arms[v][0] < rules.bandit_min_sends for v in names):
            continue
        rng = random.Random(bc.hash31(f"bandit|{kind}|{night_day}"))
        wins = {v: 0 for v in names}
        for _ in range(rules.bandit_draws):
            best, bv = None, -1.0
            for v in names:
                x = rng.betavariate(1 + arms[v][1], 1 + arms[v][0] - arms[v][1])
                if x > bv:
                    best, bv = v, x
            wins[best] += 1
        k = len(names)
        floor = rules.bandit_floor if rules.bandit_floor * k <= 1.0 else 1.0 / k
        target = {v: floor + (1.0 - k * floor) * wins[v] / rules.bandit_draws for v in names}
        now = w_now.get(kind)
        if not now or sorted(now) != names:
            now = {v: 1.0 / k for v in names}
        biggest = max(abs(target[v] - now[v]) for v in names)
        alpha = 1.0 if biggest <= rules.bandit_step else rules.bandit_step / biggest
        apply = {v: round(now[v] + alpha * (target[v] - now[v]), 4) for v in names}
        score = None
        held = test.get(kind, {})
        rates = {v: held[v][1] / held[v][0] for v in names if v in held and held[v][0] > 0}
        if len(rates) == k:
            score = {"new": round(sum(apply[v] * rates[v] for v in names), 5),
                     "cur": round(sum(now[v] * rates[v] for v in names), 5),
                     "n": sum(held[v][0] for v in names)}
        out[kind] = {"apply": apply, "target": target, "limit_hit": alpha < 1.0, "score": score}
    return {"kinds": out, "eligible": len(out)}


# ---------------------------------------------------------------------------
# 4. Dropout risk (logistic regression, 5 features)
# ---------------------------------------------------------------------------


def activity(events):
    """{anon: {first, last, days: {day: [answers, correct_first_try, reviews]}}}"""
    act = {}
    for e in events:
        a = act.setdefault(e["anon"], {"first": e["day"], "last": e["day"], "days": {}})
        a["first"] = min(a["first"], e["day"])
        a["last"] = max(a["last"], e["day"])
        d = a["days"].setdefault(e["day"], [0, 0, 0])
        if e["kind"] == "answer" and e["correct"] is not None:
            d[0] += 1
            d[1] += 1 if (e["correct"] and not e["hint"]) else 0
        elif e["kind"] == "review":
            d[2] += 1
    return act


def dropout_features(a, ref_day):
    """Features on the 14 days ending at ref_day, or None when the student was not active then."""
    days = [d for d in a["days"] if ref_day - 13 <= d <= ref_day]
    if not days:
        return None
    ans = sum(a["days"][d][0] for d in days)
    ok = sum(a["days"][d][1] for d in days)
    rev = sum(a["days"][d][2] for d in days)
    last = max(days)
    return [
        1.0,
        len(days) / 14.0,
        math.log1p(ans + rev) / 5.0,
        (ok / ans) if ans else 0.5,
        (ref_day - last) / 14.0,
        (rev / (ans + rev)) if (ans + rev) else 0.0,
    ]


def _sigmoid(z):
    return 1.0 / (1.0 + math.exp(-clamp(z, -30.0, 30.0)))


def fit_logistic(xs, ys, iters=300, lr=0.5, l2=1e-3):
    w = [0.0] * len(xs[0])
    n = len(xs)
    for _ in range(iters):
        g = [0.0] * len(w)
        for x, y in zip(xs, ys):
            p = _sigmoid(sum(a * b for a, b in zip(w, x)))
            for j, xj in enumerate(x):
                g[j] += (p - y) * xj
        w = [wj - lr * (gj / n + l2 * wj) for wj, gj in zip(w, g)]
    return w


def dropout(act, last_day: int, rules: Rules = DEFAULT_RULES):
    """Trains on 'did the student come back in the 7 days after ref_day = last_day - 7' (y = 1: did NOT).
    Eligible students: first activity >= 30 days before last_day and active in the 14 days before ref_day.
    Baseline (current rules) = the training base rate. Returns {eligible, coef, risk: {anon: p}, score}."""
    ref = last_day - 7
    tr_x, tr_y, te = [], [], []
    for anon in sorted(act):
        a = act[anon]
        if a["first"] > last_day - (rules.dropout_min_days - 1):
            continue
        x = dropout_features(a, ref)
        if x is None:
            continue
        y = 0 if any(ref < d <= last_day for d in a["days"]) else 1
        if held_out("dropout|" + anon, rules):
            te.append((x, y))
        else:
            tr_x.append(x)
            tr_y.append(y)
    n_elig = len(tr_x) + len(te)
    if n_elig < rules.dropout_min_students or not tr_x:
        return {"eligible": n_elig, "coef": None, "risk": {}, "score": None}
    coef = fit_logistic(tr_x, tr_y)
    base = clamp(sum(tr_y) / len(tr_y), 0.01, 0.99)
    score = None
    if te:
        new = sum(bce(_sigmoid(sum(a * b for a, b in zip(coef, x))), y) for x, y in te) / len(te)
        cur = sum(bce(base, y) for _x, y in te) / len(te)
        score = {"new": round(new, 5), "cur": round(cur, 5), "n": len(te)}
    risk = {}
    for anon in sorted(act):
        x = dropout_features(act[anon], last_day)
        if x is not None:
            risk[anon] = _sigmoid(sum(a * b for a, b in zip(coef, x)))
    return {"eligible": n_elig, "coef": [round(c, 5) for c in coef], "risk": risk, "score": score}


def gentle_next(prev, want: bool, day: int, rules: Rules = DEFAULT_RULES):
    """prev: {'gentle', 'gs', 'gu'} (gs = first day on, gu = resting until). Never on > 7 days in a row."""
    on = bool(prev.get("gentle"))
    gs, gu = prev.get("gs"), prev.get("gu")
    if on and want and gs is not None and day - gs + 1 > rules.gentle_max_days:
        return {"gentle": False, "gs": None, "gu": day + rules.gentle_rest_days - 1}
    if want and not on:
        if gu is not None and day <= gu:
            return {"gentle": False, "gs": None, "gu": gu}
        return {"gentle": True, "gs": day, "gu": None}
    if want and on:
        return {"gentle": True, "gs": gs if gs is not None else day, "gu": None}
    return {"gentle": False, "gs": None, "gu": gu if (gu is not None and day <= gu) else None}


# ---------------------------------------------------------------------------
# Safety metrics for the automatic undo
# ---------------------------------------------------------------------------


def _weekday(day: int) -> int:
    return day % 7


def _paired(events, kind, last_day):
    """Paired comparison (advisor 19 Dec): every student is compared with THEMSELF on the SAME weekdays.
    recent = the last 3 days; level = the 14 days before them, only on the weekdays on which that student was active
    in the recent window. Only students with data in both windows count. The level rate is weighted by each
    student's recent count, so a change in WHO studied (weekday mix, 2-a-week students) does not look like a drop."""
    rec, lev = {}, {}
    for e in events:
        if e["kind"] != kind or e["correct"] is None:
            continue
        d = e["day"]
        if last_day - 2 <= d <= last_day:
            box = rec
        elif last_day - 16 <= d <= last_day - 3:
            box = lev
        else:
            continue
        v = box.setdefault(e["anon"], {}).setdefault(_weekday(d), [0, 0])
        v[0] += 1
        v[1] += 1 if (e["correct"] and (kind == "review" or not e["hint"])) else 0
    nr = kr = nl = 0
    lvl = 0.0
    pairs = []
    for a in sorted(rec):
        wds = [w for w in sorted(rec[a]) if w in lev.get(a, {})]
        if not wds:
            continue
        r_n = sum(rec[a][w][0] for w in wds)
        r_k = sum(rec[a][w][1] for w in wds)
        l_n = sum(lev[a][w][0] for w in wds)
        l_k = sum(lev[a][w][1] for w in wds)
        nr, kr, nl = nr + r_n, kr + r_k, nl + l_n
        lvl += r_n * (l_k / l_n)
        pairs.append((r_n, l_n))
    if not pairs:
        return {"recent": None, "level": None, "n_recent": 0, "n_level": 0, "students": 0, "se": None}
    recent, level = kr / nr, lvl / nr
    p = (recent + level) / 2.0
    se = (sum(r_n * r_n * p * (1 - p) * (1.0 / r_n + 1.0 / l_n) for r_n, l_n in pairs)) ** 0.5 / nr
    return {"recent": recent, "level": level, "n_recent": nr, "n_level": nl, "students": len(pairs), "se": se}


def safety_metrics(events, last_day: int):
    """First-try success (answers) and card retention (reviews): last 3 days vs the 14 days before them, paired per
    student on the same weekdays (advisor 19 Dec). Keys kept from the first version; 'students' = students with data
    in both windows, 'se' = standard error of the paired difference (success, retention)."""
    s = _paired(events, "answer", last_day)
    r = _paired(events, "review", last_day)
    rnd = lambda v: None if v is None else round(v, 4)  # noqa: E731
    return {"success_3d": rnd(s["recent"]), "success_14d": rnd(s["level"]), "retention_3d": rnd(r["recent"]),
            "retention_14d": rnd(r["level"]), "n": [s["n_recent"], s["n_level"], r["n_recent"], r["n_level"]],
            "students": [s["students"], r["students"]], "se": [rnd(s["se"]), rnd(r["se"])], "paired": 1}


def _real_drop(recent, level, n_recent, n_level, rules, students=None, se=None):
    """More than 3 points down AND more than 2 standard errors AND >= undo_min_events in both windows AND (paired
    metrics) >= undo_min_students students in both windows."""
    if recent is None or level is None or min(n_recent, n_level) < rules.undo_min_events:
        return False
    if students is not None and students < rules.undo_min_students:
        return False
    drop = level - recent
    if se is None:
        p = (recent * n_recent + level * n_level) / (n_recent + n_level)
        se = (p * (1 - p) * (1 / n_recent + 1 / n_level)) ** 0.5
    return drop > rules.undo_drop and drop > 2 * se


def undo_check(m, rules: Rules = DEFAULT_RULES):
    """Why there is (or is not) an undo decision tonight: 'ok' | 'too_few_students' | 'too_few_events'.
    Logged in the run row (summary.undo.check)."""
    ns3, ns14, nr3, nr14 = m["n"]
    st = m.get("students") or [None, None]
    ok_ev = [min(ns3, ns14) >= rules.undo_min_events, min(nr3, nr14) >= rules.undo_min_events]
    ok_st = [x is None or x >= rules.undo_min_students for x in st]
    if any(e and s for e, s in zip(ok_ev, ok_st)):
        return "ok"
    if any(ok_ev):
        return "too_few_students"
    return "too_few_events"


def undo_reason(m, rules: Rules = DEFAULT_RULES):
    ns3, ns14, nr3, nr14 = m["n"]
    st = m.get("students") or [None, None]
    se = m.get("se") or [None, None]
    if _real_drop(m["success_3d"], m["success_14d"], ns3, ns14, rules, st[0], se[0]):
        return "success"
    if _real_drop(m["retention_3d"], m["retention_14d"], nr3, nr14, rules, st[1], se[1]):
        return "retention"
    return None
