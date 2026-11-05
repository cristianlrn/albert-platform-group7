-- Fails (returns a row) if the daily fact and the line fact disagree on a total:
-- the fan-out check. A join that multiplied rows, or a group by that lost a country,
-- shows up here.
WITH lines AS (
  SELECT SUM(qty) AS units, SUM(line_revenue_eur) AS revenue, COUNT(*) AS line_count
  FROM {{ ref('fct_order_items') }}
),
daily AS (
  SELECT SUM(units_sold) AS units, SUM(revenue_eur) AS revenue, SUM(orders_count) AS line_count
  FROM {{ ref('fct_daily_demand') }}
)
SELECT * FROM lines, daily
WHERE lines.units != daily.units
   OR lines.revenue != daily.revenue
   OR lines.line_count != daily.line_count
