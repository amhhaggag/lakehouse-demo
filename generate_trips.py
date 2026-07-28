#!/usr/bin/env python3
"""
Generate a large, realistic NYC-style taxi-trip CSV for the lakehouse demo.

Standard library only — no pandas, no faker, nothing to install.

Usage:
    python3 generate_trips.py                       # 5,000,000 rows -> data/trips_5m.csv
    python3 generate_trips.py 1000000               # fewer rows, same file
    python3 generate_trips.py 5000000 data/big.csv  # explicit output path
    python3 generate_trips.py --force               # regenerate even if it exists

The data is deterministic (fixed seed), so every run produces byte-identical
output and the numbers quoted in DEMO.md always match.

Shape of the data — chosen so the demo queries actually say something:
  * pickup zones are Pareto-weighted, so GROUP BY produces a real ranking
  * fare is correlated with distance (plus a base fare and noise)
  * card trips tip ~10-30%; cash trips almost never tip
  * pickups follow a daily rush-hour curve across a 90-day window,
    which gives ~90 daily Iceberg partitions and makes pruning visible
"""

import os
import random
import sys
import time
from datetime import datetime, timedelta

# --------------------------------------------------------------------------
# Configuration
# --------------------------------------------------------------------------
SEED = 20260728
DEFAULT_ROWS = 5_000_000
DEFAULT_OUT = "data/trips_5m.csv"

START_DAY = datetime(2026, 4, 1)
DAYS = 90                       # 2026-04-01 .. 2026-06-29

BATCH = 50_000                  # rows built in memory before one write()
PROGRESS_EVERY = 500_000

HEADER = (
    "trip_id,vendor,pickup_zone,dropoff_zone,passenger_count,"
    "trip_distance,fare_amount,tip_amount,payment_type,pickup_ts\n"
)

# Zone name -> relative popularity. Deliberately skewed (Pareto-ish).
ZONES = [
    ("Midtown",           220),
    ("Downtown",          180),
    ("Upper East Side",   140),
    ("Upper West Side",   120),
    ("JFK Airport",        95),
    ("Financial District", 85),
    ("Harlem",             70),
    ("Brooklyn Heights",   65),
    ("LaGuardia Airport",  60),
    ("Williamsburg",       55),
    ("Astoria",            45),
    ("Long Island City",   40),
    ("Bronx Park",         28),
    ("Flushing",           25),
    ("Staten Island",      12),
]
ZONE_NAMES = [z for z, _ in ZONES]
ZONE_WEIGHTS = [w for _, w in ZONES]

# Airport trips are long; everything else is short-to-medium.
AIRPORTS = {"JFK Airport", "LaGuardia Airport"}

VENDORS = ["CityCab", "MetroRide", "YellowLine", "BoroTaxi"]
VENDOR_WEIGHTS = [40, 30, 20, 10]

PAYMENT_TYPES = ["card", "cash", "wallet"]
PAYMENT_WEIGHTS = [68, 24, 8]

PASSENGER_COUNTS = [1, 2, 3, 4, 5, 6]
PASSENGER_WEIGHTS = [58, 22, 9, 6, 3, 2]

# Hour-of-day weights: morning + evening rush peaks, quiet overnight.
HOURS = list(range(24))
HOUR_WEIGHTS = [
    12, 7, 5, 4, 4, 8,        # 00-05
    22, 55, 88, 76, 58, 60,   # 06-11
    66, 63, 60, 68, 82, 96,   # 12-17
    90, 74, 58, 46, 34, 20,   # 18-23
]


def human(nbytes: float) -> str:
    for unit in ("B", "KB", "MB", "GB"):
        if nbytes < 1024 or unit == "GB":
            return f"{nbytes:.1f} {unit}"
        nbytes /= 1024
    return f"{nbytes:.1f} GB"


def count_lines(path: str) -> int:
    """Fast line count without loading the file into memory."""
    total = 0
    with open(path, "rb") as fh:
        while True:
            chunk = fh.read(1024 * 1024)
            if not chunk:
                break
            total += chunk.count(b"\n")
    return total


def _cum(weights):
    """Cumulative weights — precomputed once so random.choices() stays O(log n)."""
    total, out = 0, []
    for w in weights:
        total += w
        out.append(total)
    return out


ZONE_CUM = _cum(ZONE_WEIGHTS)
VENDOR_CUM = _cum(VENDOR_WEIGHTS)
PAYMENT_CUM = _cum(PAYMENT_WEIGHTS)
PASSENGER_CUM = _cum(PASSENGER_WEIGHTS)
HOUR_CUM = _cum(HOUR_WEIGHTS)

# Pre-rendered "YYYY-MM-DD" strings for the 90-day window.
DAY_STRINGS = [(START_DAY + timedelta(days=d)).strftime("%Y-%m-%d") for d in range(DAYS)]
# Pre-rendered zero-padded 00..59 / 00..23, so no strftime call per row.
TWO = [f"{n:02d}" for n in range(60)]


def generate(rows: int, out_path: str) -> None:
    rnd = random.Random(SEED)
    choices, uniform, random_ = rnd.choices, rnd.uniform, rnd.random
    randrange = rnd.randrange

    out_dir = os.path.dirname(out_path)
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)

    started = time.time()
    written = 0

    with open(out_path, "w", buffering=1024 * 1024) as fh:
        fh.write(HEADER)

        while written < rows:
            n = min(BATCH, rows - written)

            # Sample each column in bulk — one C-level call instead of n per column.
            pickups = choices(ZONE_NAMES, cum_weights=ZONE_CUM, k=n)
            dropoffs = choices(ZONE_NAMES, cum_weights=ZONE_CUM, k=n)
            vendors = choices(VENDORS, cum_weights=VENDOR_CUM, k=n)
            payments = choices(PAYMENT_TYPES, cum_weights=PAYMENT_CUM, k=n)
            riders = choices(PASSENGER_COUNTS, cum_weights=PASSENGER_CUM, k=n)
            hours = choices(HOURS, cum_weights=HOUR_CUM, k=n)
            days = choices(DAY_STRINGS, k=n)

            buf = []
            append = buf.append

            for i in range(n):
                pickup = pickups[i]
                dropoff = dropoffs[i]
                if dropoff == pickup:
                    # Nudge instead of resampling — keeps the pass branch-cheap.
                    dropoff = ZONE_NAMES[(ZONE_NAMES.index(pickup) + 1) % len(ZONE_NAMES)]

                # Distance: airport legs are long, inner-city legs are short.
                if pickup in AIRPORTS or dropoff in AIRPORTS:
                    distance = round(uniform(8.0, 24.0), 2)
                else:
                    distance = round(uniform(0.4, 9.5), 2)

                # Fare: $3.00 flag drop + $2.85/mile + noise, floored at $3.50.
                fare = round(max(3.00 + distance * 2.85 + uniform(-1.5, 4.0), 3.50), 2)

                payment = payments[i]
                if payment == "cash":
                    # Cash riders almost never record a tip.
                    tip = round(fare * uniform(0.0, 0.05), 2) if random_() < 0.08 else 0.0
                else:
                    tip = round(fare * uniform(0.10, 0.30), 2)

                append(
                    f"{written + i + 1},{vendors[i]},{pickup},{dropoff},{riders[i]},"
                    f"{distance},{fare:.2f},{tip:.2f},{payment},"
                    f"{days[i]} {TWO[hours[i]]}:{TWO[randrange(60)]}:{TWO[randrange(60)]}\n"
                )

            fh.write("".join(buf))
            written += n

            if written % PROGRESS_EVERY == 0 or written == rows:
                pct = written * 100.0 / rows
                elapsed = time.time() - started
                print(f"    {written:>10,} / {rows:,} rows  ({pct:5.1f}%)  {elapsed:6.1f}s",
                      flush=True)

    size = os.path.getsize(out_path)
    elapsed = time.time() - started
    print()
    print(f"    file      : {out_path}")
    print(f"    rows      : {rows:,} (+ 1 header line)")
    print(f"    size      : {human(size)} ({size:,} bytes)")
    print(f"    window    : {START_DAY:%Y-%m-%d} .. "
          f"{START_DAY + timedelta(days=DAYS - 1):%Y-%m-%d} ({DAYS} days)")
    print(f"    generated : {elapsed:.1f}s")


def main() -> int:
    argv = [a for a in sys.argv[1:] if a != "--force"]
    force = "--force" in sys.argv

    rows = int(argv[0]) if len(argv) > 0 else int(os.environ.get("ROWS", DEFAULT_ROWS))
    out_path = argv[1] if len(argv) > 1 else os.environ.get("CSV_PATH", DEFAULT_OUT)

    if os.path.exists(out_path) and not force:
        existing = count_lines(out_path)
        if existing == rows + 1:
            size = os.path.getsize(out_path)
            print(f"==> {out_path} already has {rows:,} rows ({human(size)}) — skipping.")
            print("    Use --force to regenerate.")
            return 0
        print(f"==> {out_path} exists but has {existing - 1:,} rows "
              f"(want {rows:,}) — regenerating.")

    print(f"==> Generating {rows:,} taxi trips -> {out_path}")
    generate(rows, out_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
