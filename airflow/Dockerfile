FROM apache/airflow:3.4.1-python3.13
COPY requirements.txt /tmp/requirements.txt
# dbt in its own environment: its dependencies clash with Airflow's.
RUN python -m venv /home/airflow/dbt && /home/airflow/dbt/bin/pip install --no-cache-dir -r /tmp/requirements.txt
CMD ["standalone"]
