# Data dictionary (v1)

What is landed in bronze: `bronze/legacy_csv/<table>/ingest_date=2026-10-13/`.
In bronze **every column is stored as a string** (see
[ADR-0002](adr/0002-bronze-layout.md)). The *source type* below is the type in
the PostgreSQL schema (`db/migrations/` of the company repo), which silver will
cast to.

Every legacy table also has `_csv_index`, pandas' index column from the export
(renamed from `Unnamed: 0`). It has no meaning and is not personal data. Only
`order_items` and `payment` lack it.

**PII legend:** 🔴 **secret** (must never leave the source; never in silver) ·
🟠 **personal data** (identifies or contacts a person; restricted access) ·
🟡 **pseudonymous ID** (links to a person) · — not personal.

## Customers and accounts

| Table | Column | Source type | Meaning | PII |
|---|---|---|---|---|
| customer | c_id | varchar(40) | Customer ID (buyers and sellers) | 🟡 |
| customer | fname | varchar(200) | First name | 🟠 |
| customer | lname | varchar(30) | Last name | 🟠 |
| customer | phone | char(10) | Mobile phone, **leading zero** | 🟠 |
| customer | email | varchar(250) | Email address | 🟠 |
| customer | pwd | varchar(60) | **Password in plain text** | 🔴 |
| buyer | buyer_id | varchar(40) | Customer who buys (FK → customer) | 🟡 |
| seller | seller_id | varchar(40) | Customer who sells (FK → customer) | 🟡 |
| seller | seller_type | varchar(200) | Kind of seller | — |
| seller | seller_name | varchar(1000) | Shop name (may be a person's name) | 🟠 |
| subscription | subscription_id | integer | Subscription ID | — |
| subscription | c_id | varchar(40) | Subscriber | 🟡 |
| subscription | start_date | date | Start | — |
| subscription | end_date | date | End | — |

## Addresses and payment means

| Table | Column | Source type | Meaning | PII |
|---|---|---|---|---|
| shipping_details | address_id | integer | Address ID | — |
| shipping_details | street_address | varchar(100) | Street and number | 🟠 |
| shipping_details | city | varchar(100) | Town | 🟠 |
| shipping_details | state | varchar(100) | Region | 🟠 (with other fields) |
| shipping_details | zip | varchar(10) | Postcode, text (NL has letters) | 🟠 |
| shipping_details | country | varchar(60) | Country, one of six | — (alone) |
| shipping_details | phone | char(10) | Phone, repeated from customer | 🟠 |
| customer_shipping | address_id | integer | FK → shipping_details | — |
| customer_shipping | c_id | varchar(40) | FK → customer | 🟡 |
| customer_shipping | is_default | char(1) | '1' = default address | — |
| payment_details | payment_id | integer | Saved card ID | — |
| payment_details | card_no | bigint | **Full card number (PAN)** | 🔴 |
| payment_details | cvv | smallint | **Card CVV**, lost leading zeros | 🔴 |
| payment_details | expiry_date | date | Card expiry | 🔴 |
| payment_details | billing_address | varchar(500) | Address glued without separators | 🟠 |
| customer_payment | payment_id | integer | FK → payment_details | — |
| customer_payment | c_id | varchar(40) | FK → customer | 🟡 |
| customer_payment | is_default | char(1) | '1' = default card | — |

## Catalogue

| Table | Column | Source type | Meaning | PII |
|---|---|---|---|---|
| category | category_id | integer | Category ID | — |
| category | name | varchar(30) | Category name | — |
| category | c_desc | varchar(20) | Description | — |
| product | p_id | varchar(10) | Product ID | — |
| product | p_name | varchar(1000) | Name (6 empty, some "None"/"NA" strings) | — |
| product | p_desc | varchar(5000) | Description | — |
| product | price | numeric | Catalogue price, **full float precision** | — |
| product | qty | integer | Stock | — |
| product | category_id | integer | FK → category | — |
| product_images | p_id, p_image | varchar | Product → image URL | — |
| seller_products | seller_id, p_id | varchar | Which seller lists which product | 🟡 (seller_id) |
| daily_deals | p_id, deal_date, discount | — | Empty | — |
| discount | discount_id, discount_name, d_desc, discount_amt | — | Empty | — |

## Orders, payments, shipments

| Table | Column | Source type | Meaning | PII |
|---|---|---|---|---|
| orders | order_id | integer | Order ID. **Every order appears twice** (twin 0–4 days later) | — |
| orders | buyer_id | varchar(40) | FK → buyer | 🟡 |
| orders | discount_id | integer | Always empty | — |
| orders | payment_id | integer | Saved card used, FK → payment_details | 🟡 |
| orders | order_date | date | Order date | — |
| order_items | order_id | integer | FK → orders | — |
| order_items | p_id | varchar(10) | FK → product | — |
| order_items | qty | integer | Units | — |
| order_items | price_at_purchase | numeric(10,2) | Unit price in €, rounded to cents | — |
| payment | transaction_id | integer | Transaction ID | — |
| payment | order_id | integer | FK → orders | — |
| payment | payment_id | integer | FK → payment_details | 🟡 |
| payment | amount | numeric(10,2) | Amount in € | — |
| payment | method | varchar(20) | Payment method | — |
| payment | status | varchar(10) | Status | — |
| payment | created_at | timestamp | Time of payment | — |
| shipment | shipping_id | integer | Shipment ID | — |
| shipment | order_id, p_id | — | One shipment per order line | — |
| shipment | carrier_id | integer | FK → carrier | — |
| shipment | shipment_type | char(2) | 'PP' / 'NP' | — |
| shipment | status | varchar(10) | processing / in_transit / delivered | — |
| shipment | est_delivery_date, actual_delivery_date | date | Delivery dates | — |
| carrier | carrier_id, carrier_name | — | Four fictional carriers | — |
| cart | cart_id, buyer_id, total_qty, total_price | — | Empty in the export | 🟡 (buyer_id) |
| cart_items | cart_id, p_id, qty | — | Empty | — |
| returns | return_id, buyer_id, p_id, order_id | — | Empty | 🟡 (buyer_id) |

## Reviews and wishlists

| Table | Column | Source type | Meaning | PII |
|---|---|---|---|---|
| review | review_id | integer | Review ID | — |
| review | buyer_id | varchar(40) | Author | 🟡 |
| review | r_desc | varchar(20000) | Free text: **may contain personal data** written by the buyer | 🟠 |
| review | title | varchar(300) | Title | 🟠 (free text) |
| review | rating | int | 1–5 | — |
| review | seller_product_flag | char(1) | 'S' seller review / 'P' product review | — |
| review_images | review_id, review_img | — | Review → image URL | — |
| product_reviews | p_id, review_id | — | Product ↔ review | — |
| seller_reviews | seller_id, review_id | — | Seller ↔ review | 🟡 |
| wishlist_item | product_id, buyer_id | — | Wishlist entries | 🟡 |

## What this tells lesson 3

- **Never ingest:** `customer.pwd`, `payment_details.card_no`, `cvv`,
  `expiry_date`. They have no analytical use.
- **Restricted:** names, emails, phones, addresses, review free text.
- **Pseudonymous IDs** (`c_id`, `buyer_id`) are needed for joins: keep them,
  but treat them as personal data (GDPR).
