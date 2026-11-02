# Warehouse: daily-demand view

The ML team's table (docs/model/star-daily-demand.md): units sold and revenue per
product, per delivery country, per day. Dataset `warehouse_group7`, project
`data-engineering-i2`, `europe-west1`. Measured on 2026-10-30.

| File | What it does |
|---|---|
| `01_fct_order_lines.sql` | Base table: one row per order line of a **real** order, with the delivery country. Removes the twin orders |
| `02_mv_daily_demand.sql` | The materialised view `mv_daily_demand` (grain: day, product, country) |
| `03_checks.sql` | Three checks: the twin rule (twin = id + 111322), the base table, view = base totals |

Run them in order with `bq query --use_legacy_sql=false --location=europe-west1 < file.sql`.
The five source tables (`orders`, `order_items`, `customer_shipping`,
`shipping_details`, `product`) are native copies of the bronze Parquet of
2026-10-13, loaded as delivered (every column text, ADR-0002). `01` casts the types.

## Twin orders

Every order appears twice under two different `order_id`s (docs/data-dictionary.md).
The twin of order N is order N + 111322: the export holds 222,644 orders, and
`MOD(order_id - 1, 111322) + 1` gives the original for every one of them. So the
rule is `order_id <= 111322`. Check 1 is the evidence that it is safe: all 111,322
orders above that id have a twin at `order_id - 111322` with the same buyer and the
same basket, 0 to 4 days apart, and none is left over.

An earlier version of this rule grouped orders by buyer and basket, sorted by date
and kept the odd positions. It kept 2 twins instead of their originals (a buyer who
ordered the same basket twice within days, so the pairs interleave by date). Totals
did not move, since the baskets are identical, but one order landed 3 days late in
the view. Found in review by Colin; the id rule replaces it. If a future export
does not offset the ids, the basket rule is the fallback, and it is wrong on those
two orders.

Result: **111,322 real orders out of 222,644**, and 204,280 lines out of 408,560,
exactly half.

Other checks on the base table: (`order_id`, `p_id`) is unique (so `COUNT(*)` is the
exact number of orders containing a product), no line has a missing country, no
cast failed. View totals equal base totals: 693,320 units and 19,599,950.31 EUR.

## Collapse ratio: about 1.00

The ratio is the base rows divided by the view rows.

| Grain | Rows | Collapse ratio |
|---|---|---|
| **Day × product × country (the view)** | **203,430** | **1.004** |
| Month × product × country | 187,268 | 1.09 |
| Day × country | 6,550 | 31 |
| Month × country | 222 | 920 |

The data covers 1,096 days and 41,323 products, and a product rarely sells twice
in one day in one country, so this grain is almost as fine as the order lines.
**The view stores 203,430 rows to summarise 204,280.**

## What it saves on a query

Cache off, three queries of growing coarseness, each on a copy of the base table
(no view involved) and on the view:

| Query | Base copy, bytes processed | View, bytes processed | Billed (both) |
|---|---|---|---|
| A. Full daily demand (the ML table) | 10,678,305 | 10,634,067 | 11,534,336 (11 MiB) |
| B. Units per country per month | 4,958,465 | 4,937,999 | 10,485,760 (10 MiB) |
| C. Top 10 products | 4,085,600 | 4,068,620 | 10,485,760 (10 MiB) |

The view saves **0.4 %** of the bytes. Two reasons it cannot do more here: the
collapse ratio above, and BigQuery bills at least 10 MiB per query, which B and C
are already under. Elapsed time was 0.1 to 1.6 s with no consistent gap: query A took
0.7 s on the base copy and 0.8 s and 1.6 s on the two first runs through the view,
which ran the same plan, so that is noise from one run each.

BigQuery rewrote our queries on the base table to read the view: all six first
runs show `mv_daily_demand` as the chosen materialised view, which is why the base
had to be measured on a copy (since dropped).

## What this means

- At this grain the view does not pay for itself in bytes or time. What it gives
  is a **pre-computed, always fresh, deduplicated** table with the exact grain the
  ML team asked for, and it keeps itself up to date from the base table.
- If the ML team only needs months per country, a view at that grain would collapse
  by about 920 times. The question to put to them before L05.
- The twin rule is written here against bronze because silver does not exist yet.
  In L05 it moves into the silver orders model, and this base table reads silver.
- The base table is not partitioned or clustered. Monthly partitioning does cut the
  bytes processed (3 to 13 times, measured by Colin in docs/warehouse-tuning.md), but
  almost nothing is billed less: every query bills at least 10 MiB per table and this
  table is 15.6 MB. That stops being true at a few hundred MB.
