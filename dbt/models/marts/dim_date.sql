-- Dimension: one row per calendar day from the first to the last order. GRAIN: date.
-- Days with no sale are here too: the fact has no row for them (star sketch, known
-- gaps), the ML team can left join the fact to this dimension to get explicit zeros.
SELECT
  d                                   AS date,
  FORMAT_DATE('%A', d)                AS day_of_week,
  EXTRACT(ISOWEEK FROM d)             AS iso_week,
  EXTRACT(MONTH FROM d)               AS month,
  EXTRACT(QUARTER FROM d)             AS quarter,
  EXTRACT(YEAR FROM d)                AS year
FROM UNNEST(GENERATE_DATE_ARRAY(
  (SELECT MIN(order_date) FROM {{ ref('stg_orders') }}),
  (SELECT MAX(order_date) FROM {{ ref('stg_orders') }})
)) AS d
