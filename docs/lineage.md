# Lineage

From the seven bronze tables of `warehouse_group7` to the two facts. Generated from
the `ref()` and `source()` calls of `dbt/models/` (`dbt docs generate` draws the same
graph with column detail).

```mermaid
flowchart LR
  subgraph bronze [bronze: warehouse_group7, every column text]
    o[orders]
    oi[order_items]
    p[product]
    r[review]
    pr[product_reviews]
    cs[customer_shipping]
    sd[shipping_details]
  end
  subgraph silver [silver: views]
    so[stg_orders<br/>twins removed]
    soi[stg_order_items]
    sp[stg_product]
    sr[stg_review]
    spr[stg_product_reviews]
    scs[stg_customer_shipping]
    ssd[stg_shipping_details<br/>country only]
  end
  subgraph inter [intermediate: views]
    ibc[int_buyer_country<br/>default address]
    ipr[int_product_ratings<br/>aggregated reviews]
  end
  subgraph gold [gold: tables]
    foi[fct_order_items]
    fdd[fct_daily_demand]
    dp[dim_product]
    dc[dim_country]
    dd[dim_date]
  end
  o --> so
  oi --> soi
  p --> sp
  r --> sr
  pr --> spr
  cs --> scs
  sd --> ssd
  scs --> ibc
  ssd --> ibc
  spr --> ipr
  sr --> ipr
  so --> foi
  soi --> foi
  ibc --> foi
  foi --> fdd
  sp --> dp
  ipr --> dp
  ssd --> dc
  so --> dd
  mv[(mv_daily_demand<br/>hand-built, warehouse/)] -. reconciliation test .-> fdd
```

## Where a number comes from (example: `units_sold` in `fct_daily_demand`)

`order_items.qty` (text) → `stg_order_items.qty` (cast to INT64) → kept only for real
orders by the join to `stg_orders` (`order_id <= 111322`) → given a country by
`int_buyer_country` (default address) → `fct_order_items.qty` → summed per (day,
product, country) in `fct_daily_demand.units_sold`.

## Where the two fan-outs are removed

- **Addresses**: a buyer has several. `int_buyer_country` keeps the default one, and
  its test fails if there were two.
- **Reviews**: a product has many. `int_product_ratings` aggregates them before the
  join to `dim_product`; no fact is ever joined to reviews.
