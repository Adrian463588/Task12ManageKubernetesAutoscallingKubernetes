# Kubernetes Horizontal Pod Autoscaler (HPA) with Memory-Based Scaling

This project demonstrates how to automatically provision a Kubernetes cluster (specifically GKE on GCP) using Terraform, and deploy a scalable Nginx application. The application utilizes the Horizontal Pod Autoscaler (HPA) configured to scale based on memory utilization. 

*Note: While this guide uses GCP/GKE commands for cluster provisioning, the Kubernetes deployment and HPA mechanisms are platform-agnostic and can be applied to any Kubernetes cluster (AWS EKS, Azure AKS, on-prem, etc.) as long as the Metrics Server is installed.*

## 🎯 Objectives
- **Provision Infrastructure:** Use Terraform to create a Kubernetes cluster and node pool.
- **Deploy Application:** Run a deployment with a minimum of 2 replicas and defined memory requests/limits.
- **Configure HPA:** Set up memory-based autoscaling (Target: 75%, Min Replicas: 2, Max Replicas: 5).
- **Metrics Server:** Ensure Kubernetes metrics-server is installed to provide resource metrics.
- **Validate Autoscaling:** Simulate memory load and verify both Scale-Up and Scale-Down (Cooldown) behaviors.

## 🏗️ Architecture Overview

- **Cloud Provider → Kubernetes Cluster:** The foundational infrastructure.
- **Kubernetes Deployment:** The workload running on the cluster (Normal Nginx vs Stress testing container).
- **Kubernetes HPA:** Automatically scales the deployment based on memory usage.
- **Metrics Server:** The resource metrics provider that HPA relies on.

## 📁 Project Structure

```bash
.
├── terraform/                  # Infrastructure as Code
│   ├── main.tf
│   ├── provider.tf
│   ├── variables.tf
│   └── outputs.tf
├── k8s/                        # Kubernetes Manifests
│   ├── deployment-prod.yaml    # Normal workload (Nginx)
│   ├── deployment.yaml         # Stress load workload (polinux/stress)
│   ├── hpa.yaml                # Autoscaling rules
│   └── service.yaml            # LoadBalancer/ClusterIP
├── img/                        # Documentation images
└── scripts/                    # Automation scripts
    ├── install-metrics-server.sh
    ├── deploy-k8s.sh
    └── validate-deployment.sh
```

---

## 🚀 Step-by-Step Execution Guide

### Step 1: Provision Kubernetes Cluster
Initialize and apply the Terraform configuration to provision the cluster (GKE example):
```bash
cd terraform
terraform init
terraform plan
terraform apply -auto-approve
cd ..
```

### Step 2: Configure kubectl Access
Connect your local terminal to the newly created cluster. 
*(For GCP GKE)*:
```bash
gcloud container clusters get-credentials <cluster-name> --region <region>
```
*(For AWS EKS)*: `aws eks update-kubeconfig --name <cluster-name> --region <region>`  
*(For Azure AKS)*: `az aks get-credentials --resource-group <resource-group> --name <cluster-name>`

### Step 3: Install Metrics Server
Metrics server is **mandatory** for HPA to monitor CPU/Memory usage.
```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
```

### Step 4: Deploy Normal Workload (Nginx)
Apply the base production Kubernetes manifests (Nginx with low memory footprint):
```bash
kubectl apply -f k8s/deployment-prod.yaml
kubectl apply -f k8s/service.yaml
kubectl apply -f k8s/hpa.yaml
```

**Verifikasi Deployment:**  
Pastikan pod berjalan normal dan HPA berhasil membaca metrik awal (biasanya berkisar di angka kecil seperti 3% - 5%).
![Verifikasi Deployment](img/VerifikasiDeployment.png)
![Verifikasi Deployment 2](img/VerifikasiDeployment2.png)
![Normal Command](img/cmdNormal.png)

---

### Step 5: Test Autoscaling (Scale-Up)
To verify that HPA works, we need to simulate a heavy memory load. We do this by applying a modified deployment that uses the `polinux/stress` image. This container is configured via `args` to aggressively consume 150MB of memory upon startup.

Because our memory request limit in `deployment.yaml` is 128Mi, consuming 150MB will push the utilization to ~117% (which is way above our 75% HPA target).

1. **Apply the Stress Load:**
   ```bash
   kubectl apply -f k8s/deployment.yaml
   ```

2. **Monitor the Scale-Up Process:**
   Watch the HPA react in real-time:
   ```bash
   kubectl get hpa nginx-hpa -w
   ```
   *You will see the target percentage spike (e.g., `118%/75%`), and Kubernetes will automatically increase the `REPLICAS` from 2 to maximum 5.*

![Load Naik](img/normalkeStress.png)
![Stress Load](img/cmdStress.png)

---

### Step 6: Test Recovery & Cooldown (Scale-Down)
A robust DevOps pipeline must also verify that the system scales down when the traffic drops to save costs.

1. **Remove the Load (Revert to Normal Nginx):**
   ```bash
   kubectl apply -f k8s/deployment-prod.yaml
   ```

2. **Monitor the Scale-Down Process:**
   ```bash
   kubectl get hpa nginx-hpa -w
   ```
   *You will notice the `TARGETS` percentage drop back to ~4%. However, the `REPLICAS` will remain at 5 for a while.*
   
   **Why? (The Stabilization Window):** Kubernetes implements a default 5-minute cooldown period (`ScaleDownStabilized`). This prevents "thrashing" (rapidly creating and destroying pods if traffic fluctuates by the second). After exactly 5 minutes of sustained low usage, the replicas will cleanly drop back to 2.

![Load Turun](img/Stresskenormal.png)
![Normal Load](img/StresskeNormal2.png)

## 📝 Best Practices
- **Define Requests & Limits:** Always explicitly define memory requests and limits in your deployments. HPA requires memory requests to calculate the target utilization percentage.
- **Understand the Cooldown:** Do not panic if pods don't terminate immediately when load drops. Let the 5-minute stabilization window do its job to maintain cluster stability.
- **Autoscaling API:** Use `autoscaling/v2` API version for HPA which provides better flexibility and supports multiple metrics.