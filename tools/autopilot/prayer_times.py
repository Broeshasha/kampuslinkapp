"""Maghrib times for Algiers, school year 2026-27.

Pure Python, no third-party packages. Sunset uses the standard NOAA solar
calculator equations (Spencer/NOAA "General Solar Position" formulas with the
Julian-century form used in the NOAA spreadsheet).

Run:  python tools/autopilot/prayer_times.py
Writes tools/autopilot/data/maghrib_algiers_2026_27.json
"""
import datetime as dt
import json
import math
import os

# Algiers (Alger centre)
ALGIERS_LAT = 36.7538
ALGIERS_LON = 3.0588
TZ_HOURS = 1  # Algeria: UTC+1 all year, no DST
TZ_NAME = "Africa/Algiers"

# Maghrib = astronomical sunset + MAGHRIB_OFFSET_MIN, then rounded UP to the
# next whole minute (never show Maghrib early). The official Algiers timetable
# of the Ministry of Religious Affairs and Wakfs (marw.gov.dz, calendar 1448 AH,
# media/calendrier/1448/Alger.pdf) is sunset + a safety margin (ihtiyat);
# 3 minutes + round-up matches it exactly on 17 of 19 checked days, the other
# two are off by 1 minute (see test_prayer_times.py).
MAGHRIB_OFFSET_MIN = 3

# Sun's apparent altitude at sunset: -0.833 deg (refraction 34' + semi-diameter 16').
SUNSET_ALTITUDE_DEG = -0.833

START = dt.date(2026, 9, 1)
END = dt.date(2027, 8, 31)

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_PATH = os.path.join(HERE, "data", "maghrib_algiers_2026_27.json")


def _julian_day(d: dt.date) -> float:
    """Julian day at 0h UT of date d."""
    return d.toordinal() + 1721424.5


def _sun_params(jd: float):
    """Return (declination_deg, equation_of_time_min) at Julian day jd (NOAA)."""
    t = (jd - 2451545.0) / 36525.0
    l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)) % 360.0
    m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
    e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
    mr = math.radians(m)
    c = (math.sin(mr) * (1.914602 - t * (0.004817 + 0.000014 * t))
         + math.sin(2 * mr) * (0.019993 - 0.000101 * t)
         + math.sin(3 * mr) * 0.000289)
    true_long = l0 + c
    omega = 125.04 - 1934.136 * t
    app_long = true_long - 0.00569 - 0.00478 * math.sin(math.radians(omega))
    seconds = 21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))
    eps0 = 23.0 + (26.0 + seconds / 60.0) / 60.0
    eps = eps0 + 0.00256 * math.cos(math.radians(omega))
    decl = math.degrees(math.asin(math.sin(math.radians(eps)) * math.sin(math.radians(app_long))))
    y = math.tan(math.radians(eps / 2.0)) ** 2
    l0r = math.radians(l0)
    eot = 4.0 * math.degrees(
        y * math.sin(2 * l0r)
        - 2 * e * math.sin(mr)
        + 4 * e * y * math.sin(mr) * math.cos(2 * l0r)
        - 0.5 * y * y * math.sin(4 * l0r)
        - 1.25 * e * e * math.sin(2 * mr))
    return decl, eot


def sunset_minutes(d: dt.date, lat: float = ALGIERS_LAT, lon: float = ALGIERS_LON,
                   tz_hours: float = TZ_HOURS) -> float:
    """Sunset in minutes after local midnight (float). Two iterations for accuracy."""
    jd0 = _julian_day(d)
    # first guess: 18:00 local
    minutes = 18 * 60.0
    for _ in range(3):
        jd = jd0 + (minutes - tz_hours * 60.0) / 1440.0
        decl, eot = _sun_params(jd)
        latr, declr = math.radians(lat), math.radians(decl)
        cos_ha = ((math.sin(math.radians(SUNSET_ALTITUDE_DEG)) - math.sin(latr) * math.sin(declr))
                  / (math.cos(latr) * math.cos(declr)))
        ha = math.degrees(math.acos(max(-1.0, min(1.0, cos_ha))))
        solar_noon = 720.0 - 4.0 * lon - eot + tz_hours * 60.0
        minutes = solar_noon + 4.0 * ha
    return minutes


def maghrib_minutes(d: dt.date, **kw) -> float:
    return sunset_minutes(d, **kw) + MAGHRIB_OFFSET_MIN


def fmt_hhmm(minutes: float, round_up: bool = False) -> str:
    """Format HH:MM; nearest minute, or the next whole minute if round_up."""
    m = int(math.ceil(minutes - 1e-9)) if round_up else int(math.floor(minutes + 0.5))
    return f"{m // 60:02d}:{m % 60:02d}"


def maghrib_hhmm(d: dt.date) -> str:
    return fmt_hhmm(maghrib_minutes(d), round_up=True)


def wilaya_shift_minutes(lon: float) -> float:
    """Minutes to ADD to Algiers times for a place at longitude `lon`.

    Places east of Algiers see sunset earlier (negative shift).
    Longitude-only approximation; ignores latitude (fine for +/- a few minutes
    in the north, less exact in the far south).
    """
    return (ALGIERS_LON - lon) * 4.0


def build_table(start: dt.date = START, end: dt.date = END) -> dict:
    days = {}
    d = start
    while d <= end:
        days[d.isoformat()] = maghrib_hhmm(d)
        d += dt.timedelta(days=1)
    return {"tz": TZ_NAME, "offset_min": MAGHRIB_OFFSET_MIN, "days": days}


def main():
    table = build_table()
    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    with open(OUT_PATH, "w", encoding="utf-8", newline="\n") as f:
        json.dump(table, f, indent=1, ensure_ascii=False)
        f.write("\n")
    print(f"wrote {OUT_PATH} ({len(table['days'])} days)")


if __name__ == "__main__":
    main()
