# Phase 2 Standalone Outputs

output "gke_cluster_name" {
  description = "Name of the GKE cluster"
  value       = google_container_cluster.hipaa_cluster.name
}

output "gke_cluster_endpoint" {
  description = "Endpoint of the GKE cluster"
  value       = google_container_cluster.hipaa_cluster.endpoint
  sensitive   = true
}

output "artifact_registry_url" {
  description = "URL of the Artifact Registry repository"
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.dotnet_images.name}"
}

output "attestor_name" {
  description = "Name of the Binary Authorization attestor"
  value       = google_binary_authorization_attestor.build_attestor.name
}

output "unscanned_bucket" {
  description = "Name of the unscanned clinical data bucket"
  value       = google_storage_bucket.unscanned.name
}

output "clean_bucket" {
  description = "Name of the clean clinical data bucket"
  value       = google_storage_bucket.clean.name
}

output "quarantine_bucket" {
  description = "Name of the quarantine bucket"
  value       = google_storage_bucket.quarantine.name
}
