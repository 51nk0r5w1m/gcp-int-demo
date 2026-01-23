# Phase 4 Variables

variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "org_id" {
  description = "GCP Organization ID"
  type        = string
}

variable "region" {
  description = "GCP Region"
  type        = string
  default     = "us-central1"
}

variable "forensics_project_id" {
  description = "GCP Project ID for forensics sandbox"
  type        = string
}

variable "forensics_team_members" {
  description = "List of IAM members who can access forensic evidence"
  type        = list(string)
  default     = []
}

variable "security_slack_webhook" {
  description = "Slack webhook URL for security alerts"
  type        = string
  default     = ""
  sensitive   = true
}
