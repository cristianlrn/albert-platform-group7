-- The tuned copy of fct_order_lines (docs/warehouse-tuning.md): monthly partitions on
-- order_date, clustered by p_id. Run after 01_fct_order_lines.sql.
--
-- A copy, not an ALTER: fct_order_lines feeds mv_daily_demand, and BigQuery rewrites
-- queries on a view's base table to read the view, so the base could not be measured.

CREATE OR REPLACE TABLE warehouse_group7.order_lines_pc
PARTITION BY DATE_TRUNC(order_date, MONTH)
CLUSTER BY p_id
AS SELECT * FROM warehouse_group7.fct_order_lines;
