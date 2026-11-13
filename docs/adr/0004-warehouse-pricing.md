# ADR-0004: Pay BigQuery on demand, with a per-query bytes cap

- **Status:** proposed
- **Date:** 2026-10-30
- **Author:** Colin Pietri
- **Lesson:** L04

## Context

BigQuery is our warehouse (ADR-0001). It can be paid two ways: **on demand**,
per byte a query bills ($7.50 per TiB in europe-west1, first TiB each month
free), or **capacity**, slots rented by the hour whether queries run or not.

The workload below is an estimate for Albert's Marketplace once silver and gold
exist. The per-query sizes are **measured** on our bronze copies (L04-EX1,
cache off); the counts are **estimated** from ADR-0001 (a team of 3–4 analysts,
one daily ML table) and labelled as such.

| What | Value | Source |
|---|---|---|
| Data in the warehouse | ≈ 100–200 MB across the seven tables lessons 4–5 read | Measured: `orders` 13.9 MB, `order_items` 21.2 MB, `review` 28.6 MB… |
| Queries a day | ≈ 160: ~100 analyst queries, ~40 dashboard tile refreshes, ~20 dbt models in the nightly build, 1 ML extract | Estimate |
| Concentration | Analysts and dashboards 09:00–18:00 on weekdays; dbt and the ML extract once, at night | Estimate (ADR-0001: daily freshness is enough) |
| Bytes **processed** per query | 0.85 MiB (partitioned, one quarter) to 12.5 MiB (untuned, 12 months) | Measured, L04-EX1 |
| Bytes **billed** per query | ≥ 10 MiB **per table referenced**: Q3 (two tables) billed 20 MiB to process 3.8 MiB | Measured, L04-EX1 |
| People querying at the peak | 3–4 | ADR-0001 |

At our size the **10 MiB minimum per table**, not the data, sets the bill.

## Options considered

| Option | For | Against |
|---|---|---|
| **On demand** | Nothing to pay while idle; no sizing; our volume sits inside the free TiB | Bill unbounded in principle: one careless query on a large table is billed in full |
| **Capacity, Standard edition, 50-slot baseline 24/7** | Predictable bill; no per-byte surprise | Paid every hour of the month, used ~8 h a weekday |
| **Capacity, Standard edition, autoscaling from 0** | Pays only while queries run | Billed per slot-second with a 1-minute minimum per use, so many tiny queries each cost a full minute of slots |

## Criteria: the crossover arithmetic

Prices are list prices: on demand $7.50/TiB (course figure for europe-west1);
Standard edition **$0.04 per slot-hour, US list price** — we could not confirm
the europe-west1 rate on the pricing page, which is usually a little higher.

- **On demand, today:** 160 queries × ~15 MiB billed ≈ 2.4 GiB a day ≈
  **0.07 TiB a month**, inside the free TiB: **$0**. Even with every query
  untuned and billed 20 MiB: 0.1 TiB, still $0.
- **Measured since:** over the 30 days to 2026-11-06 the two of us were billed
  **7.24 GiB = 0.007 TiB** (see `docs/adr/0009-cost-attribution.md` and
  `docs/costs.md`), about a tenth of the estimate above. The estimate assumed
  160 queries a day at ~15 MiB and was a deliberately high guess; the decision
  does not move, the volume is far inside the free TiB either way.
- **Capacity, 50 slots 24/7:** 50 × $0.04 × 730 h = **$1,460 a month**.
  Crossover with on demand: 1 + 1,460 / 7.50 ≈ **196 TiB a month**.
- **Capacity, autoscaling from 0:** 160 uses × 1 min × 50 slots ≈ 133
  slot-hours a day ≈ $5.30 a day ≈ **$160 a month**. Crossover:
  1 + 160 / 7.50 ≈ **22 TiB a month**.

We are about **300 times below** the cheaper crossover. Capacity buys
predictability we do not need, at a price we would pay for nothing.

## Decision

**On demand**, with `maximum_bytes_billed` on every query so one mistake fails
instead of being billed: 50 MiB today (where it is set, and the error it
produces: `docs/warehouse-tuning.md`).

## Consequences

- **What it costs us:** the bill is unbounded by design. At our size a
  careless full scan of everything is ~200 MB, about $0.0014; at 1,000× our
  volume it is ~$1.40 a query, and a dashboard tile refreshing it every five
  minutes through office hours (12 × 9 h × 22 days) would cost ~$3,300 a
  month. The cap is the only thing between us and
  that, so it is not optional.
- **Tuning pays in bytes, so in euros**, on this meter: partitioning cut Q2
  12.8×. On a time-billed warehouse the same change would mostly save
  seconds. The reverse is true of the result cache: it is free on demand, but
  it is invalidated whenever a source table changes, so tables loaded every
  night only hit it within the day.
- **The minimum bills dominate:** joining four small tables bills 40 MiB even
  if each read is tiny. Fewer, wider gold tables cost less than many joins.

**What would change our mind**, as a number we can watch: **billed TiB per
month**, from `INFORMATION_SCHEMA.JOBS_BY_USER` (`SUM(total_bytes_billed)`).
Above **20 TiB for two consecutive months**, re-run this arithmetic against
autoscaled capacity, with the confirmed europe-west1 slot price. That is about
300 times today's volume, so the realistic trigger is the data growing, not
the team.
