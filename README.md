# Realtime data pipeline

Changes in a PostgreSQL database reach the lake in seconds and **the tables behind the dashboard in about 5 minutes, 95 % of them in under 10** (they are rebuilt every 10). **A reconciliation proves, row by row, that both sides match**: after crashes, repeated events and schema changes. The data is synthetic.

[![Demo video](docs/img/demo.png)](docs/demo.mp4)

*Video (1 min 17 s, in Spanish): Kafka Connect is killed in the middle of the load; it recovers and the reconciliation ends at 0. Long waits are shortened; the clock in the corner is the real one.*

```mermaid
flowchart LR
  gen[Reservation generator] --> pg[(PostgreSQL)]
  pg -->|log| dbz[Debezium] --> kafka[Kafka]
  kafka --> sink[Iceberg sink]
  sink --> bronze[Bronze: every event, repeats included]
  bronze -->|dbt| silver[Silver: last state of each row]
  silver -->|dbt| next[gold_next: built and tested]
  next -->|only if every test passes| gold[Gold]
  gold --> bi[Metabase]
  pg --> rec{Reconciliation}
  silver --> rec
```

The idea that holds it together: **events may arrive twice, and it does not matter**. Bronze keeps them all. Silver keeps the newest by its position in PostgreSQL's log (LSN), never by a clock. This is not "exactly once": what is guaranteed is the result.

## Results

### Eight failures, zero differences

Each test starts from about a million reservations (115,000 in number 4, which was rewritten later), breaks something, recovers, waits, and compares every row with the source.

<!-- RESULTS -->
| Failure | New events | Back in service | Caught up in | Differences |
|---|---|---|---|---|
| 1. Kill Kafka Connect in the middle of the load | 16,219 | 76 s | 145 s | **0** |
| 2. Stop Kafka for 600 s (rows written at the source while Kafka was down: 58727) | 62,899 | 637 s | 442 s | **0** |
| 3. Process 100,000 events again | 102,000 | — | 134 s | **0** |
| 4. 1,000 events that arrive 24 hours late, after newer ones (500 differences before they arrived; 1000 arrived late; 500 new ones placed on their day, 500 newer prices kept) | 1,501 | — | 21 s | **0** |
| 5. Add a column at the source | 11,881 | — | 105 s | **0** |
| 6. Rename a column at the source (detected, nothing published) | 596 | — | 133 s | **0** |
| 7. Rebuild Silver and Gold from Bronze | 0 | 53 s | 56 s | **0** |
| 8. Debezium stopped while the source writes more than the limit (slot: lost; pg_wal: 240 MB) | 1,125,960 | 177 s | 313 s | **0** |
<!-- /RESULTS -->

The reconciliation is tested too: [a script](quality/tamper_check.sh) changes one row and repeats another, and both have to be reported by name.

"Caught up in" includes the 15 s between commits and the polling of the test itself.

### Performance

| | Objective | Measured |
|---|---|---|
| Delay to Bronze, 200 changes per second | p95 under 2 min | **p50 9 s, p95 56 s** (23,311 changes) |
| Initial load of 1,000,000 rows, to Bronze | — | 242 s, about 4,100 per second |
| Update Silver and Gold with 24,000 changes, tests included | — | 115 s |
| **Delay to Gold, what the dashboard reads**, 100 changes per second for 35 min, Airflow every 10 min | p95 under 15 min | **p50 5 min 11 s, p95 9 min 58 s**, worst 10 min 38 s (160,149 changes, 4 publications, a database of 100,000 rows at the start) |
| Delay to Bronze during that same run | — | p50 9 s, p95 16 s |
| Rebuild all Silver and Gold from Bronze, 1 million rows | Measured | **53 s** |
| Join small files in Bronze (2.3 million events) | — | 103 files become 1; the same query goes from 0.93 s to 0.24 s |
| 10 million events | Reached | **Not done**: 1 million rows and 2.3 million events |

Measured on a 2017 laptop with 2 cores and 8 GB for the virtual machine, everything on the same computer. Versions are pinned in [compose.yaml](compose.yaml).

## Try it

You need Docker with **8 GB** and Python 3.

```bash
ACCEPT_LAKEKEEPER_TERMS=yes make up   # read the terms of the catalog first; about 3 minutes plus downloads
make seed                             # 100,000 reservations; ROWS=1000000 for a million
make fail N=1                         # kills Kafka Connect during the load, and reconciles
make full && make dashboard           # Airflow on :8088 and the dashboard on :3001; needs 12 GB
```

`make down` stops everything and keeps the data. To delete the data too: `docker compose --profile full --profile tools down -v`.

## The four questions

![Dashboard with the four questions](docs/img/dashboard.jpg)

The dashboard is [created from code](scripts/metabase.py): which hours are full, how much is cancelled, whether customers come back, and how old the data is. The [data dictionary](docs/diccionario-datos.md) explains each column (in Spanish).

## What it would cost

About **155 € a month** on Azure for a volume like this, with everything on one machine:

| | € per month |
|---|---|
| Virtual machine with 4 cores and 16 GB (D4as v5), 730 h at 0.1896 € | 138 |
| 128 GB disk (E10) | 9 |
| Storage: less than 1 GB and about 1.4 million writes | 7 |

An **estimate, not a bill**: nothing was deployed. Public prices for West Europe without tax, checked on 27 December 2026. It does not include the source database, backups, or a second machine in case the first one dies. The number of writes is an assumption (8 for each commit, every 15 seconds), and shows that **committing less often is the cheapest saving**.

**A restaurant does not need this.** A nightly query on a replica is enough. It pays off with many changes per second, several consumers, or decisions that depend on data from minutes ago.

## Decisions

In Spanish: [reading the log instead of polling](docs/decisiones/0001-captura-de-cambios.md), [ordering by LSN](docs/decisiones/0002-orden-por-lsn.md), [the catalog](docs/decisiones/0003-catalogo-lakekeeper.md), [publishing only what passed the tests](docs/decisiones/0004-publicar-solo-lo-comprobado.md), and [Kafka, although this data does not need it](docs/decisiones/0005-kafka-con-pocos-datos.md). What broke and what I learned: [report](docs/informes/2026-12-27-fallos-y-rendimiento.md).

## Limitations

- **One copy of everything.** The tests cover processes that die, not disks that are lost. Kafka would need three brokers.
- **Passwords exist, but the inside is open**: Kafka, Trino and the catalog accept anyone on the internal Docker network. Ports are only open to your own computer.
- **Deletes during a lost slot.** If PostgreSQL discards the log (failure 8), rows deleted meanwhile are not in the new copy and stay alive in Silver. The reconciliation finds them; removing them is manual.
- **A renamed column stops the updates** until someone decides. That is on purpose: old and correct is better than new and wrong.
- Gold is replaced table by table: for a couple of seconds, one table can be newer than another.
- **8 GB is not enough for everything at once.** On this laptop, Airflow and the dashboard were tested one at a time.
- **The delay to Gold was measured once**, starting from 100,000 rows. Most of it is waiting for the next run; with a million rows each build also takes longer (115 s).
- **A pipeline can look healthy and not write.** It happened twice ([report](docs/informes/2026-12-27-fallos-y-rendimiento.md)). Failed tasks are now [noticed and restarted](scripts/connect-health.sh), but there is no automatic alert when data gets old; only the dashboard shows it.
- **In test 4 the lateness is simulated:** the events are held back and stamped 24 hours old. The order in which they arrive is real.
- Each failure was run once. Failure 8 has not been repeated since [its clean-up was fixed](docs/informes/2026-12-27-fallos-y-rendimiento.md): it left Debezium stopped after giving a correct result.
