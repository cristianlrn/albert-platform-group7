# Ingestion failure modes

What each of the three paths into bronze does when something goes wrong.
Tested on 2026-10-13 against the local company stack and
`gs://data-engineering-i2-group7`.

| Path | Code | Writes to | Guarantee |
|---|---|---|---|
| Connector (7 required streams + 2) | [`ingestion/connector/`](../ingestion/connector/) | `bronze/postgres/<stream>/` | at least once |
| Hand-written extractor (`orders`) | [`ingestion/extract_orders.py`](../ingestion/extract_orders.py) | `bronze/extractor/orders/` | at least once |
| Kafka consumer (`clickstream`) | [`ingestion/consume_clickstream.py`](../ingestion/consume_clickstream.py) | `bronze/clickstream/`, rejects to `bronze/_dlq/clickstream/` | at least once |

## Coverage

| Failure | Handled? | By what | What happens if it occurs |
|---|---|---|---|
| **New rows** | Yes | Inclusive cursors (`order_date`, `order_id`, `review_id`, `address_id`); full refresh for `product`, `customer_shipping` | Arrive on the next run. Measured: second connector run moved 22 `orders`, 1 `order_items`, 1 `review` |
| **Updates** | **Partly** | Full-refresh streams see them (`product` prices, `customer_shipping` defaults) | **Incremental streams do not.** Exercise 1: an update to `orders` that left `order_date` unchanged never arrived. Silver keeps the stale value until a full re-sync. Fix if it matters: CDC (wal_level is already logical) |
| **Deletes** | **Not handled** | — | A deleted row stays in bronze, and in silver, for ever. Only CDC would see it (exercise 1 step B saw the `DELETE`); full-refresh streams show it only by comparing two snapshots, which nobody does yet |
| **Source down** | Yes, bounded | `connect_with_retry`: 5 attempts, 1/2/4/8 s backoff, then exit non-zero | Tested with a wrong port: 3 attempts, then `giving up after 3 attempts`. No partial file, cursor untouched, so the next run resumes safely. Nothing alerts anyone yet (lesson 7) |
| **Kafka down** | Partly | librdkafka reconnects on its own | The consumer waits; no data lost because offsets were not committed. Nothing alerts |
| **Malformed row** | Yes | JSON Schema [`clickstream.schema.json`](../ingestion/clickstream.schema.json) per `schema_version`, DLQ | Tested: 3 broken events (not JSON / missing `p_id` and `price` / `schema_version` 2) landed in `bronze/_dlq/clickstream/` with raw payload, reason, time and offset; the consumer kept running and wrote the good events around them. A valid-looking event with an unparseable `event_time` used to pass the schema (date-time format not enforced without `rfc3339-validator`) and crash every restart; it is now rejected to the DLQ too. Tested with `"yesterday"` and `""` (an empty string parses to NaT without an error and was silently dropped at write time) |
| **Schema change (source table)** | Partly | Connector builds its SELECT from `information_schema` minus exclusions | A **new column** is picked up automatically (and lands in bronze: someone must check it is not a secret). A **renamed or dropped column** breaks silver models, not ingestion. The extractor's explicit column list fails loudly instead |
| **Schema change (event)** | Yes | `schema_version` routing | An unknown version goes to the DLQ instead of polluting bronze. Supporting it means adding a schema file |
| **Duplicate after a restart** | Accepted, not prevented | Offsets committed after write; cursor saved after upload | Exercise 1: killing the consumer between write and commit duplicated exactly the 5 rows of that batch. Extractor: the boundary date is re-read every run (11–25 rows). Silver deduplicates |
| **Duplicate `event_id` from the producer** | **Not handled** | — | Found on 2026-10-13: the load generator draws `event_id` from a **seeded** RNG, so after a producer restart it re-issued **118 IDs for different events** (different `event_time`). Deduplicating on `event_id` alone would delete real events. Silver must dedupe on `(event_id, event_time)` |
| **Credential expires** | **Not handled** | — | Postgres password: connection fails, retries, exits. `gcloud` user token: uploads fail with 401, the extractor exits before saving its cursor, so nothing is skipped. Nobody is notified |
| **Run crashes after upload, before cursor save** | Yes | State written last | The next run re-reads the same window: duplicates, never a gap |

## Where the credentials live

| Credential | Where | Who can read it | In the repo? |
|---|---|---|---|
| Postgres (`postgres` / `postgres`, local container) | `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, `PGPASSWORD` environment variables of the shell running the job, from an untracked `.env` | Whoever runs the job on that machine | **No.** `.env` is in `.gitignore`; only `.env.example` (no values) is committed |
| Google Cloud (uploads) | The user's `gcloud` login on the machine running the job (`~/.config/gcloud`) | That user | **No** |
| Long-lived keys (HMAC, service-account JSON) | **None created** | — | — |

No HMAC key or service-account key exists for this platform: there is nothing
to revoke. When lesson 7 schedules these jobs, they get their own service account
with `roles/storage.objectCreator` on `bronze/`, and this table changes.

## Replication slots

None left open. The exercise slot `cdc_cl` was dropped (`SELECT count(*) FROM
pg_replication_slots` → 0).
