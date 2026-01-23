# HIPAA-Ready GCP Platform - Makefile
# Convenience commands for development and deployment

.PHONY: help init plan apply destroy diagrams dotnet-build dotnet-run test

REGION ?= us-central1
PROJECT_ID ?= $(shell gcloud config get-value project)

help:
	@echo "HIPAA-Ready GCP Platform Commands"
	@echo ""
	@echo "Infrastructure:"
	@echo "  make init-phase1    - Initialize Phase 1 Terraform"
	@echo "  make plan-phase1    - Plan Phase 1 changes"
	@echo "  make apply-phase1   - Apply Phase 1 infrastructure"
	@echo "  make init-phase2    - Initialize Phase 2 Terraform"
	@echo "  make plan-phase2    - Plan Phase 2 changes"
	@echo "  make apply-phase2   - Apply Phase 2 infrastructure"
	@echo "  make init-phase3    - Initialize Phase 3 Terraform"
	@echo "  make plan-phase3    - Plan Phase 3 changes"
	@echo "  make apply-phase3   - Apply Phase 3 infrastructure"
	@echo "  make init-phase4    - Initialize Phase 4 Terraform"
	@echo "  make plan-phase4    - Plan Phase 4 changes"
	@echo "  make apply-phase4   - Apply Phase 4 infrastructure"
	@echo ""
	@echo "Development:"
	@echo "  make dotnet-build   - Build .NET service"
	@echo "  make dotnet-run     - Run .NET service locally"
	@echo "  make docker-build   - Build Docker image"
	@echo "  make diagrams       - Generate architecture diagrams"
	@echo ""
	@echo "Testing:"
	@echo "  make test           - Run all tests"
	@echo "  make test-dotnet    - Run .NET tests"

# Phase 1 - Foundation
init-phase1:
	cd terraform/phase1-foundation && terraform init

plan-phase1:
	cd terraform/phase1-foundation && terraform plan

apply-phase1:
	cd terraform/phase1-foundation && terraform apply

# Phase 2 - CI/CD
init-phase2:
	cd terraform/phase2-cicd && terraform init

plan-phase2:
	cd terraform/phase2-cicd && terraform plan

apply-phase2:
	cd terraform/phase2-cicd && terraform apply

# Phase 3 - SRE
init-phase3:
	cd terraform/phase3-sre && terraform init

plan-phase3:
	cd terraform/phase3-sre && terraform plan

apply-phase3:
	cd terraform/phase3-sre && terraform apply

# Phase 4 - Forensics
init-phase4:
	cd terraform/phase4-forensics && terraform init

plan-phase4:
	cd terraform/phase4-forensics && terraform plan

apply-phase4:
	cd terraform/phase4-forensics && terraform apply

# Apply all phases
apply-all: apply-phase1 apply-phase2 apply-phase3 apply-phase4

# .NET Development
dotnet-build:
	cd dotnet-service && dotnet build -c Release

dotnet-run:
	cd dotnet-service && dotnet run

test-dotnet:
	cd dotnet-service && dotnet test

# Docker
docker-build:
	docker build -t clinical-notes-api:latest -f dotnet-service/Dockerfile dotnet-service/

docker-run:
	docker run -p 8080:8080 clinical-notes-api:latest

# Malware Scanner
scanner-build:
	docker build -t malware-scanner:latest -f malware-scanner/Dockerfile malware-scanner/

scanner-run:
	docker run -p 8081:8080 malware-scanner:latest

# Diagrams
diagrams:
	cd diagrams && pip install -r requirements.txt && python architecture.py

# Testing
test: test-dotnet
	@echo "All tests passed"

# Cleanup
clean:
	rm -rf dotnet-service/bin dotnet-service/obj
	rm -rf diagrams/*.png
	find . -name "__pycache__" -type d -exec rm -rf {} +

# Format
fmt:
	cd terraform/phase1-foundation && terraform fmt
	cd terraform/phase2-cicd && terraform fmt
	cd terraform/phase3-sre && terraform fmt
	cd terraform/phase4-forensics && terraform fmt

# Validate
validate:
	cd terraform/phase1-foundation && terraform validate
	cd terraform/phase2-cicd && terraform validate
	cd terraform/phase3-sre && terraform validate
	cd terraform/phase4-forensics && terraform validate
