"""Creates the dashboard with the four questions. Can be run again: it replaces its own cards.

usage: METABASE_EMAIL=... METABASE_PASSWORD=... scripts/metabase.py     (by default, a user that only exists on this computer)
"""

import json
import os
import pathlib
import secrets
import urllib.request

URL = os.environ.get("METABASE_URL", "http://metabase:3000")
EMAIL = os.environ.get("METABASE_EMAIL", "admin@example.test")
stored = pathlib.Path("secrets/metabase_password")
if "METABASE_PASSWORD" not in os.environ and not stored.exists():
    stored.write_text(secrets.token_urlsafe(18))
PASSWORD = os.environ.get("METABASE_PASSWORD") or stored.read_text()
session = None


def call(method, path, body=None):
    headers = {"content-type": "application/json", **({"X-Metabase-Session": session} if session else {})}
    request = urllib.request.Request(URL + path, method=method, headers=headers, data=json.dumps(body).encode() if body is not None else None)
    with urllib.request.urlopen(request, timeout=120) as r:
        text = r.read()
    return json.loads(text) if text else None


properties = call("GET", "/api/session/properties")
if not properties["has-user-setup"]:
    session = call(
        "POST",
        "/api/setup",
        {
            "token": properties["setup-token"],
            "user": {"email": EMAIL, "password": PASSWORD, "first_name": "Local", "last_name": "Admin", "site_name": "Reservations"},
            "prefs": {"site_name": "Reservations", "allow_tracking": False},
        },
    )["id"]
else:
    session = call("POST", "/api/session", {"username": EMAIL, "password": PASSWORD})["id"]

databases = call("GET", "/api/database")["data"]
lake = next((d for d in databases if d["name"] == "lake"), None) or call(
    "POST",
    "/api/database",
    {
        "name": "lake",
        "engine": "starburst",
        "details": {"host": "trino", "port": 8080, "catalog": "lake", "schema": "gold", "user": "metabase", "ssl": False},
    },
)

CARDS = [
    (
        "1. Which hours are full?",
        "bar",
        ["start_hour"],
        ["occupancy_pct"],
        "select start_hour, round(100e0 * sum(reserved_minutes) / sum(available_minutes), 1) as occupancy_pct from gold.mart_occupancy group by 1 order by 1",
    ),
    (
        "2. How much is cancelled?",
        "line",
        ["month"],
        ["cancelled_pct"],
        "select cast(month as date) as month, round(100e0 * sum(cancelled) / sum(reservations), 1) as cancelled_pct from gold.mart_cancellations group by 1 order by 1",
    ),
    (
        "3. Do customers come back within 30 and 90 days?",
        "line",
        ["month"],
        ["within_30_days_pct", "within_90_days_pct"],
        (
            "select cast(month as date) as month, round(100 * returned_30d, 1) as within_30_days_pct, "
            "case when complete_90d then round(100 * returned_90d, 1) end as within_90_days_pct from gold.mart_retention where complete_30d order by 1"
        ),
    ),
    (
        "4. How old is this data, in minutes?",
        "scalar",
        [],
        [],
        "select round((to_unixtime(current_timestamp) - to_unixtime(last_source_change)) / 60, 1) as minutes_old from gold.mart_freshness",
    ),
]
for item in call("GET", "/api/search?models=dashboard&models=card")["data"]:
    if item["name"] == "Reservations" or item["name"] in {c[0] for c in CARDS}:
        call("PUT", f"/api/{item['model']}/{item['id']}", {"archived": True})
dashboard, layout = call("POST", "/api/dashboard", {"name": "Reservations"}), []
for i, (name, display, dimensions, metrics, sql) in enumerate(CARDS):
    card = call(
        "POST",
        "/api/card",
        {
            "name": name,
            "display": display,
            # One axis for every line: with two, 52 % and 82 % looked the same.
            "visualization_settings": {"graph.dimensions": dimensions, "graph.metrics": metrics, "graph.y_axis.auto_split": False},
            "dataset_query": {"type": "native", "database": lake["id"], "native": {"query": sql}},
        },
    )
    rows = call("POST", f"/api/card/{card['id']}/query", {})
    print(name, "->", rows.get("error") or rows["data"]["rows"][:3])
    layout.append({"id": -i - 1, "card_id": card["id"], "row": 6 * (i // 2), "col": 12 * (i % 2), "size_x": 12, "size_y": 6})
call("PUT", f"/api/dashboard/{dashboard['id']}", {"dashcards": layout})
print(f"http://127.0.0.1:3001/dashboard/{dashboard['id']}  user {EMAIL}, password in secrets/metabase_password")
