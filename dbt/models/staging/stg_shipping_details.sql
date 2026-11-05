-- Fixes: keeps only address_id and country. Street, city, state, zip and phone are
-- personal data (docs/data-dictionary.md) that no gold model needs, so they stop
-- at bronze. Country alone identifies nobody (six values).
SELECT
  CAST(address_id AS INT64) AS address_id,
  country
FROM {{ source('marketplace', 'shipping_details') }}
