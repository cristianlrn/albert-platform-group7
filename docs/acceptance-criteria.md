# Acceptance criteria: the gold layer

Who this is for: the ML team, which retrains on `fct_daily_demand` every morning
(ADR-0001), and anyone who reads the star of `docs/model/star-daily-demand.md`. The
layer is accepted when **every line below holds after `dbt build`**. Each criterion
names the test that enforces it, and the number it was last measured at (2026-11-05,
`PASS=61 WARN=0 ERROR=0`). A failing test stops the mart from being replaced
(ADR-0005), so readers keep the last correct table.

## 1. The grain is respected

| Criterion | Enforced by | Last measured |
|---|---|---|
| `fct_daily_demand` has one row per (order_date, p_id, country) | `unique_combination_of_columns` | 203,430 rows, 0 duplicates |
| `fct_order_items` has one row per (order_id, p_id) | `unique_combination_of_columns` | 204,280 rows, 0 duplicates |
| Each dimension has one row per key: `dim_product.p_id`, `dim_country.country`, `dim_date.date` | `unique`, `not_null` | 42,858 products, 6 countries, 1,096 days |
| `int_buyer_country` has one row per buyer. If a buyer had two default addresses, the build stops | `unique` on `buyer_id` | 0 duplicates. See "Proof" |

## 2. Nothing is counted twice

| Criterion | Enforced by | Last measured |
|---|---|---|
| Only real orders: the twin of every order is removed once, in `stg_orders` | `order_id <= 111322`, evidence in `warehouse/03_checks.sql` | 111,322 orders out of 222,644 |
| The daily fact and the line fact agree on units, revenue and line count | `fct_daily_demand_reconciles_with_order_items` | 693,320 units, 19,599,950.31 EUR, 204,280 lines |
| The dbt fact agrees with the hand-built view of `warehouse/` (two independent builds) | `fct_daily_demand_reconciles_with_warehouse_view` | same totals, 203,430 rows |
| Reviews are aggregated before they meet a dimension: `dim_product` stays at one row per product | `unique` on `dim_product.p_id` | 42,858 rows |

## 3. Nothing is lost

| Criterion | Enforced by | Last measured |
|---|---|---|
| Every line has a delivery country | `not_null` on `country` | 0 NULL |
| Every key in a fact exists in its dimension | `relationships` on `order_date`, `p_id`, `country` | 0 orphans |
| Every quantity is at least 1 | `accepted_range` on `qty`, `units_sold` | 0 below |
| Every average rating is between 1 and 5 | `accepted_range` on `avg_rating` | all inside |

## 4. It is fresh enough

| Criterion | Enforced by | Last measured |
|---|---|---|
| `orders` was loaded less than 26 h ago (warning) and 50 h (error) | `dbt source freshness` | **ERROR STALE**: the data is the one-off copy of 2026-10-13, nothing reloads it until L07 |
| `product` was loaded less than 7 days ago (warning) and 14 days (error) | `dbt source freshness` | PASS |

The freshness error is known and expected today. It is the acceptance line that will
only turn green when the pipeline is scheduled (L07).

## 5. Known limits (accepted, not hidden)

- No category **name** in `dim_product`: the `category` table is not loaded, only
  `category_id`.
- Days with no sale have no row in `fct_daily_demand`. `dim_date` carries every day
  of the period so that the ML team can build explicit zeros with a left join.
- `orders_count` is **not additive** across products (one order can hold several).
- 1,535 of the 42,858 products have no review, so `avg_rating` and `reviews_count`
  are NULL in `dim_product` for them. A NULL is "no review", not a failure.
- The reconciliation with `mv_daily_demand` depends on that hand-built view of
  `warehouse/` (#9): if someone drops it, `fct_daily_demand_reconciles_with_warehouse_view`
  fails for that reason, not because the data is wrong.
- The seller is not a dimension: an order line does not say who sold it.

## Proof that the tests fail when they should

A test that has never failed proves nothing. On 2026-11-05 the rule "only the default
address" was removed from `int_buyer_country` on purpose and the build re-run:
`unique_int_buyer_country_buyer_id` **FAIL 66781**, and the 20 downstream models and
tests (both facts, their tests, the two reconciliations) were **SKIPPED**, so no
wrong mart was written. The rule was restored and the build is green again.
