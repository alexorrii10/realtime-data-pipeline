#!/bin/sh
# Health of Kafka Connect: it answers and no task is FAILED. The failed ones are restarted; the others are not touched.
api=http://localhost:8083/connectors
curl -fs "$api?expand=status" -o /tmp/status || exit 1
grep -q '"FAILED"' /tmp/status || exit 0
for connector in source bronze; do
  curl -s -o /dev/null -X POST "$api/$connector/restart?includeTasks=true&onlyFailed=true"
done
echo "restarting failed tasks"
exit 1
