# ADR-0003: Incremental batch for the database, streaming for the clickstream, CDC deferred

- **Status:** accepted
- **Date:** 2026-10-13
- **Author:** Cristian Larrain
- **Lesson:** L03

## Context

Bronze was filled by hand in L02. Three sources now have to land without a
person in the loop:

- the company **PostgreSQL** (`wal_level=logical`, about 100 new orders a
  simulated day), whose seven tables `orders`, `order_items`, `review`,
  `product_reviews`, `product`, `customer_shipping` and `shipping_details`
  feed lessons 4 and 5;
- the **Kafka `clickstream` topic** (3 partitions, about one event a second
  locally);
- the same database's **change log**, for updates and deletes.

Constraints: freshness of one day is enough for reports and the ML table
(ADR-0001). Our laptops have **8 GB of RAM**, and Airbyte alone needs 8 GB
(route 1). The shared class project **refuses `iam.serviceAccounts.create`**,
so no HMAC key for Airbyte Cloud (route 2). Secrets (`pwd`, `card_no`, `cvv`)
must never reach bronze.

Our own measurements (exercise 1):

| Measure | Value |
|---|---|
| Kafka consumer killed between write and commit | 112 rows, 107 distinct: **5 duplicates** = the killed batch |
| `orders`, cursor `order_date >=`, nothing changed | **11 rows** re-read (the boundary date) |
| Same, after an `UPDATE` that does not touch `order_date` | updated row **absent** |
| Same with strict `>` | 0 rows, but loses rows inserted later on the boundary date |
| CDC slot after INSERT + UPDATE + DELETE | all **3** changes in the log, **664 bytes** retained |

## Options considered

| Source | Option | For | Against |
|---|---|---|---|
| PostgreSQL | **Airbyte (incremental)** | Managed retries, UI, column deselection | Does not fit in 8 GB (route 1); needs a long-lived HMAC key we cannot create (route 2) |
| PostgreSQL | **CDC (logical slot / Debezium)** | Sees updates **and deletes** | One more always-on process; a forgotten slot retains WAL; nobody downstream needs sub-day freshness yet |
| PostgreSQL | **Incremental batch, own connector (chosen)** | Fits our machines; exclusions enforced in the SELECT; inclusive cursors only cost duplicates | Blind to updates that don't move the cursor, and to deletes |
| Clickstream | Batch dump of the topic | Simple | Topic retention can expire before the dump; events are append-only facts, so a stream costs nothing extra |
| Clickstream | **Streaming consumer (chosen)** | Natural for an event log; at least once by committing after write | Small files at low volume |

## Decision

- **PostgreSQL → incremental batch**, by our connector stand-in
  (`ingestion/connector/`): incremental append on `orders` (`order_date`),
  `order_items` (`order_id`), `review` and `product_reviews` (`review_id`),
  `shipping_details` (`address_id`); full refresh on `product` and
  `customer_shipping`, the two tables whose rows are *updated* in place
  (prices, stock, default address). Cursors are inclusive (`>=`).
  `pwd`, `card_no`, `cvv` and `expiry_date` are excluded at extraction.
- **`orders` also by a hand-written extractor** (`ingestion/extract_orders.py`,
  psycopg, plain SQL), the course's reference path, into `bronze/extractor/`.
- **Clickstream → streaming consumer**, partitioned by `event_time`,
  schema-validated, with a DLQ.
- **CDC: rejected for now**, recorded as the upgrade path for `orders`.

## Consequences

- **Delivery guarantee: at least once everywhere.** We chose duplicates over
  losses: a duplicate is removable in silver (`order_id` for a row re-read after
  a restart; `(event_id, event_time)` for events, because the producer reuses
  `event_id` after a restart), a lost order is not recoverable. The twin orders
  of the legacy export are a different case: they have different `order_id`s and
  need a business key (see the star sketch).
- **Known blind spots:** updates on incremental streams, and all deletes. A
  cancelled or corrected order stays wrong in silver. If finance needs that, we
  switch `orders` to CDC: one slot, read daily, with a WAL-retention alert.
- **Bronze has three shapes:** connector files carry `_extracted_at`; extractor
  files do not; clickstream has its own columns. The data dictionary says which
  is which.
- **What would force a change:** a requirement fresher than a day, a need to see
  deletes, or a table too big for a daily full refresh of `product` (currently
  42,858 rows).
