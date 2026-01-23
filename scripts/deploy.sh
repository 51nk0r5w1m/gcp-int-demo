#!/bin/bash
# HIPAA-Ready GCP Platform - Deployment Script
# Run this from WSL: bash scripts/deploy.sh

set -e

# Configuration
PROJECT_ID="omny-interview-lab-cf"
REGION="us-central1"
TFSTATE_BUCKET="${PROJECT_ID}-tfstate"

echo "=========================================="
echo "HIPAA-Ready GCP Platform Deployment"
echo "Project: $PROJECT_ID"
echo "Region: $REGION"
echo "=========================================="

# Step 1: Create Terraform state bucket
echo ""
echo "[Step 1/6] Creating Terraform state bucket..."
if ! gsutil ls -b gs://${TFSTATE_BUCKET} &>/dev/null; then
    gsutil mb -p ${PROJECT_ID} -l ${REGION} gs://${TFSTATE_BUCKET}
    gsutil versioning set on gs://${TFSTATE_BUCKET}
    echo "✓ Created bucket: gs://${TFSTATE_BUCKET}"
else
    echo "✓ Bucket already exists: gs://${TFSTATE_BUCKET}"
fi

# Step 2: Enable required APIs
echo ""
echo "[Step 2/6] Enabling required APIs..."
gcloud services enable \
    compute.googleapis.com \
    container.googleapis.com \
    secretmanager.googleapis.com \
    artifactregistry.googleapis.com \
    cloudbuild.googleapis.com \
    binaryauthorization.googleapis.com \
    cloudkms.googleapis.com \
    run.googleapis.com \
    eventarc.googleapis.com \
    monitoring.googleapis.com \
    logging.googleapis.com \
    --project=${PROJECT_ID}
echo "✓ APIs enabled"

# Step 3: Deploy Phase 1 - Foundation
echo ""
echo "[Step 3/6] Deploying Phase 1: Foundation..."
cd "$(dirname "$0")/../terraform/phase1-foundation"

# Remove org-level files, use standalone
rm -f main.tf variables.tf outputs.tf radlab.tf radlab-variables.tf 2>/dev/null || true
mv main-standalone.tf main.tf 2>/dev/null || true
mv variables-standalone.tf variables.tf 2>/dev/null || true
mv outputs-standalone.tf outputs.tf 2>/dev/null || true

terraform init -reconfigure
terraform apply -auto-approve

# Capture outputs
VPC_ID=$(terraform output -raw vpc_id)
SUBNET_ID=$(terraform output -raw gke_subnet_id)
echo "✓ Phase 1 complete"

# Step 4: Deploy Phase 2 - CI/CD & GKE
echo ""
echo "[Step 4/6] Deploying Phase 2: CI/CD & GKE..."
cd ../phase2-cicd

# Update backend bucket
sed -i "s/hipaa-demo-tfstate/${TFSTATE_BUCKET}/g" main.tf

terraform init -reconfigure
terraform apply -auto-approve \
    -var="project_id=${PROJECT_ID}" \
    -var="region=${REGION}" \
    -var="vpc_id=${VPC_ID}" \
    -var="subnet_id=${SUBNET_ID}"

AR_URL=$(terraform output -raw artifact_registry_url)
echo "✓ Phase 2 complete"

# Step 5: Build and push container images
echo ""
echo "[Step 5/6] Building and pushing container images..."
gcloud auth configure-docker ${REGION}-docker.pkg.dev --quiet

# Build .NET service
cd ../../dotnet-service
docker build -t ${AR_URL}/clinical-notes-api:v1 -t ${AR_URL}/clinical-notes-api:latest .
docker push ${AR_URL}/clinical-notes-api:v1
docker push ${AR_URL}/clinical-notes-api:latest
echo "✓ .NET service image pushed"

# Build malware scanner
cd ../malware-scanner
docker build -t ${AR_URL}/malware-scanner:latest .
docker push ${AR_URL}/malware-scanner:latest
echo "✓ Malware scanner image pushed"

# Step 6: Deploy Phase 3 - SRE
echo ""
echo "[Step 6/6] Deploying Phase 3: SRE (Monitoring)..."
cd ../terraform/phase3-sre

# Update backend bucket
sed -i "s/hipaa-demo-tfstate/${TFSTATE_BUCKET}/g" main.tf

terraform init -reconfigure
terraform apply -auto-approve \
    -var="project_id=${PROJECT_ID}" \
    -var="region=${REGION}" \
    -var="alert_email_address=carley4469@gmail.com"

echo "✓ Phase 3 complete"

echo ""
echo "=========================================="
echo "✓ DEPLOYMENT COMPLETE!"
echo "=========================================="
echo ""
echo "Resources created:"
echo "  - VPC: hipaa-compliant-vpc"
echo "  - GKE Cluster: hipaa-clinical-cluster"
echo "  - Artifact Registry: ${AR_URL}"
echo "  - Secret Manager secrets"
echo "  - Cloud Monitoring dashboard"
echo ""
echo "Next steps:"
echo "  1. Get GKE credentials:"
echo "     gcloud container clusters get-credentials hipaa-clinical-cluster --region=${REGION}"
echo ""
echo "  2. Deploy the .NET service to GKE:"
echo "     kubectl apply -f k8s/"
echo ""
echo "  3. Test malware scanner by uploading to unscanned bucket:"
echo "     gsutil cp test.txt gs://${PROJECT_ID}-clinical-unscanned/"
echo ""
