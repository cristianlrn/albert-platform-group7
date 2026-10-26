# Data flows

One row per flow: where the data comes from, what it is, who uses it, how often
it moves, and in which format.

| # | Source | Data | Consumer | Frequency | Format | Notes |
|---|---|---|---|---|---|---|
| 1 | Storefront (checkout) | Orders, order lines (`orders`, `order_items`) | PostgreSQL `marketplace` | Continuous, per order | Transactional writes | Every order exists twice in the history (twin 0–4 days later) |
| 2 | Storefront (checkout) | Payments (`payment`), one per order | PostgreSQL | Continuous | Transactional writes | Linked to a saved card |
| 3 | Storefront (accounts) | Customers, buyers, addresses, saved cards, subscriptions (`customer`, `buyer`, `shipping_details`, `payment_details`, `subscription`) | PostgreSQL | Continuous | Transactional writes | **Personal data, plain-text passwords, card numbers with CVV** |
| 4 | Storefront (reviews, wishlists, cart) | Reviews, ratings, wishlists, carts | PostgreSQL | Continuous | Transactional writes | Free text (`review`) |
| 5 | Sellers / back office | Catalogue: products, prices, stock (`product`, seller tables) | PostgreSQL | Continuous | Transactional writes | Prices at full float precision |
| 6 | Logistics | Shipments and carriers (`shipment`, `carrier`) | PostgreSQL | Continuous, per order line | Transactional writes | Status changes over time (processing → delivered) |
| 7 | Storefront (web) | Clickstream events | Kafka topic `clickstream` | Streaming, seconds | JSON events | Not stored anywhere today |
| 8 | PostgreSQL | Orders, customers, products | Analysts (reports) | On demand | Direct SQL on the production DB | Competes with checkout |
| 9 | PostgreSQL | Selected tables | Analysts' spreadsheets | Nightly | CSV export (`legacy_csv`) | Index column, phone numbers lose their leading zero |
| 10 | *(missing)* | Units sold per product × country × day | ML team (demand forecast) | Daily | Does not exist yet | Target gold table, see `model/star-daily-demand.md` |

## Under the matrix, answer

- **Which flows carry personal data?** Flows 1–4 and 6 (buyer IDs, names,
  emails, phones, addresses), and especially flow 3, which carries passwords and
  card numbers with CVVs. Flows 8 and 9 then copy that personal data to analysts
  and spreadsheets. Flow 7 carries behavioural data linked to a session or
  customer.
- **Which consumers read directly from a system that also serves customers?**
  The analysts (flow 8) query the production PostgreSQL that checkout writes to.
  The nightly CSV export (flow 9) also runs against it.
- **Where could the same figure be computed twice, in two different ways?**
  Revenue: from `orders` + `order_items` (with or without removing duplicate
  orders), from `payment` amounts, or from the CSV in a spreadsheet. Each report
  makes its own choice, so the figures disagree. Units sold has the same
  problem, since the duplicate orders double the lines.
