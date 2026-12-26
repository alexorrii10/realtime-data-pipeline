FROM python:3.14.7-slim-trixie
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir --disable-pip-version-check -r /tmp/requirements.txt
ENV DBT_PROFILES_DIR=/work/dbt DBT_PROJECT_DIR=/work/dbt PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
