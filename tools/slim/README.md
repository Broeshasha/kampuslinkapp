# tools/slim: the database autopilot

- For the founder: `docs/claude/AUTOPILOT_RUNBOOK.md`. For engineers: `docs/claude/AUTOPILOT_INTERFACE.md`.
- `autopilot.py` night run and undo, `core.py` engine, `skills/` one file per skill, `watch.py` kl-push heartbeat + key end date, `rehearse.py` full rehearsal on a copy.
- Tests: `python -m unittest tools/slim/test_slim.py` (needs PostgreSQL and gpg; long). Rehearsal with made-up data: `python tools/slim/rehearse.py --demo`.
- Needs only Python's standard library, psql and gpg. No pip package.
