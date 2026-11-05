# ADR-0009: FinOps by lever size: caps where the money can go, a low budget alert, a ledger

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
| BigQuery on demand, expected | 0.07 TiB billed a month, inside the free TiB: **$0** | ADR-0004 |
| One full `dbt build` (61 models and tests) | **761 MiB billed** for 185 MiB processed, 62 jobs. A nightly build is 22 GiB a month, 0.02 TiB: $0 | `INFORMATION_SCHEMA.JOBS_BY_USER`, build of 2026-11-05 16:38 UTC |
| Clickstream consumer flushing at every idle poll (the L03 bug) | up to 2.6 M writes a month: **up to $13** | `docs/costs.md` L03 |
| The same with `BATCH` rows or `MAX_WAIT` = 60 s | at most 43,200 writes: **at most $0.22** | `docs/costs.md` L03 |
| Partitioning `fct_order_lines` by month | bytes processed ÷ 3.2 to ÷ 12.8, **billed bytes unchanged** (10 MiB minimum per table) | `docs/warehouse-tuning.md` §2 |
| A careless four-table `SELECT *` | would bill 61.9 MB; stopped by the 50 MiB cap | `docs/warehouse-tuning.md` §5 |

Two readings of that table decide everything. First, **the bill is dominated by
how data is written and read, not by how much there is**: the one real incident (the
flush rule) cost 59 times what the fix costs, with the same bytes stored. Second,
**the optimisation we measured does not change the bill at our size**: it saves bytes
processed, and BigQuery bills at least 10 MiB per table anyway. A FinOps rule that
rewards that optimisation would be rewarding a number nobody pays.

## Options considered

| Option | For | Against |
|---|---|---|
| **Caps where money can leave, a low budget alert, one ledger** | Each control matches a measured way to lose money; cheap to run; the alert catches what the caps miss | A budget alert only notifies, it stops nothing |
| Hard stop: a budget that disables billing at a threshold | The only true ceiling | Disabling billing takes the project down, data included, for everyone; needs billing-admin rights we do not have |
| No controls, rely on the free tier | Nothing to maintain | The flush incident was a real $13 a month for a bug found by chance; the free TiB hides a query on a large table until it is large |
| Tag and chase every resource's cost to the cent | Full attribution | At $0.003 a month the attribution costs more than what it attributes |

## Decision

1. **Caps at the three places where cost was measured to escape:**
   `maximum_bytes_billed` at 50 MiB on every `bq` and dbt query (ADR-0004,
   `docs/warehouse-tuning.md` §5); the consumer's flush rule (`BATCH` or
   `MAX_WAIT` = 60 s, ADR-0003); and the lifecycle rules of the bucket
   (`infra/lifecycle.json`). These stop money; the rest only reports it.
2. **A budget alert set far below any real spend, on the known worst case.** Budget
   **$5 a month**, notifications at **$1** (about 300 times the expected spend) and at
   **$5**. The known worst incident (up to $13 a month, $0.43 a day) would cross $1
   in about 3 days and $5 in about 12. It is an alert, not a cap, and it is what
   would catch a cost that has no cap yet. If we cannot create a budget in the
   shared project (it needs billing rights, as the iam.serviceAccounts.create denial
   did), the substitute is the number ADR-0004 already names: billed TiB a month
   from `INFORMATION_SCHEMA.JOBS_BY_USER`, read once a week.
3. **Labels with two keys**, no more: `layer` (`bronze`, `silver`, `gold`,
   `platform`) and `owner` (a member's initials, or `team`). Enough to answer "which
   layer cost this" and "who started this"; every extra key is one to keep true.
   Applied through Terraform (step 8), so a resource without them shows as drift.
4. **One ledger, `docs/costs.md`, extended every lesson**, with the same three
   columns as now: item, quantity, cost. A line is added when something new is
   bought or scheduled (the nightly `dbt build` is the next one).
5. **Optimisations are reported in billed bytes first.** A before/after in bytes
   processed (the partitioning ÷ 12.8) is written next to the billed figure, and the
   ledger says which one moved. The saving that moved the bill in this project is the
   flush rule, not the partitioning.

## Consequences

- **Easier:** a surprise has three places to be caught (the cap on the query, the
  rule on the write, the alert on the month), each tied to an incident we can point at.
  The ledger answers "what does the platform cost" in one page.
- **Harder:** the alert and the labels only work if someone reads the notification and
  keeps the two label keys true. Nothing in the pipeline enforces either, except
  Terraform drift for the labels.
- **To watch:** the cap is a per-query limit. Many allowed queries (a dashboard
  refreshing every minute) are not stopped by it; that is the case the alert and the
  billed-TiB number are for.

**What would change our mind:** the weekly billed-TiB number above 20 TiB for two
months (ADR-0004) moves us to the capacity question, not to more labels. A real spend
above $5 a month, if it comes from storage, would first send us to the lifecycle rules,
and from queries, to partitioning where a partition is large enough that the minimum no
longer hides the saving (a few hundred MB, `docs/warehouse-tuning.md`).
