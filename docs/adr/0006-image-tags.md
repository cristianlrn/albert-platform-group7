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
| History of `main` | **rewritten on 2026-11-05**: all 32 commit SHAs changed | Cristian, PR #13 thread |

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
  a digest cannot move. Today: dbt `sha256:30f34a57e8c2d46f0617d6bc08ccdff38858c7d6581a838754ae93e693206377`,
  ingestion `sha256:cfa70fcb5447daf340a0b18b5297532874f259273c055e7843ccb8ea6bd33b7e`.

### Rolling back

```bash
# the previous good build, by tag
docker pull colinp20200/albert-g7-dbt:2026-11-05
# or by digest, which cannot have been re-pushed
docker pull colinp20200/albert-g7-dbt@sha256:30f34a57e8c2d46f0617d6bc08ccdff38858c7d6581a838754ae93e693206377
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
  account goes, the images go.

**What would change our mind:** an image containing anything not meant to be
public (a model, a customer file) moves us to Artifact Registry the same day, and
Docker Hub's pull-rate limit hitting the scheduler does too. If several people push
several times a day, the date tag gains a short SHA suffix (`2026-11-05-8993d84`).
