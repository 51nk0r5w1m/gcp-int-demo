# Phase 4: Forensics & Incident Response (SecOps)
# Security Command Center, Automated Evidence Capture, and Forensics Isolation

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
    bucket = "hipaa-demo-tfstate"
    prefix = "phase4-forensics"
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
    "securitycenter.googleapis.com",
    "cloudfunctions.googleapis.com",
    "cloudbuild.googleapis.com",
    "eventarc.googleapis.com",
    "run.googleapis.com",
  ])

  project = var.project_id
  service = each.value

  disable_on_destroy = false
}

# Enable APIs in forensics project
resource "google_project_service" "forensics_apis" {
  for_each = toset([
    "compute.googleapis.com",
    "storage.googleapis.com",
  ])

  project = var.forensics_project_id
  service = each.value

  disable_on_destroy = false
}

# -----------------------------------------------------------------------------
# Step 1: Security Command Center Configuration
# -----------------------------------------------------------------------------

# SCC Notification Config - sends findings to Pub/Sub
resource "google_scc_notification_config" "critical_findings" {
  provider     = google-beta
  config_id    = "critical-security-findings"
  organization = var.org_id
  description  = "Notifications for critical security findings requiring forensic response"

  pubsub_topic = google_pubsub_topic.scc_findings.id

  streaming_config {
    filter = <<-EOT
      category="CONTAINER_ESCAPE" OR
      category="ADDED_BINARY_EXECUTED" OR
      category="MODIFIED_BINARY_EXECUTED" OR
      category="REVERSE_SHELL" OR
      category="UNEXPECTED_CHILD_SHELL" OR
      category="DATA_EXFILTRATION" OR
      category="MALICIOUS_SCRIPT_EXECUTED" OR
      severity="CRITICAL" OR
      severity="HIGH"
    EOT
  }
}

# Pub/Sub topic for SCC findings
resource "google_pubsub_topic" "scc_findings" {
  project = var.project_id
  name    = "scc-critical-findings"

  labels = {
    purpose    = "security-findings"
    compliance = "hipaa"
  }
}

# Pub/Sub subscription for the forensics function
resource "google_pubsub_subscription" "forensics_trigger" {
  project = var.project_id
  name    = "forensics-function-trigger"
  topic   = google_pubsub_topic.scc_findings.name

  ack_deadline_seconds = 600

  push_config {
    push_endpoint = google_cloudfunctions2_function.forensics_capture.service_config[0].uri

    oidc_token {
      service_account_email = google_service_account.forensics_invoker.email
    }
  }

  retry_policy {
    minimum_backoff = "10s"
    maximum_backoff = "600s"
  }
}

# -----------------------------------------------------------------------------
# Step 2: Forensics Sandbox Project
# -----------------------------------------------------------------------------

# Forensics project should already exist - we just configure it
# In production, this would be created via a separate bootstrap process

# Storage bucket for forensic snapshots
resource "google_storage_bucket" "forensic_evidence" {
  project  = var.forensics_project_id
  name     = "${var.forensics_project_id}-evidence"
  location = var.region

  uniform_bucket_level_access = true

  versioning {
    enabled = true
  }

  # Prevent accidental deletion
  lifecycle {
    prevent_destroy = false  # Set to true in production
  }

  # Retention policy for legal hold
  retention_policy {
    is_locked        = false  # Set to true in production
    retention_period = 31536000  # 1 year in seconds
  }

  labels = {
    purpose    = "forensic-evidence"
    compliance = "hipaa"
    legal_hold = "true"
  }

  depends_on = [google_project_service.forensics_apis]
}

# Restrict access to forensics bucket
resource "google_storage_bucket_iam_binding" "forensics_restricted" {
  bucket = google_storage_bucket.forensic_evidence.name
  role   = "roles/storage.objectViewer"

  members = var.forensics_team_members
}

# -----------------------------------------------------------------------------
# Step 3: Forensics Cloud Function
# -----------------------------------------------------------------------------

# Service account for the forensics function
resource "google_service_account" "forensics_function" {
  project      = var.project_id
  account_id   = "forensics-function-sa"
  display_name = "Forensics Capture Function"
  description  = "Service account for automated forensic evidence capture"
}

# Grant permissions to create disk snapshots
resource "google_project_iam_member" "forensics_compute_admin" {
  project = var.project_id
  role    = "roles/compute.admin"
  member  = "serviceAccount:${google_service_account.forensics_function.email}"
}

# Grant permissions to write to forensics bucket
resource "google_storage_bucket_iam_member" "forensics_writer" {
  bucket = google_storage_bucket.forensic_evidence.name
  role   = "roles/storage.objectCreator"
  member = "serviceAccount:${google_service_account.forensics_function.email}"
}

# Grant permissions to read SCC findings
resource "google_organization_iam_member" "forensics_scc_viewer" {
  org_id = var.org_id
  role   = "roles/securitycenter.findingsViewer"
  member = "serviceAccount:${google_service_account.forensics_function.email}"
}

# Service account for invoking the function
resource "google_service_account" "forensics_invoker" {
  project      = var.project_id
  account_id   = "forensics-invoker-sa"
  display_name = "Forensics Function Invoker"
}

# Source bucket for function code
resource "google_storage_bucket" "function_source" {
  project  = var.project_id
  name     = "${var.project_id}-forensics-function-source"
  location = var.region

  uniform_bucket_level_access = true
}

# Upload function source code
resource "google_storage_bucket_object" "function_source" {
  name   = "forensics-function-${filemd5("${path.module}/../../forensics-function/main.py")}.zip"
  bucket = google_storage_bucket.function_source.name
  source = "${path.module}/function-source.zip"

  depends_on = [google_storage_bucket.function_source]
}

# Cloud Function for forensic capture
resource "google_cloudfunctions2_function" "forensics_capture" {
  project  = var.project_id
  name     = "forensics-evidence-capture"
  location = var.region

  build_config {
    runtime     = "python311"
    entry_point = "handle_scc_finding"

    source {
      storage_source {
        bucket = google_storage_bucket.function_source.name
        object = google_storage_bucket_object.function_source.name
      }
    }
  }

  service_config {
    max_instance_count    = 10
    min_instance_count    = 0
    available_memory      = "512M"
    timeout_seconds       = 540
    service_account_email = google_service_account.forensics_function.email

    environment_variables = {
      PROJECT_ID            = var.project_id
      FORENSICS_PROJECT_ID  = var.forensics_project_id
      FORENSICS_BUCKET      = google_storage_bucket.forensic_evidence.name
      SLACK_WEBHOOK_URL     = var.security_slack_webhook
    }

    ingress_settings = "ALLOW_INTERNAL_ONLY"
  }

  depends_on = [google_project_service.apis]
}

# Grant invoker permission
resource "google_cloudfunctions2_function_iam_member" "invoker" {
  project        = var.project_id
  location       = var.region
  cloud_function = google_cloudfunctions2_function.forensics_capture.name
  role           = "roles/cloudfunctions.invoker"
  member         = "serviceAccount:${google_service_account.forensics_invoker.email}"
}

# -----------------------------------------------------------------------------
# Step 4: Audit Logging Configuration
# -----------------------------------------------------------------------------

# Ensure all data access is logged
resource "google_project_iam_audit_config" "all_services" {
  project = var.project_id
  service = "allServices"

  audit_log_config {
    log_type = "ADMIN_READ"
  }

  audit_log_config {
    log_type = "DATA_READ"
  }

  audit_log_config {
    log_type = "DATA_WRITE"
  }
}

# Same for forensics project
resource "google_project_iam_audit_config" "forensics_all_services" {
  project = var.forensics_project_id
  service = "allServices"

  audit_log_config {
    log_type = "ADMIN_READ"
  }

  audit_log_config {
    log_type = "DATA_READ"
  }

  audit_log_config {
    log_type = "DATA_WRITE"
  }
}

# Log sink to export security logs to forensics project
resource "google_logging_project_sink" "security_logs" {
  project     = var.project_id
  name        = "security-logs-to-forensics"
  destination = "storage.googleapis.com/${google_storage_bucket.forensic_evidence.name}"

  filter = <<-EOT
    protoPayload.serviceName="securitycenter.googleapis.com" OR
    protoPayload.methodName=~"SetIamPolicy" OR
    protoPayload.methodName=~"CreateServiceAccount" OR
    protoPayload.methodName=~"DeleteServiceAccount" OR
    resource.type="gce_instance" AND protoPayload.methodName=~"delete|stop|reset"
  EOT

  unique_writer_identity = true
}

# Grant the log sink permission to write to the bucket
resource "google_storage_bucket_iam_member" "log_sink_writer" {
  bucket = google_storage_bucket.forensic_evidence.name
  role   = "roles/storage.objectCreator"
  member = google_logging_project_sink.security_logs.writer_identity
}
