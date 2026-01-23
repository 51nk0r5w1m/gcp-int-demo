#!/usr/bin/env python3
"""Test script to trigger the forensics function for demo purposes."""
import requests

url = "https://us-central1-omny-interview-lab-cf.cloudfunctions.net/forensics-evidence-capture"

payload = {
    "finding": {
        "name": "demo-finding-001",
        "category": "CONTAINER_ESCAPE", 
        "severity": "HIGH",
        "resourceName": "demo-instance"
    }
}

response = requests.post(url, json=payload)
print(f"Status: {response.status_code}")
print(f"Response: {response.text}")
