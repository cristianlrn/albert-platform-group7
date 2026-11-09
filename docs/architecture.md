# Architecture

> Updated at the end of every lesson. This is the diagram we present at the oral defence.
> Current as of **2026-11-09** (after L10, see the change log).

## Context

Albert's Marketplace is a European online beauty marketplace whose shop,
analysts and exports all share one PostgreSQL database. Analysts need reliable
revenue and sales reports, and the ML team needs a clean, tested daily table of
units sold per product, per country, per day to forecast demand. Daily
freshness is enough for both. The platform must not load the shop's database,
must keep history, and must keep personal and payment data out of analysts'
reach (GDPR). A small team runs it on Google Cloud, within a student budget.

## Target architecture, as built

```mermaid
flowchart LR
  subgraph Source["Source: Albert's Marketplace"]
    pg[("PostgreSQL<br/>marketplace")]
    kafka[["Kafka<br/>clickstream"]]
    csv[/"Legacy CSV export<br/>27 files"/]
  end
  subgraph Lake["Cloud Storage · gs://data-engineering-i2-group7 · europe-west1"]
    bronze[("Bronze<br/>legacy_csv · postgres · extractor · clickstream<br/>snappy Parquet · lifecycle 90/365 d")]
    dlq[("bronze/_dlq<br/>rejected events")]
  end
  subgraph WH["BigQuery · warehouse_group7"]
    native[("Native tables<br/>copies of bronze (text)<br/>fct_order_lines · mv_daily_demand<br/>50 MiB billed cap per query")]
  end
  subgraph DBT["BigQuery · dbt_airflow · dbt build: 14 models, 47 tests"]
    stg["Staging views (7)<br/>one fix per defect"] --> inter["Intermediate views (2)"] --> gold[("Gold tables (5)<br/>fct_daily_demand · fct_order_items<br/>dim_product · dim_country · dim_date")]
  end
  csv -.->|"land_bronze.py (one-off)"| bronze
  pg -->|"connector: incremental batch<br/>no pwd, card_no, cvv"| bronze
  pg -->|"extract_orders.py<br/>cursor order_date, inclusive"| bronze
  kafka -->|"consume_clickstream.py<br/>at least once"| bronze
  kafka -->|"invalid events"| dlq
  bronze -->|"native load (L04)"| native
  native --> stg
  gold --> bi["Analysts / BI"]
  gold --> ml["ML team"]
  air["Airflow DAG marketplace_daily<br/>daily, retries, failure alert (a log line today)"] -->|"runs the dbt image<br/>date tag, never latest"| DBT
  tf["Terraform<br/>state in a versioned GCS bucket"] -.->|"declares"| Lake
  tf -.->|"declares"| WH
  tf -.->|"declares"| DBT
```

Dotted lines: Terraform declares the bucket and the datasets. A failed dbt test stops the gold tables from being replaced: readers keep the last good build.
Technologies are chosen in [ADR-0001](adr/0001-target-architecture.md).

## Layers

| Layer | What lands here | What it guarantees | Who reads it |
|---|---|---|---|
| Bronze | Extracts exactly as delivered, duplicates included, every column as text, in `gs://data-engineering-i2-group7/bronze/` ([dictionary](data-dictionary.md)); secret columns dropped by the connector, except in the legacy export (`bronze/legacy_csv/`), which still holds them (see [governance](governance.md)) | Nothing that arrived is lost, and it is never modified | The platform's own jobs only |
| Warehouse | Native BigQuery copies of bronze, the base table `fct_order_lines` (partitioned by month, clustered by product) and the materialised view `mv_daily_demand` | One cost model: on demand, capped at 50 MiB billed per query ([ADR-0004](adr/0004-warehouse-pricing.md)) | The dbt job, and us |
| Silver (dbt staging and intermediate views) | One row per real order (the twin rule `order_id <= 111322`), typed columns, one fix per named defect, passwords and card data absent | One agreed version of each fact | Data engineers |
| Gold (dbt tables) | Tables that answer a named question, e.g. `fct_daily_demand` (product × delivery country × day) | Ready to use without further cleaning; the grain is tested ([acceptance criteria](acceptance-criteria.md)) | Analysts, BI, ML team |

## Decisions

| ADR | Decision |
|---|---|
| [0001](adr/0001-target-architecture.md) | Two tiers: Cloud Storage bronze, BigQuery silver and gold |
| [0002](adr/0002-bronze-layout.md) | Bronze as snappy Parquet, one file per table, partitioned by `ingest_date` |
| [0003](adr/0003-ingestion-modes.md) | Incremental batch for Postgres, streaming for clickstream, CDC deferred |
| [0004](adr/0004-warehouse-pricing.md) | BigQuery on demand, with a per-query bytes cap |
| [0005](adr/0005-materialisations.md) | Views for staging and intermediate, tables for gold marts |
| [0006](adr/0006-image-tags.md) | Date tags on Docker Hub, three-tag retention |
| [0007](adr/0007-idempotency.md) | Idempotency by full rebuild, not by merge |
| [0008](adr/0008-remote-state.md) | Terraform state in a versioned GCS bucket |
| [0009](adr/0009-cost-attribution.md) | Caps where cost escapes, labels, a ledger, a budget alert still to obtain |
| [0010](adr/0010-data-classification.md) | Classify the columns, grant on the class (exercised, not enforced here: [governance.md](governance.md) section 6) |

## Change log

| Lesson | What changed |
|---|---|
| L01 | First version: target architecture |
| L02 | Bronze bucket built: layout, lifecycle and access shown; legacy CSV landed |
| L03 | Three automated paths into bronze (connector, extractor, Kafka consumer) and a DLQ |
| L04 | Native BigQuery tables in `warehouse_group7`; base table, partitioning and clustering; materialised view; 50 MiB cap (ADR-0004) |
| L05 | dbt project in `dbt/`: 7 staging views, 2 intermediate views, 5 gold tables, 61 checks (ADR-0005); the diagram now shows silver and gold as built |
| L06 | The dbt and ingestion jobs as pinned, non-root images tagged by date (ADR-0006) |
| L07 | Airflow DAG `marketplace_daily` runs the dbt image; retries, failure alert, quality gate fired, back-fill (ADR-0007) |
| L08 | Bucket and datasets declared in Terraform, state in a versioned bucket, `prevent_destroy`, fmt and validate in CI (ADR-0008) |
| L09 | Labels on every resource, costs ledger, caps and the open budget alert (ADR-0009) |
| L10 | Every column classified, access matrix, erasure runbook tested on a copy (#26, #27, ADR-0010); a policy tag created and tested on a synthetic table: it refuses nobody in this project, so the real columns are not tagged (#31) |
