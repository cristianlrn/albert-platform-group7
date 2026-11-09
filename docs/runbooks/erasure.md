# Runbook: erase one customer (right to erasure)

For whoever receives a request "delete my data" and did not build the platform. Allow
half a day for the warehouse and an owner's decision for the bronze files (§5). Written
from a drill run on 2026-11-08 on a **copy** of the data, on one real identifier; §6 says
what that drill found, including what did not work.

The identifier in the examples is written `$ID` (a buyer id, 28 characters, like
`ABCD…XY`, not the real one). The real value of the drill is deliberately **not** in this repository: a
runbook that quotes the identifier it erased would keep it.

## 1. Before you start

1. **Who is asking, and are they the person?** Do not erase on an unverified mail. Ask the
   data owner (the teacher or the company contact; for the course dataset, there is none:
   say so in the answer).
2. **Deadline.** One month from the request (GDPR art. 12(3)). Start the clock the day the
   request is received, not the day it is checked.
3. **What can stay.** Orders are accounting records and are kept (10 years in France,
   Code de commerce L123-22): the order lines stay, the **person is detached** from them.
   Everything that only describes the person is erased: name, email, phone, password,
   addresses, cards, review text.
4. **Never run the first attempt on `warehouse_group7`.** Copy first (§3), check the result,
   then repeat on the real tables.

## 2. Where does the identifier live?

Found by scanning for the identifier every table of `bronze/legacy_csv/` (110 MB, 27
tables), `bronze/postgres/` (84 MB, 9 tables, **two files each**: two extraction runs),
`bronze/extractor/orders`, `bronze/clickstream/` and `bronze/_dlq/`, then following the keys
(`payment_id`, `address_id`, `review_id`).

Classes: the emoji of the data dictionary, with in brackets the class names of
[`docs/governance.md`](../governance.md): 🔴 [secret], 🟠 [pii.contact] (free text such as
`review.r_desc` is [unclassified]), 🟡 [pii.pseudonymous].

| Layer | Table / object | Holds | Class | Action |
|---|---|---|---|---|
| Bronze, GCS | `customer` | first name, last name, email, phone, **password in plain text** | 🟠 [pii.contact] + 🔴 [secret] | delete the row |
| Bronze, GCS | `customer_payment` → `payment_details` | link to a saved card: **card number, CVV, expiry** | 🔴 [secret] | delete both rows |
| Bronze, GCS | `buyer`, `customer_shipping`, `orders`, `review` (+ `bronze/extractor/orders`) | the id, as buyer / owner | 🟡 [pii.pseudonymous] | token (orders, review), delete (buyer) |
| Bronze, GCS | `shipping_details` (via `customer_shipping`) | street, city, zip, phone | 🟠 [pii.contact] | blank the personal columns, keep `country` |
| Bronze, GCS | `bronze/postgres/customer` (2 files) | first name, last name, email, phone (the connector drops the password) | 🟠 [pii.contact] | delete the row in **each** file |
| Bronze, GCS | `bronze/postgres/customer_shipping`, `orders`, `review` (2 files each) | the id: 2, 6 and 3 rows per file | 🟡 [pii.pseudonymous] | token, as in the legacy files |
| Bronze, GCS | `bronze/postgres/shipping_details` (via `customer_shipping`, 2 files) | street, city, zip, phone | 🟠 [pii.contact] | blank the personal columns in each file |
| Bronze, GCS | `bronze/clickstream/` (335 events), `bronze/_dlq/` (3 rejected events) | `buyer_id` and `session_id` on every event; the DLQ keeps the raw rejected event | 🟡 [pii.pseudonymous] | scanned: **no match for this identifier**. Another person may match: scan before answering |
| Warehouse | `warehouse_group7.orders`, `review`, `customer_shipping`, `shipping_details` | same as above (the legacy tables landed as text) | 🟡 / 🟠 | same as the bronze row |
| Warehouse | `warehouse_group7.fct_order_lines`, `order_lines_pc`, `mv_daily_demand` | **no buyer id** (order, product, country, amounts) | — | nothing to erase; they must not change |
| dbt | `dbt_airflow.fct_order_items` | `buyer_id` | 🟡 | rebuilt by `dbt build` after the sources are fixed |
| dbt | `dbt_airflow.int_buyer_country`, `stg_*` (views) | `buyer_id` | 🟡 | views: follow the sources |
| Logs | BigQuery job history (`INFORMATION_SCHEMA.JOBS`) | the text of every query, **including this erasure's own SQL** | 🟡 | cannot be erased by us (§6) |
| Logs | Airflow logs on the Mac that runs the DAG | task logs; the DAG logs counts, not ids | — | check, nothing found in `alerts.log` |

`customer` and `customer_payment` are **only in bronze files**, not in BigQuery: erasing
only the warehouse leaves the passwords and the card link untouched. This is the most
important line of the table. `bronze/postgres/customer` holds the same people (names,
emails, phones) **twice**, once per extraction run: a request processed on the warehouse
alone, or on `legacy_csv/` alone, leaves them in place.

## 3. Rehearse on a copy

```bash
bq --location=europe-west1 mk -d --label team:g7 --label pipeline:erasure erasure_cl
for t in orders order_items product product_reviews review customer_shipping shipping_details; do
  bq cp -f warehouse_group7.$t erasure_cl.$t        # free: a copy is not a query
done
bq --location=europe-west1 mk -d --label team:g7 --label pipeline:erasure erasure_dbt_cl
```

`dbt build` on the copy writes to `erasure_dbt_cl` and reads `erasure_cl`; it never
touches `dbt_airflow`:

```bash
docker run --rm -v ~/.config/gcloud:/home/dbt/.config/gcloud:ro \
  -e DBT_DATASET=erasure_dbt_cl -e DBT_MAX_BYTES=1073741824 <dbt image> \
  build --profiles-dir . --vars '{bronze_schema: erasure_cl}'
```

Raise `DBT_MAX_BYTES` on purpose: a full build bills about 761 MiB (≈ $0.005).
Run it once **before** the erasure: the baseline must be 61 pass, 0 error. Without that
baseline a red test afterwards proves nothing.

## 4. Erase in the warehouse (the order matters)

One statement per `bq query` call, **never a multi-statement script** (§6, item 1).
`TOKEN` is generated for this run and printed nowhere else; it is not stored.

```bash
TOKEN="ERASED-$(uuidgen | tr A-Z a-z)"
d() { bq query --use_legacy_sql=false --quiet "$1"; }

d "UPDATE T.orders SET buyer_id='$TOKEN' WHERE buyer_id='$ID'"          # the twins too: same buyer_id
d "UPDATE T.review SET buyer_id='$TOKEN', r_desc=NULL, title=NULL WHERE buyer_id='$ID'"
d "UPDATE T.shipping_details SET street_address=NULL, city=NULL, state=NULL, zip=NULL, phone=NULL
   WHERE address_id IN (SELECT address_id FROM T.customer_shipping WHERE c_id='$ID')"
d "UPDATE T.customer_shipping SET c_id='$TOKEN' WHERE c_id='$ID'"       # LAST: the line above needs it
unset TOKEN
```

(`T` is `erasure_cl` for the rehearsal, `warehouse_group7` for the real run.)
Why this shape: `country` is not personal alone and the marts need it per buyer, so the
address row stays with only `address_id` and `country`; the review keeps its **rating**
(product averages do not move) and loses its text, which is the person's own words.
Then rebuild with dbt and verify (§5).

## 5. Verify

```sql
-- 1. the id is gone from every table that held it
SELECT (SELECT COUNT(*) FROM T.orders WHERE buyer_id='ID') o,
       (SELECT COUNT(*) FROM T.review WHERE buyer_id='ID') r,
       (SELECT COUNT(*) FROM T.customer_shipping WHERE c_id='ID') cs;      -- 0, 0, 0
-- 2. the marts did not move (compare with the baseline taken before)
SELECT SUM(units_sold), ROUND(SUM(revenue_eur),2), COUNT(*) FROM dbt_schema.fct_daily_demand;
```

and `dbt build` must end at **61 pass**, reconciliation test included.

**The bronze files** (`customer`, `customer_payment`, `payment_details`, the others of
§2) are Parquet objects: they cannot be edited in place. The method is read → drop or
blank the row → write a new object with the same schema → replace the old one. It was
rehearsed on a local copy of `customer` only (§6). **The real replacement was not done**:
it rewrites the group's source of truth and the bucket keeps the replaced object for 7
days (soft delete). It needs the owner's decision.

## 6. The drill of 2026-11-08: what happened

Identifier: a buyer with 6 order rows (3 real + 3 twins), 3 reviews, 2 addresses, 1 saved
card. Two attempts from the same baseline (the first baseline was 60 pass + 1 error, see item 3; the numbers below are after the fix).

| | Baseline | Naive erasure (delete every row) | Detach (§4) |
|---|---|---|---|
| `fct_daily_demand` units | 693,320 | 693,310 | **693,320** |
| revenue | 19,599,950.31 | 19,599,834.92 (−115.39) | **19,599,950.31** |
| rows | 203,430 | 203,427 | **203,430** |
| products with a rating | 41,323 | 41,322 | **41,323** |
| dbt build | 61 pass | 60 pass, **reconciliation red** | **61 pass** |

The red test after the naive erasure is the gate doing its job: the real view
`mv_daily_demand` still counts the erased sales. Deleting the lines changes the company's
revenue; detaching the person does not.

### What did not work

1. **The first run was a script of six `DELETE`s in one call.** It stopped at the fourth:
   the 50 MiB cap is shared between the statements of a script (16 MiB each, a DML
   statement bills at least 10 MiB). Result: three tables erased, three not, and a dbt
   build that looked fine. A half-done erasure is worse than none. Rule: one statement per
   call, count after each.
2. **Deleting is not the safe choice.** It moved the revenue and removed the only rating
   of one product (table above).
3. **The drill found a bug in our own project.** The reconciliation test looked for
   `mv_daily_demand` in the copy, because dbt 1.12.5 ignores a `schema:` on a single source
   table. The first baseline on the copy was 60 pass, 1 error. Fixed in
   [#25](https://github.com/cristianlrn/albert-platform-group7/pull/25); the image on the
   Airflow Mac still embeds the old `sources.yml` until it is rebuilt.
4. **BigQuery time travel still returns the erased rows.** On the copy, a read taken one
   second before the `UPDATE` returned the 6 orders; the table now returns 0. The window is
   168 hours by default, then 7 days of fail-safe that only Google can read. The erasure is
   complete for users after the update, and for everyone after about 14 days.
5. **The query history keeps the id, and the token next to it.** 23 jobs of the drill
   contain the literal identifier, and each `UPDATE` contains the identifier **and** the
   token. `INFORMATION_SCHEMA.JOBS` keeps them for 180 days and we cannot delete them. So
   the token is **pseudonymisation, not anonymisation**: whoever can read the job history
   can link the token back. Not solved. The only mitigation we found is to limit who may
   read the job history (a governance point, not a command).
6. **Bronze was not erased, only rehearsed.** On a local copy of `customer.parquet`:
   130,766 rows → 130,765, same schema, 10,157,171 → 10,157,136 bytes, identifier absent.
   The local copies were deleted afterwards (they held plain-text passwords). Every
   `bronze/postgres/` table exists twice (two runs), so each rewrite is done in both files.
7. **Not checked:** other datasets of the project that may hold copies (for example
   `bronze_pietri`), Airflow task logs beyond `alerts.log`, backups outside Google, and the clickstream beyond the one identifier of the drill
   (it carries `buyer_id` and `session_id`; 335 events and 3 rejected events were scanned).
   Each is a place to look before telling the person "erased".

### Cost of the drill

Copies free; each DML ≥ 10 MiB; three full dbt builds ≈ 2.2 GiB billed; the bucket scan
was a download (110 MB of legacy files, then 85 MB of `postgres/`, clickstream and DLQ). Under $0.02 in all.

## 7. Cleaning up the rehearsal

The copies hold personal data: drop them as soon as the result is recorded.

```bash
bq rm -r -f -d data-engineering-i2:erasure_cl
bq rm -r -f -d data-engineering-i2:erasure_dbt_cl
```

(Time travel keeps a dropped dataset recoverable for 7 days: the same limit as §6, item 4.)

## 8. What to tell the person

"Your data was erased from the warehouse on <date>. Order records were kept, without
your identity, for accounting. Copies in technical backups and logs disappear within
<14 days / 180 days for query logs>." Never say "everything is deleted": §6 says why.
