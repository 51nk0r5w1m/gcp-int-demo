# Phase 4 Outputs

output "scc_notification_config" {
  description = "SCC notification config name"
  value       = google_scc_notification_config.critical_findings.name
}

output "forensics_bucket" {
  description = "Forensics evidence bucket name"
  value       = google_storage_bucket.forensic_evidence.name
}

output "forensics_function_url" {
  description = "URL of the forensics capture function"
  value       = google_cloudfunctions2_function.forensics_capture.service_config[0].uri
}

output "scc_findings_topic" {
  description = "Pub/Sub topic for SCC findings"
  value       = google_pubsub_topic.scc_findings.id
}
