# The dbt runner: `dbt build` on the project in dbt/.
# Built from the repository root so the root .dockerignore applies:
#   docker build -f dbt/Dockerfile -t <name>:<tag> .
# Pinned at both ends: base by digest, every Python package by version (requirements.lock,
# frozen from the set the course image runs: dbt-core 1.12.5, dbt-bigquery 1.12.1).
FROM python:3.12.12-slim-bookworm@sha256:593bd06efe90efa80dc4eee3948be7c0fde4134606dd40d8dd8dbcade98e669c

ENV PYTHONDONTWRITEBYTECODE=1 PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1

COPY dbt/requirements.lock /tmp/requirements.lock
RUN pip install --no-deps -r /tmp/requirements.lock && rm /tmp/requirements.lock

# Non-root: the job never needs to write outside /app.
RUN useradd --create-home --uid 10001 dbt && mkdir /app && chown dbt:dbt /app
WORKDIR /app
COPY --chown=dbt:dbt dbt/ /app
USER dbt

# dbt_packages is resolved at build time from package-lock.yml, so the image does
# not depend on the package hub being up when it runs.
RUN DBT_DATASET=unused dbt deps --profiles-dir .

# Credentials are NOT in the image: mount a gcloud login at run time
# (-v ~/.config/gcloud:/home/dbt/.config/gcloud:ro) and set DBT_DATASET.
ENTRYPOINT ["dbt"]
CMD ["build", "--profiles-dir", "."]
