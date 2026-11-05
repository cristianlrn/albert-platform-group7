-- One row per product: how many reviews and the average rating. A product has many
-- reviews, so they are aggregated here, before any join to a dimension or a fact.
-- Products without a review have no row (dim_product keeps them with NULLs).
SELECT
  pr.p_id,
  COUNT(*)                   AS reviews_count,
  ROUND(AVG(r.rating), 2)    AS avg_rating
FROM {{ ref('stg_product_reviews') }} pr
JOIN {{ ref('stg_review') }} r USING (review_id)
GROUP BY pr.p_id
