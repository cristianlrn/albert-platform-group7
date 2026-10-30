-- Base table for the daily-demand star (docs/model/star-daily-demand.md).
-- One row per order line of a REAL order: the twin orders of the legacy export
-- are removed here, and the delivery country comes from the buyer's default address.
--
-- Bronze stores every column as text (ADR-0002), so types are cast here.
--
-- Twin rule: the export holds every order twice, and the twin of order N is order
-- N + 111322 (222,644 orders = 2 x 111,322). So the real orders are order_id <= 111322.
-- 03_checks.sql (check 1) is the evidence: every order above 111322 has a twin at
-- order_id - 111322 with the same buyer and the same basket, 0-4 days apart.
-- (A first version grouped by buyer and basket and kept the earliest of each pair. It
-- kept 2 twins instead of their originals, when a buyer ordered the same basket twice
-- within days. Totals did not move, but 2 orders landed on the wrong day.)
--
-- Result: 111,322 orders, 204,280 lines, 15.6 MB (the input is 408,560 lines).
-- Not partitioned or clustered: the 10 MiB minimum billed per table eats the saving
-- at this size (see docs/warehouse-tuning.md for the measured before/after).

CREATE OR REPLACE TABLE warehouse_group7.fct_order_lines AS
WITH real_orders AS (
  SELECT
    SAFE_CAST(order_id AS INT64) AS order_id,
    buyer_id,
    SAFE_CAST(order_date AS DATE) AS order_date
  FROM warehouse_group7.orders
  WHERE SAFE_CAST(order_id AS INT64) <= 111322
),
lines AS (
  SELECT
    SAFE_CAST(order_id AS INT64) AS order_id,
    p_id,
    SAFE_CAST(qty AS INT64) AS qty,
    SAFE_CAST(price_at_purchase AS NUMERIC) AS unit_price_eur
  FROM warehouse_group7.order_items
),
default_country AS (
  SELECT cs.c_id AS buyer_id, ANY_VALUE(sd.country) AS country
  FROM warehouse_group7.customer_shipping cs
  JOIN warehouse_group7.shipping_details sd USING (address_id)
  WHERE cs.is_default = '1'
  GROUP BY 1
)
SELECT
  r.order_date,
  r.order_id,
  l.p_id,
  c.country,
  l.qty,
  l.unit_price_eur,
  l.qty * l.unit_price_eur AS line_revenue_eur
FROM real_orders r
JOIN lines l USING (order_id)
LEFT JOIN default_country c USING (buyer_id);
