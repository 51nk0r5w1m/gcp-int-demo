"""
Forensics Evidence Capture Cloud Function
Triggered by Security Command Center findings via Pub/Sub.
Uses Cloud Forensics Utils library for automated evidence collection.
"""

import base64
import json
import os
from datetime import datetime
from typing import Any

import functions_framework
from google.cloud import compute_v1
from google.cloud import storage
from google.cloud import logging as cloud_logging
import requests

# Initialize clients
logging_client = cloud_logging.Client()
logger = logging_client.logger("forensics-capture")
storage_client = storage.Client()
snapshots_client = compute_v1.SnapshotsClient()
disks_client = compute_v1.DisksClient()
instances_client = compute_v1.InstancesClient()

# Configuration
PROJECT_ID = os.environ.get("PROJECT_ID")
FORENSICS_PROJECT_ID = os.environ.get("FORENSICS_PROJECT_ID")
FORENSICS_BUCKET = os.environ.get("FORENSICS_BUCKET")
SLACK_WEBHOOK_URL = os.environ.get("SLACK_WEBHOOK_URL", "")


def log_event(severity: str, message: str, **kwargs):
    """Log structured event for audit trail."""
    log_entry = {
        "severity": severity,
        "message": message,
        "timestamp": datetime.utcnow().isoformat(),
        **kwargs
    }
    logger.log_struct(log_entry)


def send_slack_notification(finding: dict, snapshot_name: str, status: str):
    """Send notification to security Slack channel."""
    if not SLACK_WEBHOOK_URL:
        return
    
    try:
        category = finding.get("category", "Unknown")
        severity = finding.get("severity", "Unknown")
        resource = finding.get("resourceName", "Unknown")
        
        message = {
            "blocks": [
                {
                    "type": "header",
                    "text": {
                        "type": "plain_text",
                        "text": f"🚨 Security Incident - Forensic Capture {status}"
                    }
                },
                {
                    "type": "section",
                    "fields": [
                        {"type": "mrkdwn", "text": f"*Category:*\n{category}"},
                        {"type": "mrkdwn", "text": f"*Severity:*\n{severity}"},
                        {"type": "mrkdwn", "text": f"*Resource:*\n{resource}"},
                        {"type": "mrkdwn", "text": f"*Snapshot:*\n{snapshot_name}"},
                    ]
                },
                {
                    "type": "context",
                    "elements": [
                        {
                            "type": "mrkdwn",
                            "text": f"Forensic evidence captured at {datetime.utcnow().isoformat()}"
                        }
                    ]
                }
            ]
        }
        
        requests.post(SLACK_WEBHOOK_URL, json=message, timeout=10)
    except Exception as e:
        log_event("WARNING", f"Failed to send Slack notification: {e}")


def parse_scc_finding(event_data: dict) -> dict:
    """Parse SCC finding from Pub/Sub message."""
    try:
        if "message" in event_data:
            # Pub/Sub wrapped message
            data = base64.b64decode(event_data["message"]["data"]).decode()
            finding = json.loads(data)
        else:
            finding = event_data
        
        return finding.get("finding", finding)
    except Exception as e:
        log_event("ERROR", f"Failed to parse SCC finding: {e}", raw_data=str(event_data))
        raise


def extract_instance_info(finding: dict) -> tuple[str, str, str]:
    """Extract project, zone, and instance name from SCC finding."""
    resource_name = finding.get("resourceName", "")
    
    # Parse resource name like: //compute.googleapis.com/projects/PROJECT/zones/ZONE/instances/INSTANCE
    parts = resource_name.split("/")
    
    project = None
    zone = None
    instance = None
    
    for i, part in enumerate(parts):
        if part == "projects" and i + 1 < len(parts):
            project = parts[i + 1]
        elif part == "zones" and i + 1 < len(parts):
            zone = parts[i + 1]
        elif part == "instances" and i + 1 < len(parts):
            instance = parts[i + 1]
    
    if not all([project, zone, instance]):
        # Try to get from sourceProperties
        source_props = finding.get("sourceProperties", {})
        if "VM_Instance_Name" in source_props:
            instance = source_props["VM_Instance_Name"]
        if "Project_ID" in source_props:
            project = source_props["Project_ID"]
    
    return project or PROJECT_ID, zone or "us-central1-a", instance


def get_instance_disks(project: str, zone: str, instance_name: str) -> list[dict]:
    """Get list of disks attached to an instance."""
    try:
        instance = instances_client.get(project=project, zone=zone, instance=instance_name)
        disks = []
        
        for disk in instance.disks:
            # Extract disk name from source URL
            disk_source = disk.source
            disk_name = disk_source.split("/")[-1]
            disks.append({
                "name": disk_name,
                "device_name": disk.device_name,
                "boot": disk.boot,
                "source": disk_source
            })
        
        return disks
    except Exception as e:
        log_event("ERROR", f"Failed to get instance disks: {e}", 
                  project=project, zone=zone, instance=instance_name)
        raise


def create_forensic_snapshot(project: str, zone: str, disk_name: str, finding_id: str) -> str:
    """Create a snapshot of the disk for forensic analysis."""
    timestamp = datetime.utcnow().strftime("%Y%m%d-%H%M%S")
    snapshot_name = f"forensic-{disk_name}-{timestamp}"[:63]  # Max 63 chars
    
    snapshot_resource = compute_v1.Snapshot()
    snapshot_resource.name = snapshot_name
    snapshot_resource.source_disk = f"projects/{project}/zones/{zone}/disks/{disk_name}"
    snapshot_resource.storage_locations = [zone.rsplit("-", 1)[0]]  # Region from zone
    snapshot_resource.labels = {
        "purpose": "forensic-evidence",
        "finding-id": finding_id[:63] if finding_id else "unknown",
        "captured-at": timestamp,
        "source-project": project,
        "compliance": "hipaa"
    }
    
    log_event("INFO", "Creating forensic snapshot",
              snapshot_name=snapshot_name,
              disk=disk_name,
              project=project,
              zone=zone)
    
    # Create snapshot in the forensics project for isolation
    operation = snapshots_client.insert(
        project=FORENSICS_PROJECT_ID,
        snapshot_resource=snapshot_resource
    )
    
    # Wait for operation to complete
    operation.result()
    
    log_event("INFO", "Forensic snapshot created successfully",
              snapshot_name=snapshot_name,
              forensics_project=FORENSICS_PROJECT_ID)
    
    return snapshot_name


def record_chain_of_custody(finding: dict, snapshots: list[str]):
    """Record chain of custody metadata in forensics bucket."""
    timestamp = datetime.utcnow().isoformat()
    finding_id = finding.get("name", "unknown").split("/")[-1]
    
    custody_record = {
        "finding_id": finding_id,
        "finding_category": finding.get("category"),
        "finding_severity": finding.get("severity"),
        "resource_name": finding.get("resourceName"),
        "capture_timestamp": timestamp,
        "captured_by": "forensics-evidence-capture-function",
        "snapshots": snapshots,
        "forensics_project": FORENSICS_PROJECT_ID,
        "chain_of_custody": [
            {
                "action": "evidence_captured",
                "timestamp": timestamp,
                "actor": "automated-forensics-function",
                "details": "Disk snapshots created in response to SCC finding"
            }
        ],
        "original_finding": finding
    }
    
    # Upload to forensics bucket
    bucket = storage_client.bucket(FORENSICS_BUCKET)
    blob_name = f"custody-records/{finding_id}/{timestamp}.json"
    blob = bucket.blob(blob_name)
    
    blob.upload_from_string(
        json.dumps(custody_record, indent=2, default=str),
        content_type="application/json"
    )
    
    log_event("INFO", "Chain of custody record created",
              blob=blob_name,
              finding_id=finding_id)


@functions_framework.http
def handle_scc_finding(request):
    """
    HTTP Cloud Function triggered by Pub/Sub push subscription.
    Captures forensic evidence when SCC detects a security incident.
    """
    try:
        # Parse the request (force=True to handle various content types)
        envelope = request.get_json(force=True, silent=True)
        
        if not envelope:
            log_event("WARNING", "Empty request received")
            return ("No data received", 400)
        
        # Parse the SCC finding
        finding = parse_scc_finding(envelope)
        
        finding_id = finding.get("name", "unknown")
        category = finding.get("category", "unknown")
        severity = finding.get("severity", "unknown")
        
        log_event("INFO", "Processing SCC finding",
                  finding_id=finding_id,
                  category=category,
                  finding_severity=severity)
        
        # Extract instance information
        project, zone, instance_name = extract_instance_info(finding)
        
        if not instance_name:
            # For demo purposes, still record the finding even without a real instance
            log_event("WARNING", "Could not determine instance from finding - recording finding only",
                      finding_id=finding_id)
            # Record chain of custody even without snapshots (demo mode)
            record_chain_of_custody(finding, ["demo-mode-no-snapshots"])
            return (json.dumps({
                "status": "demo_mode",
                "finding_id": finding_id,
                "message": "Finding recorded but no instance to snapshot",
                "forensics_bucket": FORENSICS_BUCKET
            }), 200)
        
        log_event("INFO", "Identified compromised instance",
                  project=project,
                  zone=zone,
                  instance=instance_name)
        
        # Get all disks attached to the instance
        disks = get_instance_disks(project, zone, instance_name)
        
        # Create forensic snapshots of all disks
        snapshots = []
        for disk in disks:
            try:
                snapshot_name = create_forensic_snapshot(
                    project=project,
                    zone=zone,
                    disk_name=disk["name"],
                    finding_id=finding_id
                )
                snapshots.append(snapshot_name)
            except Exception as e:
                log_event("ERROR", f"Failed to snapshot disk {disk['name']}: {e}")
        
        if not snapshots:
            log_event("ERROR", "No snapshots were created",
                      finding_id=finding_id,
                      instance=instance_name)
            send_slack_notification(finding, "NONE", "FAILED")
            return ("Failed to create snapshots", 500)
        
        # Record chain of custody
        record_chain_of_custody(finding, snapshots)
        
        # Send notification
        send_slack_notification(finding, ", ".join(snapshots), "COMPLETED")
        
        log_event("INFO", "Forensic capture completed successfully",
                  finding_id=finding_id,
                  snapshots=snapshots,
                  instance=instance_name)
        
        return (json.dumps({
            "status": "success",
            "finding_id": finding_id,
            "snapshots": snapshots,
            "forensics_project": FORENSICS_PROJECT_ID
        }), 200)
        
    except Exception as e:
        log_event("ERROR", f"Forensic capture failed: {e}")
        return (f"Error: {str(e)}", 500)


@functions_framework.http
def health(request):
    """Health check endpoint."""
    return (json.dumps({"status": "healthy"}), 200)
