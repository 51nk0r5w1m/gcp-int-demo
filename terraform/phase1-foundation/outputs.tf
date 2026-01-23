# Standalone Outputs

output "vpc_id" {
  description = "ID of the HIPAA-compliant VPC"
  value       = google_compute_network.hipaa_vpc.id
}

output "vpc_name" {
  description = "Name of the HIPAA-compliant VPC"
  value       = google_compute_network.hipaa_vpc.name
}

output "gke_subnet_id" {
  description = "ID of the GKE subnet"
  value       = google_compute_subnetwork.gke_subnet.id
}

output "gke_subnet_name" {
  description = "Name of the GKE subnet"
  value       = google_compute_subnetwork.gke_subnet.name
}

output "gke_workload_sa_email" {
  description = "Email of the GKE workload service account"
  value       = google_service_account.gke_workload.email
}

output "connection_string_secret_id" {
  description = "Secret ID for .NET connection string"
  value       = google_secret_manager_secret.dotnet_connection_string.secret_id
}
