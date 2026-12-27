.DEFAULT_GOAL := help
.PHONY: help up seed stream build reconcile fail full dashboard perf compact down

help:  ## Shows this help
	@awk -F':.*## ' '/^[a-z-]+:.*## /{printf "  %-10s %s\n", $$1, $$2}' $(MAKEFILE_LIST)
up:  ## Starts the pipeline
	@scripts/up.sh
seed:  ## Loads data and builds every table (ROWS=100000)
	@scripts/seed.sh
stream:  ## Changes at a constant pace (RATE=200 EVENTS=10000)
	@bash -c '. scripts/lib.sh; tools python source/generator/generator.py stream --rate $${RATE:-200} --events $${EVENTS:-10000}'
build:  ## Transforms, tests and publishes
	@bash -c '. scripts/lib.sh; tools scripts/pipeline.sh'
reconcile:  ## Compares Silver with the source
	@bash -c '. scripts/lib.sh; tools python quality/reconcile.py'
fail:  ## Runs one failure test: make fail N=3
	@tests/failure/run.sh $(N)
full:  ## Adds Airflow and Metabase
	@bash -c '. scripts/lib.sh; docker compose --profile full up -d --wait'
dashboard:  ## Creates the Metabase dashboard (after make full)
	@bash -c '. scripts/lib.sh; tools python scripts/metabase.py'
perf:  ## Delay until Bronze and size (MINUTES=10)
	@bash -c '. scripts/lib.sh; tools python quality/performance.py $${MINUTES:-10}'
compact:  ## Joins small files
	@bash -c '. scripts/lib.sh; tools python quality/compact.py'
down:  ## Stops everything and keeps the data
	@bash -c '. scripts/lib.sh; docker compose --profile full --profile tools down'
