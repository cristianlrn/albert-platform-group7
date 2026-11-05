# ADR-0007: Idempotency by full rebuild, not by merge

- **Status:** proposed
- **Date:** 2026-11-05
- **Author:** Colin Pietri
- **Lesson:** L07

## Context

A scheduler runs a task again: after a retry, a manual re-trigger, a back-fill. The
question is what happens when the **same interval runs twice**. The DAG
`marketplace_daily` has one writing task, `dbt_build`, which writes 14 models into
`dbt_airflow`.

Facts, measured on 2026-11-05:

| What | Value |
|---|---|
| Input | seven bronze tables, about 100 MB in all, unchanged between runs (one-off copies of 2026-10-13) |
| A full `dbt build` | 25 seconds, 61 nodes (14 models, 47 tests) |
| Runs of the same build on the real input | 5 successful (1 scheduled, 1 manual that was the false-green drill, 3 back-fill), tables at 204,280 and 203,430 rows each time |
| Does BigQuery enforce uniqueness | no: a primary key would be a claim |

## Options considered

| Option | Works when | Breaks when |
|---|---|---|
| Delete, then insert, by partition | the interval maps to one partition | an interval spans partitions, or the delete succeeds and the insert fails, leaving a hole |
| MERGE on a business key (dbt incremental) | you have a key you trust | the key is not the grain: L05-EX2's `unique_key='p_id'` overwrote 24,573 rows in one run |
| **Full rebuild** (`CREATE OR REPLACE` from the whole input) | the input fits in one build | the table gets too big to rebuild in time or in money |
| Accept duplicates | never, here | always: duplicated lines are what the gate fired on |

## Decision

**Full rebuild.** Views and mart tables are `CREATE OR REPLACE` from the complete bronze,
so a rerun replaces the previous result with the same one and there is no key to get wrong.
This is also the choice of [ADR-0005](0005-materialisations.md) (marts as tables, incremental
rejected until a build takes more than 10 minutes), seen from the scheduler's side.

| Task | Mechanism | Chosen over |
|---|---|---|
| `dbt_build` (staging views, intermediate views, marts) | `CREATE OR REPLACE` of every model | MERGE and delete-insert: no key and no partition to be wrong about |

## Consequences

- **Easier:** a retry, a re-trigger and a back-fill are all safe, and the runbook's answer
  to "can I just rerun it" is yes.
- **Harder:** a back-fill recovers no history, because every run writes the current state
  (`docs/orchestration.md`). Cost grows with the input, not with the interval.
- **The task I am least sure about is the same one:** `dbt build` writes its tables one
  after the other, so a crash in the middle leaves a mix of new and old. A rerun repairs
  it, but nothing guards the window in between. Three back-fill runs overlapped on the
  same tables and worked because BigQuery serialised the writes, not because anything
  prevented the race: `max_active_runs=1` covers the DAG's runs, **not a back-fill's**
  (`--max-active-runs`), which is now in the runbook.
- **A rerun nobody thought about** is the false green: a run that succeeds on the wrong
  data (the gate drill passed on real data because the image ignored the poisoned schema)
  is idempotent and wrong. Idempotency says nothing about whether the run read what you meant.

**What would change our mind:** a build taking more than 10 minutes or costing real money
moves the large facts to an incremental merge on the full grain (`['order_date', 'p_id',
'country']`) with a reconciliation test, as ADR-0005 states; at that point back-fills
start to matter and `--max-active-runs 1` becomes mandatory.
