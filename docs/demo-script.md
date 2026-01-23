# HIPAA-Ready GCP Platform - Interview Demo Script

## Quick Reference - What's Live

| Component | URL/Command | Status |
|-----------|-------------|--------|
| **.NET Clinical API** | http://34.36.73.81/health | Live |
| **GKE Console** | [GKE Cluster](https://console.cloud.google.com/kubernetes/clusters/details/us-central1/hipaa-clinical-cluster?project=omny-interview-lab-cf) | Running |
| **Binary Authorization** | [Policy](https://console.cloud.google.com/security/binary-authorization?project=omny-interview-lab-cf) | Enforced |
| **Malware Scanner** | [Cloud Run](https://console.cloud.google.com/run/detail/us-central1/malware-scanner?project=omny-interview-lab-cf) | Active |
| **Forensics Function** | [Cloud Function](https://console.cloud.google.com/functions/details/us-central1/forensics-evidence-capture?project=omny-interview-lab-cf) | Deployed |
| **Artifact Registry** | [Images](https://console.cloud.google.com/artifacts/docker/omny-interview-lab-cf/us-central1/dotnet-clinical-services?project=omny-interview-lab-cf) |  |
| **Secret Manager** | [Secrets](https://console.cloud.google.com/security/secret-manager?project=omny-interview-lab-cf) |  |

---

## Live Demo Commands

### 1. Show the Live API
```bash
curl http://34.36.73.81/health
# Returns: Healthy
```

### 2. Demo Malware Scanner (Clean File)
```bash
# Upload a clean file
echo "Patient clinical notes - clean document" | gsutil cp - gs://omny-interview-lab-cf-clinical-unscanned/demo-clean.txt

# Wait 10 seconds, then check - file moves to clean bucket
gsutil ls gs://omny-interview-lab-cf-clinical-clean/
```

### 3. Demo Malware Scanner (Malicious File)
```bash
# Upload a file with malware signature
echo "malware_test_signature" | gsutil cp - gs://omny-interview-lab-cf-clinical-unscanned/demo-malware.txt

# Wait 10 seconds, then check - file is quarantined
gsutil ls gs://omny-interview-lab-cf-clinical-quarantine/
```

### 4. Show Binary Authorization
```bash
# Try to deploy an unattested image (will fail)
kubectl set image deployment/clinical-notes-api clinical-notes-api=nginx:latest -n clinical-data
# Error: image policy webhook denied

# Show the attested images
gcloud container binauthz attestations list --attestor=hipaa-build-attestor --project=omny-interview-lab-cf
```

### 5. Show GKE Pods
```bash
kubectl get pods -n clinical-data
# Shows 3 healthy replicas
```

---

## Overview
This demo script walks through a 15-20 minute presentation showcasing automated governance for healthcare data platforms on GCP.

---

## Opening Pitch (30 seconds)

> "My plan for Omny Health centers on automated governance. I build HIPAA-compliant Landing Zones with Terraform, use Binary Authorization to ensure only scanned .NET containers run in GKE, and implement serverless malware scanning with Cloud Run. Finally, I treat Incident Response as an engineering task by using Forensics Utils to automate evidence capture, moving us from manual reactive monitoring to a proactive, audit-ready platform."

---

## Phase 1: HIPAA-Ready Foundation (5 minutes)

### 1.1 RAD Lab UI Demo

**Navigate to**: Google Cloud Console → Your RAD Lab deployment (typically via Cloud Shell or the RAD Lab launcher)

**Launch RAD Lab**:
```bash
# From Cloud Shell
git clone https://github.com/GoogleCloudPlatform/rad-lab.git
cd rad-lab/radlab-launcher
python3 radlab.py
```

**Talking Points**:
- "Data scientists need sandbox environments, but we can't sacrifice compliance for speed"
- "Google's RAD Lab provides a self-service catalog of pre-approved, governed modules"
- "This is Google's official solution for research and data science environments"

**Demo Flow**:
1. Launch RAD Lab from Cloud Shell or show the web UI at your deployed instance
2. Show the module catalog (Data Science, Genomics, Silicon Design, etc.)
3. Select "Data Science" module and highlight:
   - Project creation with billing controls
   - Vertex AI Workbench notebooks
   - BigQuery datasets with access controls
   - Region selection (data residency for HIPAA)
   - Trusted users/groups configuration
4. Show the Terraform plan output before deployment
5. Point out the deployment inherits org policies automatically
6. Show the deployed resources in Cloud Console

**Key Message**: *"Every environment gets the same guardrails - no exceptions, no manual steps."*

### 1.2 Terraform Org Policies (Show Code)

**File**: `terraform/phase1-foundation/main.tf`

```hcl
# Enforce no external IPs on VMs - Critical for HIPAA compliance
resource "google_org_policy_policy" "vm_external_ip_access" {
  name   = "organizations/${var.org_id}/policies/compute.vmExternalIpAccess"
  parent = "organizations/${var.org_id}"

  spec {
    rules {
      deny_all = "TRUE"
    }
  }
}

# Require Binary Authorization for all container deployments
resource "google_org_policy_policy" "require_binary_authorization" {
  name   = "organizations/${var.org_id}/policies/compute.requireBinaryAuthorization"
  parent = "organizations/${var.org_id}"

  spec {
    rules {
      enforce = "TRUE"
    }
  }
}
```

**Talking Points**:
- "These policies are enforced at the organization level"
- "Even if someone tries to create a VM with a public IP, GCP blocks it"
- "Binary Authorization ensures only signed containers can run"

### 1.3 Secret Manager Integration

**Show**: `terraform/phase1-foundation/main.tf` - Secret Manager section

**Talking Points**:
- "Connection strings never touch code or config files"
- "GKE workloads use Workload Identity to access secrets"
- "Audit logs capture every secret access"

---

## Phase 2: Secure CI/CD Pipeline (5 minutes)

### 2.1 Cloud Build Pipeline

**File**: `cloudbuild/cloudbuild.yaml`

**Demo Flow**:
1. Show the pipeline stages visually
2. Highlight the vulnerability scan step
3. Show the attestation creation step

**Talking Points**:
- "Every build runs through the same gates"
- "Trivy scans for CRITICAL and HIGH vulnerabilities"
- "If the scan fails, no attestation is created, and GKE blocks the deployment"

### 2.2 Binary Authorization Flow

**Diagram** (draw or show):
```
[Code Push] → [Cloud Build] → [Trivy Scan] → [Pass?]
                                               ↓ Yes
                                        [Create Attestation]
                                               ↓
                                        [Push to Artifact Registry]
                                               ↓
                                        [Deploy to GKE]
                                               ↓
                                        [GKE Verifies Signature] ✓
```

**Key Message**: *"Unsigned containers are blocked at the cluster level - not just policy, but enforcement."*

### 2.3 Malware Scanner Demo

**Show**: `terraform/phase2-cicd/malware-scanner.tf`

**Talking Points**:
- "Clinical notes are uploaded to an 'unscanned' bucket"
- "Eventarc triggers a Cloud Run scan automatically"
- "Clean files move to production; infected files go to quarantine"
- "Zero human intervention required"

---

## Phase 3: Platform Reliability (3 minutes)

### 3.1 Google Managed Prometheus

**Show**: GKE cluster config with GMP enabled

```hcl
monitoring_config {
  enable_components = ["SYSTEM_COMPONENTS"]

  managed_prometheus {
    enabled = true
  }
}
```

**Talking Points**:
- "No Prometheus servers to manage"
- "Scales automatically with the cluster"
- "Integrated with Cloud Monitoring dashboards"

### 3.2 Custom .NET Metrics

**Show**: `dotnet-service/Metrics/ClinicalMetrics.cs`

**Talking Points**:
- "We instrument business metrics, not just infrastructure"
- "Clinical Notes Processed Per Second tells us about business health"
- "Alertmanager routes to Slack for warnings, PagerDuty for critical"

### 3.3 Diagrams as Code

**Show**: `diagrams/architecture.py`

**Talking Points**:
- "Architecture documentation is generated from code"
- "Every PR that changes infrastructure updates the diagrams"
- "Auditors always see current state, not stale documentation"

---

## Phase 4: Incident Response (3 minutes)

### 4.1 Security Command Center

**Navigate to**: GCP Console → Security → Security Command Center

**Talking Points**:
- "SCC detects anomalies like unauthorized data access"
- "Container escape attempts trigger immediate alerts"
- "Findings are prioritized by severity"

### 4.2 Automated Forensics

**Show**: `forensics-function/main.py`

**Demo Flow**:
1. Show the Cloud Function trigger
2. Explain the disk snapshot creation
3. Show the forensics project isolation

**Talking Points**:
- "When SCC detects a compromised node, automation kicks in"
- "Disk snapshot is created within seconds"
- "Evidence moves to a locked-down forensics project"
- "Chain of custody is preserved for HIPAA auditors"

**Key Message**: *"Incident response is an engineering problem, not a manual runbook."*

---

## Closing (1 minute)

### Summary Slide

| Layer | Solution | Benefit |
|-------|----------|---------|
| Foundation | Org Policies + RAD Lab | Guardrails at scale |
| CI/CD | Binary Authorization | Only signed code runs |
| Data | Malware Scanner | Clean data pipeline |
| Observability | GMP + Custom Metrics | Business-aware monitoring |
| Security | Forensics Automation | Audit-ready response |

### Final Statement

> "This isn't just infrastructure - it's a compliance posture that scales. Every component is automated, auditable, and designed for healthcare data sensitivity. I'm excited to bring this approach to Omny Health's clinical data platform."

---

## Q&A Preparation

### Likely Questions

**Q: How do you handle PHI in transit?**
A: All traffic stays within the VPC using Private Google Access. No data traverses the public internet.

**Q: What about key rotation?**
A: KMS keys have automatic rotation policies. Secret versions are managed through Terraform with rotation triggers.

**Q: How long to recover from a security incident?**
A: Forensic snapshots are created in under 60 seconds. Isolation is automatic. Investigation can begin immediately.

**Q: Cost considerations?**
A: GKE Autopilot and Cloud Run scale to zero. We only pay for what we use. GMP is included with GKE.

**Q: How do you test the incident response automation?**
A: We run chaos engineering exercises quarterly, simulating container escapes and data exfiltration attempts.

---

## Demo Environment Checklist

- [ ] RAD Lab instance deployed and accessible
- [ ] GCP project with all APIs enabled
- [ ] Sample .NET service built and deployed
- [ ] Test file ready for malware scanner demo
- [ ] SCC findings populated (or use demo mode)
- [ ] Diagrams generated and viewable
