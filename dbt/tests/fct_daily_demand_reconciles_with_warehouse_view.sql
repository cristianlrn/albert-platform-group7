-- Fails if the dbt fact and the hand-built view of #9 (warehouse_group7.mv_daily_demand,
-- built straight from bronze with its own twin rule) give different totals. Two
-- independent builds of the same table must agree.
WITH dbt AS (
  SELECT SUM(units_sold) AS units, SUM(revenue_eur) AS revenue, COUNT(*) AS row_count
  FROM {{ ref('fct_daily_demand') }}
),
view_ AS (
  SELECT SUM(units_sold) AS units, SUM(revenue_eur) AS revenue, COUNT(*) AS row_count
  FROM {{ source('warehouse_views', 'mv_daily_demand') }}
)
SELECT * FROM dbt, view_
WHERE dbt.units != view_.units
   OR dbt.revenue != view_.revenue
   OR dbt.row_count != view_.row_count
