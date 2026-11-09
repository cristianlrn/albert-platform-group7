# Albert's Marketplace data platform (group 7)

A platform that gives **one trusted number a day** to Albert's Marketplace, a European
beauty marketplace: the units sold and the revenue **per product, per delivery country and per day**,
built from the shop's production data, tested, and delivered to the analysts and to the ML team that
forecasts demand. Group 7 of the Data Engineering & Cloud Infrastructure course (MSA-DAT09-02,
Albert School).

**The problem it solves.** The analysts queried the shop's live database, every report counted
revenue its own way, and the export held every order twice (222,644 rows for 111,322 real orders):
counting both gives €39.2 M, removing the twins gives **€19.6 M**. The platform fixes the definition
once, tests it, and refuses to publish when a test fails.

## What it does

```
Sources (PostgreSQL, Kafka clicks, legacy CSV)
   -> bronze: Parquet in Cloud Storage, as delivered, secrets dropped by the connector
   -> warehouse: BigQuery tables, partitioned, capped at 50 MiB billed per query
   -> dbt: 7 staging views, 2 intermediate views, 5 gold tables, 61 checks (14 models + 47 tests)
   -> consumers: analysts and the ML team read the gold tables only
Airflow runs `dbt build` daily from a date-tagged image; Terraform declares the infrastructure.
```

The diagram and the layers are in [`docs/architecture.md`](docs/architecture.md); the flows in
[`docs/data-flows.md`](docs/data-flows.md); the lineage in [`docs/lineage.md`](docs/lineage.md).

## Team

| Name | GitHub | Built |
|---|---|---|
| Cristian Larrain | [@cristianlrn](https://github.com/cristianlrn) | Architecture and flows (L01), bronze layer (L02), ingestion (L03), daily-demand view (L04), gold layer and its tests (L05), FinOps decision (L09), erasure runbook (L10) |
| Colin Pietri | [@colinpietri20](https://github.com/colinpietri20) | Warehouse tuning (L04), dbt project and staging (L05), images (L06), Airflow DAG (L07), Terraform (L08), labels and costs (L09), data classification (L10) |

## Decisions, and who answers for them

Ten decision records in [`docs/adr/`](docs/adr/). Each is **claimed by a member who did not write it**:
that member can state what we decided, what it costs us and what would change our mind.

| ADR | Decision | Written by | Defended by |
|---|---|---|---|
| [0001](docs/adr/0001-target-architecture.md) | Two tiers: Cloud Storage bronze, BigQuery silver and gold | Cristian | Colin |
| [0002](docs/adr/0002-bronze-layout.md) | One snappy Parquet file per table, partitioned by ingestion date | Cristian | Colin |
| [0003](docs/adr/0003-ingestion-modes.md) | Incremental batch for the database, streaming for clicks, CDC deferred | Cristian | Colin |
| [0004](docs/adr/0004-warehouse-pricing.md) | BigQuery on demand, with a per-query bytes cap | Colin | Cristian |
| [0005](docs/adr/0005-materialisations.md) | Views for staging, tables for gold marts | Colin | Cristian |
| [0006](docs/adr/0006-image-tags.md) | Date tags on Docker Hub, three-tag retention | Colin | Cristian |
| [0007](docs/adr/0007-idempotency.md) | Full rebuild, not merge | Colin | Cristian |
| [0008](docs/adr/0008-remote-state.md) | Terraform state in a versioned GCS bucket | Colin | Cristian |
| [0009](docs/adr/0009-cost-attribution.md) | Caps where cost escapes, labels, a ledger, a budget alert still to obtain | Cristian | Colin |
| [0010](docs/adr/0010-data-classification.md) | Classify columns, grant on the class | Colin | Cristian |

## Run it

Everything that touches Google Cloud needs `gcloud auth login` and `gcloud auth application-default login`
on the machine (the project is `data-engineering-i2`, region `europe-west1`).

- **dbt, in a container**: see below (61 checks expected).
- **Infrastructure**: `plan` and `apply` with Terraform in a container, [`docs/infra.md`](docs/infra.md).
- **The scheduled pipeline**: DAG `marketplace_daily` in [`orchestration/dags/`](orchestration/dags/); the
  demo (run, poison, the gate fires, fix) is [`orchestration/demo.md`](orchestration/demo.md); when a run
  fails, [`docs/runbooks/failed-run.md`](docs/runbooks/failed-run.md).
- **A slow or costly query**: [`docs/runbooks/slow-query.md`](docs/runbooks/slow-query.md).
- **Erase a customer**: [`docs/runbooks/erasure.md`](docs/runbooks/erasure.md).

## Run the jobs in containers (L06)

Assume Docker Desktop and nothing else. Both images are pinned (base by digest,
every dependency by version), run as a non-root user and contain no secret. They are
public on Docker Hub, tagged by build date ([ADR-0006](docs/adr/0006-image-tags.md)).

```bash
# dbt: builds the models into YOUR dataset (needs a gcloud login on the machine)
gcloud auth application-default login
docker run --rm -e DBT_DATASET=dbt_<your-initials> \
  -v ~/.config/gcloud:/home/dbt/.config/gcloud:ro \
  colinp20200/albert-g7-dbt:2026-11-06
# (the scheduler runs 2026-11-06-4: same 14 models, the schema variable and the fixed `warehouse_views` source; 2026-11-06 is the rollback)
# expected last line: Done. PASS=61 WARN=0 ERROR=0 SKIP=0 NO-OP=0 REUSED=0 TOTAL=61
```

```bash
# ingestion: name the job to run; credentials come from your .env and gcloud login.
# Not run end to end in this step (it needs the company database); the image itself
# was checked: Python deps import, gcloud 588.0.0 present, user ingest, no .env inside.
docker run --rm --env-file .env -e BUCKET=gs://data-engineering-i2-group7 \
  -v ~/.config/gcloud:/home/ingest/.config/gcloud:ro \
  colinp20200/albert-g7-ingest:2026-11-05 extract_orders.py
```

To rebuild instead of pulling, from the repository root:
`docker build -f dbt/Dockerfile -t albert-dbt:dev .` (same with `ingestion/`).
A rebuild gives a new digest; to run **exactly** a past build, pull it by digest
([`docs/reproduce.md`](docs/reproduce.md)).

## Where to look

| Question | File |
|---|---|
| What is each column, and how sensitive? | [`docs/data-dictionary.md`](docs/data-dictionary.md), [`docs/governance.md`](docs/governance.md) |
| What does it cost? | [`docs/costs.md`](docs/costs.md), [`docs/warehouse-tuning.md`](docs/warehouse-tuning.md) |
| Which rules do the tests enforce? | [`docs/acceptance-criteria.md`](docs/acceptance-criteria.md) |
| How is a build reproduced from nothing? | [`docs/reproduce.md`](docs/reproduce.md) |
| What goes wrong during ingestion? | [`docs/ingestion-failure-modes.md`](docs/ingestion-failure-modes.md) |

## Limits we say ourselves

- The failure alert is a line in a log file on one machine; a real alert needs a credential we do not have.
- The scheduler runs on one member's laptop with that member's login: we could not create service accounts.
- A budget alert could not be created or read with our roles (asked of the teaching team, [`docs/costs.md`](docs/costs.md)).
- The legacy bronze export still holds plain-text passwords and card data as files; access is restricted,
  erasing them is the owner's decision ([`docs/runbooks/erasure.md`](docs/runbooks/erasure.md)).
- The whole class can read our warehouse and bucket through project-level groups ([`docs/governance.md`](docs/governance.md)).

## How we work

- **Every change goes through a pull request,** reviewed by another member before it reaches `main`.
- **One decision, one ADR** in `docs/adr/`.
- **Never commit secrets:** no `.env` files, no service-account keys. `.gitignore` blocks the usual names;
  the whole history was scanned for keys, tokens and state files on 2026-11-09 and holds none.
- **Keep `docs/architecture.md` current.** It is the diagram we present.

## Layout

```
docs/                architecture, flows, lineage, costs, governance, ADRs, runbooks
ingestion/           connector, extractor, clickstream consumer (Dockerfile, requirements)
dbt/                 the course's transform/: sources, staging, intermediate, gold models and tests (Dockerfile)
warehouse/           SQL of the base table, the materialised view and its checks
orchestration/       the DAG and the live demo
infra/               Terraform, lifecycle rules, IAM notes
.github/workflows/   fmt and validate on every pull request
exercises/           individual hand-ins kept in the repository
```

## Data

The source system is Albert's Marketplace's company repo (link on the course
site). Its data is synthetic or derived from public datasets; its licence and
attribution are stated there.

## Ownership

**No licence is granted for this repository.**
- **The template:** this README, the `docs/` templates and the folder structure
  remain the course author's intellectual property. Do not reuse them outside
  the course.
- **Your work:** what your group writes here belongs to your group.
