#!/bin/bash

echo "======================================"
echo " Kubernetes Deployment Script for Task 12"
echo "======================================"

# 1. Get credentials for the newly created GKE cluster
echo "[Step 1] Configuring kubectl credentials..."
# Replace <YOUR_CLUSTER_NAME>, <YOUR_REGION>, and <YOUR_PROJECT_ID> with your actual GCP details
gcloud container clusters get-credentials <YOUR_CLUSTER_NAME> --region <YOUR_REGION> --project <YOUR_PROJECT_ID>

# 2. Install metrics server (required for HPA)
echo "[Step 2] Installing Metrics Server..."
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml

# 3. Apply Kubernetes Manifests (Deployment, Service, HPA)
echo "[Step 3] Deploying Nginx Application and HPA..."
kubectl apply -f k8s/deployment.yaml
kubectl apply -f k8s/service.yaml
kubectl apply -f k8s/hpa.yaml

echo "Deployment complete! You can verify the HPA status by running: kubectl get hpa nginx-hpa -w"
