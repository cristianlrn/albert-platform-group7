# Runbook: the scheduled run failed

For whoever is on call and did not build this. DAG `marketplace_daily`, Airflow on
Colin's Mac (UI `http://localhost:8080`, login `airflow`/`airflow`), project
`data-engineering-i2`. Allow 15 minutes. Written from the failures of the week it was
built, not from theory.

> **Never expose this Airflow outside the Mac.** Its UI uses the course's default login
> (`airflow`/`airflow`) and the scheduler mounts the Docker socket, which is root on the host:
> anyone who reaches the UI can run any container. The UI listens on `localhost` only; keep it
> there. We say it ourselves as a limit.

## 1. How do I know something is wrong?

A line appears in `~/de/l07/logs/alerts.log` (on the Mac that runs Airflow):

```
2026-11-05T17:57:52+00:00 FAILED dag=marketplace_daily task=dbt_build run=manual__…17:52:59 try=3
```

It is written **once, after the last retry** (`try=3`), about 5 minutes after the run
started: two retries 2 minutes apart come first, so a red run that is only 1 or 2
minutes old is **not yet** an alert. A line only reaches someone who reads the file:
there is no email or chat yet (`docs/orchestration.md`). The other signal is the UI:
the run is red.

## 2. What do I look at first?

1. UI → **Dags** → `marketplace_daily` → the red run → task **`dbt_build`** → **Logs**,
   attempt 3 (the last).
2. Find the dbt line that decides it. In the log, search for `Done.`:
   - `Done. PASS=40 … ERROR=1 SKIP=20`: **a test failed.** Search `FAIL`. Go to §3, row 1.
   - The task failed **before** any dbt line (a stack trace, `UndefinedError`,
     `ModuleNotFoundError`, no `Running with dbt=`): the problem is Airflow or the
     container, not the data. §3 rows 2 and 3.
   - dbt ran and printed `Database Error` / `Reauthentication failed`: credentials.
     §3 row 4.

## 3. What usually broke (the four that did, this week)

| # | What you see | What it is | What to do |
|---|---|---|---|
| 1 | `FAIL n <test>` and `SKIP` on the marts | **The gate did its job.** The input broke a rule (a duplicated line, a null, an orphan key). The marts were **not** rebuilt: they still hold the last good build | Read the test name, then query the failing rows. Fix the source or the rule. **Do not remove the test.** Rerun after the fix. Nothing downstream is wrong, so nobody needs to be told the marts are bad |
| 2 | `UndefinedError: 'data_interval_start' is undefined` (a **manual** run) | A manually triggered run has no data interval, so the template that fills `RUN_DATE` cannot render | Already fixed (`dag_run.data_interval_start or dag_run.run_after`). If it returns, the DAG file was replaced by an older copy |
| 3 | The run is **green** but the data is not what you gave it (for example a drill on `poison_cp` passed) | The image is older than the DAG: it ignores the schema variable and read the real data. A green that has never failed may be checking something else | `docker run --rm --entrypoint grep <image> bronze_schema /app/models/sources.yml`. No output means rebuild and push a new date tag, and change `IMAGE` in the DAG |
| 4 | `Reauthentication failed` / `invalid_grant` / `Access Denied` in dbt | The gcloud login on the Mac expired (it did, several times in a week). Airflow mounts it read-only into the container | In a terminal: `gcloud auth login <your school account>`, then clear the failed task |

Also seen: a back-fill with the default limit starts up to 10 runs at once on the same
tables (`orchestration.md`). Use `--max-active-runs 1`.

## 4. Is it safe to just re-run it?

**Yes.** `dbt build` rebuilds every table and view from the full input with
`CREATE OR REPLACE`: running it twice, or three times at once in the back-fill, left
`fct_order_items` at 204,280 rows and `fct_daily_demand` at 203,430 each time
(`docs/orchestration.md`, [ADR-0007](../adr/0007-idempotency.md)).

Two cases where **not yet**:
- The failure was a **test** (§3 row 1): rerunning will fail the same way, three more
  times and five more minutes. Fix the cause first.
- You see `dbt_airflow` with **some tables new and some old** after a crash in the
  middle of a build. That is the one partial state, and a rerun is what repairs it.
  Nobody reads that dataset in between except a person.

To rerun: UI → the red run → **Clear** (or the **Trigger** button; give it the
`bronze_schema` default `warehouse_group7`, never another).

## 5. Who do I tell, and when do I stop?

- Tell **Cristian** if a test fails (§3 row 1) and the cause is in the data, not
  in the code you changed: he wrote the gold models and the tests.
- Stop after **two reruns** that fail the same way, or **15 minutes**, whichever comes
  first. Then write down the run id, the attempt-3 log and the `FAIL` line, and ask.
- Never "fix" a failing gate by editing the test or pointing `bronze_schema` at
  another dataset to make it green: that is the false green of §3 row 3.
