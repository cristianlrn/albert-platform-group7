-- Fixes, one place each:
-- * drops _csv_index (the export's `Unnamed: 0`, on all 222,644 rows);
-- * drops discount_id (empty on every row);
-- * casts order_id and order_date (bronze is text);
-- * removes the twin orders: the export holds every order twice, and the twin of
--   order N is N + 111322. Real orders are order_id <= 111322 (111,322 orders),
--   proven in warehouse/03_checks.sql (same buyer, same basket, 0-4 days apart).
SELECT
  CAST(order_id AS INT64)  AS order_id,
  buyer_id,
  payment_id,
  CAST(order_date AS DATE) AS order_date
FROM {{ source('marketplace', 'orders') }}
WHERE CAST(order_id AS INT64) <= 111322
