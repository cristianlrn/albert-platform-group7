# ADR-0010: Classify the columns, grant on the class

- **Status:** proposed
- **Date:** 2026-11-08
- **Author:** Colin Pietri
- **Lesson:** L10

## Context

Our warehouse holds personal data (street, town, postcode, phone, and identifiers that link
to a person) next to business data, in tables that **every student of the class can read**
(`docs/governance.md` §5). The question is not only "who may read what" but "how do we
express it so that it survives the next table".

Facts, checked on 2026-11-08:

| What | Value | Source |
|---|---|---|
| Columns in our two datasets | 118 in 24 tables | `INFORMATION_SCHEMA.COLUMNS` |
| Columns holding contact data | 5, all in `shipping_details` | `docs/governance.md` §2 |
| Columns that identify a person once joined | 10 (`buyer_id`, `c_id`, `payment_id`) | same |
| Free-text columns we cannot vouch for | 6 | same |
| Readers of the five contact columns in our code | **none**: every model selects `address_id` and `country` only | `grep` of `dbt/`, `warehouse/`, `orchestration/` |
| Roles we can create | none: no service accounts, no project-level bindings | `infra/iam.md` |

## Options considered

| Option | Buys you | Costs you |
|---|---|---|
| **Classify columns, grant on the class (ours)** | One rule survives new tables: a new column inherits a class, not a new decision. Auditable: the class is visible in the schema | Two things to keep true (the tag and the grant), and a tag that silently protects nothing if the taxonomy is misconfigured: we have to be seen refused to believe it |
| A view per consumer | Exactly the right shape for each reader, no tagging | A view to maintain per consumer, for ever, and each view is a place the sensitive column can be re-exposed |
| A dataset per sensitivity level | Simple, coarse, hard to get wrong | The same data copied twice and two things to keep in step; we would copy personal data to build it, which is what we are trying to avoid |
| Trust people not to query it | Nothing to build | Not a control. The audit log would eventually prove it, and today it cannot even tell us who reads `shipping_details` (one entry in 30 days) |

## Criteria

Fewest places to keep true; the control must be **verifiable by being refused**; no extra copy
of personal data; usable with the rights a student has (no service accounts, no project
bindings).

## Decision

**Classify every column, tag the contact columns with a policy tag, and grant on the class.**
Six classes (`public`, `internal`, `pii.pseudonymous`, `pii.contact`, `unclassified`,
`secret`); the five contact columns of `shipping_details` carry the `pii.contact` policy tag
in a taxonomy declared in Terraform; Fine-Grained Reader on that tag is the grant, and it is
given to named group members only.

Where a class cannot be enforced, the matrix says so
(`docs/governance.md` §5): the scheduler and the "ML service account" are roles we cannot
create, so the matrix is what we **would** grant.

## Consequences

- **Easier:** a new table with a `phone` column gets the answer "tag it `pii.contact`", not a
  new access debate. `fct_daily_demand` (no buyer column) is the table that can be granted
  widely.
- **Harder:** the tag protects columns, **not the table**: while `projectReaders` and
  `projectWriters` stay on the dataset's access list, the class can still read every
  *untagged* column, including `buyer_id`. This ADR narrows one thing; the larger gap
  (the class-wide access list) is named, not closed.
- **What the test of 2026-11-09 changed (`docs/governance.md` §6):** the policy tag is created and attaches, but it **did not refuse a read** by
  a group member, because the project-level role every student holds already carries
  `datacatalog.categories.fineGrainedGet`. So in this project the decision is *designed and exercised*, not
  *enforced*: it protects against an identity outside that role, and we have none to prove it with. We kept it as the
  decision (the alternatives are worse here) and did not tag the real columns, so as not to show a control that
  refuses nobody.
- **To watch:** tagging takes effect immediately for everyone, including us. A `SELECT *` on
  `shipping_details` now fails for anyone without the grant. Nothing in our code does that
  today (checked), but a tired person at 23:00 will, and the error will look like an outage.
- **Free text:** `unclassified` is a class of honesty, not of protection. It tells a reader
  which columns are uncertain; it does not make them safe.

**What would change our mind:** a second person with a real need to read contact data
regularly (the grant stops being "named members" and becomes a group to manage), or a
service account we are allowed to create: then the matrix becomes enforceable role by role
instead of person by person, and a view per consumer becomes cheaper than a tag.
