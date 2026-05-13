# Task 12 Walkthrough - GKE & HPA Implementation

This document summarizes the execution and verification of Task 12: Managing Kubernetes Autoscaling on Google Cloud Platform.

## 🛠️ Execution Summary

1.  **GKE Cluster Provisioning:**
    *   Successfully initialized Terraform and provisioned the GKE cluster `task12-cluster` in `us-central1`.
    *   Configured Master Authorized Networks to allow access for verification.
2.  **Environment Setup:**
    *   Installed `gke-gcloud-auth-plugin` for secure `kubectl` access.
    *   Configured `kubectl` context to point to the GKE cluster.
3.  **Metrics Server Installation:**
    *   Deployed the Kubernetes Metrics Server to enable resource monitoring.
4.  **Application Deployment:**
    *   Deployed Nginx with 2 replicas, memory requests (128Mi), and limits (256Mi).
    *   Created a `ClusterIP` service (later upgraded to `LoadBalancer`).
5.  **HPA Configuration:**
    *   Applied HPA using `autoscaling/v2` with a target of 75% memory utilization.

## 📈 Autoscaling Validation Results

I performed a load test to verify that the HPA scales the deployment when memory usage exceeds the 75% threshold.

### 1. Initial State
*   **Replicas:** 2
*   **Memory Usage:** ~3% (per pod)
*   **HPA Status:** OK

### 2. Load Testing (Scale Up)
I patched the deployment to use a stress tool:
```bash
kubectl patch deployment nginx-deployment --patch '{"spec": {"template": {"spec": {"containers": [{"name": "nginx", "image": "polinux/stress", "command": ["/bin/sh", "-c", "stress --vm 1 --vm-bytes 150M --vm-hang 1"]}]}}}}'
```
*   **Observed Memory Usage:** ~118% of requested 128Mi.
*   **HPA Action:** Automatically scaled the deployment from **2 replicas to 4 replicas**.

### 3. Recovery (Scale Down)
I reverted the deployment to the original Nginx state:
*   **Replicas:** Scaled back down to **2 replicas** once memory usage dropped below the threshold.

## 🌐 External Access
The Nginx service has been exposed via a GCP LoadBalancer:
*   **External IP:** `34.135.236.198`
*   **Port:** 80

## ✅ Final Verification Checklist
- [x] GKE cluster created via Terraform
- [x] Metrics server installed and reporting
- [x] Deployment running with resource limits
- [x] HPA created and successfully tested scaling behavior
- [x] Service exposed via LoadBalancer

---
*Task 12 Completed Successfully.*
