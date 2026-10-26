"""Read the clickstream topic and land it in bronze as partitioned Parquet.

Delivery guarantee: AT LEAST ONCE. Each batch is written to bronze (and its
rejects to the dead letter queue) before the Kafka offset is committed, so a
crash between the two re-reads and re-writes that batch; nothing is lost, and
duplicates are removed downstream on `event_id`.

Partitioning: by `event_time` (when it happened), not `emitted_at` (when it was
sent). Analysis asks "what happened on day D"; a late event must land in its
real day even if it arrives tomorrow. The cost: an old partition can receive
new files, so readers must not assume a past day is closed.

Validation: every event is checked against `clickstream.schema.json`, chosen by
its `schema_version`, and its timestamps must parse (the date we partition by
is computed at write time, so an unparseable one would crash the batch on every
restart). An event that fails goes to the DLQ with the raw payload, the reason
and the time; it never stops the flow and is never dropped.

Files: a batch is flushed when it reaches BATCH rows or when its oldest row has
waited MAX_WAIT seconds, not on every idle poll, so a quiet stream does not
produce one tiny file per second.

Environment:
    CONSUMER_GROUP   required, e.g. clickstream-group7
    BUCKET           e.g. gs://data-engineering-i2-group7 (omit to keep files local)
    BATCH            rows per file, default 500
    MAX_WAIT         seconds a row may wait before a partial batch is flushed, default 60
    KAFKA_BOOTSTRAP  default localhost:9092
"""
import json
import os
import subprocess
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd
from confluent_kafka import Consumer
from jsonschema import Draft202012Validator, FormatChecker

BOOTSTRAP = os.environ.get("KAFKA_BOOTSTRAP", "localhost:9092")
TOPIC = os.environ.get("KAFKA_TOPIC", "clickstream")
GROUP = os.environ["CONSUMER_GROUP"]
BUCKET = os.environ.get("BUCKET", "")
BATCH = int(os.environ.get("BATCH", "500"))
MAX_WAIT = float(os.environ.get("MAX_WAIT", "60"))
STAGING = Path(os.environ.get("STAGING", tempfile.mkdtemp(prefix="clickstream-")))

SCHEMAS = {
    1: Draft202012Validator(
        json.loads((Path(__file__).parent / "clickstream.schema.json").read_text()),
        format_checker=FormatChecker(),
    )
}

consumer = Consumer({
    "bootstrap.servers": BOOTSTRAP,
    "group.id": GROUP,
    "auto.offset.reset": "earliest",
    "enable.auto.commit": False,
})
consumer.subscribe([TOPIC])


def validate(raw: bytes) -> dict:
    """Return the event, or raise ValueError saying why it is rejected."""
    try:
        event = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise ValueError(f"not JSON: {exc}") from exc
    if not isinstance(event, dict):
        raise ValueError("not a JSON object")
    validator = SCHEMAS.get(event.get("schema_version"))
    if validator is None:
        raise ValueError(f"unknown schema_version {event.get('schema_version')!r}")
    errors = sorted(validator.iter_errors(event), key=str)
    if errors:
        raise ValueError("; ".join(e.message for e in errors[:3]))
    for field in ("event_time", "emitted_at"):  # "format": "date-time" is only enforced if rfc3339-validator is installed
        try:
            parsed = pd.to_datetime(event[field], format="mixed", utc=True)
        except (ValueError, TypeError) as exc:
            raise ValueError(f"{field} is not a date-time: {event[field]!r}") from exc
        if pd.isna(parsed):  # "", "NaT", "nan" parse to NaT without raising, then vanish in groupby("dt")
            raise ValueError(f"{field} is not a date-time: {event[field]!r}")
    return event


def write(rows: list[dict], prefix: str, time_field: str) -> None:
    """One Parquet file per day under <prefix>/dt=YYYY-MM-DD/, then upload."""
    df = pd.DataFrame(rows)
    if "items" in df:  # nested list: kept as its JSON text so the column has one type
        df["items"] = df["items"].map(lambda v: json.dumps(v) if isinstance(v, list) else None)
    df["dt"] = pd.to_datetime(df[time_field], format="mixed", utc=True).dt.strftime("%Y-%m-%d")
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%f")
    for dt, part in df.groupby("dt"):
        folder = STAGING / prefix / f"dt={dt}"
        folder.mkdir(parents=True, exist_ok=True)
        path = folder / f"part-{stamp}.parquet"
        part.drop(columns=["dt"]).to_parquet(path, index=False)
        if BUCKET:
            subprocess.run(["gcloud", "storage", "cp", "--no-user-output-enabled", str(path),
                            f"{BUCKET}/{prefix}/dt={dt}/{path.name}"], check=True)
        print(f"  wrote {len(part):4d} rows  {prefix}/dt={dt}/{path.name}")


def flush(good: list[dict], bad: list[dict]) -> None:
    if good:
        write(good, "bronze/clickstream", "event_time")
    if bad:
        write(bad, "bronze/_dlq/clickstream", "rejected_at")
        print(f"  {len(bad)} row(s) sent to the dead letter queue")
    if good or bad:
        consumer.commit(asynchronous=False)  # only after the files exist: at least once


def main() -> None:
    print(f"reading {TOPIC} from {BOOTSTRAP} as {GROUP} -> {BUCKET or STAGING}")
    good, bad = [], []
    oldest = None  # monotonic time the first pending row arrived
    while True:
        # Before poll(): commit() commits the consumer's position, and after poll()
        # that position is past a message not yet in good/bad, which would be lost.
        if oldest is not None and time.monotonic() - oldest >= MAX_WAIT:
            flush(good, bad)
            good, bad, oldest = [], [], None
        msg = consumer.poll(1.0)
        if msg is None:
            continue
        if msg.error():
            print(f"  kafka error: {msg.error()}")
            continue
        if oldest is None:
            oldest = time.monotonic()
        try:
            good.append(validate(msg.value()))
        except ValueError as exc:
            bad.append({
                "raw": msg.value().decode("utf-8", errors="replace"),
                "reason": str(exc),
                "rejected_at": datetime.now(timezone.utc).isoformat(),
                "topic": msg.topic(), "partition": msg.partition(), "offset": msg.offset(),
            })
        if len(good) + len(bad) >= BATCH:
            flush(good, bad)
            good, bad, oldest = [], [], None


if __name__ == "__main__":
    main()
