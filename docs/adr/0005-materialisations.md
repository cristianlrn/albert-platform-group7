# ADR-0005: Staging and intermediate as views, gold marts as tables

- **Status:** proposed
- **Date:** 2026-11-03
- **Author:** Colin Pietri
- **Lesson:** L05

## Context

dbt builds three layers from bronze (`dbt/`): staging (one model per source, each
fixing named defects), intermediate (joins and aggregations that are not for
consumers), and gold marts (the star of `docs/model/star-daily-demand.md`, read by
the ML team and the dashboards). How each layer is materialised is set once in
`dbt/dbt_project.yml` and is otherwise invisible in the code.

The facts that decide it, measured on 2026-11-03:

| What | Value | Source |
|---|---|---|
| Size of what dbt reads | ≈ 100 MB across seven bronze tables, the largest 28 MB (`review`) | `docs/warehouse-tuning.md` |
| Time to rebuild a mart as a table | 3 to 5 s (`fct_order_items`, 408k rows, in L05-EX1) | dbt run log |
| What a read costs | at least **10 MiB billed per table referenced** | ADR-0004, measured in L04 |
| How fresh the consumers need it | daily: the ML table is retrained every morning | ADR-0001 |
| How often bronze changes | once a night at most (`orders` freshness: warn 26 h) | `dbt/models/sources.yml` |

The 10 MiB minimum is what makes this decision concrete at our size: a view is
re-run by every query that reads it, and is billed for **every table under it**.

## Options considered

| Option | For | Against |
|---|---|---|
| Everything as views | Always fresh, nothing stored, no rebuild step | Every read re-runs the whole chain: a mart that joins 3 bronze tables bills ≥ 30 MiB per read instead of 10 MiB; a dashboard tile pays it on every refresh |
| Everything as tables | Fastest and cheapest to read at every layer | Stale between runs at every layer; every layer stored twice; staging tables nobody reads directly still cost a write each run |
| **Views for staging and intermediate, tables for marts** | Staging is always exactly bronze plus its fixes; the marts people read are one table each (10 MiB a read) | A rebuild step: marts are only as fresh as the last `dbt build` |
| Incremental marts | Cheap rebuilds once the data is large | We must define what "new" means and handle late rows. L05-EX2 showed how this fails silently (a `unique_key` that is not the grain overwrote 24,573 rows in one run) |

## Criteria

- **Read cost:** marts are read many times a day (dashboards, ML extract), staging
  only by dbt itself. Tables where reads happen, views where they do not.
- **Freshness:** consumers need daily data and bronze changes at most nightly, so a
  nightly `dbt build` loses nothing. Views would buy a freshness nobody uses.
- **Rebuild time:** a full rebuild is seconds. Incremental would save seconds at the
  price of the most fragile code in the project.

## Decision

**Staging and intermediate are views; gold marts are tables, rebuilt in full by
`dbt build`.** Incremental is rejected for now.

## Consequences

- **Easier:** a staging fix is live at the next query with no rebuild; a mart read
  is one table, so 10 MiB billed. A failing test in `dbt build` stops the mart from
  being replaced, so readers keep yesterday's correct table (L05-EX1: the fan-out
  test failed and `fct_daily_demand` was skipped).
- **Harder:** marts are stale until the next build, so `dbt build` must run after
  every load. Until L07 schedules it, that is a person typing it.
- **To watch:** a view in staging over a large table is scanned on every build of
  every mart that reads it; it costs nothing at our size.

**What would change our mind:** a full `dbt build` taking **more than 10 minutes**,
or a consumer needing data **fresher than an hour**. Then the large fact marts move
to **incremental**, merged on their full grain (for `fct_daily_demand`, product × delivery country ×
day: `unique_key=['order_date', 'p_id', 'country']`, never a part of it, or two
countries on the same product and day overwrite each other) with a 3-day look-back for late rows, plus a test that
reconciles their totals with the order lines, because that is the layer where a
wrong key loses data without an error.
