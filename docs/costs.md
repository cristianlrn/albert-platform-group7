# Costs

Monthly cost of what the platform holds, computed from published prices.
Extended every lesson; the input to L09 FinOps.

## Prices used

Google Cloud Storage, `europe-west1`, read on **2026-10-13** from
<https://cloud.google.com/storage/pricing>:

| Item | Price |
|---|---|
| Standard storage | $0.020 per GiB-month |
| Nearline / Coldline / Archive storage | $0.010 / $0.004 / $0.0012 per GiB-month |
| Class A operations (writes, lists), Standard | $0.005 per 1,000 |
| Class B operations (reads), Standard | $0.0004 per 1,000 |
| Minimum storage duration | Nearline 30 d, Coldline 90 d, Archive 365 d |

## L02: bronze layer

| Item | Quantity | Cost |
|---|---|---|
| Bronze storage (27 Parquet files, Standard) | 110.4 MB = 0.103 GiB | **$0.0021 / month** |
| Writes for one full delivery | 27 Class A | $0.0001 per delivery |
| Reads (BigQuery external tables, about 100 full scans a month) | 2,700 Class B | $0.001 / month |
| **Total** | | **≈ $0.003 / month** |

Bronze stays in Standard for its first 90 days, then moves to Coldline (90 d)
and Archive (365 d), so one delivery costs $0.002, then $0.0004, then $0.0001 a
month. There is no Nearline step: the 100 scans a month above (and silver, which
reads bronze from L05) are too frequent for it, since every read of a Nearline
object adds a $0.01/GiB retrieval fee and its Class B operations cost more than
Standard's. Each cold class also has a minimum storage duration (table above)
and a retrieval fee, so a rule is only worth it once reads of that data stop.

**To check at L05:** Coldline at 90 days still has a retrieval fee, so the same
argument applies to it. Silver must read only recent `ingest_date` partitions of
bronze; if it rescans older ones, keep them in Standard for longer.

**If the data were 100× larger** (11 GB): storage is about $0.21 a month, still
negligible. What would matter is how it is written. Keeping one file per table
per delivery keeps the operations at 27 a delivery, whatever the size. A
small-file layout like `dt` + `p_id` (exercise 1: 8,680 writes for one month)
at 100× would be roughly 870,000 writes, about $4.30 a load. Its query time
also grows with the number of files, not with the data. **The layout, not the
volume, is the cost risk.**

## L03: clickstream consumer, files written

The consumer writes one file per batch, so the number of Class A operations is
set by its flush rule, not by the volume of events. With the live trickle (a few
events a second), the two rules compare like this for one partition:

| Flush rule | Files a day | Class A a month | Cost a month |
|---|---|---|---|
| Every idle poll (about one file a second, before this fix) | up to 86,400 | up to 2.6 M | up to **$13** |
| `BATCH` rows or `MAX_WAIT` = 60 s (current) | at most 1,440 | at most 43,200 | at most **$0.22** |

The bytes stored are the same either way. The rows are identical, and only the
number of files changes. Reads scale with the file count too (L02 exercise: 279×
the objects made the same query 3× slower).

## L09: attribution, the biggest consumer, one saving, the ledger

Measured on 2026-11-05. Prices: the Cloud Storage table above (read 2026-10-13);
BigQuery on demand **$7.50/TiB, first TiB each month free** (course figure for
`europe-west1`); BigQuery storage **$0.02 per GiB-month**, which I did **not** read on
the pricing page (it is the usual list price: unconfirmed, flagged in the ledger).

### Labels: the convention

Four keys on every resource, applied through Terraform (`infra/terraform/main.tf`):

| Key | Values here | Why it exists |
|---|---|---|
| `team` | `g7` | who to ask when a resource costs something |
| `environment` | `prod` | what may be broken freely (`dev`) and what may not; everything of ours is `prod` today |
| `pipeline` | `bronze`, `warehouse`, `scheduler`, `terraform` | which data flow the resource serves, so a bill can be cut by flow |
| `lesson` | `l02`, `l04`, `l07`, `l08` | which step created it: the answer to "why does this exist?" |

Four is the number that gets applied: with more than six, people leave keys out.

**What labels do not cover, said plainly:**
- Labels apply **from the day they are set** (2026-11-05). Anything spent before then
  is not attributable by label.
- **Our personal datasets** (`l04_cp`, `l05_cp`, `dbt_cp`) and Cristian's are not
  labelled: they are individual scratch work, not group resources, and the shared
  project's other groups' resources are not ours to label.
- **Nothing enforces the labels.** A new resource made in the console without them
  is invisible to a bill cut by `team` until someone notices.
- **`warehouse_group7` is labelled in the code but not yet in the cloud.** Terraform
  applied the labels on the bronze bucket and on `dbt_airflow`, then stopped on the
  warehouse dataset: `bigquery.datasets.update denied`. Our role on it is
  BigQuery Data Editor (read and write tables), and changing a dataset's own
  metadata needs OWNER, which only Cristian holds. `terraform plan` shows exactly
  that one pending change until he applies it.
- The state bucket, made by hand, was labelled by hand (`gcloud storage buckets
  update --update-labels`); Terraform cannot manage it.
- I could not read the **billing export** (it needs rights on the billing account),
  so I did not check that these labels reach it.

### The alert, and what it does not do

**A budget exists on the project's billing account but we cannot read it.** The
course says it was created before we logged in; the project is on billing account
`0192F3-70E18D-2F5B30`. Opening its budgets page in the console (2026-11-05, as
`cpietri@albertschool.com`) answers "You need additional access": `billing.accounts.get`,
`billing.budgets.list` and `billing.resourceAssociations.list` are missing, and the
role that holds them is Billing Account Viewer (`roles/billing.viewer`, read-only).
From the terminal, `gcloud billing budgets list` fails first on a disabled Cloud
Billing Budget API in the shared project, which we did not enable. So **we do not know
its amount, its thresholds or who receives it**, and we have not set a threshold of
our own: the billing account is the school's, not ours.

**What the alert does not do, whatever its numbers:** it **does not stop** anything.
It emails at a threshold and the spend keeps going past it, by any amount. What stops
a query is `maximum_bytes_billed` (`docs/warehouse-tuning.md` §5), which **refuses**
instead of reporting, at the price of breaking the pipeline rather than the bill.
That is the only spending control we own, and it is per query, not per day.

**What we would ask for:** Billing Account Viewer for the group, so that the people
who spend can read the budget that watches them, and a named recipient for its
emails. Until then, the budget cannot be called attributable to anyone in the group.

### The largest cost, and its shape

**By units, not money** (the bill is all zeros, inside the free tier): BigQuery
**analysis** is the largest consumer of billable units, far above storage. Source:
`INFORMATION_SCHEMA.JOBS_BY_USER` (my own queries only: the project-wide `JOBS` view
is denied, no `jobs.listAll`; Cristian's and the other groups' queries are not in it),
last 30 days, `QUERY` jobs:

| Day | Jobs | GiB processed | GiB billed |
|---|---|---|---|
| 2026-10-24 | 7 | 0.000 | 0.029 |
| 2026-10-28 | 37 | 0.257 | 0.440 |
| 2026-10-30 | 44 | 0.256 | 0.514 |
| 2026-11-01 | 19 | 0.206 | 0.285 |
| 2026-11-03 | 79 | 0.572 | 0.908 |
| 2026-11-05 | 257 | 0.620 | 2.698 |

**Missing days:** 24 of the 30 days have no row at all, because a day on which I ran
nothing produces none (the billing export has the same gap). Read by position these
six rows would put 5 November next to 24 October; read by date, there is a quiet
stretch (my first BigQuery query in this window is on 24 October), then bursts.

**Shape: a series of spikes on working days, getting taller** (0.03 → 0.5 → 2.7 GiB
billed). The latest, 5 November, is 257 jobs: dbt builds (24 then 61 tests each),
the measurements of step 4, and the plan/test loops of this week. Not a plateau: it is
work, and it stops when work stops. **GiB billed is 4 times GiB processed** that day
because every query on a small table bills at least 10 MiB (ADR-0004).

In money: 4.87 GiB billed in 30 days = 0.0048 TiB, **inside the free TiB: $0**.
Without the free tier it would be $0.036.

### One optimisation, with a before and an after

| What we measured | bytes processed by query B (revenue per delivery country, one quarter), cache off |
|---|---|
| Before, on 2026-10-30 | **8,226,945** (untuned copy of `fct_order_lines`) |
| The change | `order_lines_pc`: partitioned by month on `order_date`, clustered by `p_id` |
| After, on 2026-10-30, re-measured 2026-11-03 on the rebuilt table | **640,832** (same figure both days: 12.8×) |
| At $7.50/TiB | $0.000056 → $0.0000044 per run |

**What would have told us we were wrong:** the same query on the partitioned table
processing **within 5% of 8.2 MB**. That means the filter no longer prunes: it was
lost, or wrapped in a function on `order_date`, which is the first row of the runbook
(`docs/runbooks/slow-query.md`).

**What this saving does not do:** the **bill does not move**. Both runs are billed
10,485,760 bytes (the 10 MiB minimum per table), so the euro is identical before and
after. The ratio is what survives a change of scale: on a table 100× bigger the same
partitioning is the difference between scanning a quarter and scanning everything. The
"before" copy was dropped afterwards, so it cannot be re-measured today.

### The ledger

One row per resource we own. Estimates are for one month at today's size.

| Resource | What drives its cost | Unit price (date read) | Size today | Estimate |
|---|---|---|---|---|
| Bucket `data-engineering-i2-group7` (bronze) | Standard storage; Class A on each delivery | $0.020/GiB-month (2026-10-13) | 0.187 GiB (`legacy_csv` 110 MB, `postgres` 84 MB, `extractor` 6 MB, `clickstream`, `_dlq` < 1 MB) | $0.0037 |
| Bucket `…-tfstate` (state, by hand) | Standard storage | $0.020/GiB-month (2026-10-13) | 12 KB | ~$0 |
| Dataset `warehouse_group7` | BigQuery storage | $0.02/GiB-month (**unconfirmed**) | 138 MiB, 10 tables | $0.0027 |
| Dataset `dbt_airflow` | storage, once the scheduler writes | $0.02/GiB-month (**unconfirmed**) | empty | $0 |
| Queries (BigQuery on demand) | bytes billed | $7.50/TiB, first TiB free (course figure, 2026-10-13) | 4.87 GiB billed in 30 days (Colin's jobs) + 2.37 GiB (Cristian's, measured 2026-11-06) = 7.24 GiB, 0.007 TiB | $0 |
| Datasets `l04_cp`, `l05_cp`, `dbt_cp` (Colin's, personal, unlabelled) | storage | $0.02/GiB-month (**unconfirmed**) | 170 + 45 + 39 MiB | $0.005 |
| Dataset `dbt_cl` (Cristian's, personal, unlabelled) | storage | $0.02/GiB-month (**unconfirmed**) | 39 MiB, 14 tables and views | $0.0008 |
| Docker Hub images (2 repos, 3 tags) | free public repositories | free (2026-11-05) | about 0.5 GiB compressed | $0 |
| **Total** | | | | **≈ $0.012 a month** |

Not in the ledger, because we cannot see them: the project's budget and the billing
account (not ours), and the other groups' resources in the shared project.
