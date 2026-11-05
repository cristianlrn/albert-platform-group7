-- Dimension: one row per delivery country. GRAIN: country.
SELECT DISTINCT country
FROM {{ ref('stg_shipping_details') }}
