# Data classification (docs/governance.md, ADR-0010): a taxonomy with one policy tag per
# class that is enforced on BigQuery columns. Display names cannot contain a dot, so the
# class `pii.contact` of the policy is the tag `pii_contact` here.
#
# Tagging a column takes effect immediately for everyone: attach the tag only after
# checking what reads the column (docs/governance.md section 4).
#
# To REMOVE the protection (reversible): see docs/governance.md section 6.

variable "grant_pii_contact_reader" {
  description = "Give Fine-Grained Reader on pii_contact to the two group members. false = nobody can read tagged columns (used to prove the refusal)."
  type        = bool
  default     = false
}

resource "google_data_catalog_taxonomy" "classification" {
  region                 = var.region
  display_name           = "group7-data-classification"
  description            = "Group 7 data classes (docs/governance.md). Fine-grained access control."
  activated_policy_types = ["FINE_GRAINED_ACCESS_CONTROL"]
}

resource "google_data_catalog_policy_tag" "pii_contact" {
  taxonomy     = google_data_catalog_taxonomy.classification.id
  display_name = "pii_contact"
  description  = "Directly identifies or contacts a person: street, town, region, postcode, phone."
}

# Who may read a column carrying pii_contact: named group members, nobody else.
# Not the whole class, not a service account (none can be created).
resource "google_data_catalog_policy_tag_iam_member" "pii_contact_reader" {
  for_each   = var.grant_pii_contact_reader ? toset(["user:cpietri@albertschool.com", "user:clarrain@albertschool.com"]) : toset([])
  policy_tag = google_data_catalog_policy_tag.pii_contact.name
  role       = "roles/datacatalog.categoryFineGrainedReader"
  member     = each.value
}

output "pii_contact_policy_tag" {
  description = "Resource name to put in a column's policyTags."
  value       = google_data_catalog_policy_tag.pii_contact.name
}
