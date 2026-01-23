# Phase 3: Platform Reliability (SRE)
# Google Managed Prometheus, Alerting, and Monitoring Infrastructure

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
    prefix = "phase3-sre"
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
    "monitoring.googleapis.com",
    "logging.googleapis.com",
    "cloudtrace.googleapis.com",
  ])

  project = var.project_id
  service = each.value

  disable_on_destroy = false
}

# -----------------------------------------------------------------------------
# Step 1: Monitoring Dashboard for Clinical Data Platform
# -----------------------------------------------------------------------------

resource "google_monitoring_dashboard" "clinical_platform" {
  project        = var.project_id
  dashboard_json = jsonencode({
    displayName = "Clinical Data Platform - HIPAA Compliance"
    
    mosaicLayout = {
      columns = 12
      tiles = [
        {
          width  = 6
          height = 4
          widget = {
            title = "Clinical Notes Processed (per second)"
            xyChart = {
              dataSets = [{
                timeSeriesQuery = {
                  prometheusQuery = "rate(clinical_notes_processed_total[5m])"
                }
                plotType = "LINE"
              }]
              timeshiftDuration = "0s"
              yAxis = {
                scale = "LINEAR"
              }
            }
          }
        },
        {
          xPos   = 6
          width  = 6
          height = 4
          widget = {
            title = "Validation Failures"
            xyChart = {
              dataSets = [{
                timeSeriesQuery = {
                  prometheusQuery = "rate(clinical_notes_validation_failed_total[5m])"
                }
                plotType = "LINE"
              }]
            }
          }
        },
        {
          yPos   = 4
          width  = 6
          height = 4
          widget = {
            title = "Processing Latency (p99)"
            xyChart = {
              dataSets = [{
                timeSeriesQuery = {
                  prometheusQuery = "histogram_quantile(0.99, rate(clinical_notes_processing_duration_seconds_bucket[5m]))"
                }
                plotType = "LINE"
              }]
            }
          }
        },
        {
          xPos   = 6
          yPos   = 4
          width  = 6
          height = 4
          widget = {
            title = "Pending Notes Queue"
            xyChart = {
              dataSets = [{
                timeSeriesQuery = {
                  prometheusQuery = "clinical_notes_pending"
                }
                plotType = "LINE"
              }]
            }
          }
        },
        {
          yPos   = 8
          width  = 4
          height = 4
          widget = {
            title = "Malware Scanner - Files Processed"
            scorecard = {
              timeSeriesQuery = {
                prometheusQuery = "sum(increase(malware_scanner_files_processed_total[24h]))"
              }
            }
          }
        },
        {
          xPos   = 4
          yPos   = 8
          width  = 4
          height = 4
          widget = {
            title = "Files Quarantined (24h)"
            scorecard = {
              timeSeriesQuery = {
                prometheusQuery = "sum(increase(malware_scanner_files_quarantined_total[24h]))"
              }
              thresholds = [{
                value     = 1
                color     = "YELLOW"
                direction = "ABOVE"
              }, {
                value     = 10
                color     = "RED"
                direction = "ABOVE"
              }]
            }
          }
        },
        {
          xPos   = 8
          yPos   = 8
          width  = 4
          height = 4
          widget = {
            title = "GKE Pod Health"
            scorecard = {
              timeSeriesQuery = {
                timeSeriesFilter = {
                  filter = "resource.type=\"k8s_container\" AND metric.type=\"kubernetes.io/container/restart_count\""
                  aggregation = {
                    alignmentPeriod  = "60s"
                    perSeriesAligner = "ALIGN_RATE"
                  }
                }
              }
            }
          }
        }
      ]
    }
  })

  depends_on = [google_project_service.apis]
}

# -----------------------------------------------------------------------------
# Step 2: Alert Policies
# -----------------------------------------------------------------------------

# Notification Channel - Email
resource "google_monitoring_notification_channel" "email" {
  project      = var.project_id
  display_name = "Clinical Platform Oncall Email"
  type         = "email"

  labels = {
    email_address = var.alert_email_address
  }
}

# Notification Channel - Slack (if configured)
resource "google_monitoring_notification_channel" "slack" {
  count = var.slack_webhook_url != "" ? 1 : 0

  project      = var.project_id
  display_name = "Clinical Platform Slack"
  type         = "slack"

  labels = {
    channel_name = "#clinical-platform-alerts"
  }

  sensitive_labels {
    auth_token = var.slack_webhook_url
  }
}

# Notification Channel - PagerDuty (if configured)
resource "google_monitoring_notification_channel" "pagerduty" {
  count = var.pagerduty_key != "" ? 1 : 0

  project      = var.project_id
  display_name = "Clinical Platform PagerDuty"
  type         = "pagerduty"

  labels = {
    service_key = var.pagerduty_key
  }
}

# Alert: High Error Rate
resource "google_monitoring_alert_policy" "high_error_rate" {
  project      = var.project_id
  display_name = "Clinical Notes API - High Error Rate"
  combiner     = "OR"

  conditions {
    display_name = "Error rate > 5%"

    condition_prometheus_query_language {
      query    = "sum(rate(clinical_notes_validation_failed_total[5m])) / sum(rate(clinical_notes_processed_total[5m])) > 0.05"
      duration = "300s"

      alert_rule = "AlwaysOn"
    }
  }

  notification_channels = concat(
    [google_monitoring_notification_channel.email.name],
    var.slack_webhook_url != "" ? [google_monitoring_notification_channel.slack[0].name] : []
  )

  alert_strategy {
    auto_close = "1800s"
  }

  documentation {
    content   = "Error rate for clinical notes processing has exceeded 5%. Check application logs and recent deployments."
    mime_type = "text/markdown"
  }
}

# Alert: High Latency
resource "google_monitoring_alert_policy" "high_latency" {
  project      = var.project_id
  display_name = "Clinical Notes API - High Latency"
  combiner     = "OR"

  conditions {
    display_name = "P99 latency > 2s"

    condition_prometheus_query_language {
      query    = "histogram_quantile(0.99, rate(clinical_notes_processing_duration_seconds_bucket[5m])) > 2"
      duration = "300s"

      alert_rule = "AlwaysOn"
    }
  }

  notification_channels = [google_monitoring_notification_channel.email.name]

  alert_strategy {
    auto_close = "1800s"
  }

  documentation {
    content   = "P99 latency for clinical notes processing has exceeded 2 seconds. Investigate database performance and resource utilization."
    mime_type = "text/markdown"
  }
}

# Alert: Malware Detected
resource "google_monitoring_alert_policy" "malware_detected" {
  project      = var.project_id
  display_name = "Malware Scanner - Threat Detected"
  combiner     = "OR"
  severity     = "CRITICAL"

  conditions {
    display_name = "Files quarantined"

    condition_matched_log {
      filter = <<-EOT
        resource.type="cloud_run_revision"
        resource.labels.service_name="malware-scanner"
        jsonPayload.message=~"File quarantined"
      EOT

      label_extractors = {
        "file_name" = "EXTRACT(jsonPayload.object)"
        "reason"    = "EXTRACT(jsonPayload.reason)"
      }
    }
  }

  notification_channels = concat(
    [google_monitoring_notification_channel.email.name],
    var.pagerduty_key != "" ? [google_monitoring_notification_channel.pagerduty[0].name] : [],
    var.slack_webhook_url != "" ? [google_monitoring_notification_channel.slack[0].name] : []
  )

  alert_strategy {
    notification_rate_limit {
      period = "300s"
    }
  }

  documentation {
    content   = "Malware has been detected in an uploaded clinical file. The file has been quarantined. Investigate the source and notify security team."
    mime_type = "text/markdown"
  }
}

# Alert: Pod Restarts
resource "google_monitoring_alert_policy" "pod_restarts" {
  project      = var.project_id
  display_name = "GKE - Excessive Pod Restarts"
  combiner     = "OR"

  conditions {
    display_name = "Pod restart rate > 3 per hour"

    condition_threshold {
      filter          = "resource.type=\"k8s_container\" AND resource.labels.namespace_name=\"clinical-data\" AND metric.type=\"kubernetes.io/container/restart_count\""
      duration        = "300s"
      comparison      = "COMPARISON_GT"
      threshold_value = 3

      aggregations {
        alignment_period   = "3600s"
        per_series_aligner = "ALIGN_DELTA"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.email.name]

  documentation {
    content   = "Pods in the clinical-data namespace are restarting frequently. Check for OOM kills, liveness probe failures, or application crashes."
    mime_type = "text/markdown"
  }
}

# -----------------------------------------------------------------------------
# Step 3: Log-based Metrics for HIPAA Audit
# -----------------------------------------------------------------------------

resource "google_logging_metric" "secret_access" {
  project     = var.project_id
  name        = "secret_manager_access"
  description = "Tracks access to Secret Manager secrets for HIPAA audit"
  filter      = <<-EOT
    protoPayload.serviceName="secretmanager.googleapis.com"
    protoPayload.methodName=~"AccessSecretVersion"
  EOT

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"

    labels {
      key         = "secret_id"
      value_type  = "STRING"
      description = "The secret that was accessed"
    }

    labels {
      key         = "principal"
      value_type  = "STRING"
      description = "The principal that accessed the secret"
    }
  }

  label_extractors = {
    "secret_id"  = "EXTRACT(protoPayload.resourceName)"
    "principal"  = "EXTRACT(protoPayload.authenticationInfo.principalEmail)"
  }
}

resource "google_logging_metric" "data_access" {
  project     = var.project_id
  name        = "clinical_data_access"
  description = "Tracks access to clinical data buckets for HIPAA audit"
  filter      = <<-EOT
    resource.type="gcs_bucket"
    protoPayload.methodName=~"storage.objects.get|storage.objects.list"
    resource.labels.bucket_name=~"clinical"
  EOT

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"

    labels {
      key         = "bucket"
      value_type  = "STRING"
      description = "The bucket that was accessed"
    }

    labels {
      key         = "principal"
      value_type  = "STRING"
      description = "The principal that accessed the data"
    }
  }

  label_extractors = {
    "bucket"    = "EXTRACT(resource.labels.bucket_name)"
    "principal" = "EXTRACT(protoPayload.authenticationInfo.principalEmail)"
  }
}
