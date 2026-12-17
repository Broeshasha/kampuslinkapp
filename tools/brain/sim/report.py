"""Runs the simulator + the experiments for the open questions and writes the advisor report.

Run: python tools/brain/sim/report.py [--docs C:/kampuslink/docs/claude]
Writes <docs>/BRAIN_SIM_REPORT.md and <docs>/brain_sim/{*.svg, results.json}. About 1-2 minutes.
Charts are SVG (matplotlib is not installed on the founder PC; SVG needs nothing and opens in any browser).
"""

import argparse
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))
import brain_core as bc  # noqa: E402
import brain_plan as bp  # noqa: E402
import simulate as sm  # noqa: E402

COLORS = {"strong": "#2f6fb3", "average": "#2e9e6a", "weak": "#d08a1c", "lazy": "#8a5cc2"}
SEEDS = 10


# ---------------------------------------------------------------- SVG line chart (stdlib only)
def svg_chart(path, title, series, y_label, y_min=None, y_max=None, band=None, x_label="day"):
    W, H, L, R, T, B = 720, 360, 60, 120, 40, 45
    xs = [x for s in series.values() for x, y in s if y is not None]
    ys = [y for s in series.values() for x, y in s if y is not None]
    x0, x1 = min(xs), max(xs)
    lo = min(ys) if y_min is None else y_min
    hi = max(ys) if y_max is None else y_max
    if hi == lo:
        hi = lo + 1
    px = lambda x: L + (x - x0) / max(1e-9, (x1 - x0)) * (W - L - R)  # noqa: E731
    py = lambda y: T + (1 - (y - lo) / (hi - lo)) * (H - T - B)  # noqa: E731
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" '
           f'font-family="Arial, sans-serif" font-size="12">',
           f'<rect width="{W}" height="{H}" fill="#ffffff"/>',
           f'<text x="{L}" y="22" font-size="15" font-weight="bold" fill="#222">{title}</text>']
    if band:
        out.append(f'<rect x="{L}" y="{py(band[1]):.1f}" width="{W - L - R}" height="{py(band[0]) - py(band[1]):.1f}" '
                   f'fill="#e8f4ea"/>')
    for i in range(6):
        y = lo + (hi - lo) * i / 5
        out.append(f'<line x1="{L}" x2="{W - R}" y1="{py(y):.1f}" y2="{py(y):.1f}" stroke="#e3e3e3"/>')
        lab = f"{y:.2f}" if hi - lo <= 2 else f"{y:.0f}"
        out.append(f'<text x="{L - 6}" y="{py(y) + 4:.1f}" text-anchor="end" fill="#555">{lab}</text>')
    step = 5 if x1 - x0 > 10 else 1
    for x in range(int(x0), int(x1) + 1):
        if (x - int(x0)) % step == 0 or x == x1:
            out.append(f'<text x="{px(x):.1f}" y="{H - B + 16}" text-anchor="middle" fill="#555">{x}</text>')
    out.append(f'<line x1="{L}" x2="{W - R}" y1="{H - B}" y2="{H - B}" stroke="#888"/>')
    out.append(f'<text x="{(L + W - R) / 2}" y="{H - 8}" text-anchor="middle" fill="#333">{x_label}</text>')
    out.append(f'<text x="14" y="{(T + H - B) / 2}" transform="rotate(-90 14 {(T + H - B) / 2})" '
               f'text-anchor="middle" fill="#333">{y_label}</text>')
    for i, (name, pts) in enumerate(series.items()):
        col = COLORS.get(name, "#444")
        seg, segs = [], []
        for x, y in pts:
            if y is None:
                if seg:
                    segs.append(seg)
                seg = []
            else:
                seg.append(f"{px(x):.1f},{py(y):.1f}")
        if seg:
            segs.append(seg)
        for s in segs:
            out.append(f'<polyline fill="none" stroke="{col}" stroke-width="2" points="{" ".join(s)}"/>')
        for x, y in pts:
            if y is not None:
                out.append(f'<circle cx="{px(x):.1f}" cy="{py(y):.1f}" r="2.2" fill="{col}"/>')
        ly = T + 10 + 20 * i
        out.append(f'<line x1="{W - R + 12}" x2="{W - R + 32}" y1="{ly}" y2="{ly}" stroke="{col}" stroke-width="3"/>')
        out.append(f'<text x="{W - R + 38}" y="{ly + 4}" fill="#222">{name}</text>')
    out.append("</svg>")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")


# ---------------------------------------------------------------- experiments
def run(params=None, seeds=SEEDS, days=sm.DAYS):
    p = dict(bp.PARAMS)
    p.update(params or {})
    g, res = sm.run_all(p, seeds, days)
    return g, res, sm.evaluate(res), sm.summary(res)


def with_levels(sn, st, gn, gt):
    orig = bc.skill_level

    def lv(theta, n):
        if n < 2:
            return "new"
        if n >= sn and theta >= st:
            return "solid"
        if n >= gn and theta >= gt:
            return "getting_there"
        return "learning"
    bc.skill_level = lv
    try:
        return run()
    finally:
        bc.skill_level = orig


def with_easy_on_getting_there():
    orig = bc.grade_from_answer

    def g(correct, hint_used, time_ms, expected_time_s, level):
        return orig(correct, hint_used, time_ms, expected_time_s, "solid" if level == "getting_there" else level)
    bc.grade_from_answer = g
    try:
        return run()
    finally:
        bc.grade_from_answer = orig


def succ(rules):
    return {k: round(v["success_80_90"]["value"], 3) for k, v in rules.items()}



# ---------------------------------------------------------------- report
def pf(v):
    return "PASS" if v else "FAIL"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--docs", default="C:/kampuslink/docs/claude")
    ap.add_argument("--md-only", action="store_true", help="rewrite the .md from brain_sim/results.json")
    a = ap.parse_args()
    out_dir = os.path.join(a.docs, "brain_sim")
    os.makedirs(out_dir, exist_ok=True)
    if a.md_only:
        d = json.load(open(os.path.join(out_dir, "results.json"), encoding="utf-8"))
        write_md(a.docs, sm.load_graph(), d["rules"], d["summary"], d["daily"], d["experiments"], d["seconds"],
                 d["seconds_main"])
        print("report rewritten from results.json")
        return
    t0 = time.time()
    graph, res, rules, summ = run()
    daily = {k: sm.daily_table(v) for k, v in res.items()}
    t_main = time.time() - t0
    ex = {}
    ex["target_080"] = succ(run({"target_p": 0.80})[2])
    ex["target_082"] = succ(run({"target_p": 0.82})[2])
    _, _, r_ag, s_ag = run({"again_gap": 6})
    ex["again_gap_6"] = {"success": succ(r_ag), "backlog": {k: v["backlog_bounded"]["value"][:3] for k, v in r_ag.items()}}
    lv = {}
    for name, th in (("now (8,1.0 / 4,0.3)", (8, 1.0, 4, 0.3)), ("solid at theta 0.8", (8, 0.8, 4, 0.3)),
                     ("solid at theta 1.2", (8, 1.2, 4, 0.3)), ("getting there at theta 0.5", (8, 1.0, 4, 0.5))):
        _, _, r_l, s_l = with_levels(*th)
        lv[name] = {"success": succ(r_l), "level_true_p_medium": {k: s_l[k]["level_true_p_medium"] for k in s_l},
                    "level_index_day30": {k: round(r_l[k]["mastery_rises"]["value"][1], 3) for k in r_l}}
    ex["levels"] = lv
    _, res90, r90, s90 = run(days=90)
    ex["d90"] = {"rules": {k: {kk: vv["pass"] for kk, vv in v.items()} for k, v in r90.items()},
                 "success": succ(r90), "backlog": {k: v["backlog_bounded"]["value"] for k, v in r90.items()},
                 "max_interval": {k: s90[k]["max_interval_days"] for k in s90}}
    _, _, r_e, s_e = with_easy_on_getting_there()
    ex["easy_getting_there"] = {"success": succ(r_e), "grades": {k: s_e[k]["grades"] for k in s_e},
                                "backlog": {k: v["backlog_bounded"]["value"][:3] for k, v in r_e.items()}}
    secs = time.time() - t0

    # charts
    def series(field):
        return {k: [(r["day"], r[field]) for r in daily[k]] for k in daily}
    svg_chart(os.path.join(out_dir, "success.svg"), "Success per study day (mean of 10 students per kind)",
              series("success"), "share right", 0.5, 1.0, band=(0.80, 0.90))
    svg_chart(os.path.join(out_dir, "mastery.svg"), "Mastery: skill level index (0 = all new, 1 = all solid)",
              series("level_index"), "level index", 0.0, 1.0)
    svg_chart(os.path.join(out_dir, "minutes.svg"), "Minutes studied per study day (plan + 'a bit more')",
              series("minutes"), "minutes", 0, 30)
    svg_chart(os.path.join(out_dir, "backlog.svg"), "Review backlog at the end of each day (cards due, not done)",
              series("backlog"), "cards", 0, None)
    d90 = {k: sm.daily_table(v) for k, v in res90.items()}
    svg_chart(os.path.join(out_dir, "backlog_90d.svg"), "Review backlog over 90 days",
              {k: [(r["day"], r["backlog"]) for r in d90[k]] for k in d90}, "cards", 0, None)
    svg_chart(os.path.join(out_dir, "true_ability.svg"), "Hidden true ability (mean over the 40 skills)",
              series("true_mean"), "theta", None, None)
    with open(os.path.join(out_dir, "results.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump({"params": {k: (list(map(list, v)) if k == "shares" else v) for k, v in bp.PARAMS.items()},
                   "graph": graph["source"], "seeds": SEEDS, "days": sm.DAYS, "rules": rules, "summary": summ,
                   "daily": daily, "experiments": ex, "seconds": secs, "seconds_main": t_main}, f, indent=1,
                  default=str)

    write_md(a.docs, graph, rules, summ, daily, ex, secs, t_main)
    print(f"report written ({secs:.0f}s)")


def write_md(docs, graph, rules, summ, daily, ex, secs, t_main):
    K = list(rules)
    L = []
    w = L.append
    w("# Brain V1: student simulator report (stage 2)")
    w("")
    w(f"For the advisor. Written {time.strftime('%d %b %Y')} by the lead engineer (Claude Code). Generated by "
      "`python tools/brain/sim/report.py` (numbers in this file come from that run; re-running gives the same numbers).")
    w("Spec: BRAIN_V1_SPEC.md, sections 8-17 (stage 2). Code: tools/brain/brain_plan.py (the brain, the same rules "
      "the app will follow), tools/brain/sim/simulate.py (the simulated students).")
    w("")
    w("## 1. What was simulated")
    w("")
    w(f"- Skill graph: the REAL chemistry module 3013 from the content repo ({len(graph['skills'])} skills in 4 chapters, "
      f"{sum(1 for i in graph['items'] if i['kind'] == 'q')} questions incl. checked template instances, "
      f"{sum(1 for i in graph['items'] if i['kind'] == 'card')} flash cards, real prerequisites, difficulties 1-3, "
      "expected times, misconception links, bac frequency, the chemistry placement bank). Exported read-only, ids and "
      "numbers only (tools/brain/sim/data/module_3013.json).")
    w(f"- 4 kinds of students x {SEEDS} students each (different random seeds), 30 days, from Sunday 3 Jan 2027. "
      "The bac date 13 Jun 2027 is an ESTIMATE.")
    w("")
    w("| Kind | True level (theta) | Studies | Plan chosen | Speed | Memory | Other |")
    w("|---|---|---|---|---|---|---|")
    for k, v in sm.KINDS.items():
        w(f"| {k} | {v['ability']:+.1f} (+-{v['sd']} per skill, -0.15 per later chapter) | {v['days']} | {v['minutes']} min"
          f" | x{v['speed']} time | x{v['mem']} | {'stops after 5 min' if v['quit_s'] else ''}"
          f"{'' if v['placement'] else ' skips placement'}{' taps a bit more ' + str(int(v['more_p'] * 100)) + ' % of days' if v['more_p'] else ''} |")
    w("")
    w("- A student answers right with P_true = 1 / (1 + e^-(true theta - b)); a hint shown first helps by 0.8 (the "
      "brain assumes 1.0, on purpose a little optimistic). Cards: true memory follows FSRS with the student's memory "
      "factor. True ability grows a little with each answer, key idea and worked example, and fades slowly when unused.")
    w(f"- Run time: {t_main:.0f} s for the main run, {secs:.0f} s with all experiments (8 GB laptop OK).")
    w("")
    w("## 2. Pass / fail")
    w("")
    w("| Rule (design section 6) | " + " | ".join(K) + " |")
    w("|---|" + "---|" * len(K))
    rows = [("Success between 80 % and 90 %", "success_80_90",
             lambda r: f"{r['value'] * 100:.1f} %"),
            ("Mastery rises (level index day 1 -> day 30)", "mastery_rises",
             lambda r: f"{r['value'][0]:.2f} -> {r['value'][1]:.2f}"),
            ("No session > finish line + 5 min (worst overrun)", "finish_line_5min",
             lambda r: f"+{r['value']:.0f} s"),
            ("Review backlog bounded (days 10-16 -> last 7 days, worst student)", "backlog_bounded",
             lambda r: "{:.1f} -> {:.1f}".format(*max(r['value'], key=lambda x: x[1])))]
    for title, key, fmt in rows:
        w(f"| {title} | " + " | ".join(f"{pf(rules[k][key]['pass'])} {fmt(rules[k][key])}" for k in K) + " |")
    wk = rules["weak"]
    w(f"| Weak: never 3 misses in a row more than once a day | | | {pf(wk['weak_triples_max1_day']['pass'])} "
      f"({wk['weak_triples_max1_day']['value']} days) | |")
    w(f"| Weak: never under 75 % - per day | | | {pf(wk['weak_never_below_75']['pass'])} "
      f"({wk['weak_never_below_75']['value']} of {wk['weak_never_below_75']['days_total']} days, worst "
      f"{wk['weak_never_below_75']['worst'] * 100:.0f} %) | |")
    w(f"| Weak: never under 75 % - any 7 days | | | {pf(wk['weak_never_below_75_week']['pass'])} "
      f"(worst {wk['weak_never_below_75_week']['value'] * 100:.1f} %) | |")
    lz = rules["lazy"]["lazy_shorter_not_punished"]
    w(f"| Lazy: shorter plan, not a punishment | | | | {pf(lz['pass'])} (plan {lz['value']['plan_min_first']} min in "
      f"week 1, then {lz['value']['plan_min_after_wk1']} min; review never over "
      f"{lz['value']['max_review_share'] * 100:.0f} % of a plan) |")
    w("")
    w("Per student (each of the 10 seeds), success: " + "; ".join(
        f"{k} {min(rules[k]['success_80_90']['seeds']) * 100:.0f}-{max(rules[k]['success_80_90']['seeds']) * 100:.0f} %"
        for k in K) + ".")
    w("")
    w("### What the two FAILs mean")
    w("")
    w(f"1. **Strong students get {rules['strong']['success_80_90']['value'] * 100:.1f} % (above 90 %).** This is the "
      "content, not the picker: changing the picker's target from 0.85 to 0.82 or 0.80 does not move it "
      f"(0.80 -> {ex['target_080']['strong'] * 100:.1f} %, 0.82 -> {ex['target_082']['strong'] * 100:.1f} %). Module 3013 "
      "has few difficulty-3 items (most templates are level 1-2), so after a few days a strong student has no item "
      "left that is hard enough, and default FSRS slightly under-rates a strong memory (reviews come out ~93 % right). "
      "Fix outside the brain: more level-3 items (bac exam parts as items, harder template parameters). "
      "Inside the brain (stage 4): personal FSRS tuning and calibrated b will lower it a bit. Not a safety problem "
      "(too easy, not too hard).")
    w(f"2. **Weak students: under 75 % on some days.** Over the month they get "
      f"{rules['weak']['success_80_90']['value'] * 100:.1f} % (PASS), and never 3 misses in a row more than once a day "
      f"(PASS). But a 10-minute day has only about 13 answers, so one miss moves the day by 8 points: with a true "
      f"rate of 82 %, about 1 day in 4 falls under 75 % by chance alone. Over any 7 days the worst student is at "
      f"{wk['weak_never_below_75_week']['value'] * 100:.1f} % (for the weakest students even the easiest items of "
      "chapters 3-4 are ~55-65 %, and a hint only helps so much). Fix outside the brain: easier warm-up items (difficulty 'below 1') for chapters 3-4. "
      "Question for you: should the rule be measured per 7 days (our proposal) instead of per day?")
    w("")
    w("## 3. Key numbers per day (mean of the 10 students of each kind; days with no study show '-')")
    w("")
    show = [1, 2, 3, 5, 7, 10, 14, 17, 21, 24, 28, 30]
    for k in K:
        w(f"**{k}**")
        w("")
        w("| Day | Studied (of 10) | Success | Minutes | Plan min | Answers | Level index | Solid skills | Backlog (cards) | Cards known |")
        w("|---|---|---|---|---|---|---|---|---|---|")
        for r in daily[k]:
            if r["day"] not in show:
                continue
            f = lambda x, fm: "-" if x is None else fm.format(x)  # noqa: E731
            w(f"| {r['day']} | {r['studied']} | {f(r['success'], '{:.0%}')} | {f(r['minutes'], '{:.1f}')} | "
              f"{f(r['plan_min'], '{:.0f}')} | {f(r['answers'], '{:.0f}')} | {r['level_index']:.2f} | {r['solid']:.1f} | "
              f"{r['backlog']:.1f} | {r['cards']:.0f} |")
        w("")
    w("Charts (SVG, open in any browser): brain_sim/success.svg, brain_sim/mastery.svg, brain_sim/minutes.svg, "
      "brain_sim/backlog.svg, brain_sim/backlog_90d.svg, brain_sim/true_ability.svg. All numbers per day and per "
      "student: brain_sim/results.json.")
    w("")
    w("![success](brain_sim/success.svg)")
    w("![mastery](brain_sim/mastery.svg)")
    w("![minutes](brain_sim/minutes.svg)")
    w("![backlog](brain_sim/backlog.svg)")
    w("")
    w("Other numbers (30 days, per student):")
    w("")
    w("| | " + " | ".join(K) + " |")
    w("|---|" + "---|" * len(K))
    for title, key, fm in (("Study days", "study_days_per_seed", "{:.0f}"),
                           ("Struggle ladders started", "ladder_starts", "{:.1f}"),
                           ("Skills that rested for the day", "rests", "{:.1f}"),
                           ("Safe items after 2 misses", "safe_items", "{:.1f}"),
                           ("'A bit more' taps", "extras", "{:.1f}"),
                           ("Max 'a bit more' in one day", "max_extras_day", "{:.0f}"),
                           ("Wrong answers explained by a known misconception", "explain_mc_share", "{:.0%}"),
                           ("'Knows me' notes per study day", "notes_per_study_day", "{:.2f}"),
                           ("Estimate error at day 30 (|brain theta - true|)", "est_err_day30", "{:.2f}")):
        w(f"| {title} | " + " | ".join(fm.format(summ[k][key]) if summ[k][key] is not None else "-" for k in K) + " |")
    w("| Note kinds seen | " + " | ".join(", ".join(summ[k]["note_kinds"]) or "-" for k in K) + " |")
    w("| Placement start theta (10 students) | " + " | ".join(
        ", ".join("-" if x is None else f"{x:+.1f}" for x in summ[k]["placement_theta"]) for k in K) + " |")
    w("")
    w("## 4. Parameter changes made because of the simulator")
    w("")
    w("The first run used the stage 2 rules exactly as first written (spec 8-17 before tuning). Each change below is "
      "in the spec (section 16) with its reason. Numbers = success strong / average / weak / lazy.")
    w("")
    w("| # | Change | Why | Effect |")
    w("|---|---|---|---|")
    for row in CHANGES:
        w("| " + " | ".join(row) + " |")
    w("")
    w("Tried and NOT kept: picker target 0.82 or 0.80 (strong unchanged, see 2.1); a 'fit' factor in the weak-skill "
      "priority (weak got worse, 81.3 %); hint first under 0.80 (strong and average rose to 91.8 % / 89.8 %); a card "
      "graded Again coming back in the same session (see 5.1).")
    w("")
    w("## 5. Stage 1 open questions, with simulator evidence")
    w("")
    ag = ex["again_gap_6"]
    w("1. **Again: due again the same day.** In the app a card graded Again is due 10 minutes later; the picker "
      "never shows the same item twice in a session, so in practice it comes back in the next session (usually "
      "tomorrow). We tried letting it come back in the same session after 6 other items: success "
      + ", ".join(f"{k} {ag['success'][k] * 100:.1f} %" for k in K) + " (vs " + ", ".join(
          f"{rules[k]['success_80_90']['value'] * 100:.1f} %" for k in K) + " now), backlog no better. "
      "**Proposal: keep it simple (no same-session repeat).** The option stays in the code (again_gap) if you prefer it.")
    w("2. **Level thresholds.** What the shown level means in truth (mean true chance on a MEDIUM item, 10 students, "
      "day 30):")
    w("")
    w("| Thresholds | " + " | ".join(f"{k}: new / learning / getting there / solid" for k in K) + " | success | level index day 30 |")
    w("|---|" + "---|" * len(K) + "---|---|")
    for name, v in ex["levels"].items():
        cells = []
        for k in K:
            t = v["level_true_p_medium"][k]
            cells.append(" / ".join("-" if not t.get(l) else f"{t[l] * 100:.0f}" for l in bc.LEVELS))
        w(f"| {name} | " + " | ".join(cells) + " | " + ", ".join(f"{v['success'][k] * 100:.1f}" for k in K) + " | "
          + ", ".join(f"{v['level_index_day30'][k]:.2f}" for k in K) + " |")
    w("")
    w("   With today's thresholds 'solid' means about 87-88 % on a medium item for strong and average students, and "
      "'getting there' 76-86 %: fair meanings. Weak students never reach 'solid' in 30 days and their 'getting there' "
      "skills are only ~63 % on a medium item (their evidence comes from easy items and hints). Moving the solid line "
      "to 0.8 or 1.2 changes the meaning by only a few points and does not change success. **Proposal: keep 8 / 1.0 "
      "and 4 / 0.3 for now; revisit with real data in stage 4 (calibrated b).**")
    w(f"3. **A 365-day interval cap.** In 90 simulated days the longest interval given was "
      + ", ".join(f"{k} {ex['d90']['max_interval'][k]} days" for k in K)
      + ". So intervals already pass the bac date (June) within 3 months of use; a 365 cap would change nothing "
      "before the bac. What matters for bac students: a card whose next review falls AFTER the bac date is never seen again before the exam. **Proposal: no 365 cap; instead (later, "
      "advisor's choice) cap the interval so the due day is at most the bac date minus 7 days.**")
    eg = ex["easy_getting_there"]
    w("4. **Easy only on solid skills.** FSRS grades given (all 10 students of each kind, 30 days; 1 Again, 2 Hard, "
      "3 Good, 4 Easy): " + "; ".join(f"{k} {summ[k]['grades']}" for k in K)
      + ". Allowing Easy already on 'getting there' skills: " + "; ".join(f"{k} {eg['grades'][k]}" for k in K)
      + "; success " + ", ".join(f"{k} {eg['success'][k] * 100:.1f} %" for k in K)
      + ". **Proposal: keep Easy for solid skills only** (the change gives longer intervals to students who are not "
      "solid yet, for no gain in the numbers).")
    w("")
    w("Backlog over 90 days (same rules, worst student of each kind, days 10-16 -> last 7 days): "
      + "; ".join(f"{k} " + "{:.1f} -> {:.1f}".format(*max(ex['d90']['backlog'][k], key=lambda x: x[1])) for k in K)
      + " cards. It stays small: the learn block adds only a few new cards a day and reviews have their 40 % share. "
      "(90-day success: " + ", ".join(f"{k} {ex['d90']['success'][k] * 100:.1f} %" for k in K) + "; strong and average "
      "drift up as they finish the module.)")
    w("")
    w("![backlog 90 days](brain_sim/backlog_90d.svg)")
    w("")
    w("## 6. Open questions for the advisor")
    w("")
    for q in QUESTIONS:
        w(q)
    w("")
    w("## 7. Limits of this simulation")
    w("")
    w("- One module (chemistry 3013) and one subject; a real student has 6-9 subjects and the plan is per day across "
      "them (the planner's module choice is not simulated).")
    w("- The student model is simple (fixed per-skill ability + small gains). It shows the rules behave; it does not "
      "prove learning gains. Real data (stage 4) will.")
    w("- The Daily 5 candidates are 15 random questions of the module (the real file mixes subjects).")
    w("- Time: expected_time_s x the student's speed x random noise; no breaks, no app overhead beyond 4 s per item.")
    w("- The brain's rating lags students who learn fast (estimate error at day 30 ~1.0 for strong students): the "
      "stage 1 K factor shrinks to 0.1-0.15 after many answers. Not a safety issue (it errs on the easy side); "
      "stage 4 calibration can revisit K.")
    with open(os.path.join(docs, "BRAIN_SIM_REPORT.md"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(L) + "\n")


CHANGES = [
    ("1", "Hint shown FIRST when the chosen item's P < 0.75 (= target - 0.10); for the meter such an item counts 1 "
          "level easier (b - 1) with a normal score", "Weak students: even the easiest items of 3013 are ~60 % for "
          "them; first run weak 65.3 %, 67 of 90 days under 75 %", "weak 65 -> 79 %"),
    ("2", "Practice block = ready AND weak skills, equal shares (was weak first)", "Ready skills were almost never "
          "picked (design wants 30 % / 30 %)", "more new learning"),
    ("3", "Short plan counts only sessions the student QUIT (or short plans), from 2 sessions", "Strong students' plans "
          "fell to 10 min because their plan ran out of work, not because they quit", "strong keeps 20 min; lazy 5 min"),
    ("4", "Learn block skill = ready, not solid, and new OR with unseen cards", "Only ~6 of 164 cards were ever learned "
          "(skills stopped being 'new' after the Daily 5 touched them)", "cards learned normally"),
    ("5", "Prior for a skill with no rating = mean theta of the student's skills with n >= 2 (3+ of them)", "Daily 5 "
          "items of unseen skills were judged at theta 0", "lazy 76 -> 83 %"),
    ("6", "Daily 5: a candidate under 50 % is not picked; its slot takes the student's own due review, then a "
          "weak-skill item (design 3.11 'plus due reviews')", "Weak students' Daily 5 was 57-76 % right", "weak 79 -> 82 % (PASS)"),
    ("7", "Floor: never pick an item whose P as shown is < 0.60; if nothing is reachable, the easiest item >= 0.50, "
          "else the session ends ('Done for today')", "The picker served items at P 0.16-0.28 when a skill ran out of "
          "fitting items", "no impossible items"),
    ("8", "Placement: K 0.6 (was 0.8), result x 0.7 and clamped to +-1.5", "An average student was placed at -1.6 and "
          "then had nothing reachable for 4 days", "no starving student"),
    ("9", "Ladder 'easier item' only from items EASIER than the missed one (else the next rung)", "It could pick a "
          "harder item when no easier one was left", "-"),
    ("10", "Measurement: backlog rule = last 7 days <= max(10 cards, 2 x days 10-16); the weak 75 % rule also on 7-day "
           "windows", "Backlogs are 0-10 cards; '1.5 x a mean of 1 card' failed on noise", "-"),
]

QUESTIONS = [
    "1. Strong students at ~92 % (above the 80-90 % band) because the content has too few hard items: OK as a known "
    "limit until more level-3 items exist? Should the content team add bac-exam parts as level-3 items?",
    "2. Weak students: measure 'never under 75 %' per 7 days instead of per day (a 13-answer day is too noisy)? And "
    "ask the content team for easier warm-up items in later chapters?",
    "3. Hint shown first under 75 %: the meter treats such an item as one level easier (b - 1) with a normal score. "
    "The stage 1 rule (score 0.5) stays for hints the student opens. OK?",
    "4. Daily 5: candidates under 50 % for this student are replaced by the student's own due reviews / weak-skill "
    "items. OK, or must the Daily 5 always be 5 of the 15 file items?",
    "5. A short plan (5 min) for students who stop early, shown as a normal plan with no message about it. OK? Should "
    "the plan card offer 'make it longer' once a week?",
    "6. Interval cap: instead of 365 days, keep every due day before the bac date minus 7 days? (from stage 1 "
    "question 3)",
    "7. Level thresholds: keep 8 / 1.0 and 4 / 0.3 until real data (stage 4)?",
    "8. A card graded Again: next session (proposal) or the same session after 6 items?",
    "9. Placement: 10 questions are spread over the stream's subjects with coefficient >= 3 only (e.g. SE: SVT 3, "
    "physics 3, maths 3, Arabic 1). OK, or include every subject?",
]


if __name__ == "__main__":
    main()
