# The ingestion jobs (extractor, connector, clickstream consumer) in one image.
# Built from the repository root so the root .dockerignore applies:
#   docker build -f ingestion/Dockerfile -t <name>:<tag> .
# Run one job by naming it:  docker run ... <image> extract_orders.py
#
# Pinned at both ends: base by digest; the gcloud CLI the jobs shell out to
# (`gcloud storage cp/cat`) by package version; Python packages by version
# (requirements.lock, resolved from requirements.in).
FROM python:3.12.12-slim-bookworm@sha256:593bd06efe90efa80dc4eee3948be7c0fde4134606dd40d8dd8dbcade98e669c

ENV PYTHONDONTWRITEBYTECODE=1 PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1

ARG GCLOUD_VERSION=588.0.0-0
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl gnupg \
 && curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg | gpg --dearmor -o /usr/share/keyrings/cloud.google.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" > /etc/apt/sources.list.d/google-cloud-sdk.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends google-cloud-cli=${GCLOUD_VERSION} \
 && apt-get purge -y curl gnupg && apt-get autoremove -y && rm -rf /var/lib/apt/lists/*

COPY ingestion/requirements.lock /tmp/requirements.lock
RUN pip install --no-deps -r /tmp/requirements.lock && rm /tmp/requirements.lock

# Non-root. Jobs write their local staging files under /app only.
RUN useradd --create-home --uid 10001 ingest && mkdir /app && chown ingest:ingest /app
WORKDIR /app
COPY --chown=ingest:ingest ingestion/ /app/
USER ingest

# No credentials in the image: PG* variables come from --env-file .env at run time,
# the gcloud login from a read-only mount (-v ~/.config/gcloud:/home/ingest/.config/gcloud:ro).
ENTRYPOINT ["python"]
CMD ["extract_orders.py"]
