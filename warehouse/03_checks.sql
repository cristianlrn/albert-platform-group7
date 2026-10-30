-- Checks to run after 01 (each query returns the line it is named for).

-- 1. The twin rule holds: every order above 111322 has a twin at order_id - 111322 with
--    the same buyer and the same basket, at most 4 days apart, and no order is
--    left over.
WITH basket AS (
  SELECT SAFE_CAST(o.order_id AS INT64) AS order_id, o.buyer_id, SAFE_CAST(o.order_date AS DATE) AS order_date,
         STRING_AGG(CONCAT(i.p_id, 'x', i.qty, '@', i.price_at_purchase), ',' ORDER BY i.p_id, i.qty, i.price_at_purchase) AS signature
  FROM warehouse_group7.orders o JOIN warehouse_group7.order_items i USING (order_id)
  GROUP BY 1, 2, 3)
SELECT
  COUNT(*)                                                         AS orders_in,
  COUNTIF(t.order_id <= 111322)                                    AS orders_kept,
  COUNTIF(t.order_id > 111322)                                     AS twins,
  COUNTIF(t.order_id > 111322 AND o.order_id IS NULL)              AS twins_without_original,
  COUNTIF(t.order_id > 111322 AND (o.buyer_id != t.buyer_id
                                   OR o.signature != t.signature)) AS twins_with_other_buyer_or_basket,
  COUNTIF(t.order_id > 111322
          AND ABS(DATE_DIFF(t.order_date, o.order_date, DAY)) > 4) AS twins_over_4_days_apart
FROM basket t
LEFT JOIN basket o ON o.order_id = t.order_id - 111322;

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
