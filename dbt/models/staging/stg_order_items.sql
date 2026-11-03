-- Fixes: casts qty and price_at_purchase (bronze is text). No index column here.
-- Twin lines are NOT removed here: they disappear when joined to stg_orders,
-- which holds the one rule for what an order is.
SELECT
  CAST(order_id AS INT64)              AS order_id,
  p_id,
  CAST(qty AS INT64)                   AS qty,
  CAST(price_at_purchase AS NUMERIC)   AS unit_price
FROM {{ source('marketplace', 'order_items') }}
