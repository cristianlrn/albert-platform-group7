# Architecture

> Update this page at the end of every lesson. It is the diagram you present at
> the oral defence.

## Context

Albert's Marketplace is a European online beauty marketplace whose shop,
analysts and exports all share one PostgreSQL database. Analysts need reliable
revenue and sales reports, and the ML team needs a clean, tested daily table of
units sold per product, per country, per day to forecast demand. Daily
freshness is enough for both. The platform must not load the shop's database,
must keep history, and must keep personal and payment data out of analysts'
reach (GDPR). A small team runs it on Google Cloud, within a student budget.

## Target architecture

```mermaid
flowchart LR
  subgraph Source["Source: Albert's Marketplace"]
    pg[("PostgreSQL<br/>marketplace")]
    kafka[["Kafka<br/>clickstream"]]
  end
  subgraph Lake["Cloud Storage · gs://data-engineering-i2-group7 · europe-west1"]
    bronze[("Bronze · built L02-L03<br/>legacy_csv/TABLE/ingest_date=…<br/>postgres/STREAM/ingest_date=…<br/>clickstream/dt=…<br/>snappy Parquet · lifecycle 30/90/365 d<br/>read: group 7 + project viewers")]
    dlq[("bronze/_dlq<br/>rejected events")]
  end
  subgraph WH["BigQuery · europe-west1"]
    silver[("Silver<br/>deduplicated, typed, no secrets")]
    gold[("Gold<br/>marts: daily demand, revenue")]
  end
  csv[/"Legacy CSV export<br/>27 files, 206 MB"/]
  csv -.->|"L02 one-off: land_bronze.py"| bronze
  pg -->|"connector/sync.py<br/>incremental batch, 9 streams<br/>no pwd, card_no, cvv"| bronze
  pg -->|"extract_orders.py<br/>cursor order_date, inclusive"| bronze
  kafka -->|"consume_clickstream.py<br/>at least once, by event_time"| bronze
  kafka -->|"invalid events"| dlq
  bronze --> silver --> gold
  gold --> bi["Analysts / BI"]
  gold --> ml["ML team"]
```

Technologies are chosen in [ADR-0001](adr/0001-target-architecture.md).

## Layers

| Layer | What lands here | What it guarantees | Who reads it |
|---|---|---|---|
| Bronze | Extracts of the source tables exactly as delivered, duplicates included, every column as text, in `gs://data-engineering-i2-group7/bronze/` ([dictionary](data-dictionary.md)) | Nothing that arrived is lost, and it is never modified | The platform's own jobs only |
| Silver | One row per real order, typed columns, conformed keys; passwords and card data removed | One agreed version of each fact | Data engineers, analytics engineers |
| Gold | Tables that answer a named question, e.g. `fct_daily_demand` | Ready to use without further cleaning, tested | Analysts, BI, ML team |

## Decisions

| ADR | Decision | Status |
|---|---|---|
| [0001](adr/0001-target-architecture.md) | Two-tier: Cloud Storage bronze + BigQuery silver/gold | accepted |
| [0002](adr/0002-bronze-layout.md) | Bronze as snappy Parquet, one file per table, partitioned by `ingest_date` | accepted |
| [0003](adr/0003-ingestion-modes.md) | Incremental batch for Postgres, streaming for clickstream, CDC deferred | accepted |

## Change log

| Lesson | What changed |
|---|---|
| L01 | First version: target architecture |
| L02 | Bronze bucket built: layout, lifecycle and access shown; legacy CSV landed |
| L03 | Three automated paths into bronze (connector, extractor, Kafka consumer) and a DLQ |
