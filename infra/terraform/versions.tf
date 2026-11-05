terraform {
  # Pinned at both ends: the CLI (a 1.14 release) and the provider (7.x; the exact
  # build is fixed by .terraform.lock.hcl, which is committed).
  required_version = "~> 1.14.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
  }

  # State lives in a versioned bucket, made by hand once (it cannot manage itself):
  # docs/adr/0008-remote-state.md, docs/infra.md.
  backend "gcs" {
    bucket = "data-engineering-i2-group7-tfstate"
    prefix = "platform"
  }
}
