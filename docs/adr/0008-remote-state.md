# ADR-0008: Terraform state in a versioned GCS bucket

- **Status:** proposed
- **Date:** 2026-11-05
- **Author:** Colin Pietri
- **Lesson:** L08

## Context

The platform is declared in `infra/terraform/` (bucket, warehouse dataset, the
scheduler's dataset). Terraform keeps a **state file** that maps each block of the
configuration to the real resource, so the file decides what `plan` believes
exists. Two people applying with two different state files would each be right about
a different platform.

Facts, checked on 2026-11-05:

| What | Value | Source |
|---|---|---|
| People who will run `apply` | 2 (Colin, Cristian), each on their own laptop | README team table |
| What the state holds | names, locations, lifecycle rules, dataset ids. **No secret**: nothing declared takes a password or a key | `infra/terraform/main.tf` |
| Who can write to a new bucket in this project | every `projectEditor`, read by every `projectViewer`: the **whole class** (shared project, `infra/iam.md`) | `gcloud storage buckets get-iam-policy` on the state bucket |
| What the platform costs to keep | a few KB of state | negligible |

## Options considered

| Option | Buys you | Costs you |
|---|---|---|
| Local state | Nothing to set up | One laptop holds the only copy; the other person cannot apply; a lost laptop is a lost map |
| **A GCS bucket (ours)** | Shared, versioned, and locked while someone applies | A bucket Terraform cannot manage itself, made by hand once |
| Terraform Cloud | Locking, history, policy, managed | An account each, and our state on somebody else's platform |

## Criteria

Two people need the same copy (rules out local). The state holds nothing secret, so
keeping it inside the project we already trust is enough. A third-party account per
person is cost and onboarding for a team of two.

## Decision

State in **`gs://data-engineering-i2-group7-tfstate`**: region `europe-west1`,
**object versioning on**, uniform bucket-level access, public access prevention
enforced, prefix `platform`. The backend is declared in `versions.tf`. The bucket
was created by hand with `gcloud storage buckets create`, and that is recorded in
`docs/infra.md`: it is the one resource Terraform cannot create for itself.

## Consequences

**Who can read that bucket:** every member of the class. The bucket inherits the
shared project's default bindings (`projectViewer` reads, `projectEditor` writes).
That is acceptable for **this** state, which has no secret. It would not be for state
holding a password or a key, and the first resource that does moves the state to a
bucket with its own IAM. We cannot narrow it at project level: `iam.serviceAccounts.create`
and project-level bindings are denied to us (`infra/iam.md`).

**What happens if somebody deletes the state file:**

- With **versioning on**, the deleted object becomes a noncurrent version and can be
  restored: `gcloud storage objects list --all-versions gs://.../platform/` then copy
  the last generation back. The bucket also keeps deleted objects 7 days by default
  (soft delete).
- With **no state at all**, Terraform believes nothing exists: `plan` wants to
  *create* the bucket and datasets, and `apply` should fail with "already exists" (the usual 409) rather than
  overwrite anything: expected, not tested. The `import` blocks in `main.tf` rebuild the map from the real
  resources, which is why they stay in the configuration.
- What is **not** recoverable from the real world: any value Terraform alone knew.
  We have none today.

**Easier:** one shared view of the platform, a history of every state, a lock while
one person applies. **Harder:** the state bucket is outside Terraform's reach, and
a classmate with editor rights could overwrite it.

**What would change our mind:** state that contains a secret, or a third person
applying from a CI job. Then the state moves to a bucket restricted to named
identities (a resource-level IAM binding, which we can declare), and `plan` runs in
CI with workload identity instead of anyone's login.
