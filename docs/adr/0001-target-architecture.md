# ADR-0001: Build a two-tier platform: object storage for bronze, a cloud warehouse for silver and gold

- **Status:** accepted
- **Date:** 2026-10-13
- **Author:** Cristian Larrain
- **Lesson:** L01

## Context

Albert's Marketplace runs everything on one PostgreSQL database (27 tables,
dataset card v1.0.0). The storefront writes to it, the analysts query it
directly, and a nightly CSV export feeds their spreadsheets.

- **Revenue reports disagree.** Every order in the history appears twice, and
  each report deduplicates differently, or not at all.
- **No history.** Only the current state is kept, for example today's product
  price.
- **Sensitive data sits next to analytical data.** Passwords are stored in plain
  text in `customer.pwd`, and card numbers with their CVV in `payment_details`.
- **New need: a daily demand table for the ML team.** Units sold per product,
  per country, per day, clean and tested every day.
- **Constraints:** a small team of 3–4 people who know SQL and Python, data
  under GDPR, a Google Cloud project with a limited budget, and data volumes in
  the hundreds of MB (the CSV export is about 75 MB compressed).

## Options considered

| Option | For | Against |
|---|---|---|
| **Data warehouse only** | Mature SQL, governance and history; ideal for reports | Review text and raw files fit poorly; loading raw data straight into tables loses the "as delivered" copy |
| **Data lake only** | Cheap, keeps everything raw, any format | No guarantees for reporting: no schema enforcement, nobody agrees on figures; analysts need an engine anyway |
| **Two-tier (lake + warehouse)** | Raw, immutable copy in cheap storage (bronze); modelled, tested, governed tables in a serverless warehouse (silver/gold); both managed | Two systems to keep in sync; data copied once from lake to warehouse |
| **Lakehouse (open table format on object storage)** | One copy of the data; ACID tables on cheap storage; suits ML | More moving parts (table format, catalogue, engine) for a small team; benefits show at larger scale |

## Criteria

| Criterion | Warehouse | Lake | Two-tier | Lakehouse |
|---|---|---|---|---|
| **Workload:** reports *and* ML features | + | − | + | + |
| **Data types:** tables plus review text | ~ | + | + | + |
| **Freshness:** daily is enough, no streaming requirement | + | + | + | + |
| **Team and skills:** small, SQL-first, no ops team | + | − | + (all managed) | ~ (more to run) |
| **Cost:** small volumes, pay per query | + | + | + | ~ |
| **Governance:** GDPR, secrets must never reach analysts | + | − | + (secrets dropped before silver) | ~ |

## Decision

We build a **two-tier platform**. Raw extracts land unchanged in a Cloud Storage
bucket as bronze. Silver and gold are modelled in a serverless SQL warehouse
(BigQuery) and organised in medallion layers. Consumers read only gold.

## Consequences

- **Easier:** one agreed definition of revenue (silver deduplicates orders
  once). History is kept, since bronze is immutable and dated. Analysts stop
  touching the production database. The ML table becomes a tested gold model.
- **Harder:** data is copied twice (source → bronze → warehouse). We must keep
  bronze and the warehouse consistent and pay attention to transfer and query
  costs.
- **To watch:** that passwords and card data never leave bronze, or better,
  are never ingested at all (lesson 3). Also query costs in the warehouse
  (lesson 4). If unstructured data or volume grows a lot, a lakehouse ADR
  could supersede this one.
