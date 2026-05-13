# Terraform Outputs for GKE Cluster
# These outputs provide cluster information and kubectl configuration

# Cluster name output
output "cluster_name" {
  description = "The name of the GKE cluster"
  value       = google_container_cluster.primary.name
}

# Cluster region/location output
output "region" {
  description = "The GCP region where the cluster is located"
  value       = google_container_cluster.primary.location
}

# Cluster endpoint (API server address)
output "cluster_endpoint" {
  description = "The endpoint of the GKE cluster API server"
  value       = google_container_cluster.primary.endpoint
  sensitive   = true
}

# Cluster CA certificate for kubectl authentication
output "cluster_ca_certificate" {
  description = "The CA certificate for the GKE cluster"
  value       = google_container_cluster.primary.master_auth.0.cluster_ca_certificate
  sensitive   = true
}

# Kubernetes version of the cluster
output "kubernetes_version" {
  description = "The Kubernetes version of the GKE cluster"
  value       = google_container_cluster.primary.master_version
}

# Node pool name
output "node_pool_name" {
  description = "The name of the primary node pool"
  value       = google_container_node_pool.primary_nodes.name
}



# Number of nodes in the pool
output "node_count" {
  description = "The initial number of nodes in the node pool"
  value       = google_container_node_pool.primary_nodes.initial_node_count
}

# Minimum nodes (autoscaling)
output "min_node_count" {
  description = "Minimum number of nodes when autoscaling is enabled"
  value       = google_container_node_pool.primary_nodes.autoscaling[0].min_node_count
}

# Maximum nodes (autoscaling)
output "max_node_count" {
  description = "Maximum number of nodes when autoscaling is enabled"
  value       = google_container_node_pool.primary_nodes.autoscaling[0].max_node_count
}