provider "google" {
  project = var.project_id
  region  = var.region
}

# Label convention (docs/costs.md §Labels): four keys, every resource. Labels apply
# from the moment they are set; spend before that is not attributable.
locals {
  base_labels = {
    team        = "g7"
    environment = "prod"
  }
}

# ---- Bronze: the landing zone of lesson 2 (ADR-0002), adopted, not recreated ----

import {
  to = google_storage_bucket.bronze
  id = "data-engineering-i2-group7"
}

resource "google_storage_bucket" "bronze" {
  name                        = "data-engineering-i2-group7"
  location                    = "EUROPE-WEST1"
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "inherited"

  labels = merge(local.base_labels, {
    pipeline = "bronze"
    lesson   = "l02"
  })

  # Adopted, not created by us: a `terraform destroy` (or a change that forces a
  # replacement) must fail instead of deleting the bronze layer.
  lifecycle {
    prevent_destroy = true
  }

  # Bronze files are read often for 90 days (silver rescans recent partitions), then
  # rarely: Coldline at 90 days, Archive at 365. No Nearline step (docs/costs.md).
  lifecycle_rule {
    condition {
      age            = 90
      matches_prefix = ["bronze/"]
    }
    action {
      type          = "SetStorageClass"
      storage_class = "COLDLINE"
    }
  }
  lifecycle_rule {
    condition {
      age            = 365
      matches_prefix = ["bronze/"]
    }
    action {
      type          = "SetStorageClass"
      storage_class = "ARCHIVE"
    }
  }
}

# ---- Warehouse: the dataset of lesson 4, adopted ----

import {
  to = google_bigquery_dataset.warehouse
  id = "projects/data-engineering-i2/datasets/warehouse_group7"
}

resource "google_bigquery_dataset" "warehouse" {
  dataset_id  = "warehouse_group7"
  location    = var.region
  description = "Group 7 warehouse (L04): native copies of bronze tables, daily-demand materialised view"

  labels = merge(local.base_labels, {
    pipeline = "warehouse"
    lesson   = "l04"
  })

  # Shared with the dataset's owner and holds tables others depend on: same protection.
  lifecycle {
    prevent_destroy = true
  }
}

# ---- Created by Terraform: where the scheduler's dbt runs write (step 7) ----

resource "google_bigquery_dataset" "dbt_airflow" {
  dataset_id  = "dbt_airflow"
  location    = var.region
  description = "Written by the scheduled dbt build (Airflow DAG marketplace_daily), never by a person"

  labels = merge(local.base_labels, {
    pipeline = "scheduler"
    lesson   = "l07"
  })
}
