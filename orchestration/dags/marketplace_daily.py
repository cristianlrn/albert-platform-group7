"""marketplace_daily: the pipeline, on a schedule.

Structure only: no pandas, no query and no cloud call at import time, because this
file is re-parsed on a timer (docs/orchestration.md).

One task for now: the dbt image of step 6, whose default command is `dbt build`.
`dbt build` runs each model and its tests together and skips everything downstream of
a failed test, so it is the quality gate (docs/orchestration.md).
"""
import os
from datetime import datetime, timedelta, timezone

from airflow.providers.docker.operators.docker import DockerOperator
from airflow.sdk import DAG, Param
from docker.types import Mount

IMAGE = "colinp20200/albert-g7-dbt:2026-11-06-4"  # a date tag, never latest (ADR-0006)
ALERT_LOG = "/opt/airflow/logs/alerts.log"


def alert(context):
    """on_failure_callback: fires once, when a task has failed for the last time.

    Not on_retry_callback, which fires on every attempt. Where it lands and who reads
    it: docs/orchestration.md.
    """
    ti = context["task_instance"]
    line = (
        f"{datetime.now(timezone.utc).isoformat()} FAILED dag={ti.dag_id} task={ti.task_id} "
        f"run={context['run_id']} try={ti.try_number}\n"
    )
    with open(ALERT_LOG, "a") as f:
        f.write(line)


with DAG(
    dag_id="marketplace_daily",
    schedule="@daily",
    start_date=datetime(2026, 11, 1, tzinfo=timezone.utc),
    catchup=False,
    # Two runs at once would both CREATE OR REPLACE the same tables: one at a time.
    max_active_runs=1,
    params={
        # Which bronze dbt reads. Only changed on purpose, to point the gate at a
        # poisoned COPY (never warehouse_group7 itself): docs/orchestration.md.
        # Only these two: the real bronze, or the drill's poisoned copy. Anything else is
        # refused by the UI and by `airflow dags trigger`, not just by the runbook.
        "bronze_schema": Param(
            "warehouse_group7", type="string", enum=["warehouse_group7", "poison_cp"]
        ),
    },
    default_args={
        # The retried thing is a BigQuery job: a delay shorter than a minute would
        # turn one transient failure into three.
        "retries": 2,
        "retry_delay": timedelta(minutes=2),
        "on_failure_callback": alert,
    },
    tags=["marketplace"],
) as dag:
    DockerOperator(
        task_id="dbt_build",
        image=IMAGE,
        # Image default is `build --profiles-dir .`; the schema variable is added here.
        command=[
            "build",
            "--profiles-dir",
            ".",
            "--vars",
            "{bronze_schema: {{ params.bronze_schema }}}",
        ],
        environment={
            "DBT_DATASET": "dbt_airflow",  # written by Terraform (infra/terraform)
            # The period comes from the run, never from the clock. A manually triggered
            # run has no data interval (the name is not even defined in its template
            # context), so fall back to the moment it was requested.
            "RUN_DATE": "{{ (dag_run.data_interval_start or dag_run.run_after) | ds }}",
        },
        mounts=[
            # The host's gcloud login, read-only: no key in the image or in the DAG.
            Mount(
                source=os.environ["GCLOUD_DIR"],
                target="/home/dbt/.config/gcloud",
                type="bind",
                read_only=True,
            )
        ],
        docker_url="unix://var/run/docker.sock",
        auto_remove="success",
        mount_tmp_dir=False,
        force_pull=False,
    )
