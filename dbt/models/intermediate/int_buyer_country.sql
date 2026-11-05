-- One row per buyer: the delivery country, from the buyer's default address
-- (docs/model/star-daily-demand.md). The rule is is_default; the fan-out (a buyer has
-- several addresses) is removed here so that no mart joins addresses directly.
-- If a buyer ever had two default addresses, the join would return two rows and the
-- unique test on buyer_id in _intermediate.yml would fail loudly, not pick one silently.
SELECT
  cs.c_id AS buyer_id,
  sd.country
FROM {{ ref('stg_customer_shipping') }} cs
JOIN {{ ref('stg_shipping_details') }} sd USING (address_id)
WHERE cs.is_default
