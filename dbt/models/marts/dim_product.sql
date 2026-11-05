-- Dimension: one row per product. GRAIN: p_id.
-- Conformed: the same dimension serves fct_daily_demand and a future fct_reviews.
-- No category name: the `category` table is not loaded in warehouse_group7 (only
-- category_id is carried), see _marts.yml.
SELECT
  p.p_id,
  p.p_name,
  p.category_id,
  p.list_price,
  rt.reviews_count,
  rt.avg_rating
FROM {{ ref('stg_product') }} p
LEFT JOIN {{ ref('int_product_ratings') }} rt USING (p_id)
