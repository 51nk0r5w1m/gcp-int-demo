# Phase 2: Secure CI/CD & GKE Deployment (Standalone Version)
# Works without organization-level access

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
    google-beta = {
      source  = "hashicorp/google-beta"
      version = "~> 5.0"
    }
  }

  backend "gcs" {
    bucket = "omny-interview-lab-cf-tfstate"
    prefix = "phase2-cicd"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

provider "google-beta" {
  project = var.project_id
  region  = var.region
}

# -----------------------------------------------------------------------------
# Enable Required APIs
# -----------------------------------------------------------------------------

resource "google_project_service" "apis" {
  for_each = toset([
    "container.googleapis.com",
    "binaryauthorization.googleapis.com",
    "containeranalysis.googleapis.com",
    "cloudkms.googleapis.com",
    "cloudbuild.googleapis.com",
    "artifactregistry.googleapis.com",
    "run.googleapis.com",
    "eventarc.googleapis.com",
  ])

  project = var.project_id
  service = each.value

  disable_on_destroy = false
}

# -----------------------------------------------------------------------------
# Artifact Registry
# -----------------------------------------------------------------------------

resource "google_artifact_registry_repository" "dotnet_images" {
  project       = var.project_id
  location      = var.region
  repository_id = "dotnet-clinical-services"
  description   = "Container images for .NET clinical data services"
  format        = "DOCKER"

  labels = {
    environment = var.environment
    compliance  = "hipaa"
  }

  depends_on = [google_project_service.apis]
}

# -----------------------------------------------------------------------------
# Binary Authorization Setup
# -----------------------------------------------------------------------------

resource "google_kms_key_ring" "binary_auth" {
  project  = var.project_id
  name     = var.kms_key_ring_name
  location = var.region

  depends_on = [google_project_service.apis]
}

resource "google_kms_crypto_key" "attestor_key" {
  name     = var.kms_key_name
  key_ring = google_kms_key_ring.binary_auth.id
  purpose  = "ASYMMETRIC_SIGN"

  version_template {
    algorithm        = "EC_SIGN_P384_SHA384"
    protection_level = "SOFTWARE"
  }
}

data "google_kms_crypto_key_version" "attestor_key_version" {
  crypto_key = google_kms_crypto_key.attestor_key.id
}

resource "google_container_analysis_note" "build_attestor" {
  project = var.project_id
  name    = var.attestor_name

  attestation_authority {
    hint {
      human_readable_name = "HIPAA Build Attestor"
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_binary_authorization_attestor" "build_attestor" {
  project = var.project_id
  name    = var.attestor_name

  attestation_authority_note {
    note_reference = google_container_analysis_note.build_attestor.name

    public_keys {
      id = data.google_kms_crypto_key_version.attestor_key_version.id

      pkix_public_key {
        public_key_pem      = data.google_kms_crypto_key_version.attestor_key_version.public_key[0].pem
        signature_algorithm = data.google_kms_crypto_key_version.attestor_key_version.public_key[0].algorithm
      }
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_binary_authorization_policy" "policy" {
  project = var.project_id

  default_admission_rule {
    evaluation_mode  = "REQUIRE_ATTESTATION"
    enforcement_mode = "ENFORCED_BLOCK_AND_AUDIT_LOG"

    require_attestations_by = [
      google_binary_authorization_attestor.build_attestor.name
    ]
  }

  global_policy_evaluation_mode = "ENABLE"

  admission_whitelist_patterns {
    name_pattern = "gcr.io/google-containers/*"
  }

  admission_whitelist_patterns {
    name_pattern = "gcr.io/gke-release/*"
  }

  admission_whitelist_patterns {
    name_pattern = "gcr.io/stackdriver-agents/*"
  }

  admission_whitelist_patterns {
    name_pattern = "${var.region}-docker.pkg.dev/${var.project_id}/*"
  }

  depends_on = [google_project_service.apis]
}

# -----------------------------------------------------------------------------
# GKE Autopilot Cluster
# -----------------------------------------------------------------------------

resource "google_container_cluster" "hipaa_cluster" {
  provider = google-beta

  name     = "hipaa-clinical-cluster"
  project  = var.project_id
  location = var.region

  enable_autopilot = true

  network    = var.vpc_id
  subnetwork = var.subnet_id

  ip_allocation_policy {
    cluster_secondary_range_name  = "gke-pods"
    services_secondary_range_name = "gke-services"
  }

  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false
    master_ipv4_cidr_block  = var.master_cidr
  }

  binary_authorization {
    evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"
  }

  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]

    managed_prometheus {
      enabled = true
    }
  }

  release_channel {
    channel = "REGULAR"
  }

  deletion_protection = false

  depends_on = [google_project_service.apis]
}

# -----------------------------------------------------------------------------
# Cloud Build Permissions
# -----------------------------------------------------------------------------

data "google_project" "project" {
  project_id = var.project_id
}

# NOTE: Binary Auth IAM binding managed via gcloud due to ADC quota project issue
# gcloud beta container binauthz attestors add-iam-policy-binding hipaa-build-attestor \
#   --project=omny-interview-lab-cf \
#   --member='serviceAccount:74151505222@cloudbuild.gserviceaccount.com' \
#   --role='roles/binaryauthorization.attestorsVerifier'

resource "google_kms_crypto_key_iam_member" "cloudbuild_signer" {
  crypto_key_id = google_kms_crypto_key.attestor_key.id
  role          = "roles/cloudkms.signerVerifier"
  member        = "serviceAccount:${data.google_project.project.number}@cloudbuild.gserviceaccount.com"
}

resource "google_artifact_registry_repository_iam_member" "cloudbuild_writer" {
  project    = var.project_id
  location   = var.region
  repository = google_artifact_registry_repository.dotnet_images.name
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${data.google_project.project.number}@cloudbuild.gserviceaccount.com"
}

resource "google_container_analysis_note_iam_member" "cloudbuild_note_attacher" {
  project = var.project_id
  note    = google_container_analysis_note.build_attestor.name
  role    = "roles/containeranalysis.notes.attacher"
  member  = "serviceAccount:${data.google_project.project.number}@cloudbuild.gserviceaccount.com"
}

# -----------------------------------------------------------------------------
# GCS Buckets for Clinical Data Pipeline
# -----------------------------------------------------------------------------

resource "google_storage_bucket" "unscanned" {
  project  = var.project_id
  name     = "${var.project_id}-clinical-unscanned"
  location = var.region

  uniform_bucket_level_access = true
  force_destroy               = true

  labels = {
    environment = var.environment
    compliance  = "hipaa"
    scan_status = "unscanned"
  }
}

resource "google_storage_bucket" "clean" {
  project  = var.project_id
  name     = "${var.project_id}-clinical-clean"
  location = var.region

  uniform_bucket_level_access = true
  force_destroy               = true

  labels = {
    environment = var.environment
    compliance  = "hipaa"
    scan_status = "clean"
  }
}

resource "google_storage_bucket" "quarantine" {
  project  = var.project_id
  name     = "${var.project_id}-clinical-quarantine"
  location = var.region

  uniform_bucket_level_access = true
  force_destroy               = true

  labels = {
    environment = var.environment
    compliance  = "hipaa"
    scan_status = "quarantine"
  }
}
