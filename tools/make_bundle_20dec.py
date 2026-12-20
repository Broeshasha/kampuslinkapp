"""Builds docs/claude/ADVISOR_BUNDLE_20DEC.md: ONE file for the advisor (20 Dec), parts a-h, from the real files.

a) SQL 175/176 + rollback in full + local run log        b) SQL 181/182 + rollback in full + local run log
c) kl-push deploy (ADVISOR_KLPUSH_DEPLOY.md + the code diff since the deployed commit, tests excluded)
d) PR #3 full diff     e) PR #4 full diff     f) kampus-site PR #2: changed sentences before -> after
g) re-sim table (BRAIN_SIM_REPORT.md section 11.0)     h) founder steps (docs/claude/BUNDLE_20DEC_STEPS.md, by hand)
Head: docs/claude/BUNDLE_20DEC_HEAD.md (by hand). Needs git + gh (read only).
Run: python tools/make_bundle_20dec.py [--deployed <commit>]
"""

from __future__ import annotations

import html
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOCS = os.path.join(ROOT, "docs", "claude")
SQL = os.path.join(ROOT, "backend", "sql")
OUT = os.path.join(DOCS, "ADVISOR_BUNDLE_20DEC.md")


def read(path, missing=None):
    if not os.path.exists(path):
        if missing is not None:
            return missing
        raise SystemExit(f"missing: {path}")
    with open(path, encoding="utf-8") as f:
        return f.read()


def run(*cmd):
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8")
    if r.returncode != 0:
        raise SystemExit(f"failed: {' '.join(cmd)}\n{r.stderr}")
    return r.stdout


def expected(text):
    m = [l for l in text.splitlines()[:40] if re.search(r"(?i)expected", l)]
    return " / ".join(l.strip("- ").strip() for l in m) or "(see file header)"


def sql_block(name, who):
    text = read(os.path.join(SQL, name)).replace("\r\n", "\n")
    return (f"### `{name}`\n- Who runs it: **{who}**\n- Expected: {expected(text)}\n\n"
            f"```sql\n{text.rstrip()}\n```\n")


def section(title, body):
    return f"\n---\n\n# {title}\n\n{body.rstrip()}\n"


def sim_table():
    rep = read(os.path.join(DOCS, "BRAIN_SIM_REPORT.md"))
    m = re.search(r"^### 11\.0.*?(?=^### 11\.1)", rep, re.S | re.M)
    return m.group(0) if m else "(section 11.0 not found)"


def legal_sentences(diff):
    """Changed lines of the HTML diff, tags stripped, as before -> after pairs per file."""
    out, cur, minus, plus = [], None, [], []

    def flush():
        if minus or plus:
            out.append("**Before:**\n" + "\n".join(f"> {t}" for t in minus or ["(nothing)"]) +
                       "\n\n**After:**\n" + "\n".join(f"> {t}" for t in plus or ["(removed)"]) + "\n")
        minus.clear(), plus.clear()

    def clean(s):
        s = re.sub(r"<[^>]+>", " ", s)
        return re.sub(r"\s+", " ", html.unescape(s)).strip()

    for line in diff.splitlines():
        if line.startswith("diff --git"):
            flush()
            cur = line.split(" b/")[-1]
            out.append(f"\n### {cur}\n")
        elif line.startswith("@@") or not line[:1] in "+-" or line.startswith(("+++", "---")):
            flush()
        elif line.startswith("-"):
            t = clean(line[1:])
            if t:
                minus.append(t)
        elif line.startswith("+"):
            t = clean(line[1:])
            if t:
                plus.append(t)
    flush()
    return "\n".join(out)


def main():
    deployed = "a409fa2"
    if "--deployed" in sys.argv:
        deployed = sys.argv[sys.argv.index("--deployed") + 1]
    parts = [read(os.path.join(DOCS, "BUNDLE_20DEC_HEAD.md"))]

    a = "".join(sql_block(n, w) for n, w in [
        ("175_BRAIN_NOTIF_STATS.sql", "founder, only after your OK"),
        ("176_TEST_BRAIN_NOTIF_STATS.sql", "founder, right after 175"),
        ("175_ROLLBACK_BRAIN_NOTIF_STATS.sql", "NO (review only)")])
    a += "\n### Local run log (throw-away Postgres)\n```\n" + read(os.path.join(DOCS, "BRAIN_175_LOCAL_RUN.log")).rstrip() + "\n```\n"
    parts.append(section("a) SQL 175 / 176: push totals for the nightly bandit", a))

    b = "".join(sql_block(n, w) for n, w in [
        ("181_AUTOPILOT_ALERT_RELEASE.sql", "founder, only after your OK (before the kl-push deploy)"),
        ("182_TEST_AUTOPILOT_ALERT_RELEASE.sql", "founder, right after 181"),
        ("181_ROLLBACK_AUTOPILOT_ALERT_RELEASE.sql", "NO (review only)")])
    b += "\n### Local run log (throw-away Postgres)\n```\n" + read(
        os.path.join(DOCS, "AUTOPILOT_181_LOCAL_RUN.log"),
        missing="(log file not written yet: see 'Tests' in part c for the run summary)").rstrip() + "\n```\n"
    parts.append(section("b) SQL 181 / 182: an alert is not lost when Telegram fails", b))

    diff = run("git", "diff", deployed, "HEAD", "--", "backend/workers/kl-push", ":(exclude)backend/workers/kl-push/test")
    stat = run("git", "diff", "--stat", deployed, "HEAD", "--", "backend/workers/kl-push")
    c = read(os.path.join(DOCS, "BUNDLE_20DEC_KLPUSH.md"))
    c += "\n\n## The deploy note written with the fixes (ADVISOR_KLPUSH_DEPLOY.md)\n\n" + read(os.path.join(DOCS, "ADVISOR_KLPUSH_DEPLOY.md"))
    c += f"\n\n## Code diff since the deployed code (tests left out)\nThe 16 Dec deploy (Cloudflare version 98c6a2a4, GitHub run 49797810912) ran on commit 788da47; the last kl-push change before it is {deployed}, and kl-push is identical between the two.\n"
    c += f"\n## Diff {deployed}..HEAD\n```\n{stat.rstrip()}\n```\n```diff\n{diff.rstrip()}\n```\n"
    parts.append(section("c) The ONE kl-push deploy", c))

    parts.append(section("d) PR #3: brain_nightly.yml on main (full diff)",
                         "https://github.com/Broeshasha/kampuslinkapp/pull/3\n\n```diff\n" +
                         run("gh", "pr", "diff", "3", "--repo", "Broeshasha/kampuslinkapp").rstrip() + "\n```"))
    parts.append(section("e) PR #4: autopilot fixes 1 + 2 + heartbeat reader (full diff)",
                         "https://github.com/Broeshasha/kampuslinkapp/pull/4\n\n```diff\n" +
                         run("gh", "pr", "diff", "4", "--repo", "Broeshasha/kampuslinkapp").rstrip() + "\n```"))
    parts.append(section("f) kampus-site PR #2: legal pages, changed sentences (before -> after)",
                         "https://github.com/Broeshasha/kampus-site/pull/2 (HTML tags removed below; the full diff is on "
                         "the PR)\n" + legal_sentences(run("gh", "pr", "diff", "2", "--repo", "Broeshasha/kampus-site"))))
    parts.append(section("g) Brain re-sim after Q1 + Q2 (BRAIN_SIM_REPORT.md 11.0)", sim_table()))
    parts.append(section("h) Founder steps for all of the above, in order", read(os.path.join(DOCS, "BUNDLE_20DEC_STEPS.md"))))

    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(parts))
    print(OUT, os.path.getsize(OUT), "bytes")


if __name__ == "__main__":
    main()
