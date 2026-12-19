"""Builds docs/claude/ADVISOR_BUNDLE_BRAIN_STAGE34.md: ONE file for the advisor (19 Dec).

a) every brain SQL file from 166 on, in full, with its expected result (from the file's own header);
b) the founder steps (docs/claude/FOUNDER_BRAIN_STEPS.md, verbatim);
c) the stage 3+4 simulator report (BRAIN_SIM_REPORT.md section 11), the R2 cost note, the content team list.
The head (status + answers) is docs/claude/BUNDLE_HEAD_BRAIN_STAGE34.md, written by hand.
Run: python tools/brain/make_advisor_bundle.py
"""

from __future__ import annotations

import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DOCS = os.path.join(ROOT, "docs", "claude")
SQL = os.path.join(ROOT, "backend", "sql")

FILES = [  # (file, who runs it, state)
    ("166_BRAIN_MODE_TESTERS.sql", "founder", "RUN 19 Dec (early, accepted): testers | 2 | true"),
    ("166_ROLLBACK_BRAIN_MODE_TESTERS.sql", "NO (review only)", "not run"),
    ("167_BRAIN_BAC_COEFFICIENTS.sql", "founder", "RUN 19 Dec: 4 | 26 | 0 | true"),
    ("168_TEST_BRAIN_BAC_COEFFICIENTS.sql", "founder", "RUN 19 Dec: ALL 5 PASSED"),
    ("167_ROLLBACK_BRAIN_BAC_COEFFICIENTS.sql", "NO (review only)", "not run"),
    ("169_BRAIN_STAGE3.sql", "founder, after your review", "not run; local ALL 9 PASSED"),
    ("170_TEST_BRAIN_STAGE3.sql", "founder, after 169", "not run"),
    ("169_ROLLBACK_BRAIN_STAGE3.sql", "NO (review only)", "not run"),
    ("171_BRAIN_STAGE4.sql", "founder, after 169/170", "not run; local ALL 9 PASSED"),
    ("172_TEST_BRAIN_STAGE4.sql", "founder, after 171", "not run"),
    ("171_ROLLBACK_BRAIN_STAGE4.sql", "NO (review only)", "not run"),
    ("173_BRAIN_FOUNDER_NIGHTLY.sql", "founder, after 171/172", "not run; local ALL 4 PASSED"),
    ("174_TEST_BRAIN_FOUNDER_NIGHTLY.sql", "founder, after 173", "not run"),
    ("173_ROLLBACK_BRAIN_FOUNDER_NIGHTLY.sql", "NO (review only)", "not run"),
]


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def expected(text):
    """The 'Expected ...' lines of a SQL file's header comment."""
    out, on = [], False
    for line in text.splitlines():
        if not line.startswith("--"):
            if on:
                break
            continue
        body = line[2:].strip()
        if re.match(r"^Expected", body):
            on = True
        elif on and not line.startswith("--   ") and not line.startswith("--  "):
            on = False
        if on:
            out.append(body)
    return " ".join(out) or "(see the file header)"


def section(md, title_prefix):
    """The markdown section that starts with `## <title_prefix>` up to the next '## ' heading."""
    lines = md.splitlines()
    for i, l in enumerate(lines):
        if l.startswith("## " + title_prefix):
            j = i + 1
            while j < len(lines) and not lines[j].startswith("## "):
                j += 1
            return "\n".join(lines[i:j]).strip()
    return f"(section '{title_prefix}' not found)"


def main():
    parts = [read(os.path.join(DOCS, "BUNDLE_HEAD_BRAIN_STAGE34.md")).strip(), ""]

    parts += ["---", "", "# a) SQL, in the order the founder runs them", "",
              "| File | Who runs it | State | Expected result (from the file) |", "|---|---|---|---|"]
    for f, who, state in FILES:
        parts.append(f"| {f} | {who} | {state} | {expected(read(os.path.join(SQL, f))).replace('|', '¦')} |")
    parts += ["", "Local proof of all of them (throw-away Postgres, production chain + shim; every file run twice, its",
              "test twice, its rollback twice, the test after the rollback must FAIL, run again; old functions, the",
              "1.4.0 fingerprint and app_config checked after every step):", "",
              "```", read(os.path.join(DOCS, "BRAIN_STAGE4_LOCAL_RUN.log")).strip(), "```", ""]
    for f, _, _ in FILES:
        parts += [f"## {f}", "", "```sql", read(os.path.join(SQL, f)).strip(), "```", ""]

    parts += ["---", "", "# b) Founder steps (verbatim: docs/claude/FOUNDER_BRAIN_STEPS.md)", "",
              read(os.path.join(DOCS, "FOUNDER_BRAIN_STEPS.md")).strip().replace("\n# ", "\n## "), ""]

    sim = read(os.path.join(DOCS, "BRAIN_SIM_REPORT.md"))
    parts += ["---", "", "# c) Simulator report, stages 3 + 4 (BRAIN_SIM_REPORT.md section 11)", "",
              section(sim, "11.").replace("\n## ", "\n### "), "",
              "---", "", "# R2 cost (docs/claude/BRAIN_R2_COST.md)", "",
              read(os.path.join(DOCS, "BRAIN_R2_COST.md")).strip().replace("\n## ", "\n### ").replace("# Brain R2", "## Brain R2", 1), "",
              "---", "", "# Content team: what is still to do (docs/claude/CONTENT_REQUESTS_BRAIN.md)", "",
              read(os.path.join(DOCS, "CONTENT_REQUESTS_BRAIN.md")).strip().replace("\n## ", "\n### ").replace("# ", "## ", 1), ""]

    out = os.path.join(DOCS, "ADVISOR_BUNDLE_BRAIN_STAGE34.md")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(parts) + "\n")
    print(out, os.path.getsize(out), "bytes")


if __name__ == "__main__":
    main()
