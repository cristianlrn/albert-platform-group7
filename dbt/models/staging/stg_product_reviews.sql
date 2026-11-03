-- Fixes: drops _csv_index. Many reviews per product: aggregate before joining to
-- order lines (int_product_ratings), never join this to a fact directly.
SELECT p_id, review_id
FROM {{ source('marketplace', 'product_reviews') }}
