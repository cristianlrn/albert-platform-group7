# Ingestion

Three paths into bronze (see [ADR-0003](../docs/adr/0003-ingestion-modes.md)
and [the failure modes](../docs/ingestion-failure-modes.md)).

| Path | Run |
|---|---|
| Connector, 9 streams | `BUCKET=gs://data-engineering-i2-group7 python ingestion/connector/sync.py` |
| Extractor, `orders` | `BUCKET=gs://data-engineering-i2-group7 python ingestion/extract_orders.py` |
| Consumer, `clickstream` | `CONSUMER_GROUP=clickstream-group7 BUCKET=gs://data-engineering-i2-group7 python ingestion/consume_clickstream.py` |

Database credentials come from `PG*` variables (copy `.env.example` to `.env`,
then `set -a; . ./.env; set +a`). Python: `pandas pyarrow psycopg[binary]
confluent-kafka jsonschema[format]` (the `[format]` extra is what makes
`"format": "date-time"` in the schema actually checked). Uploads use the `gcloud` CLI.

## Evidence: secret columns excluded at the connector

The exclusions are declared in [`connector/streams.json`](connector/streams.json)
(`excluded_columns`) and applied when the SELECT is built, so the columns are
never read. Output of the sync of 2026-10-13, columns read per stream:

```
customer          130766 rows  [full_refresh]  5 columns   c_id, fname, lname, phone, email        (no pwd)
payment_details   100000 rows  [full_refresh]  2 columns   payment_id, billing_address             (no card_no, cvv, expiry_date)
```

Read back from the bucket on 2026-10-13 (each file also carries `_extracted_at`):

```
customer         ['c_id', 'fname', 'lname', 'phone', 'email', '_extracted_at']
payment_details  ['payment_id', 'billing_address', '_extracted_at']
```

In L06 each job here gets its Dockerfile.
