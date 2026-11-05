-- Fact: one row per line of a real order. GRAIN: (order_id, p_id).
-- Real orders only (the twin rule lives in stg_orders: the inner join drops the twin
-- lines). The country comes from int_buyer_country, one row per buyer, so no line is
-- multiplied. A buyer without a default address would give a NULL country, which the
-- not_null test on country reports.
SELECT
  o.order_id,
  o.order_date,
  o.buyer_id,
  i.p_id,
  c.country,
  i.qty,
  i.unit_price,
  i.qty * i.unit_price AS line_revenue_eur
FROM {{ ref('stg_orders') }} o
JOIN {{ ref('stg_order_items') }} i USING (order_id)
LEFT JOIN {{ ref('int_buyer_country') }} c ON c.buyer_id = o.buyer_id
