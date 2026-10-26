# IAM bindings on the bronze bucket

Bucket: `gs://data-engineering-i2-group7` · `europe-west1` · uniform
bucket-level access · lifecycle from [`lifecycle.json`](lifecycle.json).

Read on 2026-10-13 with:

```
gcloud storage buckets get-iam-policy gs://data-engineering-i2-group7
gcloud storage buckets describe gs://data-engineering-i2-group7
```

## What is applied today

| Principal | Role | Scope | Why |
|---|---|---|---|
| `projectOwner:data-engineering-i2` | `roles/storage.legacyBucketOwner`, `legacyObjectOwner` | This bucket | Default binding when a bucket is created: project owners (teaching team) administer it |
| `projectEditor:data-engineering-i2` | `roles/storage.legacyBucketOwner`, `legacyObjectOwner` | This bucket | Default binding: project editors, i.e. the group members, write bronze deliveries |
| `projectViewer:data-engineering-i2` | `roles/storage.legacyBucketReader`, `legacyObjectReader` | This bucket | Default binding: anyone with viewer on the project can list and read. **Too broad for bronze**, which holds passwords and card numbers (see below) |

## What it should be (target, lesson 8 Terraform / lesson 10)

| Principal | Role | Scope | Why |
|---|---|---|---|
| Group 7 members | `roles/storage.objectAdmin` | This bucket | They run and repair the landing jobs |
| Ingestion service account | `roles/storage.objectCreator` | `bronze/` | Writes new deliveries; cannot overwrite or delete: protects the "never modified" promise |
| Transformation service account (dbt) | `roles/storage.objectViewer` | This bucket | Reads bronze to build silver; cannot write |
| ML team / analysts | **none** | — | Consumers never read bronze; they read gold in BigQuery |

## Known gaps

- **The default `projectViewer` read binding is still in place.** It is the
  project's default, and the shared class project gives us no permission to
  create service accounts (`iam.serviceAccounts.create` denied), so the target
  bindings cannot be applied yet.
- **Secrets are in bronze** (`customer.pwd`, `payment_details.card_no`/`cvv`).
  Until lesson 3 stops ingesting them, the bucket's read access is the only
  control. Raise it with the teaching team before anyone else is given viewer.
