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

Then open the stages: the *Execution details* tab in the console, or
`bq show --format=prettyjson -j --location=europe-west1 JOB_ID`
(`statistics.query.queryPlan`, one entry per stage).

Per stage, read four things:

| Field (console label) | What it tells you |
|---|---|
| `name` | What the stage does (input, join, aggregate, sort, output) |
| `computeMsAvg` / `computeMsMax` (*Compute*, avg and max) | Time spent computing, per worker: the average and the slowest |
| `recordsRead` / `recordsWritten` (*Input rows*, *Output rows*) | Rows going in and out |
| Stage time against its neighbours | Whether one stage is where the query spent its time |

## 3. Match the symptom

| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Bytes processed ≈ whole table, though only a few days are needed | No filter on the partition column, or it is wrapped in a function | `WHERE` on the partitioning column; `SELECT *` | Filter directly on the partition column; select only the columns needed |
| Slow with few bytes, table is **external** | Many small files: each one is a request. We measured ×279 objects → ×3.1 query time for the same bytes (`docs/costs.md`) | Object count under the prefix; table type | Load into a native table, or compact files (one file per table per delivery) |
| **One stage dominates**: its time is far above the stages around it | The cost sits in one operation (a join, a sort, a big aggregate), not spread across the query | Execution details: sort the stages by time; note its `name` and its input rows | Work on that stage only: filter or aggregate before it, drop the sort, join fewer rows. Rewriting the rest changes nothing |
| **Skew** inside that stage: slowest worker (`computeMsMax`) far above the average (`computeMsAvg`) | A few keys hold most of the rows (a hot `p_id`, a `NULL` key, a default country), so one worker does the work of many | Compare max and avg for the dominant stage; `SELECT key, COUNT(*) … GROUP BY key ORDER BY 2 DESC LIMIT 10` on the join or group key | Different fix from a bad join: filter out or pre-aggregate the hot key, or give `NULL` keys their own branch. More slots or a rewritten join do not help |
| **The table grew past what the grain suits**: same query, more partitions or smaller ones | Partitions too small or too many (metadata cost, no pruning gain), or one partition has grown huge | Partition count and average size, query below. Today a monthly partition of `order_lines_pc` is about 0.42 MB (`docs/warehouse-tuning.md`): compare with that | Move to a coarser grain (month → quarter) if partitions shrank; cluster the big one if a partition grew |
| **The data changed shape**: the same query, run before and after, differs in rows per stage | The input changed (a new delivery, a duplicate load, a join key that stopped being unique), not the query | Find an earlier run of the same query text (step 1 list, longer window). Compare `recordsRead` and `recordsWritten` stage by stage; the first stage where they differ is the cause | Fix the input or the key; check against the twin-order and fan-out rows |
| Counts or revenue are about double the expectation | Twin orders: each order appears twice with different `order_id`s | `docs/model/star-daily-demand.md` | Deduplicate on the business key before aggregating; not a performance problem, a correctness one |
| A stage reads or writes far more rows than it started with | A join on a non-unique key multiplies rows | Row counts per stage in the plan | Aggregate or deduplicate before the join |
| The same aggregate runs many times a day | Nothing pre-computed | Same `query` text repeated in the job list | Use the daily-demand materialised view (`warehouse/`) |
| Query fails with a *bytes billed* error | `maximum_bytes_billed` cap did its job. Example: `Query exceeded limit for bytes billed: 1000000. 10485760 or higher required.` | The second number is the minimum that query needs (here 10 MiB, the per-table minimum) | Cut the scan (rows above); only raise the cap on purpose, to that second number at most, and note why |

Partition count and size for the third row (replace the table name):

```sql
SELECT COUNT(*) AS partitions,
       ROUND(AVG(total_logical_bytes) / 1e6, 2) AS avg_mb,
       ROUND(MAX(total_logical_bytes) / 1e6, 2) AS max_mb
FROM warehouse_group7.INFORMATION_SCHEMA.PARTITIONS
WHERE table_name = 'order_lines_pc';
```

## 4. Before running anything expensive again

- Run a **dry run** first (`bq query --dry_run`, or the console estimate): it
  reports bytes processed without running or billing. On a **clustered** table the
  estimate is an **upper bound**, because it ignores cluster pruning: in L04-EX1,
  `WHERE p_id = '...'` on a table clustered by `p_id` was estimated at 8,171,200
  bytes and actually processed 380,220. A high estimate does not prove a bad query.
- Keep the **cap** on: it fails the query instead of billing it.
- Measure again with cache off and write the before/after next to the change.

## 5. Escalate

Ask the teaching team when the plan shows nothing wrong but the query is still
slow, or when a job you did not start is using the shared project's slots. Include
the job ID, location, the query text and the numbers from step 2.
