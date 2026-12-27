"""Reads the status of a connector from standard input. Exit code 1 if any of its tasks is not running."""

import json
import sys

status = json.load(sys.stdin)
states = [status["connector"]["state"]] + [task["state"] for task in status["tasks"]]
print(status["name"], states, file=sys.stderr)
sys.exit(len(states) < 2 or any(state != "RUNNING" for state in states))
