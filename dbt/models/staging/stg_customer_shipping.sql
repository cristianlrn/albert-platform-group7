-- Fixes: drops _csv_index; turns is_default ('1'/'0' text) into a boolean.
SELECT
  CAST(address_id AS INT64) AS address_id,
  c_id,
  is_default = '1'          AS is_default
FROM {{ source('marketplace', 'customer_shipping') }}
