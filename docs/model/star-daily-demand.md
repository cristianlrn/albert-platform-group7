# Star schema sketch: daily demand

Requested by the ML team: units sold per product, per country, per day.

1. **Business process:** selling products (order lines of real, non-duplicate
   orders).
2. **Grain:** one row per product, per delivery country, per calendar day.
3. **Dimensions:**
   - `dim_product`: product ID, name, category (shared with a future
     `fct_reviews`, so it is a conformed dimension)
   - `dim_country`: country name. `orders` has no address of its own, so the
     country comes from the buyer's default shipping address
     (`orders.buyer_id → customer_shipping (is_default = '1') → shipping_details.country`).
     All of a customer's addresses are in one country, so this is unambiguous.
   - `dim_date`: date, day of week, ISO week, month, year
4. **Facts:**
   - `units_sold`: sum of `order_items.qty`. **Additive.**
   - `revenue_eur`: sum of `qty × price_at_purchase`. **Additive.**
   - `orders_count`: number of distinct orders containing the product.
     **Not additive** across products (one order can hold several products).

```mermaid
erDiagram
  FCT_DAILY_DEMAND }o--|| DIM_PRODUCT : "product_id"
  FCT_DAILY_DEMAND }o--|| DIM_COUNTRY : "country_code"
  FCT_DAILY_DEMAND }o--|| DIM_DATE : "date"
  FCT_DAILY_DEMAND {
    date date
    string product_id
    string country_code
    int units_sold
    numeric revenue_eur
  }
```

**What the platform must carry from the first ingestion:** `orders.order_id`,
`order_date`, `buyer_id`; `order_items.p_id`, `qty`, `price_at_purchase`;
`product.category_id` and `category.name`; `customer_shipping` and
`shipping_details.country` (to get the country).

**Known gaps:**
- The seller cannot be a dimension at this grain: an order line does not say
  which seller sold the product.
- Duplicate orders must be removed in silver, or every count here doubles. The
  twins have **different `order_id`s** (222,644 rows, 222,644 distinct ids, 111,322
  pairs sharing buyer, lines and a 0-4 day gap). Settled in L04-L05: the twin of
  order N is order N + 111322, so the real orders are `order_id <= 111322`. The rule
  lives in one place, `dbt/models/staging/stg_orders.sql` (evidence:
  `warehouse/03_checks.sql`). A rule on buyer and basket was tried first and was
  wrong on 2 orders.
- Days with zero sales produce no row. The ML team must decide whether they
  want explicit zeros.
