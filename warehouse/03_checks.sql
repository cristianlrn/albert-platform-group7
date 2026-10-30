-- Checks to run after 01 (each query returns the line it is named for).

-- 1. The twin rule holds: the second order of every pair is 0-4 days after the first,
--    and every (buyer, basket) group has an even number of orders.
WITH basket AS (
  SELECT SAFE_CAST(o.order_id AS INT64) AS order_id, o.buyer_id, SAFE_CAST(o.order_date AS DATE) AS order_date,
         STRING_AGG(CONCAT(i.p_id, 'x', i.qty, '@', i.price_at_purchase), ',' ORDER BY i.p_id, i.qty, i.price_at_purchase) AS signature
  FROM warehouse_group7.orders o JOIN warehouse_group7.order_items i USING (order_id)
  GROUP BY 1, 2, 3),
ranked AS (
  SELECT *, ROW_NUMBER() OVER w AS pos, LAG(order_date) OVER w AS prev_date, COUNT(*) OVER (PARTITION BY buyer_id, signature) AS group_size
  FROM basket WINDOW w AS (PARTITION BY buyer_id, signature ORDER BY order_date, order_id))
SELECT
  COUNTIF(MOD(group_size, 2) = 1)                                          AS odd_sized_groups_rows,
  COUNTIF(MOD(pos, 2) = 0 AND DATE_DIFF(order_date, prev_date, DAY) > 4)   AS second_of_pair_over_4_days,
  COUNTIF(MOD(pos, 2) = 1)                                                 AS orders_kept,
  COUNT(*)                                                                 AS orders_in
FROM ranked;

-- 2. The base table: (order_id, p_id) unique, no line lost, country known.
SELECT
  COUNT(*)                                          AS lines_kept,
  COUNT(DISTINCT CONCAT(order_id, '/', p_id))       AS distinct_order_product,
  COUNT(DISTINCT order_id)                          AS orders_kept,
  COUNTIF(country IS NULL)                          AS lines_without_country,
  COUNTIF(qty IS NULL OR unit_price_eur IS NULL)    AS lines_failed_cast
FROM warehouse_group7.fct_order_lines;

-- 3. The view agrees with the base table (totals must match exactly).
SELECT
  (SELECT SUM(qty) FROM warehouse_group7.fct_order_lines)             AS base_units,
  (SELECT SUM(units_sold) FROM warehouse_group7.mv_daily_demand)      AS view_units,
  (SELECT SUM(line_revenue_eur) FROM warehouse_group7.fct_order_lines) AS base_revenue,
  (SELECT SUM(revenue_eur) FROM warehouse_group7.mv_daily_demand)     AS view_revenue;
