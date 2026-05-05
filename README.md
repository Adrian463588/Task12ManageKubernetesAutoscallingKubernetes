# Kubernetes Horizontal Pod Autoscaler (HPA) with Memory-Based Scaling on GCP

This project demonstrates how to automatically provision a Google Kubernetes Engine (GKE) cluster on GCP using Terraform, and deploy a scalable Nginx application. The application utilizes the Horizontal Pod Autoscaler (HPA) configured to scale based on memory utilization.

## 🎯 Objectives
- **Provision Infrastructure:** Use Terraform to create a GKE cluster and node pool.
- **Deploy Application:** Run an Nginx deployment with minimum 2 replicas and defined memory requests/limits.
- **Configure HPA:** Set up memory-based autoscaling (Target: 75%, Min Replicas: 2, Max Replicas: 5).
- **Metrics Server:** Ensure Kubernetes metrics-server is installed to provide resource metrics.
- **Validate Autoscaling:** Simulate memory load and verify the scaling behavior.

## 🏗️ Architecture Overview

- **GCP → GKE Cluster:** The foundational Kubernetes infrastructure.
- **Kubernetes Deployment (Nginx):** The workload running on the cluster.
- **Kubernetes HPA:** Automatically scales the Nginx deployment based on memory usage.
- **Metrics Server:** The resource metrics provider that HPA relies on.

## 📁 Project Structure

```bash
.
├── terraform/
│   ├── main.tf
│   ├── provider.tf
│   ├── variables.tf
│   └── outputs.tf
├── k8s/
│   ├── deployment.yaml
│   ├── hpa.yaml
│   └── service.yaml
└── scripts/
    ├── install-metrics-server.sh
    └── validate-deployment.sh
```

## 🚀 Execution Guide

### Step 1: Provision GKE Cluster
Initialize and apply the Terraform configuration to provision the GKE cluster:
```bash
cd terraform
terraform init
terraform plan
terraform apply -auto-approve
```

### Step 2: Configure kubectl Access
Connect to your newly created cluster:
```bash
gcloud container clusters get-credentials <cluster-name> --region <region>
```

### Step 3: Install Metrics Server
Metrics server is required for HPA to monitor memory usage. You can use the provided script or install it manually:
```bash
./scripts/install-metrics-server.sh
# OR manually:
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
```

### Step 4: Deploy Nginx Application and HPA
Apply the Kubernetes manifests for the deployment, service, and HPA:
```bash
kubectl apply -f k8s/deployment.yaml
kubectl apply -f k8s/service.yaml
kubectl apply -f k8s/hpa.yaml
```

### Step 5: Validation
Check if the HPA is active and reading metrics:
```bash
kubectl get hpa -w
```
You can also run the provided validation script:
```bash
./scripts/validate-deployment.sh
```

### Step 6: Load Testing
To test the autoscaling, you can simulate memory load:
```bash
kubectl run stress --image=polinux/stress --restart=Never -- \
  /bin/sh -c "stress --vm 1 --vm-bytes 150M --vm-hang 1"
```
Monitor the HPA to see the pod count increase as memory usage exceeds 75%.

## 📝 Best Practices
- **Define Requests & Limits:** Always explicitly define memory requests and limits in your deployments. HPA requires memory requests to calculate the target utilization percentage.
- **Autoscaling API:** Use `autoscaling/v2` API version for HPA which provides better flexibility and supports multiple metrics.
- **Monitor Behavior:** Observe autoscaling trends over time to fine-tune your limits and targets.