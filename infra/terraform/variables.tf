variable "project_id" {
  description = "The shared class project that holds the platform."
  type        = string
  default     = "data-engineering-i2"
}

variable "region" {
  description = "Everything lives in one region (ADR-0002: data and compute together)."
  type        = string
  default     = "europe-west1"
}
