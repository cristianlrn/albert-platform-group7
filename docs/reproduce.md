# Reproducing a build from nothing

The dbt runner image, built once, pushed, **deleted from this machine, pulled back
by tag, and run again**. Machine: Colin's Mac (Docker Desktop, 2026-11-05). The
images are `colinp20200/albert-g7-dbt` and `colinp20200/albert-g7-ingest`, tagged
`2026-11-05` (scheme and reasons: [ADR-0006](adr/0006-image-tags.md)).

Only the dbt image is reproduced here, because it is the one whose output can be
compared without credentials the ingestion job needs (`PG*`, a live source). The
ingestion image is pushed and pinned the same way; its digest is at the bottom.

## 1. Push: the digest

```
$ docker push colinp20200/albert-g7-dbt:2026-11-05
2026-11-05: digest: sha256:30f34a57e8c2d46f0617d6bc08ccdff38858c7d6581a838754ae93e693206377 size: 856
```

## 2. Run, delete, pull, run again (one transcript)

The job is `dbt build` on the seven staging models, 17 tests and 7 sources, into
the dataset `dbt_cp`. The input is bronze in `warehouse_group7`, which did not
change between the two runs (one-off copies of 2026-10-13), so the two outputs
are comparable without any pinning of the input.

```
$ docker run --rm -e DBT_DATASET=dbt_cp -v ~/.config/gcloud:/home/dbt/.config/gcloud:ro colinp20200/albert-g7-dbt:2026-11-05
Running with dbt=1.12.5
Found 7 models, 17 data tests, 7 sources, 677 macros
Done. PASS=24 WARN=0 ERROR=0 SKIP=0 NO-OP=0 REUSED=0 TOTAL=24

$ docker rmi colinp20200/albert-g7-dbt:2026-11-05
Untagged: colinp20200/albert-g7-dbt:2026-11-05
Deleted: sha256:30f34a57e8c2d46f0617d6bc08ccdff38858c7d6581a838754ae93e693206377
$ docker images colinp20200/albert-g7-dbt
IMAGE   ID             DISK USAGE   CONTENT SIZE   EXTRA

$ docker pull colinp20200/albert-g7-dbt:2026-11-05
2026-11-05: Pulling from colinp20200/albert-g7-dbt
adb9506ca5fb: Pulling fs layer
d030317ef5f9: Pulling fs layer
Digest: sha256:30f34a57e8c2d46f0617d6bc08ccdff38858c7d6581a838754ae93e693206377
Status: Downloaded newer image for colinp20200/albert-g7-dbt:2026-11-05

$ docker run (same command)
Running with dbt=1.12.5
Found 7 models, 17 data tests, 7 sources, 677 macros
Done. PASS=24 WARN=0 ERROR=0 SKIP=0 NO-OP=0 REUSED=0 TOTAL=24
```

## 3. The two digests, side by side

| | Digest |
|---|---|
| From `docker push` | `sha256:30f34a57e8c2d46f0617d6bc08ccdff38858c7d6581a838754ae93e693206377` |
| From `docker pull` after `docker rmi` | `sha256:30f34a57e8c2d46f0617d6bc08ccdff38858c7d6581a838754ae93e693206377` |

Identical. The two runs print the same line, `PASS=24 WARN=0 ERROR=0 SKIP=0`, with
the same dbt (1.12.5), because the image is the same bytes.

## 4. What this does not prove

- **The build is not reproducible, the image is.** `docker build` run again would
  give a different digest (file timestamps, layer metadata). What is reproducible is
  *pulling the exact bytes back by tag*: the guarantee comes from the registry, not
  from the Dockerfile. The Dockerfile pins what it can (base by digest, every
  package by version) so that a rebuild installs the same software.
- **Two things sit outside the image:** the gcloud login mounted at run time, and the
  data. A different `DBT_DATASET` or a reloaded bronze changes the numbers.
- **The tag is a promise, not a lock.** Docker Hub lets the owner re-push a tag. The
  digest is what cannot move: to name a build for good, pull by
  `colinp20200/albert-g7-dbt@sha256:30f34a57…`.

## 5. The ingestion image

```
$ docker push colinp20200/albert-g7-ingest:2026-11-05
2026-11-05: digest: sha256:cfa70fcb5447daf340a0b18b5297532874f259273c055e7843ccb8ea6bd33b7e size: 856
```

## 6. Retention, executed

A throwaway tag was pushed, deleted in the Docker Hub web UI (Repositories →
albert-g7-ingest → Tags), and its absence checked from the terminal. Policy:
[ADR-0006](adr/0006-image-tags.md).

```
$ docker push colinp20200/albert-g7-ingest:2026-11-04-obsolete
2026-11-04-obsolete: digest: sha256:cfa70fcb5447daf340a0b18b5297532874f259273c055e7843ccb8ea6bd33b7e size: 856
$ docker manifest inspect colinp20200/albert-g7-ingest:2026-11-04-obsolete     # before: prints the manifest
   ...deleted in the web UI...
$ docker manifest inspect colinp20200/albert-g7-ingest:2026-11-04-obsolete
no such manifest: docker.io/colinp20200/albert-g7-ingest:2026-11-04-obsolete
$ docker manifest inspect colinp20200/albert-g7-ingest:2026-11-05              # the kept tag still resolves
```

The deleted tag pointed at the same digest as `2026-11-05`; deleting a tag removes
the name, not the image, as long as another tag references the same digest.
