-- Daily demand: units sold and revenue per product, per delivery country, per day.
-- Grain of docs/model/star-daily-demand.md. Built on the deduplicated base table, so
-- every figure here is for real orders only.
--
-- BigQuery materialised views allow SUM and COUNT but not COUNT(DISTINCT). Here
-- (order_id, p_id) is unique in the base table (checked in 03_checks.sql), so
-- COUNT(*) is the number of distinct orders containing the product (`orders_count`).
-- It stays non-additive across products, as the star sketch says.
--
-- Days with no sale have no row, as the star sketch says.

CREATE MATERIALIZED VIEW warehouse_group7.mv_daily_demand AS
SELECT
  order_date,
  p_id,
  country,
  SUM(qty)              AS units_sold,
  SUM(line_revenue_eur) AS revenue_eur,
  COUNT(*)              AS orders_count
FROM warehouse_group7.fct_order_lines
GROUP BY order_date, p_id, country;
