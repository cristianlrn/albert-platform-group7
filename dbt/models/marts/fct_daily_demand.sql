-- Fact for the ML team: units sold and revenue per product, per delivery country,
-- per day. GRAIN: (order_date, p_id, country) (docs/model/star-daily-demand.md).
-- (order_id, p_id) is unique in fct_order_items, so COUNT(*) is the number of distinct
-- orders containing the product: orders_count, NOT additive across products.
SELECT
  order_date,
  p_id,
  country,
  SUM(qty)               AS units_sold,
  SUM(line_revenue_eur)  AS revenue_eur,
  COUNT(*)               AS orders_count
FROM {{ ref('fct_order_items') }}
GROUP BY order_date, p_id, country
