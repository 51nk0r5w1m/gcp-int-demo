"""
Theoretical Best-Practice GitLab CI/CD Pipeline with DevSecOps
Shows what a production-grade pipeline would look like.
"""

from diagrams import Cluster, Diagram, Edge
from diagrams.onprem.vcs import Gitlab
from diagrams.onprem.security import Trivy, Vault
from diagrams.onprem.monitoring import Prometheus, Grafana
from diagrams.onprem.container import Docker
from diagrams.gcp.compute import GKE
from diagrams.gcp.devtools import ContainerRegistry
from diagrams.gcp.security import KMS, SecurityCommandCenter
from diagrams.generic.blank import Blank
from diagrams.custom import Custom
import os

graph_attr = {
    "fontsize": "16",
    "bgcolor": "white",
    "pad": "0.5",
    "splines": "ortho",
    "nodesep": "0.8",
    "ranksep": "1.0",
}

with Diagram(
    "GitLab CI/CD DevSecOps Pipeline (Best Practice)",
    show=False,
    filename="gitlab_devsecops_pipeline",
    outformat="png",
    graph_attr=graph_attr,
    direction="LR",
):
    
    with Cluster("Developer Workflow"):
        gitlab = Gitlab("GitLab\nRepository")
    
    with Cluster("CI Pipeline Stages"):
        
        with Cluster("1. Build"):
            docker_build = Docker("Docker\nBuild")
        
        with Cluster("2. Security Scanning"):
            trivy = Trivy("Trivy\nContainer Scan")
            sast = SecurityCommandCenter("SAST\n(Semgrep)")
            secrets = Vault("Secret\nDetection\n(Gitleaks)")
            dependency = SecurityCommandCenter("Dependency\nScan\n(OWASP)")
        
        with Cluster("3. Quality Gates"):
            sonar = Prometheus("SonarQube\nCode Quality")
            coverage = Grafana("Test\nCoverage")
        
        with Cluster("4. Sign & Attest"):
            cosign = KMS("Cosign\nImage Signing")
            attestation = KMS("Binary Auth\nAttestation")
        
        with Cluster("5. Registry"):
            registry = ContainerRegistry("Artifact\nRegistry")

    with Cluster("CD Pipeline"):
        
        with Cluster("6. Deploy"):
            gke_staging = GKE("GKE\nStaging")
            gke_prod = GKE("GKE\nProduction")
    
    with Cluster("Observability"):
        prometheus = Prometheus("Prometheus\nMetrics")
        grafana = Grafana("Grafana\nDashboards")
        
        prometheus >> grafana

    # Pipeline flow
    gitlab >> Edge(label="Push") >> docker_build
    
    docker_build >> Edge(label="Scan") >> trivy
    docker_build >> sast
    docker_build >> secrets
    docker_build >> dependency
    
    trivy >> Edge(label="Pass", color="green") >> sonar
    sast >> sonar
    secrets >> sonar
    dependency >> sonar
    
    sonar >> coverage
    coverage >> Edge(label="Quality Gate\nPassed", color="green") >> cosign
    
    cosign >> attestation
    attestation >> registry
    
    registry >> Edge(label="Deploy\nStaging") >> gke_staging
    gke_staging >> Edge(label="Promote", color="blue") >> gke_prod
    
    gke_staging >> prometheus
    gke_prod >> prometheus


print("Diagram generated: gitlab_devsecops_pipeline.png")
