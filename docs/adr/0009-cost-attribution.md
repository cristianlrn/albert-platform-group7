# ADR-0009: FinOps by lever size: caps where the money can go, labels, a ledger, and a budget alert still to obtain

- **Status:** proposed
- **Date:** 2026-11-06
- **Author:** Cristian Larrain
- **Lesson:** L09

## Context

The platform costs almost nothing today, so the question of this ADR is not "how do
we save money" but "what would make the bill jump, and who would hear about it".
Every figure below is from `docs/costs.md`, `docs/warehouse-tuning.md` or ADR-0004,
except the dbt line, measured on 2026-11-05.

| What | Value | Source |
|---|---|---|
| Bronze storage and operations | ≈ **$0.003 a month** | `docs/costs.md` L02 |
| BigQuery on demand | estimate 0.07 TiB a month (ADR-0004); measured **0.007 TiB** over 30 days to 2026-11-06. Inside the free TiB either way: **$0** | ADR-0004, `INFORMATION_SCHEMA.JOBS_BY_USER` |
| One full `dbt build` (61 models and tests) | **761 MiB billed** for 185 MiB processed, 62 jobs. A nightly build is 22 GiB a month, 0.02 TiB: $0 | `INFORMATION_SCHEMA.JOBS_BY_USER`, build of 2026-11-05 16:38 UTC |
| Clickstream consumer flushing at every idle poll (the L03 bug) | up to 2.6 M writes a month: **up to $13** | `docs/costs.md` L03 |
| The same with `BATCH` rows or `MAX_WAIT` = 60 s | at most 43,200 writes: **at most $0.22** | `docs/costs.md` L03 |
| Partitioning `fct_order_lines` by month | bytes processed ÷ 3.2 to ÷ 12.8, **billed bytes unchanged** (10 MiB minimum per table) | `docs/warehouse-tuning.md` §2 |
| A careless four-table `SELECT *` | would bill 61.9 MB; stopped by the 50 MiB cap | `docs/warehouse-tuning.md` §5 |

Two readings of that table decide everything. First, **the bill is dominated by
how data is written and read, not by how much there is**: the exposure we found
(the flush rule) would have cost up to 59 times what the fix costs, with the same bytes
stored. That $13 is a maximum computed from the number of writes, not a bill: we cannot
read the bill, so nobody saw that money leave. Second,
**the optimisation we measured does not change the bill at our size**: it saves bytes
processed, and BigQuery bills at least 10 MiB per table anyway. A FinOps rule that
rewards that optimisation would be rewarding a number nobody pays.

## Options considered

| Option | For | Against |
|---|---|---|
| **Caps where money can leave, labels, one ledger, a budget alert once we may read it** | Each control matches a measured way to lose money; cheap to run; the alert catches what the caps miss | A budget alert only notifies, it stops nothing |
| Hard stop: a budget that disables billing at a threshold | The only true ceiling | Disabling billing takes the project down, data included, for everyone; needs billing-admin rights we do not have |
| No controls, rely on the free tier | Nothing to maintain | The flush rule was a real exposure of up to $13 a month (L03); the free TiB hides a query on a large table until it is large |
| Tag and chase every resource's cost to the cent | Full attribution | At $0.003 a month the attribution costs more than what it attributes |

## Decision

1. **Caps at the three places where cost was measured to escape:**
   `maximum_bytes_billed` at 50 MiB on every `bq` and dbt query (ADR-0004,
   `docs/warehouse-tuning.md` §5); the consumer's flush rule (`BATCH` or
   `MAX_WAIT` = 60 s, ADR-0003); and the lifecycle rules of the bucket
   (`infra/lifecycle.json`). These stop money; the rest only reports it.
2. **A budget alert is wanted, and today we can neither read nor create one.** A
   budget exists on the project's billing account, set by the teaching team, but
   our roles miss `billing.accounts.get`, `billing.budgets.list` and
   `billing.resourceAssociations.list` (the role that holds them is Billing Account
   Viewer), and the Cloud Billing Budget API is not enabled in the shared project
   (`docs/costs.md` L09). So no threshold is decided here: **we ask the teaching team
   for Billing Account Viewer and for a named recipient of the budget's emails.** If
   we were free to set one, $5 a month with notifications at $1 and $5 would fit the
   figures above (the $13 maximum, at $0.43 a day, crosses $1 in 3 days and $5 in
   12), as a proposal, not a setting. An alert only notifies and stops nothing.
   **Until it exists, the control is the number ADR-0004 already names: billed TiB a
   month from `INFORMATION_SCHEMA.JOBS_BY_USER`, read weekly.** That view shows only
   the caller's own jobs (the project-wide view is denied: no `jobs.listAll`), so
   each member reads their own number and the group figure is the sum. Measured for
   the last 30 days on 2026-11-06: **4.87 GiB (Colin) + 2.37 GiB (Cristian) = 7.24 GiB
   = 0.007 TiB**, inside the free TiB.
3. **Labels with four keys, applied through Terraform** (`infra/terraform/main.tf`,
   convention in `docs/costs.md`): `team`, `environment`, `pipeline` (`bronze`,
   `warehouse`, `scheduler`, `terraform`) and `lesson`. They answer "who to ask",
   "what may be broken", "which flow cost this" and "why does this exist". They
   replace the two keys (`layer`, `owner`) proposed in the first version of this ADR:
   `pipeline` does the work of `layer`, `team` that of `owner`, and the two documents
   must say the same thing. They are in force on the bucket, `dbt_airflow` and (since
   2026-11-06) `warehouse_group7`; nothing enforces them on a resource made in the
   console, and personal datasets are not labelled.
4. **One ledger, `docs/costs.md`, extended every lesson**, with the same three
   columns as now: item, quantity, cost. A line is added when something new is
   bought or scheduled (the nightly `dbt build` is the next one).
5. **Optimisations are reported in billed bytes first.** A before/after in bytes
   processed (the partitioning ÷ 12.8) is written next to the billed figure, and the
   ledger says which one moved. The saving that would have moved the bill in this project is
   the flush rule (a computed maximum, not a read bill), not the partitioning.

## Consequences

- **Easier:** a surprise has three places to be caught (the cap on the query, the
  rule on the write, the alert on the month), each tied to an exposure we measured.
  The ledger answers "what does the platform cost" in one page.
- **Harder:** the alert and the labels only work if someone reads the notification and
  keeps the four label keys true. Nothing in the pipeline enforces either, except
  Terraform drift for the labels.
- **To watch:** the cap is a per-query limit. Many allowed queries (a dashboard
  refreshing every minute) are not stopped by it; that is the case the alert and the
  billed-TiB number are for. Until the alert exists, nobody is notified: the weekly
  reading of two numbers is a person's job.

**What would change our mind:** the weekly billed-TiB number above 20 TiB for two
months (ADR-0004) moves us to the capacity question, not to more labels. A real spend
above $5 a month, if it comes from storage, would first send us to the lifecycle rules,
and from queries, to partitioning where a partition is large enough that the minimum no
longer hides the saving (a few hundred MB, `docs/warehouse-tuning.md`).
