-- Base table for the daily-demand star (docs/model/star-daily-demand.md).
-- One row per order line of a REAL order: the twin orders of the legacy export
-- are removed here, and the delivery country comes from the buyer's default address.
--
-- Bronze stores every column as text (ADR-0002), so types are cast here.
--
-- Twin rule (measured in 03_checks.sql): every (buyer, basket) group holds an even
-- number of orders. Sorted by date, positions 1+2, 3+4, ... are pairs, and the
-- second of each pair comes 0-4 days after the first. We keep the odd positions.
-- A genuine repeat purchase of the same basket (groups of 4, 6, 8) is kept once
-- per purchase, because each purchase has its own twin.
--
-- Not partitioned or clustered on purpose: 408,560 rows (about 12 MB) is below the
-- size where partitioning pays (docs/costs.md: small partitions cost more than they save).

CREATE OR REPLACE TABLE warehouse_group7.fct_order_lines AS
WITH orders_typed AS (
  SELECT
    SAFE_CAST(o.order_id AS INT64) AS order_id,
    o.buyer_id,
    SAFE_CAST(o.order_date AS DATE) AS order_date
  FROM warehouse_group7.orders o
),
lines AS (
  SELECT
    SAFE_CAST(i.order_id AS INT64) AS order_id,
    i.p_id,
    SAFE_CAST(i.qty AS INT64) AS qty,
    SAFE_CAST(i.price_at_purchase AS NUMERIC) AS unit_price_eur
  FROM warehouse_group7.order_items i
),
basket AS (
  SELECT
    o.order_id, o.buyer_id, o.order_date,
    STRING_AGG(CONCAT(l.p_id, 'x', CAST(l.qty AS STRING), '@', CAST(l.unit_price_eur AS STRING)), ','
               ORDER BY l.p_id, l.qty, l.unit_price_eur) AS signature
  FROM orders_typed o JOIN lines l USING (order_id)
  GROUP BY 1, 2, 3
),
ranked AS (
  SELECT
    order_id, buyer_id, order_date,
    ROW_NUMBER() OVER (PARTITION BY buyer_id, signature ORDER BY order_date, order_id) AS pos
  FROM basket
),
real_orders AS (
  SELECT order_id, buyer_id, order_date FROM ranked WHERE MOD(pos, 2) = 1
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
