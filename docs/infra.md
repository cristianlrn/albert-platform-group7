# Infrastructure as code

The platform of `data-engineering-i2` that group 7 owns, declared in
`infra/terraform/`. Measured on 2026-11-05 (Terraform 1.14.1, google provider 7.x,
the pinned build is in `.terraform.lock.hcl`).

## How to run it

`plan` and `apply` run on our own machines, where our own login already works; CI
only checks the files (`.github/workflows/terraform.yml`: `fmt -check`,
`init -backend=false`, `validate`, no credentials needed).

```bash
gcloud auth application-default login      # once
cd infra/terraform
docker run --rm -v "$PWD":/w -w /w -v ~/.config/gcloud:/gc:ro \
  -e GOOGLE_APPLICATION_CREDENTIALS=/gc/application_default_credentials.json \
  hashicorp/terraform:1.14.1 plan          # or init / apply, with a saved plan
```

State: `gs://data-engineering-i2-group7-tfstate`, prefix `platform`, versioned
([ADR-0008](adr/0008-remote-state.md)). No state file is in git: `git log -- infra/terraform/terraform.tfstate`
finds nothing, and `.gitignore` excludes `*.tfstate*`, `.terraform/` and `*.tfplan`.

## Adopted, not recreated

`terraform plan` with the `import` blocks, before anything was applied:

```
Plan: 2 to import, 1 to add, 0 to change, 0 to destroy.
```

The two adopted resources came in **with no change** (the only difference at the first
attempt was the dataset description, now copied into the configuration). After `apply`:

```
Apply complete! Resources: 2 imported, 1 added, 0 changed, 0 destroyed.
$ terraform plan
No changes. Your infrastructure matches the configuration.
```

## Why each resource exists

| Resource | Why it exists | Made by hand? |
|---|---|---|
| `google_storage_bucket.bronze` (`data-engineering-i2-group7`) | The bronze landing zone of L02 (ADR-0002), with the Coldline (90 d) and Archive (365 d) lifecycle rules of `docs/costs.md` | No: adopted with an `import` block |
| `google_bigquery_dataset.warehouse` (`warehouse_group7`) | The group warehouse of L04: native copies of bronze, `fct_order_lines`, `mv_daily_demand` | No: adopted |
| `google_bigquery_dataset.dbt_airflow` | Where the **scheduled** dbt build writes (step 7), apart from the personal datasets, so the scheduler never overwrites someone's work | No: created by Terraform |
| State bucket `data-engineering-i2-group7-tfstate` | Holds Terraform's state; it cannot manage itself | **Yes, once**: `gcloud storage buckets create … --uniform-bucket-level-access --public-access-prevention`, then `buckets update --versioning` |

## Protected against deletion

`prevent_destroy = true` on the two adopted resources (`bronze` bucket and
`warehouse_group7`), which we did not create and which hold data others depend on. Checked:
`terraform plan` still says `No changes`, and `terraform plan -destroy` now stops with
`Error: Instance cannot be destroyed … has lifecycle.prevent_destroy set`. It also blocks a
change that would force a *replacement*, which is the same deletion by another route. To remove
one of them on purpose, the flag is removed in a reviewed pull request first.

## What is not declared, and why

- **The service account of L02** (`infra/iam.md`): it was never created, because
  `iam.serviceAccounts.create` is denied to students in the shared project. There is
  nothing to import. Its bindings stay in `infra/iam.md` as a target, not as code.
- **Project-level IAM and the enabled APIs.** The project does not give us the role
  that allows project-level bindings (lesson 10 is about why), and the APIs were
  switched on by the teaching team. We could declare resource-level bindings
  (`google_storage_bucket_iam_member`, `google_bigquery_dataset_iam_member`) and have
  not yet: the bucket and the dataset keep the shared project's default bindings.
- **Personal scratch datasets** (`l04_cp`, `dbt_cp`, `dbt_cl`…): each member's own
  work, not part of the platform. Declaring them would make one person's experiment a
  group resource.

- **Changing `warehouse_group7` itself.** We hold Data Editor on it, which is enough
  to import and read it, and to write its tables, but not `bigquery.datasets.update`.
  The labels of L09 applied on the bucket and on `dbt_airflow` and were refused here
  with a 403; the dataset's owner applies that one change. A resource the group
  shares with its owner is a resource only the owner can change through Terraform.

## A drift, caused and caught

**Caused:** outside Terraform, a table expiration of one day was set on `dbt_airflow`
(`bq update --default_table_expiration 86400`), the kind of "temporary" console edit
that nobody writes down. `terraform plan`:

```
  # google_bigquery_dataset.dbt_airflow will be updated in-place
  ~ resource "google_bigquery_dataset" "dbt_airflow" {
      - default_table_expiration_ms     = 86400000 -> null
        id                              = "projects/data-engineering-i2/datasets/dbt_airflow"
        # (20 unchanged attributes hidden)
    }
Plan: 0 to add, 1 to change, 0 to destroy.
```

**Decided: overwrite**, with a saved plan (`plan -out`, then `apply` of that exact
file). One day of expiration would delete every table the scheduler builds, the next
morning, without an error: that is not a setting worth keeping. After the apply,
`bq show` returns no expiration and `plan` says `No changes`.

**If it had been an emergency fix during an incident** (someone raising a limit at
3 am to unblock the pipeline), the answer reverses: **adopt it in the code first**,
in the same hour, so that no `apply` undoes the fix in the middle of the incident,
and review it when the incident is over. Overwriting a live fix is the way to cause
the second outage. In both cases the rule is the same: the console edit must end up
either in the file or reverted, never left as the difference nobody reads.

State history after the three applies of this step:
`gcloud storage ls -a gs://data-engineering-i2-group7-tfstate/platform/` lists three
generations of `default.tfstate`: versioning works.

## Next

Labels on every resource (L09, step 9) go through this configuration: a `labels`
block per resource, and a `plan` that shows only changes in place.
