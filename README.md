# Albert's Marketplace data platform: group repo

This repository is your group's data platform for **Albert's Marketplace**, the
fictional European beauty marketplace of the Data Engineering & Cloud
Infrastructure course (MSA-DAT09-02, Albert School).

It starts almost empty. Every lesson adds a layer on top of the previous one. By
the end of the course it holds the platform your group defends orally:
- ingestion
- a bronze, silver and gold warehouse
- containerised jobs and orchestration
- infrastructure as code
- cost controls and a security baseline

## Team

| Name | GitHub | Role |
|---|---|---|
| Cristian Larrain | [@cristianlrn](https://github.com/cristianlrn) | Architecture, bronze layer and ingestion (L01-L03) |
| Colin Pietri | [@colinpietri20](https://github.com/colinpietri20) | Review and data checks, consumer fixes |
| | | |
| | | |

## How this repo grows

| Lesson | What your group adds | Where |
|---|---|---|
| L01 · Architecture decision frame | Data-flow matrix, first ADR, architecture diagram v1, star schema sketch | `docs/` |
| L02 · Object storage foundations | Bronze layer on Cloud Storage, data dictionary v1 | `docs/` |
| L03 · Batch, streaming, CDC | Ingestion pipelines | `ingestion/` |
| L04 · SQL warehouses | Warehouse tables, three costed queries | `docs/` |
| L05 · dbt and the medallion pattern | Silver and gold models, tests | `dbt/` |
| L06 · Packaging data jobs | Dockerfiles for the ingestion job and dbt | `ingestion/`, `dbt/` |
| L07 · Airflow | A scheduled DAG | `orchestration/` |
| L08 · Terraform | The platform as code, `terraform plan` in CI | `infra/`, `.github/workflows/` |
| L09 · FinOps | Labels, a budget alert, one measured optimisation | `infra/`, `docs/` |
| L10 · Security and governance | Least-privilege access, PII redaction, data classification | `infra/`, `dbt/`, `docs/` |

Starter files for later lessons arrive as **pull requests** opened by the
teaching team. Review and merge them like any other change.

## How we work

- **Every change goes through a pull request,** reviewed by another member
  before it reaches `main`.
- **One decision, one ADR** in `docs/adr/`. Every member writes at least one. At
  the oral defence, each of you defends a technical choice unprepared.
- **The commit history is graded.** Commit in small steps, with messages that
  say why.
- **Never commit secrets:** no `.env` files, no service-account keys.
  `.gitignore` blocks the usual names; it cannot catch everything.
- **Keep `docs/architecture.md` current.** It is the diagram you present at the
  defence.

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

## Layout

```
docs/
  architecture.md    target architecture and medallion layers
  data-flows.md      data-flow matrix
  adr/               architecture decision records
  model/             dimensional model sketches
ingestion/           from L03
dbt/                 from L05
orchestration/       from L07
infra/               from L08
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
