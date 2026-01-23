# Phase 2 Standalone Variables

variable "project_id" {
  description = "GCP Project ID"
  type        = string
  default     = "omny-interview-lab-cf"
}

variable "region" {
  description = "GCP Region"
  type        = string
  default     = "us-central1"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "demo"
}

variable "vpc_id" {
  description = "VPC ID from Phase 1"
  type        = string
}

variable "subnet_id" {
  description = "Subnet ID from Phase 1"
  type        = string
}

variable "master_cidr" {
  description = "CIDR range for GKE master"
  type        = string
  default     = "172.16.0.0/28"
}

variable "attestor_name" {
  description = "Name of the Binary Authorization attestor"
  type        = string
  default     = "hipaa-build-attestor"
}

variable "kms_key_ring_name" {
  description = "Name of the KMS key ring"
  type        = string
  default     = "binary-auth-keyring"
}

variable "kms_key_name" {
  description = "Name of the KMS key"
  type        = string
  default     = "attestor-key"
}
