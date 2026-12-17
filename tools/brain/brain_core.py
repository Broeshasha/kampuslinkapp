"""Fhemt Brain V1, stage 1: the pure engines (Python reference).

Spec: docs/claude/BRAIN_V1_SPEC.md. The Dart side is lib/brain/ and both pass tools/brain/vectors/*.json.
Standard library only. No network, no database, no clock: every function takes "today" as a brain day.

Brain day = whole days since 2024-01-01 in the phone's LOCAL calendar (0 = 2024-01-01).
"""

from __future__ import annotations

import base64
import json
import math
import struct
from datetime import date

# ---------------------------------------------------------------------------
# Common helpers
# ---------------------------------------------------------------------------

DAY_EPOCH = date(2024, 1, 1)


def brain_day(d: date) -> int:
    """Local calendar date -> brain day."""
    return (d - DAY_EPOCH).days


def round_half_up(x: float) -> int:
    """floor(x + 0.5). Same in Dart ((x + 0.5).floor()); Python's round() is banker's rounding, so never use it."""
    return int(math.floor(x + 0.5))


def _clamp(x, lo, hi):
    return lo if x < lo else hi if x > hi else x


M31 = 2147483647  # 2^31 - 1


def hash31(text: str) -> int:
    """h = (h * 31 + byte) mod (2^31 - 1) over the UTF-8 bytes; 0 -> 1. Exact with doubles (Dart web safe).
    Spec 8.1 (also used by the bac cap spread, 3.2)."""
    h = 0
    for byte in text.encode("utf-8"):
        h = (h * 31 + byte) % M31
    return h or 1


# ---------------------------------------------------------------------------
# Skill meter (Elo), spec section 1
# ---------------------------------------------------------------------------

THETA_MIN, THETA_MAX = -4.0, 4.0
FAIR_SOURCES = ("night_battle", "challenge")


def b_from_difficulty(difficulty) -> float:
    """Content difficulty 1/2/3 -> b = -1/0/+1. Missing or odd values count as 2 (b = 0)."""
    return {1: -1.0, 2: 0.0, 3: 1.0}.get(difficulty, 0.0)


def p_success(theta: float, b: float) -> float:
    return 1.0 / (1.0 + math.exp(-(theta - b)))


K_MIN = 0.1  # floor of the meter's K (stage 1 value; the simulator may try others: simulate.py --set-k-min)


def k_factor(n: float) -> float:
    return max(K_MIN, 0.4 / (1.0 + 0.05 * n))


def answer_score(correct: bool, hint_used: bool) -> float:
    if not correct:
        return 0.0
    return 0.5 if hint_used else 1.0


def source_weight(source) -> float:
    return 0.5 if source in FAIR_SOURCES else 1.0


def elo_update(theta: float, n: float, b: float, score: float, weight: float = 1.0):
    """One answer. Returns (theta', n'). K uses n BEFORE this answer; n grows by the weight (0.5 or 1)."""
    p = p_success(theta, b)
    theta2 = _clamp(theta + weight * k_factor(n) * (score - p), THETA_MIN, THETA_MAX)
    return theta2, n + weight


# ---------------------------------------------------------------------------
# Levels + readiness, spec section 2
# ---------------------------------------------------------------------------

LEVELS = ("new", "learning", "getting_there", "solid")
LEVEL_RANK = {name: i for i, name in enumerate(LEVELS)}


def skill_level(theta: float, n: float) -> str:
    if n < 2:
        return "new"
    if n >= 8 and theta >= 1.0:
        return "solid"
    if n >= 4 and theta >= 0.3:
        return "getting_there"
    return "learning"


def is_ready(prereqs, states, known_skills=None) -> bool:
    """Ready to learn = every prerequisite at least 'getting_there'.

    states: {skill_id: (theta, n)}; a skill without state is 'new'.
    known_skills: if given, prerequisites not in it are ignored (data errors must not block a skill).
    """
    for p in prereqs:
        if known_skills is not None and p not in known_skills:
            continue
        st = states.get(p)
        level = skill_level(st[0], st[1]) if st else "new"
        if LEVEL_RANK[level] < LEVEL_RANK["getting_there"]:
            return False
    return True


# ---------------------------------------------------------------------------
# Memory engine: FSRS-6, spec section 3
# ---------------------------------------------------------------------------

FSRS6_DEFAULT_W = (
    0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722, 0.1666, 0.796,
    1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425, 0.0912, 0.0658, 0.1542,
)
DESIRED_RETENTION = 0.9
MAX_INTERVAL = 36500
S_MIN = 0.001
AGAIN, HARD, GOOD, EASY = 1, 2, 3, 4
GRADE_NAMES = {"again": AGAIN, "hard": HARD, "good": GOOD, "easy": EASY}

DEFAULT_EXPECTED_TIME_S = 30.0
TIME_CAP_MS = 600_000
SLOW_FACTOR = 2.0  # very slow: time > 2 x expected
FAST_FACTOR = 0.5  # fast: time <= 0.5 x expected


def grade_from_answer(correct: bool, hint_used: bool, time_ms, expected_time_s, level: str) -> int:
    """level = the skill's level BEFORE this answer is counted by the Elo meter."""
    if not correct:
        return AGAIN
    exp = expected_time_s if expected_time_s and expected_time_s > 0 else DEFAULT_EXPECTED_TIME_S
    t = min(time_ms or 0, TIME_CAP_MS)
    if hint_used or t > SLOW_FACTOR * exp * 1000.0:
        return HARD
    if t > 0 and t <= FAST_FACTOR * exp * 1000.0 and level == "solid":
        return EASY
    return GOOD


class Fsrs:
    def __init__(self, w=FSRS6_DEFAULT_W, retention=DESIRED_RETENTION, max_interval=MAX_INTERVAL):
        if len(w) != 21:
            raise ValueError("FSRS-6 needs 21 parameters")
        self.w = tuple(float(x) for x in w)
        self.retention = retention
        self.max_interval = max_interval
        self.decay = -self.w[20]
        self.factor = 0.9 ** (1.0 / self.decay) - 1.0

    # -- formulas -----------------------------------------------------------
    def retrievability(self, t: float, s: float) -> float:
        return (1.0 + self.factor * t / s) ** self.decay

    def init_stability(self, g: int) -> float:
        return max(self.w[g - 1], S_MIN)

    def init_difficulty_raw(self, g: int) -> float:
        return self.w[4] - math.exp(self.w[5] * (g - 1)) + 1.0

    def init_difficulty(self, g: int) -> float:
        return _clamp(self.init_difficulty_raw(g), 1.0, 10.0)

    def next_difficulty(self, d: float, g: int) -> float:
        delta = -self.w[6] * (g - 3)
        d2 = d + (10.0 - d) * delta / 9.0
        d3 = self.w[7] * self.init_difficulty_raw(EASY) + (1.0 - self.w[7]) * d2
        return _clamp(d3, 1.0, 10.0)

    def recall_stability(self, d: float, s: float, r: float, g: int) -> float:
        hard = self.w[15] if g == HARD else 1.0
        easy = self.w[16] if g == EASY else 1.0
        return s * (1.0 + math.exp(self.w[8]) * (11.0 - d) * s ** (-self.w[9])
                    * (math.exp((1.0 - r) * self.w[10]) - 1.0) * hard * easy)

    def forget_stability(self, d: float, s: float, r: float) -> float:
        long_term = (self.w[11] * d ** (-self.w[12]) * ((s + 1.0) ** self.w[13] - 1.0)
                     * math.exp((1.0 - r) * self.w[14]))
        short_term = s / math.exp(self.w[17] * self.w[18])
        return min(long_term, short_term)

    def short_term_stability(self, s: float, g: int) -> float:
        inc = math.exp(self.w[17] * (g - 3 + self.w[18])) * s ** (-self.w[19])
        if g >= HARD:
            inc = max(inc, 1.0)
        return s * inc

    def interval_days(self, s: float) -> int:
        raw = s / self.factor * (self.retention ** (1.0 / self.decay) - 1.0)
        return _clamp(round_half_up(raw), 1, self.max_interval)

    # -- one review ---------------------------------------------------------
    def review(self, card, g: int, today: int, card_id=None, bac_day=None):
        """card: dict {id,s,d,due,last,reps,lapses} or None for a never-reviewed card.

        Returns (new_card, interval_days). Again -> interval 0 (due today; the picker shows it in the NEXT session).
        bac_day (brain day, an estimate): Hard/Good/Easy due days go through bac_cap_due (spec 3.2).
        """
        if card is None:
            s2 = self.init_stability(g)
            d2 = self.init_difficulty(g)
            reps, lapses = 1, 0
            cid = card_id
        else:
            s, d = card["s"], card["d"]
            t = max(0, today - card["last"])
            if t < 1:
                s2 = self.short_term_stability(s, g)
            else:
                r = self.retrievability(t, s)
                s2 = self.forget_stability(d, s, r) if g == AGAIN else self.recall_stability(d, s, r, g)
            d2 = self.next_difficulty(d, g)
            reps = card["reps"] + 1
            lapses = card["lapses"] + (1 if (g == AGAIN and t >= 1) else 0)
            cid = card.get("id", card_id)
        s2 = max(s2, S_MIN)
        ivl = 0 if g == AGAIN else self.interval_days(s2)
        if ivl > 0 and bac_day is not None:
            ivl = bac_cap_due(cid if cid is not None else 0, today + ivl, today, bac_day) - today
        out = {"id": cid, "s": s2, "d": d2, "due": today + ivl, "last": today, "reps": reps, "lapses": lapses}
        return out, ivl


# ---------------------------------------------------------------------------
# Bac cap + spread (advisor 17 Dec), spec section 3.2
# ---------------------------------------------------------------------------

BAC_CAP_DAYS = 14      # no due day after (bac day - 14)
BAC_SPREAD_DAYS = 35   # capped cards are spread over the 5 weeks before the cap day ...
BAC_SPREAD_MIN_DAYS = 21  # ... and never fewer than 3 weeks
BAC_LAST_DUE_DAYS = 3  # advisor 17 Dec (evening): never a due day after (bac day - 3)


def bac_cap_due(card_id, due: int, today: int, bac_day) -> int:
    """A due day after the cap day (bac day - 14) moves to a fixed day of the spread window before the cap day.

    cap = bac_day - 14. Window = [lo, cap], lo = max(cap - 34, min(cap - 20, today + (cap - today + 1) // 2)):
    the 5 weeks before the cap day; when the cap day is only 5-10 weeks away the window starts at half of the time
    left (so a card is not pulled much closer), but it never gets shorter than 3 weeks. Day = lo + hash31(str(card_id)) mod (cap - lo + 1): fixed per
    card, spread over cards. No change when there is no bac day, when the due day is not after the cap day, or when
    today is already inside the window (today >= cap - 34): that review WAS the card's last one before the bac
    (but even then never a due day after bac day - 3, see below).
    """
    if bac_day is None:
        return due
    cap = bac_day - BAC_CAP_DAYS
    if due <= cap:
        return due
    if today < cap - BAC_SPREAD_DAYS + 1:
        lo = max(cap - BAC_SPREAD_DAYS + 1, min(cap - BAC_SPREAD_MIN_DAYS + 1, today + (cap - today + 1) // 2))
        return lo + hash31(str(card_id)) % (cap - lo + 1)
    # advisor 17 Dec (evening): inside the window (and in bac mode) the card keeps its normal interval, but no due
    # day after (bac day - 3). A later due day moves to a fixed day of [max(today + 1, bac day - 13), bac day - 3]
    # (spread, so the cards do not all land on bac day - 3). Nothing changes in the last 3 days.
    last = bac_day - BAC_LAST_DUE_DAYS
    if due <= last or today >= last:
        return due
    lo = max(today + 1, bac_day - BAC_CAP_DAYS + 1)
    return lo + hash31(str(card_id)) % (last - lo + 1)


def apply_bac_cap(cards, today: int, bac_day):
    """The bac date was set or edited: re-cap every card (changed in place). Returns the changed ids, sorted.
    Only moves due days earlier; a later bac date leaves cards as they are (they reschedule at their next review)."""
    changed = []
    for c in cards:
        d = bac_cap_due(c["id"], c["due"], today, bac_day)
        if d != c["due"]:
            c["due"] = d
            changed.append(c["id"])
    return sorted(changed)


# ---------------------------------------------------------------------------
# Boxes <-> FSRS, spec section 4
# ---------------------------------------------------------------------------

BOX_STABILITY = (0.5, 1.0, 3.0, 7.0, 14.0)
BOX_DELAY_DAYS = (0, 1, 3, 7, 14)  # box 1 was 10 minutes = same day


def migrate_box(card_id, box: int, due_day, last_day=None, today=0, reps=None, lapses=None):
    """One-time move of a Leitner card. due_day None (never scheduled) -> today."""
    b = _clamp(int(box), 1, 5)
    due = today if due_day is None else due_day
    last = last_day if last_day is not None else max(0, due - BOX_DELAY_DAYS[b - 1])
    return {
        "id": card_id, "s": BOX_STABILITY[b - 1], "d": 5.0, "due": due, "last": last,
        "reps": reps if reps is not None else b - 1,
        "lapses": lapses if lapses is not None else 0,
    }


def box_from_interval(days: int) -> int:
    """FSRS interval (due day - review day) -> the box number old app versions read."""
    if days <= 0:
        return 1
    if days < 3:
        return 2
    if days < 7:
        return 3
    if days < 14:
        return 4
    return 5


def pull_skill_cards(cards, card_skill, missed_skill, today):
    """A wrong quiz answer on missed_skill: that skill's reviewed cards due after tomorrow come back tomorrow.

    cards: list of card dicts (changed in place). card_skill: {card_id: skill_id}. Returns the changed ids, sorted.
    FSRS stability/difficulty are NOT changed; only the due day moves.
    """
    changed = []
    for c in cards:
        if card_skill.get(c["id"]) == missed_skill and c["due"] > today + 1:
            c["due"] = today + 1
            changed.append(c["id"])
    return sorted(changed)


# ---------------------------------------------------------------------------
# Packed card memory format v1 (brain_card_memory.mem, format = 1), spec section 5
# ---------------------------------------------------------------------------

PACK_VERSION = 1
MAX_PACKED_B64 = 65536


def _varint(n: int, out: bytearray):
    if n < 0:
        raise ValueError("varint must be >= 0")
    while True:
        byte = n & 0x7F
        n >>= 7
        if n:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            return


def _read_varint(buf: bytes, i: int):
    n, shift = 0, 0
    while True:
        byte = buf[i]
        i += 1
        n |= (byte & 0x7F) << shift
        if not byte & 0x80:
            return n, i
        shift += 7


def _u16(x: int) -> int:
    return _clamp(int(x), 0, 0xFFFF)


def pack_cards(cards) -> str:
    out = bytearray([PACK_VERSION])
    items = sorted(cards, key=lambda c: c["id"])
    _varint(len(items), out)
    prev = 0
    for k, c in enumerate(items):
        if c["id"] < 0 or (k > 0 and c["id"] == prev):
            raise ValueError("negative or duplicate card id")
        _varint(c["id"] - prev, out)
        prev = c["id"]
        out += struct.pack("<fHHH", c["s"], _u16(round_half_up(c["d"] * 1000.0)), _u16(c["due"]), _u16(c["last"]))
        _varint(int(c["reps"]), out)
        _varint(int(c["lapses"]), out)
    text = base64.b64encode(bytes(out)).decode("ascii")
    if len(text) > MAX_PACKED_B64:
        raise ValueError("packed card memory over 64 KB")
    return text


def unpack_cards(text: str):
    buf = base64.b64decode(text)
    if not buf or buf[0] != PACK_VERSION:
        raise ValueError("unknown card memory format")
    count, i = _read_varint(buf, 1)
    cards, prev = [], 0
    for _ in range(count):
        delta, i = _read_varint(buf, i)
        prev += delta
        s, d, due, last = struct.unpack_from("<fHHH", buf, i)
        i += 10
        reps, i = _read_varint(buf, i)
        lapses, i = _read_varint(buf, i)
        cards.append({"id": prev, "s": s, "d": d / 1000.0, "due": due, "last": last, "reps": reps, "lapses": lapses})
    if i != len(buf):
        raise ValueError("trailing bytes in card memory")
    return cards


# ---------------------------------------------------------------------------
# Skill state jsonb v1 (brain_skill_state.state), spec section 6
# ---------------------------------------------------------------------------

SKILL_STATE_VERSION = 1
MAX_SKILL_STATE_BYTES = 60000  # the table allows 65536; keep a margin


def encode_skill_state(skills, extra=None) -> dict:
    """skills: {skill_id: (theta, n, last_day)}. extra: other top-level keys (kept as they are)."""
    obj = dict(extra or {})
    obj["v"] = SKILL_STATE_VERSION
    obj["s"] = {k: [round_half_up(t * 10000.0) / 10000.0, n, int(last)] for k, (t, n, last) in sorted(skills.items())}
    if len(json.dumps(obj, separators=(",", ":"), ensure_ascii=False).encode("utf-8")) > MAX_SKILL_STATE_BYTES:
        raise ValueError("skill state over the size cap")
    return obj


def decode_skill_state(obj):
    """Returns (skills, extra). Unknown version -> ValueError (the phone then keeps its own state)."""
    if not isinstance(obj, dict) or obj.get("v") != SKILL_STATE_VERSION:
        raise ValueError("unknown skill state version")
    skills = {}
    for k, val in (obj.get("s") or {}).items():
        skills[k] = (float(val[0]), float(val[1]), int(val[2]))
    extra = {k: v for k, v in obj.items() if k not in ("v", "s")}
    return skills, extra
