# Phase 3 Outputs

output "dashboard_id" {
  description = "ID of the monitoring dashboard"
  value       = google_monitoring_dashboard.clinical_platform.id
}

output "email_notification_channel" {
  description = "Email notification channel name"
  value       = google_monitoring_notification_channel.email.name
}

output "alert_policies" {
  description = "List of alert policy names"
  value = [
    google_monitoring_alert_policy.high_error_rate.name,
    google_monitoring_alert_policy.high_latency.name,
    google_monitoring_alert_policy.malware_detected.name,
    google_monitoring_alert_policy.pod_restarts.name,
  ]
}
