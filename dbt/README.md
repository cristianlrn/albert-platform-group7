# dbt

Silver and gold, built from the bronze tables of `warehouse_group7` (L05).
Materialisations: [ADR-0005](../docs/adr/0005-materialisations.md).

| Folder | Layer | Materialised as |
|---|---|---|
| `models/sources.yml` | bronze, declared (with freshness and why) | — |
| `models/staging/` | silver: one model per source, the header names the defect it fixes | views |
| `models/intermediate/` | joins and aggregations not meant for consumers | views |
| `models/marts/` | gold: the star schema, grain declared and tested | tables |

## Run it from a clean checkout

Once per machine: Docker Desktop running, and a gcloud login dbt can use:

```bash
gcloud auth application-default login
```

Then, from this folder (`DBT_DATASET` is **your own** dataset: dbt writes every
model there, so two people never overwrite each other):

```bash
docker run --rm -v "$PWD":/usr/app -w /usr/app -v ~/.config/gcloud:/root/.config/gcloud \
  -e DBT_DATASET=dbt_<your-initials> charlestng/dbt-bigquery:1.12.1 deps --profiles-dir .
# same line with `build` instead of `deps`, then `source freshness`
```

`profiles.yml` is committed: it holds no secret (oauth uses your gcloud login).
Every query is capped at 50 MiB billed (`docs/warehouse-tuning.md`); to raise it
for one run, on purpose, add `-e DBT_MAX_BYTES=<bytes>`.

`dbt source freshness` reports `orders` **STALE** today, and that is correct:
`warehouse_group7` holds the one-off copies of 2026-10-13 and nothing reloads it
until L07 schedules the pipeline. `product` passes with the same age, because its
threshold is a week (reasons in `sources.yml`).

In **L06** the dbt runner gets its Dockerfile here. In **L10** the PII-redaction
model joins it.
