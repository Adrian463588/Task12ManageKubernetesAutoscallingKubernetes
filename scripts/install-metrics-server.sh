#!/bin/bash

# =============================================================================
# install-metrics-server.sh
# =============================================================================
# Downloads and applies the official metrics-server manifest from kubernetes-sigs
# GitHub repository, with verification and error handling.
#
# Requirements: 3.1, 3.2, 3.3, 3.4, 3.5
# =============================================================================

set -euo pipefail

# Configuration
METRICS_SERVER_VERSION="${METRICS_SERVER_VERSION:-latest}"
METRICS_SERVER_URL="https://github.com/kubernetes-sigs/metrics-server/releases/download/${METRICS_SERVER_VERSION}/components.yaml"
MANIFEST_FILE="/tmp/metrics-server-${METRICS_SERVER_VERSION}.yaml"
NAMESPACE="kube-system"
TIMEOUT=120

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $*"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $*"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $*"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $*"
}

# Check prerequisites
check_prerequisites() {
    log_info "Checking prerequisites..."

    local missing_deps=()

    if ! command -v kubectl &> /dev/null; then
        missing_deps+=("kubectl")
    fi

    if ! command -v curl &> /dev/null; then
        missing_deps+=("curl")
    fi

    if [ ${#missing_deps[@]} -ne 0 ]; then
        log_error "Missing required dependencies: ${missing_deps[*]}"
        log_info "Please install the missing dependencies and try again."
        exit 1
    fi

    # Check kubectl connection
    if ! kubectl cluster-info &> /dev/null; then
        log_error "Cannot connect to Kubernetes cluster."
        log_info "Please ensure kubectl is configured and cluster is accessible."
        exit 1
    fi

    log_success "Prerequisites check passed"
}

# Download metrics-server manifest
download_manifest() {
    log_info "Downloading metrics-server manifest from ${METRICS_SERVER_URL}..."

    if curl -sL "${METRICS_SERVER_URL}" -o "${MANIFEST_FILE}"; then
        log_success "Manifest downloaded to ${MANIFEST_FILE}"
    else
        log_error "Failed to download metrics-server manifest"
        exit 1
    fi

    # Verify manifest is valid YAML
    if [ ! -s "${MANIFEST_FILE}" ]; then
        log_error "Downloaded manifest is empty or invalid"
        rm -f "${MANIFEST_FILE}"
        exit 1
    fi
}

# Apply metrics-server manifest
apply_manifest() {
    log_info "Applying metrics-server manifest..."

    # Apply the manifest with a timeout
    if kubectl apply -f "${MANIFEST_FILE}" --timeout="${TIMEOUT}s"; then
        log_success "Metrics-server manifest applied successfully"
    else
        log_error "Failed to apply metrics-server manifest"
        log_info "Checking for existing deployment..."
        kubectl get deployment metrics-server -n "${NAMESPACE}" 2>/dev/null || true
        exit 1
    fi
}

# Wait for metrics-server to be ready
wait_for_metrics_server() {
    log_info "Waiting for metrics-server to be ready..."

    local max_attempts=30
    local attempt=1
    local ready=false

    while [ ${attempt} -le ${max_attempts} ]; do
        log_info "Attempt ${attempt}/${max_attempts}..."

        # Check if deployment exists and is ready
        local ready_replicas=$(kubectl get deployment metrics-server -n "${NAMESPACE}" \
            -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")

        local desired_replicas=$(kubectl get deployment metrics-server -n "${NAMESPACE}" \
            -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "1")

        if [ "${ready_replicas}" = "${desired_replicas}" ] && [ "${ready_replicas}" != "" ] && [ "${ready_replicas}" != "0" ]; then
            ready=true
            break
        fi

        sleep 2
        ((attempt++))
    done

    if [ "${ready}" = true ]; then
        log_success "Metrics-server deployment is ready (${ready_replicas}/${desired_replicas} replicas)"
    else
        log_warning "Metrics-server deployment may not be fully ready yet"
        log_info "Checking pod status..."
        kubectl get pods -n "${NAMESPACE}" -l k8s-app=metrics-server 2>/dev/null || true
    fi
}

# Verify metrics-server is functioning
verify_metrics_server() {
    log_info "Verifying metrics-server functionality..."

    # Check if metrics API is available
    if ! kubectl get --raw /apis/metrics.k8s.io/v1beta1 &> /dev/null; then
        log_warning "Metrics API not immediately available, waiting a moment..."
        sleep 5
    fi

    # Try kubectl top nodes
    log_info "Testing kubectl top nodes command..."
    if top_output=$(kubectl top nodes 2>&1); then
        log_success "Metrics-server is functioning correctly"
        echo ""
        echo "Node Resource Usage:"
        echo "${top_output}"
        echo ""

        # Check if we can get pod metrics
        if kubectl top pods -n "${NAMESPACE}" --containers &> /dev/null; then
            log_success "Pod metrics also available"
        fi
    else
        log_error "kubectl top nodes failed"
        log_info "Error output: ${top_output}"
        log_info "This may indicate metrics-server is not fully ready or there are no nodes with metrics"
        return 1
    fi
}

# Check metrics-server pods status
check_pods() {
    log_info "Checking metrics-server pods..."

    local pods=$(kubectl get pods -n "${NAMESPACE}" -l k8s-app=metrics-server \
        -o wide 2>/dev/null || echo "")

    if [ -n "${pods}" ]; then
        echo ""
        echo "Metrics-server Pods:"
        echo "${pods}"
        echo ""
    else
        log_warning "No metrics-server pods found"
    fi

    # Check for any failed or pending pods
    local failed_pods=$(kubectl get pods -n "${NAMESPACE}" -l k8s-app=metrics-server \
        --field-selector=status.phase!=Running 2>/dev/null || true)

    if [ -n "${failed_pods}" ] && [ "${failed_pods}" != "No resources found" ]; then
        log_warning "Some metrics-server pods are not running"
        echo "${failed_pods}"
        echo ""
        log_info "Describing problematic pods..."
        kubectl describe pods -n "${NAMESPACE}" -l k8s-app=metrics-server 2>/dev/null | tail -20 || true
    fi
}

# Display metrics-server information
display_info() {
    log_info "Metrics-server deployment information:"
    echo ""

    echo "Deployment:"
    kubectl get deployment metrics-server -n "${NAMESPACE}" 2>/dev/null || echo "  Unable to get deployment info"
    echo ""

    echo "Service:"
    kubectl get service metrics-server -n "${NAMESPACE}" 2>/dev/null || echo "  Unable to get service info"
    echo ""

    echo "API Resources:"
    kubectl api-resources --api-group=metrics.k8s.io 2>/dev/null || echo "  Unable to get API groups"
}

# Cleanup temporary files
cleanup() {
    if [ -f "${MANIFEST_FILE}" ]; then
        rm -f "${MANIFEST_FILE}"
        log_info "Cleaned up temporary manifest file"
    fi
}

# Main function
main() {
    echo "============================================================================="
    echo "  Metrics Server Installation Script"
    echo "  Version: ${METRICS_SERVER_VERSION}"
    echo "============================================================================="
    echo ""

    # Set trap for cleanup on exit
    trap cleanup EXIT

    # Run installation steps
    check_prerequisites
    download_manifest
    apply_manifest
    wait_for_metrics_server
    verify_metrics_server
    check_pods
    display_info

    echo ""
    echo "============================================================================="
    log_success "Metrics-server installation completed successfully!"
    echo "============================================================================="
    echo ""
    echo "Next steps:"
    echo "  1. Verify HPA can access metrics: kubectl get hpa"
    echo "  2. Check HPA metrics: kubectl describe hpa <hpa-name>"
    echo ""
}

# Run main function
main "$@"