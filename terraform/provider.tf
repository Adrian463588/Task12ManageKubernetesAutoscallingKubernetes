# GCP Provider Configuration
# Configures both google and google-beta providers for GKE

terraform {
  required_version = ">= 1.0.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 5.0.0"
    }
    google-beta = {
      source  = "hashicorp/google-beta"
      version = ">= 5.0.0"
    }
  }
}

# Google Provider Configuration
provider "google" {
  project = var.project_id
  region  = var.region
}

# Google Beta Provider for GKE-specific features
provider "google-beta" {
  project = var.project_id
  region  = var.region
}