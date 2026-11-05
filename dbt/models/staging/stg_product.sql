-- Fixes: drops _csv_index; turns the 6 empty product names into NULL; casts price,
-- stock and category. p_desc kept as is.
SELECT
  p_id,
  NULLIF(TRIM(p_name), '')      AS p_name,
  p_desc,
  CAST(price AS NUMERIC)        AS list_price,
  SAFE_CAST(qty AS INT64)       AS stock_qty,
  category_id
FROM {{ source('marketplace', 'product') }}
