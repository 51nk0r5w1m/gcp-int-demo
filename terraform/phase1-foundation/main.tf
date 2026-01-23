# Phase 1: HIPAA-Ready Foundation (Standalone Project Version)
# This version works without organization-level access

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
    prefix = "phase1-foundation"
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
    "compute.googleapis.com",
    "container.googleapis.com",
    "secretmanager.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "iam.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
  ])

  project = var.project_id
  service = each.value

  disable_on_destroy = false
}

# -----------------------------------------------------------------------------
# VPC Network (Project-level, not Shared VPC)
# -----------------------------------------------------------------------------

resource "google_compute_network" "hipaa_vpc" {
  name                            = "hipaa-compliant-vpc"
  project                         = var.project_id
  auto_create_subnetworks         = false
  routing_mode                    = "REGIONAL"
  delete_default_routes_on_create = false

  depends_on = [google_project_service.apis]
}

# Private subnet for GKE
resource "google_compute_subnetwork" "gke_subnet" {
  name                     = "gke-private-subnet"
  project                  = var.project_id
  ip_cidr_range            = var.gke_subnet_cidr
  region                   = var.region
  network                  = google_compute_network.hipaa_vpc.id
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "gke-pods"
    ip_cidr_range = var.gke_pods_cidr
  }

  secondary_ip_range {
    range_name    = "gke-services"
    ip_cidr_range = var.gke_services_cidr
  }

  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# Cloud NAT for egress
resource "google_compute_router" "nat_router" {
  name    = "hipaa-nat-router"
  project = var.project_id
  region  = var.region
  network = google_compute_network.hipaa_vpc.id
}

resource "google_compute_router_nat" "nat" {
  name                               = "hipaa-nat"
  project                            = var.project_id
  router                             = google_compute_router.nat_router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# Firewall rules
resource "google_compute_firewall" "allow_internal" {
  name     = "allow-internal"
  project  = var.project_id
  network  = google_compute_network.hipaa_vpc.id
  priority = 1000

  allow {
    protocol = "tcp"
  }

  allow {
    protocol = "udp"
  }

  allow {
    protocol = "icmp"
  }

  direction     = "INGRESS"
  source_ranges = [var.gke_subnet_cidr, var.gke_pods_cidr, var.gke_services_cidr]
}

resource "google_compute_firewall" "allow_health_checks" {
  name     = "allow-health-checks"
  project  = var.project_id
  network  = google_compute_network.hipaa_vpc.id
  priority = 1000

  allow {
    protocol = "tcp"
  }

  direction = "INGRESS"
  source_ranges = ["35.191.0.0/16", "130.211.0.0/22"]
}

# -----------------------------------------------------------------------------
# Secret Management
# -----------------------------------------------------------------------------

resource "google_secret_manager_secret" "dotnet_connection_string" {
  project   = var.project_id
  secret_id = "dotnet-db-connection-string"

  replication {
    auto {}
  }

  labels = {
    environment = var.environment
    compliance  = "hipaa"
    managed_by  = "terraform"
  }

  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret" "api_keys" {
  project   = var.project_id
  secret_id = "clinical-api-keys"

  replication {
    auto {}
  }

  labels = {
    environment = var.environment
    compliance  = "hipaa"
    managed_by  = "terraform"
  }

  depends_on = [google_project_service.apis]
}

# GKE Service Account
resource "google_service_account" "gke_workload" {
  project      = var.project_id
  account_id   = "gke-workload-sa"
  display_name = "GKE Workload Service Account"
  description  = "Service account for GKE workloads to access secrets"

  depends_on = [google_project_service.apis]
}

# Grant Secret Accessor role to GKE Service Account
resource "google_secret_manager_secret_iam_member" "gke_secret_access" {
  project   = var.project_id
  secret_id = google_secret_manager_secret.dotnet_connection_string.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.gke_workload.email}"
}

resource "google_secret_manager_secret_iam_member" "gke_api_keys_access" {
  project   = var.project_id
  secret_id = google_secret_manager_secret.api_keys.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.gke_workload.email}"
}
