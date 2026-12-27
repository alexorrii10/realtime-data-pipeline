"""Builds the failure table of the README and results/failures.json from results/raw/*.json."""

import json
import pathlib
import re

root = pathlib.Path(__file__).parent.parent
results = [json.loads(p.read_text()) for p in sorted((root / "results/raw").glob("[1-8].json"))]
(root / "results/failures.json").write_text(json.dumps(results, indent=1) + "\n")
rows = ["| Failure | New events | Back in service | Caught up in | Differences |", "|---|---|---|---|---|"]
for r in results:
    back = "—" if r["recovery_s"] is None else f"{r['recovery_s']} s"
    note = f" ({r['note']})" if r["note"] else ""
    rows.append(f"| {r['n']}. {r['title']}{note} | {r['bronze_events']:,} | {back} | {r['drain_s']} s | **{r['differences']}** |")
readme = root / "README.md"
block = "<!-- RESULTS -->\n" + "\n".join(rows) + "\n<!-- /RESULTS -->"
readme.write_text(re.sub(r"<!-- RESULTS -->.*?<!-- /RESULTS -->", lambda _: block, readme.read_text(), flags=re.DOTALL))
