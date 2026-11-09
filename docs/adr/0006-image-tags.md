# ADR-0006: Date tags on Docker Hub, with a three-tag retention policy

- **Status:** proposed
- **Date:** 2026-11-05
- **Author:** Colin Pietri
- **Lesson:** L06

## Context

Two jobs are images (`dbt/Dockerfile`, `ingestion/Dockerfile`), pushed under
`colinp20200/albert-g7-dbt` and `colinp20200/albert-g7-ingest`. Lesson 7 will
schedule them, so a tag must name **one** build, and a build must still exist
when the scheduler asks for it three weeks later.

Facts that decide it:

| What | Value | Source |
|---|---|---|
| Images | 2, about 270 and 290 MB compressed | `docker images` |
| Who pulls them | the group's machines and Airflow on Colin's Mac, never the public | ADR-0001 (team of 3–4) |
| Secrets inside | none: `.env` and keys excluded by the root `.dockerignore`, checked with a planted `.env` | `docs/reproduce.md` |
| What the public can read in them | the project id, dataset and table names, the column structure of the models. No secret, no personal data (staging keeps country only) | `dbt/` copied into the image |
| Dependency closure of the dbt image | 103 packages, **all required by `dbt-core` 1.12.5 and `dbt-bigquery` 1.12.1 themselves** (`google-cloud-aiplatform`, `google-cloud-dataproc`, `nbformat` come from dbt-bigquery; `metricflow` from dbt-core). Checked with `pip show`. Trimming means not installing dbt-bigquery as shipped | `dbt/requirements.lock` |
| History of `main` | **rewritten on 2026-11-05**: all 32 commit SHAs changed | agreed by mail, 2026-11-05 |

## Options considered

| What goes in the tag | For | Against |
|---|---|---|
| **Build date** (`2026-11-05`, `-2` for a second build the same day) | Readable by a person at 3 am; sorts in order; survives a history rewrite | Does not say which commit; two builds the same day need a suffix |
| Git short SHA | Names the exact commit | **Broke on 5 Nov**: after the rewrite, every SHA in a tag points at a commit that no longer exists in `main`, so the tag is a name nobody can look up |
| Semantic version | Says what kind of change | Needs a decision at every push, and nobody consumes a version number here |
| `latest` | Nothing to choose | One tag, many builds on different days: makes "reproduce a previous build" impossible. **Forbidden here** |

| Registry | For | Against |
|---|---|---|
| **Docker Hub (public)** | Free, no GCP permissions needed, any machine can pull | Public: readable by anyone, so nothing private may ever be in an image |
| Artifact Registry | Private, same project as the data | $0.10 per GiB-month above 0.5 GiB free (our two images are about 0.55 GiB: cents), but creating a repository needs rights the shared project may not give us. **Not tested** |

## Decision

- **Tag = build date**, `YYYY-MM-DD`, plus `-2`, `-3` for further builds the same
  day. **`latest` is never pushed.** The commit is recorded where the tag is
  used (the DAG, `docs/reproduce.md`), not in the tag.
- **Docker Hub, public**, on Colin's account (`colinp20200`).
- **To name a build for good, use its digest**, not its tag: a tag can be re-pushed,
  a digest cannot move. Today: dbt (2026-11-06) `sha256:1c7acd0e1f2008e61028219f9ae2a6ef3cdc18f51ab6c9853dd5c9be1d30a2ce`,
  ingestion `sha256:cfa70fcb5447daf340a0b18b5297532874f259273c055e7843ccb8ea6bd33b7e`.

**In use by the scheduler:** `2026-11-06-4` (the 14 models of `2026-11-06`, the schema variable
and the `warehouse_views` fix of #25, built from commit `41540f7`, digest `sha256:639ce382…`).
**`2026-11-06` stays the rollback.** `-2` (built before it was committed; the gate drill ran on
it) and `-3` (commit `94dafd4`, before #25) are superseded and are the first tags the retention
policy removes.

### Rolling back

```bash
# the previous good build, by tag
docker pull colinp20200/albert-g7-dbt:2026-11-06
# or by digest, which cannot have been re-pushed
docker pull colinp20200/albert-g7-dbt@sha256:1c7acd0e1f2008e61028219f9ae2a6ef3cdc18f51ab6c9853dd5c9be1d30a2ce
# then point the DAG's image (or `docker run`) at that tag
```

### Retention policy

**Per image: keep the last three date tags, plus the one in use by the DAG or
named in a hand-in. Everything older is deleted at the end of each lesson step.**
Without a rule, a tag per push per job grows without anyone deciding it.

**Executed:** a throwaway tag, `albert-g7-ingest:2026-11-04-obsolete`, was pushed,
deleted in the Docker Hub UI, and `docker manifest inspect` then returned
`no such manifest` while `2026-11-05` still resolved (`docs/reproduce.md` §6). Deleting
a tag removes the name, not the image, while another tag points at the same digest.

## Consequences

- **Easier:** a person can read a tag and know when it was built; rolling back is
  one command; a rewritten Git history cannot orphan a tag.
- **Harder:** a tag does not name its commit, so the DAG must record which commit
  built the image it runs. A tag is also not immutable: Docker Hub lets the owner
  re-push it, so only the digest is a guarantee.
- **To watch:** the images sit on **one person's** Docker Hub account. If that
  account goes, the images go. Versions are pinned but not hashes
  (`pip --require-hashes`): a compromised release re-uploaded under the same version
  would not be caught. Lower priority at our size.

**What would change our mind:** an image containing anything not meant to be
public (a model, a customer file) moves us to Artifact Registry the same day, and
Docker Hub's pull-rate limit hitting the scheduler does too. If several people push
several times a day, the date tag gains a short SHA suffix (`2026-11-05-8993d84`).
