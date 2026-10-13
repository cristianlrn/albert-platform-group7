# ADR-0002: Land bronze as one snappy Parquet file per table, partitioned by ingestion date

- **Status:** accepted
- **Date:** 2026-10-13
- **Author:** Cristian Larrain
- **Lesson:** L02

## Context

Bronze must hold the legacy export (27 tables, 206 MB of CSV) **exactly as it
arrived**, in the group bucket in `europe-west1`. Lesson 3 will add more
deliveries to the same layout (batch extracts, a stream, a CDC log), so the
layout must accept repeated loads without rewriting what is already there.

Facts we measured ourselves in exercise 1, on `order_items` (408,560 rows):

| Measure | Value |
|---|---|
| CSV → Parquet (snappy) | 10.4 MB → 3.5 MB, **2.9× smaller** |
| Partitioned by order day, 3 years | **1,096 files, 26.4 MB**: 7.4× *larger* than one file |
| One month by `dt` against `dt` + `p_id` | 31 against 8,649 objects (279×), 0.37 against 32.7 MB (88×), query 308 against 1,041 ms (3.4×), bytes processed identical |
| Writes for those 8,680 small files | $0.043, 32× a month of storing everything |

Landing the whole export with every column read as text gives 27 files and
**110 MB of Parquet against 206 MB of CSV** (1.9×).

## Options considered

| Option | For | Against |
|---|---|---|
| **Keep the CSVs as delivered** | Byte-for-byte original; no tooling | 1.9× larger; no schema; every reader re-parses and re-guesses types (phone numbers lose their leading zero in pandas) |
| **Parquet, partitioned by business date (`order_date`)** | Prunes date-filtered queries | Only fits tables that have a date (orders, payment, shipment); 1,096 partitions of ~24 KB for `order_items` (7.4× size blow-up we measured); a late correction rewrites an old partition, which breaks "never modified" |
| **Parquet, partitioned by `dt` + `p_id`** | — | 279× the objects, 88× the bytes, 3.4× slower, same bytes billed (measured) |
| **Parquet, partitioned by ingestion date (chosen)** | Every delivery is a new, append-only partition: nothing already landed is ever rewritten; one file per table per delivery stays big (MBs); same layout for every table and for lesson 3's incremental loads | Does not prune by business date: a query on "August orders" reads the whole delivery. That is acceptable, because consumers never query bronze; silver is where business dates get modelled |

**Codec:** snappy, the default we measured (2.9× on `order_items`). zstd would
compress about a third more, but snappy is faster to read and the gain is worth
less than a cent a month at this volume.

## Criteria

- **Fidelity (the bronze promise):** ingestion-date keeps every delivery
  untouched. Every column is stored as **text**, so nothing is reinterpreted.
  Only pandas' unnamed index column is renamed (`Unnamed: 0` → `_csv_index`),
  because BigQuery rejects that name; its values are kept.
- **Small-files cost:** at most one file per table per delivery, not thousands.
- **Readability:** BigQuery reads it as external tables, with hive partitioning
  on `ingest_date`.
- **Cost:** 110 MB in Standard storage costs about $0.002 a month, and 27 writes
  a delivery cost almost nothing.

## Decision

`gs://<group-bucket>/bronze/legacy_csv/<table>/ingest_date=YYYY-MM-DD/<table>.parquet`,
snappy-compressed, every column stored as a string, written by
[`ingestion/legacy_csv/land_bronze.py`](../../ingestion/legacy_csv/land_bronze.py).

## Consequences

- **Cheap:** appending a new delivery, re-reading exactly what arrived on a given
  day, typing and deduplicating once in silver.
- **Awkward:** every column is a string, so silver must cast types. A business-date
  filter on bronze scans the whole delivery.
- **What would force a rewrite:** deliveries so large that one file per table
  passes about 1 GB (then split files inside the partition), or a consumer that
  must query bronze by business date (that is a sign it belongs in silver).
- **Sensitive data:** `customer.pwd` and `payment_details.card_no` / `cvv` are in
  bronze because they were in the export. Access is restricted (see
  [`infra/iam.md`](../../infra/iam.md)). Lesson 3 decides to stop ingesting them
  at the source.
