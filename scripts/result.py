"""Formats the result of a failure test. Reads the values that run.sh leaves in the environment."""

import json
import os

e = os.environ
reconciliation = json.loads(e["rec"])
print(
    json.dumps(
        {
            "n": int(e["n"]),
            "title": e["title"],
            "bronze_events": int(e["after"]) - int(e["before"]),
            "recovery_s": json.loads(e["recovery"]),
            "drain_s": int(e["drained"]),
            "differences": reconciliation["differences"],
            "rows": reconciliation["tables"]["reservations"],
            "note": e["extra"],
        }
    )
)
