"""
Architecture Diagram as Code - ACTUAL DEPLOYED STATE
Generates up-to-date system documentation automatically.
Run: pip install diagrams && python architecture.py
"""

from diagrams import Cluster, Diagram, Edge
from diagrams.gcp.compute import GKE, Run, Functions
from diagrams.gcp.devtools import Build, ContainerRegistry
from diagrams.gcp.network import VPC
from diagrams.gcp.operations import Monitoring, Logging
from diagrams.gcp.security import KMS, SecurityCommandCenter
from diagrams.gcp.storage import GCS
from diagrams.onprem.client import Users
from diagrams.programming.language import Csharp

graph_attr = {
    "fontsize": "20",
    "bgcolor": "white",
    "pad": "0.5",
    "splines": "spline",
}

with Diagram(
    "HIPAA-Compliant Clinical Data Platform (Demo)",
    show=False,
    filename="hipaa_platform_architecture",
    outformat="png",
    graph_attr=graph_attr,
    direction="TB",
):
    users = Users("Users")

    with Cluster("GCP Project: omny-interview-lab-cf"):
        
        with Cluster("Network"):
            vpc = VPC("HIPAA VPC")

        with Cluster("CI/CD & Registry"):
            artifact_reg = ContainerRegistry("Artifact Registry")
            kms = KMS("KMS\n(Attestor Key)")
            binary_auth = SecurityCommandCenter("Binary\nAuthorization")
            
            artifact_reg >> Edge(label="Attestation") >> kms
            kms >> binary_auth

        with Cluster("GKE Autopilot Cluster", graph_attr={"bgcolor": "lightblue"}):
            gke = GKE("GKE Autopilot\n(Binary Auth Enforced)")
            
            with Cluster("clinical-data namespace"):
                dotnet_api = Csharp(".NET Clinical\nNotes API\n(3 replicas)")
            
            binary_auth >> Edge(label="Verify") >> gke
            gke - dotnet_api

        with Cluster("Malware Scanning Pipeline"):
            unscanned = GCS("clinical-unscanned\nBucket")
            malware_scanner = Run("Malware Scanner\n(Cloud Run)")
            clean = GCS("clinical-clean\nBucket")
            quarantine = GCS("clinical-quarantine\nBucket")
            
            unscanned >> Edge(label="Eventarc") >> malware_scanner
            malware_scanner >> Edge(label="Clean", color="green") >> clean
            malware_scanner >> Edge(label="Infected", color="red") >> quarantine

        with Cluster("Secrets"):
            secrets = KMS("Secret Manager")
            dotnet_api >> Edge(label="Workload Identity") >> secrets

        with Cluster("Observability"):
            monitoring = Monitoring("Cloud Monitoring\nDashboard")
            logging = Logging("Cloud Logging")
            
            dotnet_api >> monitoring
            malware_scanner >> logging

        with Cluster("Incident Response"):
            forensics_fn = Functions("Forensics\nCloud Function")
            forensics_gcs = GCS("forensics-evidence\nBucket")
            
            forensics_fn >> Edge(label="Chain of Custody") >> forensics_gcs

    users >> Edge(label="HTTP") >> dotnet_api
    vpc >> gke


print("Diagram generated: hipaa_platform_architecture.png")
