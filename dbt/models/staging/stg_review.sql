-- Fixes: drops _csv_index; turns blank review text into NULL (14 empty strings and
-- 110 single spaces: 124 rows); casts rating.
SELECT
  review_id,
  buyer_id,
  NULLIF(TRIM(r_desc), '')   AS review_text,
  title,
  CAST(rating AS INT64)      AS rating,
  seller_product_flag
FROM {{ source('marketplace', 'review') }}
