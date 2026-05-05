# Terraform Variables for GKE Cluster
# These variables allow customization of the cluster configuration

# GCP Project ID (required for API access)
variable "project_id" {
  description = "The GCP project ID where the GKE cluster will be created"
  type        = string
}

# Cluster name identifier
variable "cluster_name" {
  description = "The name of the GKE cluster"
  type        = string
}

# GCP region for cluster location
variable "region" {
  description = "The GCP region where the cluster will be created"
  type        = string
}

# Kubernetes version for the cluster
# Uses a version that supports autoscaling/v2 API
variable "kubernetes_version" {
  description = "The Kubernetes version for the GKE cluster (must support autoscaling/v2)"
  type        = string
  default     = "1.29"
}

# Machine type for node pool
# e2-medium provides a balanced choice for cost and performance
variable "machine_type" {
  description = "The machine type for nodes in the node pool"
  type        = string
  default     = "e2-medium"
}

# Initial number of nodes in the node pool
variable "node_count" {
  description = "The initial number of nodes in the node pool"
  type        = number
  default     = 1
}

# Enable horizontal pod autoscaling for the node pool
variable "enable_autoscaling" {
  description = "Whether to enable autoscaling for the node pool"
  type        = bool
  default     = true
}

# Minimum nodes for autoscaling
variable "min_node_count" {
  description = "Minimum number of nodes in the node pool when autoscaling is enabled"
  type        = number
  default     = 1
}

# Maximum nodes for autoscaling
variable "max_node_count" {
  description = "Maximum number of nodes in the node pool when autoscaling is enabled"
  type        = number
  default     = 3
}