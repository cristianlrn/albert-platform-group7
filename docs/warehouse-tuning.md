# Warehouse tuning

Dataset `warehouse_group7`, project `data-engineering-i2`, `europe-west1`. Measured
on 2026-10-30.

**How every number here was measured:** query cache off (`bq query --nouse_cache`,
in the console *More → Query settings → Use cached results* unticked), and the figure
is **bytes processed** from the job statistics. Bytes billed are given only where
they say something, because BigQuery bills at least 10 MiB per table referenced
and every table here is smaller than that.

## 1. What is loaded, and what stays in the bucket

Loaded as native tables, as delivered (every column text, ADR-0002), from
`bronze/legacy_csv/<table>/ingest_date=2026-10-13/`:

| Table | Rows | Why it is in the working set |
|---|---|---|
| `orders`, `order_items` | 222,644 / 408,560 | Every revenue and demand question filters them by date |
| `customer_shipping`, `shipping_details` | 200,001 / 200,001 | The delivery country of the daily-demand view. **Personal data** (addresses, phones): read inside the dataset only, never exported |
| `product` | 42,858 | Product names and categories for every product-level question |
| `review`, `product_reviews` | 111,322 / 111,322 | Ratings per product (query C below) and the L05 review models |

`orders`, `order_items`, `customer_shipping`, `shipping_details` and `product` were
loaded by Cristian for the view (`warehouse/`); `review` and `product_reviews` by me.

Deliberately left in the bucket:

| What | Why not loaded |
|---|---|
| The other 20 legacy tables (`cart`, `wishlist_item`, `seller`, `returns`…) | No question we answer today filters them. Loading them would copy data nobody queries |
| `customer_payment`, `payment_details` | Payment data. A native copy is one more place it can leak from, for no question that needs it |
| `bronze/clickstream/` | Written continuously by the consumer (L03). A native copy is stale the minute it is made; when we need it, an external table on `dt=` partitions reads it where it lands |
| `bronze/postgres/`, `bronze/extractor/` | The same entities from the other two ingestion paths. Which source wins is a silver decision (L05), not something to settle by loading all three |

## 2. Tuning, and what each change was worth

The tuned table is `order_lines_pc` (`warehouse/04_order_lines_pc.sql`): a copy of
`fct_order_lines` (204,280 real order lines, 15.6 MB) partitioned by month on
`order_date` and clustered by `p_id`. It is measured against an untuned copy, not
against `fct_order_lines` itself: BigQuery rewrites queries on that table to read
`mv_daily_demand`, which would hide the effect. The copy was dropped afterwards.

Grain: **month**. The data covers 37 months; per day it would be 1,096 partitions
of about 14 KB, and every question we ask is in months or quarters. Today a
partition holds 2,478 to 9,292 rows, 0.42 MB on average (`INFORMATION_SCHEMA.PARTITIONS`):
that is the number the slow-query runbook compares against.

| Table | Change | Query | Bytes before | Bytes after | Ratio |
|---|---|---|---|---|---|
| `fct_order_lines` | Partition by month | A. Revenue per month, last 12 months | 4,902,720 | 1,537,296 | **3.2×** |
| `fct_order_lines` | Partition by month | B. Revenue per country, Q2 2026 | 8,226,945 | 640,832 | **12.8×** |
| `fct_order_lines` | Partition by month | Monthly sales of one product (`p_id = 'B0CHXWTSM6'`) | 5,719,840 | 5,719,840 | **1.0×**: no date filter, nothing to prune |
| `fct_order_lines` | + cluster by `p_id` | Same, rare product (`B0CHXWTSM6`, sold in 2 months) | 5,719,840 | 264,992 | **21.6×** |
| `fct_order_lines` | + cluster by `p_id` | Same, best seller (`B0BM4GX6TT`, sold in all 37 months) | 5,719,840 | 5,719,812 | **1.0×** |
| `fct_order_lines` | + cluster by `p_id` | A and B | as partitioned | as partitioned | **1.0×**: neither filters on `p_id` |
| `product_reviews` | Cluster by `p_id` | Reviews of one product (either one) | 2,222,441 | 2,222,441 | **1.0×**: dropped, see below |

**Why clustering helped one product and not the other.** The numbers behave as if
each monthly partition of 0.42 MB were a single block: clustering never skipped part
of a month, only whole months in which the product does not appear. The rare product sold
in 2 months, so 35 of 37 were skipped. The best seller sold every month, so nothing
was. On `product_reviews` (3 MB, unpartitioned, so a single block) there was nothing
to skip at all, and the clustered copy was dropped. **Clustering starts to pay when
a partition is large enough to hold several blocks**; at our size it only helps
look-ups of products that sell rarely.

**Two things a tired reader should know:**

- The dry run **ignores cluster pruning**: it estimated 5,719,840 bytes for the
  rare-product query, which processed 264,992. On a clustered table the estimate is
  an upper bound.
- **None of this is billed differently today.** Every query above billed exactly
  10,485,760 bytes (10 MiB), tuned or not. Partitioning cuts what is processed, and
  that only reaches the bill once the columns a query reads pass 10 MiB. The ratios are
  what carries over to that size; the euros are not.

## 3. The materialised view

`warehouse/README.md` (Cristian): collapse ratio 1.004 at day × product × country,
31× at day × country, 920× at month × country.

## 4. Three analytical queries, costed

Cost at $7.50/TiB on bytes processed, cache off. Tuned = `order_lines_pc`, untuned =
an unpartitioned copy of `fct_order_lines`.

**A. Revenue per month over the last 12 months** (finance's first question):

```sql
SELECT DATE_TRUNC(order_date, MONTH) AS month, SUM(line_revenue_eur) AS revenue_eur
FROM warehouse_group7.order_lines_pc
WHERE order_date BETWEEN '2025-10-01' AND '2026-09-30'
GROUP BY month ORDER BY month;
```

**B. Revenue and units per delivery country, last full quarter** (where to stock):

```sql
SELECT country, SUM(line_revenue_eur) AS revenue_eur, SUM(qty) AS units
FROM warehouse_group7.order_lines_pc
WHERE order_date BETWEEN '2026-04-01' AND '2026-06-30'
GROUP BY country ORDER BY revenue_eur DESC;
```

**C. Average rating of every product with more than 50 reviews** (which products to
look at first):

```sql
SELECT pr.p_id, COUNT(*) AS reviews, ROUND(AVG(SAFE_CAST(r.rating AS INT64)), 2) AS avg_rating
FROM warehouse_group7.product_reviews pr
JOIN warehouse_group7.review r USING (review_id)
GROUP BY pr.p_id HAVING COUNT(*) > 50
ORDER BY reviews DESC;
```

| Query | Untuned, bytes | Tuned, bytes | Ratio | Cost untuned | Cost tuned | Billed |
|---|---|---|---|---|---|---|
| A | 4,902,720 | 1,537,296 | 3.2× | $0.000033 | $0.000010 | 10 MiB, $0.000072 |
| B | 8,226,945 | 640,832 | 12.8× | $0.000056 | $0.000004 | 10 MiB, $0.000072 |
| C | 3,442,984 | 3,442,984 | 1.0× | $0.000023 | $0.000023 | 20 MiB (two tables), $0.000143 |

C has no tuned variant: it reads every review, so there is no date and no key to
prune on. It stays cheap because it names its columns: `review` is 28 MB, almost
all of it the review text, and C reads only `review_id` and `rating`.

## 5. The cap: `maximum_bytes_billed`

**Value: 52,428,800 bytes (50 MiB).** The largest legitimate query we run bills
20 MiB (a two-table join; the minimum is 10 MiB per table). 50 MiB lets through any
join of up to five tables at the minimum, and stops the typical mistake: a
`SELECT *` across the working set. That mistake, measured:

```sql
SELECT * FROM warehouse_group7.review r
JOIN warehouse_group7.product_reviews USING (review_id)
JOIN warehouse_group7.fct_order_lines USING (p_id)
JOIN warehouse_group7.orders o ON CAST(o.order_id AS INT64) = fct_order_lines.order_id;
```

```
Query exceeded limit for bytes billed: 52428800. 61865984 or higher required.
```

The job is rejected at planning: nothing is processed or billed. The second number
is what the query would have needed. Raise the cap for one query, on purpose, only
if that number is expected.

**Where it is set:**

| Where | How | Covers |
|---|---|---|
| `bq` CLI, every member's machine | `~/.bigqueryrc`: `[query]` then `--maximum_bytes_billed=52428800` | Every `bq query` without its own flag. Set on Colin's machine; Cristian to do the same |
| dbt (from L05) | `maximum_bytes_billed: 52428800` in the `dev` output of `profiles.yml` | Every model dbt builds |
| BigQuery console | *More → Query settings → Advanced options → Maximum bytes billed* | **One query only**: the console has no default, so it does not protect the console |

Not set: the project-level custom quota (*IAM & Admin → Quotas → Query usage per
day*), which would also cover the console. It needs project rights we do not have;
it is the first thing to ask the course admin for if this ran on real money.
