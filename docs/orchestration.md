# Orchestration

The DAG `marketplace_daily` (`orchestration/dags/marketplace_daily.py`) runs the
pipeline on a schedule with Airflow 3.3.2 on Colin's Mac (the compose file of the
course, plus the Docker provider: seven containers). Measured on 2026-11-05.

## What it runs

One task, `dbt_build`: the dbt image of step 6, **`colinp20200/albert-g7-dbt:2026-11-06-4`**
(a date tag, never `latest`), built from commit **`41540f7`** (`main` after #25) with that
commit recorded in the image (`org.opencontainers.image.revision`), digest
`sha256:639ce3827f8066a104b55f73680477e7a73e09db3702152abb3646fe4a1de0d7`. It has the same 14
models as `2026-11-06` plus the schema variable and the fix of #25 (`mv_daily_demand` in its own
source `warehouse_views`: a `schema:` on a single source table is ignored by dbt 1.12.5), and
`dbt build` inside it gives `PASS=61`. `2026-11-06` stays the **rollback**. The gate drill and
the back-fill below ran on `2026-11-06-2` (digest `sha256:7ba5f0b0…`), the same code built from a
working tree that was not yet committed; in that drill the reconciliation test with the real view
was **skipped**, not red, because it sits downstream of the failed grain test, so its result stands.
`-3` (commit `94dafd4`) is superseded by `-4`. Default command `build`, writing into `dbt_airflow` (created by
Terraform). `dbt build` runs each model and its tests together and **skips everything
downstream of a failed test**, so the build is also the quality gate. The ingestion job
is not in the DAG: it reads the company's PostgreSQL (`PG*` variables), which is not
reachable from this project's scheduler, and the image for it was not run end to end
in step 6 either. A second task is where the DAG would grow.

The file holds structure only: no pandas, no query at import time. The period reaches the
task as an environment variable filled by the run (`RUN_DATE`), never from the clock.
`catchup=False`, `max_active_runs=1` (two runs at once would both `CREATE OR REPLACE` the
same tables).

## Idempotency: one line per writing task

| Task | What it writes | Why running it twice is safe |
|---|---|---|
| `dbt_build` | the 14 models of `dbt/` (7 staging and 2 intermediate views, 5 mart tables) in `dbt_airflow` | Views and tables are written with `CREATE OR REPLACE` from the full input: the second run replaces the first with the same result. **No increment and no append**, so no key to get wrong. Measured: five successful runs on the same data (one scheduled, one manual, three back-fill) left `fct_order_items` at 204,280 rows and `fct_daily_demand` at 203,430 each time |

The mechanism is the rebuild, not a constraint: BigQuery does not enforce uniqueness, so
a primary key would be a claim and not a mechanism. What breaks it: a **partial** write.
`dbt build` creates the tables one after the other, so a crash between two of them leaves
`dbt_airflow` with some tables new and some old. A rerun repairs it; nothing reads
`dbt_airflow` in between except a person. This is the task I am least sure about
([ADR-0007](adr/0007-idempotency.md)).

## Retries, and an alert that reaches a person

- **Retries:** 2, 2 minutes apart. The retried thing is a BigQuery job, and a
  seconds-long delay would turn one transient failure into three.
- **Alert:** `on_failure_callback`, which fires once, **when the task has failed for the
  last time**; `on_retry_callback` would fire on every attempt. Measured on a failing run:
  three attempts, **one** line in `logs/alerts.log`, written at attempt 3 and not before:
  `2026-11-05T17:57:52 FAILED dag=marketplace_daily task=dbt_build run=manual__…17:52:59 try=3`.
- **Who sees it, and what they do:** the line lands in a file on Colin's Mac, which is
  the weakest part of this step: a log line reaches nobody who is not looking. It is
  read by Colin, who then follows `docs/runbooks/failed-run.md`. A real alert (a Slack
  webhook or an email) needs a credential we do not have in the project; saying so is
  better than a channel nobody has set up.

## The gate, fired

A gate nobody has seen fire is a decoration, so it was fired on purpose.

**Poison.** A bad row designed against one of our own tests: a copy of `order_items` with
one line duplicated (order 1, product `B097R46CSY`, present twice), in a **new dataset**
`poison_cp`, never `warehouse_group7`. The other six sources in it were *views* on the
real tables, so no personal data was copied. The DAG was triggered with
`{"bronze_schema": "poison_cp"}` (the schema variable in `dbt/models/sources.yml`).

**A false green came first.** The first run on the "poisoned" schema ended `success`. The
image it ran was built before the variable existed, so it ignored `poison_cp` and read
the real, clean data: the gate had never looked at the poison. Caught by checking the
image (`grep bronze_schema` in its `sources.yml`), fixed by rebuilding. The lesson is
the same as the exercise's: a check that has not been seen to fail may be checking
something else.

**What happened with the right image:**

```
8 of 61 FAIL 1 dbt_utils_unique_combination_of_columns_stg_order_items_order_id__p_id
39 of 61 SKIP relation dbt_airflow.fct_order_items
48 of 61 SKIP relation dbt_airflow.fct_daily_demand
…
Done. PASS=40 WARN=0 ERROR=1 SKIP=20 NO-OP=0 REUSED=0 TOTAL=61
```

- **Which test failed:** the grain test on `stg_order_items` (order_id, p_id): FAIL 1, the
  one duplicated line.
- **Did the run go red:** yes, after 3 attempts (about 5 minutes: retries are wasted on a
  failure that is not transient).
- **Did the alert arrive:** yes, one line, at attempt 3 (above).
- **Did the bad number reach the marts:** **no.** The two marts and their 18 tests were
  skipped: `fct_order_items` and `fct_daily_demand` kept 204,280 and 203,430 rows and
  their last-modified times (17:52:13 and 17:52:16) did not move. The gate is a lock,
  not an alarm, because `dbt build` tests each model as it builds and skips what is
  downstream of a failure (the same behaviour shown in L05-EX1).
- **Poison deleted:** the dataset `poison_cp` was dropped after the run.

## A back-fill

**Range:** 2026-11-01 to 2026-11-03, the `@daily` schedule, so 3 runs (checked with
`--dry-run`, which listed exactly the logical dates 11-01, 11-02 and 11-03).

**Prediction, written before running it:** 3 runs, one after the other (`max_active_runs=1`),
each succeeding in about 25 seconds. The row counts **do not change**: `fct_order_items`
stays at 204,280 and `fct_daily_demand` at 203,430, because each run rebuilds the full
tables from the same bronze, and bronze has not changed. If the counts moved, the task
would not be idempotent.

**Result:**

| | Predicted | Actual |
|---|---|---|
| Runs created | 3 (11-01, 11-02, 11-03) | 3, all `success` |
| `fct_order_items` | 204,280 | **204,280** |
| `fct_daily_demand` | 203,430 | **203,430** |
| Each run | about 25 s, one after the other | `Done. PASS=61 WARN=0 ERROR=0` three times, but **all three started at 17:58:57 and ended at 17:59:16: in parallel** |

The counts are what I predicted, so the task is idempotent in the sense that matters:
three rebuilds of the same input left the tables as they were.

**The part I got wrong:** I predicted the runs would go one after the other because the
DAG has `max_active_runs=1`. They did not: that limit applies to the DAG's own scheduled
and manual runs, and a back-fill has **its own** limit (`airflow backfill create
--max-active-runs`, default 10). So three `dbt build`s ran at once and each did
`CREATE OR REPLACE` on the same tables. BigQuery serialised the writes and nothing broke,
but this is exactly the race the DAG-level setting was meant to rule out, and it worked
by luck of the engine, not by design. **Next time: `--max-active-runs 1`**, and the
runbook says so.

The back-fill of a task that rebuilds everything also **does not recover any history**:
each of the three runs wrote the same current state. Back-filling here is harmless and
pointless; it would matter for a task that reads one day (`RUN_DATE`) and writes one
partition, which is what the incremental option of ADR-0005 would become.
