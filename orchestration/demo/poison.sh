#!/usr/bin/env bash
# Builds the poisoned bronze for the live demo of the quality gate (docs/orchestration.md).
#
#   poison_cp.order_items  = a COPY of warehouse_group7.order_items plus ONE duplicated line
#                            (no personal data in it: order, product, quantity, price)
#   the other six sources  = VIEWS on warehouse_group7, so nothing personal is copied
#                            (shipping_details exposes only address_id and country)
#
# Never touches warehouse_group7. Remove everything with ./unpoison.sh.
# Needs the `bq` CLI logged in on the project; the 50 MiB cap of ~/.bigqueryrc applies.
set -euo pipefail

PROJECT="${PROJECT:-data-engineering-i2}"
REAL=warehouse_group7
POISON=poison_cp
bq_q() { bq --project_id="$PROJECT" query --location=europe-west1 --use_legacy_sql=false --quiet "$1"; }

bq --project_id="$PROJECT" --location=europe-west1 mk -d -f \
  --description "Poisoned variant of bronze for the gate demo. order_items is a copy with one duplicated line; every other table is a VIEW on ${REAL}: no personal data copied." \
  --label team:g7 --label environment:dev --label pipeline:scheduler --label lesson:l07 \
  "${PROJECT}:${POISON}"

for t in orders product review product_reviews customer_shipping; do
  bq_q "CREATE OR REPLACE VIEW ${POISON}.${t} AS SELECT * FROM ${REAL}.${t}" >/dev/null
done

# The staging model reads only address_id and country from shipping_details; street,
# city, zip and phone are personal data, so the view does not even expose them.
bq_q "CREATE OR REPLACE VIEW ${POISON}.shipping_details AS
      SELECT address_id, country FROM ${REAL}.shipping_details" >/dev/null

bq_q "CREATE OR REPLACE TABLE ${POISON}.order_items AS
      SELECT * FROM ${REAL}.order_items
      UNION ALL (SELECT * FROM ${REAL}.order_items WHERE order_id = '1' LIMIT 1)" >/dev/null

echo "poison_cp ready. The duplicated line:"
bq --project_id="$PROJECT" query --location=europe-west1 --use_legacy_sql=false --quiet --format=pretty \
  "SELECT order_id, p_id, COUNT(*) AS copies FROM ${POISON}.order_items GROUP BY 1, 2 HAVING COUNT(*) > 1"
