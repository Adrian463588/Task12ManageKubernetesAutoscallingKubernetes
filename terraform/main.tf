# GKE Cluster and Node Pool Configuration
# Provisions a GKE cluster with autoscaling/v2 support

# Enable required GCP APIs
# The container.googleapis.com API is required for GKE operations
resource "google_project_service" "container_api" {
  project = var.project_id
  service = "container.googleapis.com"

  timeouts {
    create = "30m"
    update = "40m"
  }

  # Prevent destroy to protect against accidental deletion
  disable_dependent_services = false
  disable_on_destroy         = false
}

# GKE Cluster Resource
# Creates the Kubernetes control plane with remove_default_node_pool = true
# to allow custom node pool configuration
resource "google_container_cluster" "primary" {
  name     = var.cluster_name
  location = var.region

  # Remove default node pool to use custom configuration
  remove_default_node_pool = true

  # Initial Kubernetes version for autoscaling/v2 API support
  # Version 1.29+ supports the latest HPA features
  initial_node_version = var.kubernetes_version

  # Enable network policy for security
  network_policy {
    enabled = true
  }

  # Enable IP alias for pod networking
  ip_allocation_policy {
    cluster_ipv4_cidr_block  = "/16"
    services_ipv4_cidr_block = "/22"
  }

  # Addons configuration
  addons_config {
    # Enable horizontal pod autoscaling addon
    horizontal_pod_autoscaling {
      disabled = false
    }

    # Enable HTTP load balancing
    http_load_balancing {
      disabled = false
    }
  }

  # Master authorized networks for security
  master_authorized_networks_config {
    # Allow access from any network (for development)
    # In production, restrict to specific CIDR ranges
    dynamic "cidr_blocks" {
      for_each = var.master_authorized_networks
      content {
        cidr_block   = cidr_blocks.value.cidr_block
        display_name = cidr_blocks.value.display_name
      }
    }
  }

  # Timeouts for cluster operations
  timeouts {
    create = "45m"
    update = "60m"
    delete = "30m"
  }

  # Dependency on container API being enabled
  depends_on = [google_project_service.container_api]
}

# Custom Node Pool Resource
# Creates a node pool with e2-medium machine type
# Supports autoscaling for dynamic workload management
resource "google_container_node_pool" "primary_nodes" {
  name       = "${var.cluster_name}-node-pool"
  location   = var.region
  cluster    = google_container_cluster.primary.name

  # Node count configuration
  initial_node_count = var.node_count

  # Machine type for the nodes
  # e2-medium provides 2 vCPU and 4GB memory per node
  machine_type = var.machine_type

  # Disk configuration for nodes
  disk_type    = "pd-standard"
  disk_size_gb = 100

  # Autoscaling configuration
  autoscaling {
    enabled      = var.enable_autoscaling
    min_node_count = var.min_node_count
    max_node_count = var.max_node_count
  }

  # Management configuration for node lifecycle
  management {
    auto_repair  = true
    auto_upgrade = true
  }

  # Node configuration
  node_config {
    # OAuth scopes for node access
    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform",
      "https://www.googleapis.com/auth/logging.write",
      "https://www.googleapis.com/auth/monitoring",
      "https://www.googleapis.com/auth/devstorage.read_only",
    ]

    # Labels for resource identification
    labels = {
      environment = "development"
      workload    = "nginx-autoscaling"
    }

    # Resource labels for cost allocation
    resource_labels = {
      managed_by = "terraform"
      project    = var.cluster_name
    }

    # Enable gke-encryption for data at rest
    encryption_config {
      kms_key_name = var.kms_key_name
    }
  }

  # Timeouts for node pool operations
  timeouts {
    create = "30m"
    update = "45m"
    delete = "30m"
  }

  # Dependency on cluster creation
  depends_on = [google_container_cluster.primary]
}

# Optional: KMS key for encryption (if provided)
variable "kms_key_name" {
  description = "The KMS key name for encrypting node disks (optional)"
  type        = string
  default     = null
}

# Optional: Master authorized networks configuration
variable "master_authorized_networks" {
  description = "List of CIDR blocks for master authorized networks"
  type = list(object({
    cidr_block   = string
    display_name = string
  }))
  default = []
}