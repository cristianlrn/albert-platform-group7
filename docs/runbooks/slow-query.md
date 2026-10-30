# Runbook: a query is slow or expensive

For anyone in group 7 who gets "this dashboard / query takes too long" or sees an
unexpected bill. Project `data-engineering-i2`, location `europe-west1`. Allow
15 minutes; most cases end at step 3.

## 1. Find the job

Ask for the job ID (console: *Job information*), or list your slowest recent
queries:

```sql
SELECT job_id, creation_time,
       TIMESTAMP_DIFF(end_time, start_time, SECOND) AS seconds,
       total_bytes_processed, total_bytes_billed, total_slot_ms, cache_hit,
       SUBSTR(query, 1, 120) AS query_start
FROM `region-europe-west1`.INFORMATION_SCHEMA.JOBS_BY_USER
WHERE creation_time > TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 DAY)
  AND job_type = 'QUERY' AND state = 'DONE'
ORDER BY seconds DESC
LIMIT 10;
```

`JOBS_BY_PROJECT` shows everyone's jobs but needs `bigquery.jobs.listAll`, which
students may not have in the shared project.

## 2. Read three numbers

| Number | Meaning | Looks wrong when |
|---|---|---|
| `total_bytes_processed` | What the query scanned; what on-demand billing is based on | Far above the size of the data it needed |
| `total_slot_ms` ÷ elapsed ms | Average slots used | Low with a long runtime: waiting on something other than compute (external files, a queue) |
| `cache_hit` | Result served from cache | `true`: the query was not really slow; re-run with cache off to measure |

Then open the stages: `bq show --format=prettyjson -j --location=europe-west1 JOB_ID`
(`statistics.query.queryPlan`), or the *Execution graph* tab in the console.

## 3. Match the symptom

| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Bytes processed ≈ whole table, though only a few days are needed | No filter on the partition column, or it is wrapped in a function | `WHERE` on the partitioning column; `SELECT *` | Filter directly on the partition column; select only the columns needed |
| Slow with few bytes, table is **external** | Many small files: each one is a request. We measured ×279 objects → ×3.1 query time for the same bytes (`docs/costs.md`) | Object count under the prefix; table type | Load into a native table, or compact files (one file per table per delivery) |
| Counts or revenue are about double the expectation | Twin orders: each order appears twice with different `order_id`s | `docs/model/star-daily-demand.md` | Deduplicate on the business key before aggregating; not a performance problem, a correctness one |
| A stage reads or writes far more rows than it started with | A join on a non-unique key multiplies rows | Row counts per stage in the plan | Aggregate or deduplicate before the join |
| The same aggregate runs many times a day | Nothing pre-computed | Same `query` text repeated in the job list | Use the daily-demand materialised view (`warehouse/`) |
| Query fails with a *bytes billed* error | `maximum_bytes_billed` cap did its job | Error text | Cut the scan (rows above); only raise the cap on purpose and note why |

## 4. Before running anything expensive again

- Run a **dry run** first (`bq query --dry_run`, or the console estimate): it
  reports bytes processed without running or billing.
- Keep the **cap** on: it fails the query instead of billing it.
- Measure again with cache off and write the before/after next to the change.

## 5. Escalate

Ask the teaching team when the plan shows nothing wrong but the query is still
slow, or when a job you did not start is using the shared project's slots. Include
the job ID, location, the query text and the numbers from step 2.
