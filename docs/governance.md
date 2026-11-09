# Data governance: classification, access, and what we could not enforce

Scope: every column of the two datasets group 7 owns in `data-engineering-i2`
(`warehouse_group7` and `dbt_airflow`, 118 columns in 24 tables) read from
`INFORMATION_SCHEMA.COLUMNS` on 2026-11-08. The bronze bucket keeps the classification of
[`docs/data-dictionary.md`](data-dictionary.md) (🔴 secret, 🟠 personal, 🟡 pseudonymous), which
this file maps onto the classes below (🔴 = `secret`, 🟠 = `pii.contact`, and `unclassified` for free
text, 🟡 = `pii.pseudonymous`). Personal data in bronze is the reason this file exists.

## 1. The classes

| Class | Meaning | Examples here |
|---|---|---|
| `public` | Could be shown on the storefront or in the course | calendar, the six delivery countries |
| `internal` | Business data with no personal content. Not for outsiders | prices, quantities, order dates |
| `pii.pseudonymous` | An identifier that links to a person once joined with the customer tables | `buyer_id`, `c_id`, `payment_id` |
| `pii.contact` | Directly identifies or contacts a person | street, town, region, postcode, phone |
| `unclassified` | **Free text. We cannot tell what is in it, so we do not claim it is clean** | `review.r_desc`, `review.title`, `product.p_desc` |
| `secret` | Must never reach the warehouse | passwords, card numbers, CVV, expiry. Excluded by the connector (`ingestion/connector/streams.json`), **but still in the files of `bronze/legacy_csv/`** (§5) |

**Owner.** Every column below is owned by **group 7**, and the role that answers questions
about it is the data engineer who loaded or modelled it: Cristian for the bronze copies and the
gold models, Colin for the tuning tables and the scheduler's dataset. "Nobody", the owner of
these columns before this file, is what we are removing; a named person is the minimum, not a
service desk.

## 2. Every column

Counts: **90 `internal`, 10 `pii.pseudonymous`, 7 `public`, 6 `unclassified`, 5 `pii.contact`**.
The five `pii.contact` columns are all in `warehouse_group7.shipping_details`; they are the only
place in either dataset that holds a street, a town, a postcode or a phone number.

#### `warehouse_group7.customer_shipping`

| Column | Class | Why |
|---|---|---|
| `_csv_index` | internal | Row number of the export, no meaning |
| `address_id` | internal | No personal content |
| `c_id` | pii.pseudonymous | Identifier that links to a person once joined with the customer tables |
| `is_default` | internal | No personal content |

#### `warehouse_group7.fct_order_lines`

| Column | Class | Why |
|---|---|---|
| `order_date` | internal | No personal content |
| `order_id` | internal | No personal content |
| `p_id` | internal | No personal content |
| `country` | internal | One of six delivery countries; identifies nobody alone |
| `qty` | internal | No personal content |
| `unit_price_eur` | internal | No personal content |
| `line_revenue_eur` | internal | No personal content |

#### `warehouse_group7.mv_daily_demand`

| Column | Class | Why |
|---|---|---|
| `order_date` | internal | No personal content |
| `p_id` | internal | No personal content |
| `country` | internal | One of six delivery countries; identifies nobody alone |
| `units_sold` | internal | No personal content |
| `revenue_eur` | internal | No personal content |
| `orders_count` | internal | No personal content |

#### `warehouse_group7.order_items`

| Column | Class | Why |
|---|---|---|
| `order_id` | internal | No personal content |
| `p_id` | internal | No personal content |
| `qty` | internal | No personal content |
| `price_at_purchase` | internal | No personal content |

#### `warehouse_group7.order_lines_pc`

| Column | Class | Why |
|---|---|---|
| `order_date` | internal | No personal content |
| `order_id` | internal | No personal content |
| `p_id` | internal | No personal content |
| `country` | internal | One of six delivery countries; identifies nobody alone |
| `qty` | internal | No personal content |
| `unit_price_eur` | internal | No personal content |
| `line_revenue_eur` | internal | No personal content |

#### `warehouse_group7.orders`

| Column | Class | Why |
|---|---|---|
| `_csv_index` | internal | Row number of the export, no meaning |
| `order_id` | internal | No personal content |
| `buyer_id` | pii.pseudonymous | Identifier that links to a person once joined with the customer tables |
| `discount_id` | internal | No personal content |
| `payment_id` | pii.pseudonymous | Identifier that links to a person once joined with the customer tables |
| `order_date` | internal | No personal content |

#### `warehouse_group7.product`

| Column | Class | Why |
|---|---|---|
| `_csv_index` | internal | Row number of the export, no meaning |
| `p_id` | internal | No personal content |
| `p_name` | internal | No personal content |
| `p_desc` | unclassified | Free text written by a seller: may contain contact details. We cannot tell what is in it |
| `price` | internal | No personal content |
| `qty` | internal | No personal content |
| `category_id` | internal | No personal content |

#### `warehouse_group7.product_reviews`

| Column | Class | Why |
|---|---|---|
| `_csv_index` | internal | Row number of the export, no meaning |
| `p_id` | internal | No personal content |
| `review_id` | internal | No personal content |

#### `warehouse_group7.review`

| Column | Class | Why |
|---|---|---|
| `_csv_index` | internal | Row number of the export, no meaning |
| `review_id` | internal | No personal content |
| `buyer_id` | pii.pseudonymous | Identifier that links to a person once joined with the customer tables |
| `r_desc` | unclassified | Free text written by a buyer: may contain anything. We cannot tell what is in it |
| `title` | unclassified | Free text written by a buyer. We cannot tell what is in it |
| `rating` | internal | No personal content |
| `seller_product_flag` | internal | No personal content |

#### `warehouse_group7.shipping_details`

| Column | Class | Why |
|---|---|---|
| `_csv_index` | internal | Row number of the export, no meaning |
| `address_id` | internal | No personal content |
| `street_address` | pii.contact | Directly identifies or contacts a person (street, town, postcode, phone); region and town only identify with the other fields |
| `city` | pii.contact | Directly identifies or contacts a person (street, town, postcode, phone); region and town only identify with the other fields |
| `state` | pii.contact | Directly identifies or contacts a person (street, town, postcode, phone); region and town only identify with the other fields |
| `zip` | pii.contact | Directly identifies or contacts a person (street, town, postcode, phone); region and town only identify with the other fields |
| `country` | internal | One of six delivery countries; identifies nobody alone |
| `phone` | pii.contact | Directly identifies or contacts a person (street, town, postcode, phone); region and town only identify with the other fields |

#### `dbt_airflow.dim_country`

| Column | Class | Why |
|---|---|---|
| `country` | public | One of six delivery countries; identifies nobody alone |

#### `dbt_airflow.dim_date`

| Column | Class | Why |
|---|---|---|
| `date` | public | Calendar |
| `day_of_week` | public | Calendar |
| `iso_week` | public | Calendar |
| `month` | public | Calendar |
| `quarter` | public | Calendar |
| `year` | public | Calendar |

#### `dbt_airflow.dim_product`

| Column | Class | Why |
|---|---|---|
| `p_id` | internal | No personal content |
| `p_name` | internal | No personal content |
| `category_id` | internal | No personal content |
| `list_price` | internal | No personal content |
| `reviews_count` | internal | No personal content |
| `avg_rating` | internal | No personal content |

#### `dbt_airflow.fct_daily_demand`

| Column | Class | Why |
|---|---|---|
| `order_date` | internal | No personal content |
| `p_id` | internal | No personal content |
| `country` | internal | One of six delivery countries; identifies nobody alone |
| `units_sold` | internal | No personal content |
| `revenue_eur` | internal | No personal content |
| `orders_count` | internal | No personal content |

#### `dbt_airflow.fct_order_items`

| Column | Class | Why |
|---|---|---|
| `order_id` | internal | No personal content |
| `order_date` | internal | No personal content |
| `buyer_id` | pii.pseudonymous | Identifier that links to a person once joined with the customer tables |
| `p_id` | internal | No personal content |
| `country` | internal | One of six delivery countries; identifies nobody alone |
| `qty` | internal | No personal content |
| `unit_price` | internal | No personal content |
| `line_revenue_eur` | internal | No personal content |

#### `dbt_airflow.int_buyer_country`

| Column | Class | Why |
|---|---|---|
| `buyer_id` | pii.pseudonymous | Identifier that links to a person once joined with the customer tables |
| `country` | internal | One of six delivery countries; identifies nobody alone |

#### `dbt_airflow.int_product_ratings`

| Column | Class | Why |
|---|---|---|
| `p_id` | internal | No personal content |
| `reviews_count` | internal | No personal content |
| `avg_rating` | internal | No personal content |

#### `dbt_airflow.stg_customer_shipping`

| Column | Class | Why |
|---|---|---|
| `address_id` | internal | No personal content |
| `c_id` | pii.pseudonymous | Identifier that links to a person once joined with the customer tables |
| `is_default` | internal | No personal content |

#### `dbt_airflow.stg_order_items`

| Column | Class | Why |
|---|---|---|
| `order_id` | internal | No personal content |
| `p_id` | internal | No personal content |
| `qty` | internal | No personal content |
| `unit_price` | internal | No personal content |

#### `dbt_airflow.stg_orders`

| Column | Class | Why |
|---|---|---|
| `order_id` | internal | No personal content |
| `buyer_id` | pii.pseudonymous | Identifier that links to a person once joined with the customer tables |
| `payment_id` | pii.pseudonymous | Identifier that links to a person once joined with the customer tables |
| `order_date` | internal | No personal content |

#### `dbt_airflow.stg_product`

| Column | Class | Why |
|---|---|---|
| `p_id` | internal | No personal content |
| `p_name` | internal | No personal content |
| `p_desc` | unclassified | Free text written by a seller: may contain contact details. We cannot tell what is in it |
| `list_price` | internal | No personal content |
| `stock_qty` | internal | No personal content |
| `category_id` | internal | No personal content |

#### `dbt_airflow.stg_product_reviews`

| Column | Class | Why |
|---|---|---|
| `p_id` | internal | No personal content |
| `review_id` | internal | No personal content |

#### `dbt_airflow.stg_review`

| Column | Class | Why |
|---|---|---|
| `review_id` | internal | No personal content |
| `buyer_id` | pii.pseudonymous | Identifier that links to a person once joined with the customer tables |
| `review_text` | unclassified | Free text written by a buyer: may contain anything. We cannot tell what is in it |
| `title` | unclassified | Free text written by a buyer. We cannot tell what is in it |
| `rating` | internal | No personal content |
| `seller_product_flag` | internal | No personal content |

#### `dbt_airflow.stg_shipping_details`

| Column | Class | Why |
|---|---|---|
| `address_id` | internal | No personal content |
| `country` | internal | One of six delivery countries; identifies nobody alone |

**Two things worth reading in that list.**
- `fct_order_items.buyer_id` (gold) is `pii.pseudonymous` and is only there to join the delivery
  country. `fct_daily_demand`, the table the ML team reads, has no buyer column at all: that is
  the table to grant widely, and the one to keep consuming.
- `product.p_desc` is marked `unclassified` because a seller wrote it. We did not read all
  42,858 descriptions to decide; the class says that nobody did.

## 3. The access matrix

What each role may do **by class**. "Engineer" is a group member.

| Role | public | internal | pii.pseudonymous | pii.contact | unclassified | secret |
|---|---|---|---|---|---|---|
| **Analyst** (reads the gold tables) | read | read | no | no | no | no |
| **Engineer** (group member) | read | read | read | read, only to fix a defect, and noted in the pull request | read | no: never in the warehouse |
| **ML service account** (reads `fct_daily_demand`) | read | read | no | no | no | no |
| **The scheduler** (Airflow, runs `dbt build`) | read, write in `dbt_airflow` | read, write in `dbt_airflow` | read (staging joins buyers) | **no** (staging selects `address_id` and `country` only) | read (staging selects review text) | no |

**For each "no", what to do when the data is genuinely needed:**
- *pii.pseudonymous / unclassified, as Analyst or ML:* ask an Engineer in writing, name the
  question and the columns, and receive an **aggregate or a view** that answers it. A copy of
  the column is not an answer.
- *pii.contact, as anyone but an Engineer:* a named group member reads it, for a stated reason,
  and records it in the pull request or the ticket. Contact data is never exported out of the
  dataset (Cristian's condition when he granted write access on 2026-10-30: no exports, no screenshots).
- *secret:* there is no route. If a secret is in the warehouse, that is the incident.

## 4. What the policy tags enforce, and what they do not

Before tagging, the question the course asks: **what reads these columns?** In this repository,
only three things read `shipping_details`, and **none reads a `pii.contact` column**:
`dbt/models/staging/stg_shipping_details.sql` (`address_id`, `country`), `warehouse/01_fct_order_lines.sql`
(`address_id`, `country`) and the demo's poisoned view (`address_id`, `country`). So tagging
the five contact columns breaks no model. The audit log did not help: its query returned one
entry for the table in 30 days (a job by Cristian on 2026-10-30) and none by query text, so it
is not evidence that nothing else reads it. The evidence is the code.

**Status on 2026-11-09: classified, not enforced.** The design is in ADR-0010: a taxonomy
`group7-data-classification` with one policy tag `pii_contact` (a display name cannot contain a dot),
attached to the five columns, with Fine-Grained Reader given to the two group members only. It is
**not applied**: tagging takes effect immediately for everyone, including the dataset's owner, so
it waits for his agreement, and it will be added to `infra/terraform/` in its own pull request
with the proof that a read of `phone` is refused. Until then the five columns have a class and
no technical protection, which is the honest state of this file. Taxonomies can be created in
this project (another group has one: `taxonomies list` works), so the obstacle is a decision,
not a missing right; whether we may *grant* Fine-Grained Reader is untested.

## 5. Gaps between the matrix and reality, written down

- **The matrix describes roles that do not exist.** We could not create service accounts
  (`iam.serviceAccounts.create` denied, `infra/iam.md`). There is no "ML service account"
  and no "scheduler" identity: the scheduler runs with **Colin's own gcloud login**, which means
  its rights are Colin's, not the narrow ones in the matrix. The matrix is what we would
  grant; today one person's login does all of it.
- **The whole class can read our warehouse.** The dataset's access list holds the special
  groups `projectReaders` and `projectWriters` of the shared class project, so every student can
  read `warehouse_group7` and every `projectEditor` can write to it. The bronze bucket is the
  same (`projectViewer` reads it). We cannot see who is in those groups, and the project-level
  bindings are denied to us. **This is the biggest gap in the file**, larger than any tag: a
  policy tag on `phone` does not matter if the table itself is open to the class.
- **Bronze still holds personal data and secrets in its Parquet files.** The legacy export in
  `bronze/legacy_csv/` has `customer` (name, email, phone and the **password in plain text**) and
  `customer_payment` → `payment_details` (**card number, CVV**, expiry), and none of that is in
  BigQuery (found by scanning the 29 tables, `docs/runbooks/erasure.md` §2). The connector's
  output in `bronze/postgres/` leaves the secrets out but keeps names, emails and phones. This is the
  `secret` class sitting in the bucket the whole class can read: the most serious line of this file.
  Policy tags apply to BigQuery columns; they do not reach the bucket.
- **Nobody can be refused a look at the query history.** `INFORMATION_SCHEMA.JOBS` keeps the text of
  every query for 180 days, including a statement that names a person and the token that replaced
  them (`docs/runbooks/erasure.md` §6, item 5). A token in an `UPDATE` is pseudonymisation, not
  anonymisation, until we restrict who may read the job history, which we cannot do from this
  project.
- **Free text stays unclassified.** We did not scan the reviews for personal data.
- **No column-level audit.** We could not show who read what.
