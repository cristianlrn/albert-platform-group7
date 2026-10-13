"""Connector stand-in: syncs the streams declared in streams.json into bronze.

Why not Airbyte: route 1 needs 8 GB of RAM for Airbyte alone (our machines have
8 GB in total) and route 2 needs an HMAC key on a service account, which the
shared class project does not let us create. This script plays the connector's
role with the same contract: declared streams, a sync mode and cursor per
stream, and excluded columns enforced *at extraction*. The SELECT is built from
the table's real columns minus the exclusions, so a secret column is never
read, let alone written to bronze; a newly added column is picked up, an
excluded one never is.

Every row gets `_extracted_at` (UTC), the equivalent of `_airbyte_extracted_at`.
Delivery guarantee: at least once (inclusive cursors; state saved after data).

    BUCKET=gs://data-engineering-i2-group7 python ingestion/connector/sync.py
"""
import json
import os
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd
import psycopg

CONFIG = json.loads((Path(__file__).parent / "streams.json").read_text())
BUCKET = os.environ["BUCKET"]
NOW = datetime.now(timezone.utc)


def connect() -> psycopg.Connection:
    for attempt in range(1, 6):
        try:
            return psycopg.connect(connect_timeout=5)
        except psycopg.OperationalError as exc:
            if attempt == 5:
                sys.exit(f"source unreachable after 5 attempts: {exc}")
            time.sleep(2 ** (attempt - 1))


def state_path(stream: str) -> str:
    return f"{BUCKET}/_state/connector/{stream}.cursor"


def read_state(stream: str) -> str | None:
    r = subprocess.run(["gcloud", "storage", "cat", state_path(stream)], capture_output=True, text=True)
    return r.stdout.strip() or None if r.returncode == 0 else None


def columns(cur, table: str) -> list[str]:
    cur.execute("SELECT column_name FROM information_schema.columns "
                "WHERE table_schema = 'public' AND table_name = %s ORDER BY ordinal_position", (table,))
    excluded = set(CONFIG["excluded_columns"].get(table, []))
    return [c for (c,) in cur.fetchall() if c not in excluded]


def sync(cur, stream: str, spec: dict) -> None:
    cols = columns(cur, stream)
    sql, params = f"SELECT {', '.join(cols)} FROM {stream}", ()
    cursor = read_state(stream) if spec["mode"] == "incremental_append" else None
    if cursor is not None:
        sql += f" WHERE {spec['cursor']} >= %s"
        params = (cursor,)
    cur.execute(sql, params)
    df = pd.DataFrame(cur.fetchall(), columns=[c.name for c in cur.description])
    df["_extracted_at"] = NOW
    rel = f"bronze/postgres/{stream}/ingest_date={NOW:%Y-%m-%d}/{stream}-{NOW:%Y%m%dT%H%M%S}.parquet"
    local = Path(tempfile.mkdtemp()) / "part.parquet"
    df.to_parquet(local, index=False)
    subprocess.run(["gcloud", "storage", "cp", "--no-user-output-enabled", str(local), f"{BUCKET}/{rel}"], check=True)
    if spec["mode"] == "incremental_append" and len(df):
        subprocess.run(["gcloud", "storage", "cp", "-", state_path(stream)],
                       input=str(df[spec["cursor"]].max()), text=True, check=True, capture_output=True)
    how = spec["mode"] + (f" {spec['cursor']} >= {cursor}" if cursor else "")
    print(f"{stream:18} {len(df):>8} rows  [{how}]  {len(cols)} columns")


def main() -> None:
    with connect() as conn, conn.cursor() as cur:
        for stream, spec in CONFIG["streams"].items():
            sync(cur, stream, spec)


if __name__ == "__main__":
    main()
