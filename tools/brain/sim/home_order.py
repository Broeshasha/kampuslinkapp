"""Python mirror of the Home order rules, for the simulator ONLY (never app code).

SimpleRulesRanker.baseSlot / rank (lib/data/home/shelves/shelf_ranker.dart, "For you" chip, no server hints) and
BrainShelfRanker (lib/data/home/shelves/brain_shelf_ranker.dart, stage 3a), rule by rule. A shelf is a dict
{id, kind, subject}. Kinds use the Dart enum names (hero, event, quickPicks, ...).
"""

from __future__ import annotations

MAX_MOVE = 3


def base_slot(s, evening, new_student=False):
    k = s["kind"]
    return {
        "hero": 0, "spotlight": 0.5 if new_student else 5.5, "event": 0.7 if evening else 8, "quickPicks": 1,
        "channels": 2 if s.get("unread") else 11, "tallCards": 3, "listRows": 4, "continueRow": 5,
        "readyToLearn": 6, "reviewSoon": 7, "progress": 9, "bacPapers": 10, "friendsLeague": 12, "saved": 12.5,
        "seasonal": 13, "legacy": 14,
    }[k]


def simple_rank(shelves, evening, new_student=False):
    """SimpleRulesRanker.rank without hints / filters: base slot, the list order breaks ties."""
    order = {s["id"]: base_slot(s, evening, new_student) + i / 1000 for i, s in enumerate(shelves)}
    return sorted(shelves, key=lambda s: order[s["id"]])


def review_lift(due):
    return 3 if due >= 10 else 2 if due >= 4 else 1 if due >= 1 else 0


def is_video(s):
    return s["id"].startswith("video") or str(s.get("embed") or "").startswith("video")


def _move(simple, evening, due, weak_subjects, weak):
    at = {s["id"]: i for i, s in enumerate(simple)}
    target = {s["id"]: float(at[s["id"]]) for s in simple}
    if weak and weak_subjects:
        def movable(s):
            return s.get("subject") is not None and s["kind"] not in ("hero", "event", "reviewSoon")
        subj = [s for s in simple if movable(s)]

        def rank_of(s):
            return weak_subjects.index(s["subject"]) if s["subject"] in weak_subjects else len(weak_subjects)
        srt = sorted(subj, key=lambda s: (rank_of(s), at[s["id"]]))
        for i in range(len(subj)):
            s = srt[i]
            slot = at[subj[i]["id"]]
            a = at[s["id"]]
            target[s["id"]] = float(min(max(slot, a - MAX_MOVE), a + MAX_MOVE)) + i / 1000
    lift = review_lift(due)
    if lift > 0:
        hero_at = 1 if simple[0]["kind"] == "hero" else 0
        for s in simple:
            if s["kind"] != "reviewSoon":
                continue
            a = at[s["id"]]
            target[s["id"]] = min(max(a - lift, hero_at), a) - 0.5

    def pinned(s):
        return s["kind"] == "hero" or (evening and s["kind"] == "event")
    free = sorted([s for s in simple if not pinned(s)], key=lambda s: (target[s["id"]], at[s["id"]]))
    out = list(free)
    for s in simple:
        if pinned(s):
            out.insert(min(max(at[s["id"]], 0), len(out)), s)
    return out


def safe(simple, out, evening):
    if len(out) != len(simple):
        return False
    pos = {s["id"]: j for j, s in enumerate(out)}
    for i, s in enumerate(simple):
        j = pos.get(s["id"])
        if j is None or abs(j - i) > MAX_MOVE:
            return False
        if s["kind"] == "hero" and j != i:
            return False
        if evening and s["kind"] == "event" and j != i:
            return False
    return True


def brain_rank(shelves, evening, due, weak_subjects, videos=False, new_student=False):
    """BrainShelfRanker.rank on the "For you" chip. Returns (order, which: 'full' | 'no_weak' | 'simple')."""
    simple = [s for s in simple_rank(shelves, evening, new_student) if videos or not is_video(s)]
    if len(simple) < 2:
        return simple, "simple"
    for full in (True, False):
        out = _move(simple, evening, due, weak_subjects, weak=full)
        if safe(simple, out, evening):
            return out, "full" if full else "no_weak"
    return simple, "simple"
