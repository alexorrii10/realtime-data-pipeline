"""Every 10 minutes: transform and test -> publish -> reconcile.

If a test fails, `publish` does not run and the dashboard keeps the last correct data.
To reprocess a range of dates: trigger with {"from": "2026-12-01", "to": "2026-12-31"}.
"""

import logging
from datetime import datetime, timedelta

from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import DAG, Param

log = logging.getLogger(__name__)
BIN = "/home/airflow/dbt/bin"


def warn(context):
    # Here you would call Slack or email. Locally it is enough to leave it in the log.
    log.error("PIPELINE FAILED task=%s run=%s", context["task_instance"].task_id, context["run_id"])


with DAG(
    dag_id="reservations",
    schedule=timedelta(minutes=10),
    start_date=datetime(2026, 1, 1),
    catchup=False,
    max_active_runs=1,  # two simultaneous MERGE on the same table would conflict
    params={"from": Param("", type="string"), "to": Param("", type="string")},
    default_args={"retries": 2, "retry_delay": timedelta(minutes=1), "on_failure_callback": warn, "cwd": "/work"},
) as dag:
    env = {"DBT_PROFILES_DIR": "/work/dbt", "DBT_PROJECT_DIR": "/work/dbt", "DBT_TARGET_PATH": "/tmp/dbt", "DBT_LOG_PATH": "/tmp/dbt"}
    transform = BashOperator(
        task_id="transform_and_test",
        bash_command=BIN + """/dbt build --vars '{"from": "{{ params.from }}", "to": "{{ params.to }}"}'""",
        env=env,
        append_env=True,
    )
    publish = BashOperator(task_id="publish", bash_command=f"{BIN}/python scripts/publish.py")
    # With traffic running, recent changes are still on their way, so this one informs and does not block.
    reconcile = BashOperator(task_id="reconcile", bash_command=f"{BIN}/python quality/reconcile.py || true")
    transform >> publish >> reconcile
