"""Incremental extractor for `orders`: plain SQL through psycopg, no ORM.

Cursor: `order_date`, compared with >= (inclusive). The boundary date is re-read
on every run, on purpose. A strict > would lose any order inserted later on the
same date, and `order_date` is a DATE shared by ~100 orders a day. Delivery
guarantee: at least once; silver deduplicates on `order_id`.
Blind spots, by construction: an update that does not change `order_date` and
a delete are never seen (see docs/ingestion-failure-modes.md).

State: the cursor lives next to the data, in `<BUCKET>/_state/orders.cursor`
(or ./_state locally), and is written only after the data file is uploaded, so
a crash re-reads a window instead of skipping one.

Credentials: from the environment only (PGHOST, PGPORT, PGDATABASE, PGUSER,
PGPASSWORD, read natively by libpq). Nothing is in this file.

    BUCKET=gs://data-engineering-i2-group7 python ingestion/extract_orders.py
"""
import os
import subprocess
import sys
import tempfile
import time
from datetime import date, datetime, timezone
from pathlib import Path

import pandas as pd
import psycopg

TABLE = "orders"
CURSOR_COLUMN = "order_date"
COLUMNS = "order_id, buyer_id, discount_id, payment_id, order_date"  # explicit, never SELECT *
BUCKET = os.environ.get("BUCKET", "")
LOCAL = Path(os.environ.get("LOCAL_DIR", "_local_bronze"))
STATE = f"{BUCKET}/_state/extractor/{TABLE}.cursor" if BUCKET else str(LOCAL / "_state" / f"{TABLE}.cursor")
MAX_ATTEMPTS = int(os.environ.get("MAX_ATTEMPTS", "5"))


def gcloud(*args: str, check: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(["gcloud", "storage", *args], capture_output=True, text=True, check=check)


def read_cursor() -> str | None:
    if BUCKET:
        result = gcloud("cat", STATE, check=False)
        return result.stdout.strip() or None if result.returncode == 0 else None
    return Path(STATE).read_text().strip() if Path(STATE).exists() else None


def write_cursor(value: str) -> None:
    if BUCKET:
        subprocess.run(["gcloud", "storage", "cp", "-", STATE], input=value, text=True,
                       check=True, capture_output=True)
    else:
        Path(STATE).parent.mkdir(parents=True, exist_ok=True)
        Path(STATE).write_text(value)


def connect_with_retry() -> psycopg.Connection:
    """Retry with a doubling delay (1, 2, 4, 8 s...), then give up loudly."""
    for attempt in range(1, MAX_ATTEMPTS + 1):
        try:
            return psycopg.connect(connect_timeout=5)  # parameters come from PG* variables
        except psycopg.OperationalError as exc:
            if attempt == MAX_ATTEMPTS:
                sys.exit(f"giving up after {MAX_ATTEMPTS} attempts: {exc}")
            delay = 2 ** (attempt - 1)
            print(f"connection failed ({exc.__class__.__name__}), retry {attempt}/{MAX_ATTEMPTS - 1} in {delay}s")
            time.sleep(delay)


def main() -> None:
    cursor = read_cursor()
    sql = f"SELECT {COLUMNS} FROM {TABLE}"
    params: tuple = ()
    if cursor:
        sql += f" WHERE {CURSOR_COLUMN} >= %s"
        params = (date.fromisoformat(cursor),)
    with connect_with_retry() as conn, conn.cursor() as cur:
        cur.execute(sql + f" ORDER BY {CURSOR_COLUMN}", params)
        df = pd.DataFrame(cur.fetchall(), columns=[c.name for c in cur.description])
    if df.empty:
        print(f"{TABLE}: nothing at or after {cursor}")
        return

    ingest_date = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    name = f"{TABLE}-{datetime.now(timezone.utc):%Y%m%dT%H%M%S}.parquet"
    rel = f"bronze/extractor/{TABLE}/ingest_date={ingest_date}/{name}"
    staging = Path(tempfile.mkdtemp()) / name
    df.to_parquet(staging, index=False)
    if BUCKET:
        gcloud("cp", "--no-user-output-enabled", str(staging), f"{BUCKET}/{rel}")
    else:
        (LOCAL / rel).parent.mkdir(parents=True, exist_ok=True)
        staging.replace(LOCAL / rel)

    new_cursor = str(df[CURSOR_COLUMN].max())
    write_cursor(new_cursor)  # after the data: a crash re-reads, never skips
    print(f"{TABLE}: {len(df)} rows ({'full' if not cursor else f'>= {cursor}'}) -> {rel}; cursor {new_cursor}")


if __name__ == "__main__":
    main()
