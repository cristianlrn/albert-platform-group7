# The live demo: run, poison, the gate fires, fix, green

> **If the live demo does not start in front of the jury, we say what the gate did on 5 Nov
> (FAIL 1, SKIP 20, marts unchanged, the false green first) from `docs/orchestration.md`, and
> we do not debug live.**

Rehearsed on 2026-11-05 on Colin's Mac. Total on screen: **about 3 minutes** if nobody
waits for the retries. All timings were measured, not guessed.

## Before the room fills (once)

```bash
cd ~/de/l07 && docker compose up -d          # about 1 minute until the UI answers
gcloud auth list                              # the school account must be valid (runbook, row 4)
docker images | grep albert-g7-dbt            # 2026-11-06-4 present, so no pull in front of people
./orchestration/demo/unpoison.sh              # start from a clean state (a no-op if poison_cp is absent)
```

UI: `http://localhost:8080` (`airflow` / `airflow`), the DAG `marketplace_daily`, **unpaused**.
Have `logs/alerts.log` open in a second window.

## The sequence

| # | Step | Command / click | Time | What to say |
|---|---|---|---|---|
| 1 | **Run it, green** | UI: Trigger (default `bronze_schema` = `warehouse_group7`) | **about 25 s** | "One task: the dbt image of step 6, pinned by digest. `dbt build` runs each model and its tests together." Result: `PASS=61`, `fct_order_items` 204,280 rows, `fct_daily_demand` 203,430 |
| 2 | **Poison** | `./orchestration/demo/poison.sh` | about 15 s | "A copy of `order_items` with **one line duplicated** (order 1, product B097R46CSY), in a new dataset, never in the warehouse. The other six sources are views, so no personal data is copied." |
| 3 | **Fire the gate** | UI: Trigger with `bronze_schema = poison_cp` (the field is a dropdown with two values, nothing else is accepted) | **18 s to the failure** | Open the task log, attempt 1. "`FAIL 1` on the grain test of `stg_order_items`. `PASS=40, ERROR=1, SKIP=20`." |
| 4 | **Show what did not happen** | Log, or `bq show dbt_airflow.fct_order_items` | 10 s | "The two marts and their tests were **skipped**. Their rows and last-modified time did not move: the bad number never reached what people read. A lock, not an alarm." |
| 5 | **Free the queue** | UI: the red run, **Mark Run as… Failed** | 5 s | See "The trap" below. Do **not** wait for the retries. |
| 6 | **Fix** | `./orchestration/demo/unpoison.sh` | 5 s | "The cause is in the data, not in the code: I remove it." |
| 7 | **Green again** | UI: Trigger (default schema) | **about 25 s** | Same totals: **693,320 units, 19,599,950.31 EUR**. "Idempotent: it replaced the tables with the same result." |

## The trap (found in rehearsal)

A failing run **keeps the single slot** (`max_active_runs=1`) while it waits to retry: 2 retries,
2 minutes apart, about **5 minutes** before it ends red. A run triggered in the meantime
**queues behind it** and the screen stays empty. Step 5 frees it. The alert line in
`logs/alerts.log` is written only when a run ends red **by itself** after its last retry, so
marking the run failed by hand skips it. To show the alert, say so and show the line recorded
on 5 Nov (`docs/orchestration.md`), or let one drill run the full 5 minutes before the demo.

## If it goes wrong

| What you see | Do |
|---|---|
| UI does not answer | `docker compose up -d`, wait 1 minute. Still nothing: use the recorded numbers in `docs/orchestration.md` |
| `Reauthentication failed` in the log | `gcloud auth login <school account>` in a terminal, then Clear the task (runbook, row 4) |
| Step 3 passes green | It is the **false green**: check that the DAG uses `2026-11-06-4` (the image with the schema variable). Say it: it happened in the drill and is in the runbook |
| Everything fails at once | Say what the gate proved on 5 Nov (`FAIL 1`, `SKIP 20`, marts unchanged) from `docs/orchestration.md`, and move on. Do not debug live |

## Numbers to have in your head

222,644 orders → 111,322 · 204,280 lines · 203,430 daily rows · 61 nodes = 14 models + 47 tests ·
`FAIL 1`, `SKIP 20` · 693,320 units · 19,599,950.31 EUR.

## Limits we say ourselves

Airflow runs on one Mac, and its UI uses the default login with the Docker socket mounted: never
exposed. The alert is a line in a file. The ingestion job is not in the DAG.
