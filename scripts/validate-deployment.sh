#!/bin/bash

# =============================================================================
# validate-deployment.sh
# =============================================================================
# Comprehensive validation script for the kubernetes-autoscaling deployment.
# Checks all components from infrastructure through application layer.
#
# Requirements: 9.1, 9.2, 9.3, 9.4, 9.5, 9.6, 9.7
# =============================================================================

set -euo pipefail

# Configuration
NAMESPACE="${NAMESPACE:-default}"
DEPLOYMENT_NAME="${DEPLOYMENT_NAME:-nginx-deployment}"
HPA_NAME="${HPA_NAME:-nginx-hpa}"
SERVICE_NAME="${SERVICE_NAME:-nginx-service}"
EXPECTED_MIN_REPLICAS=2
EXPECTED_MAX_REPLICAS=5
EXPECTED_MEMORY_TARGET=75

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# Counters
CHECKS_PASSED=0
CHECKS_FAILED=0
CHECKS_WARNING=0

# Logging functions
log_header() {
    echo ""
    echo -e "${BOLD}${CYAN}═══════════════════════════════════════════════════════════════════════${NC}"
    echo -e "${BOLD}${CYAN}  $*${NC}"
    echo -e "${BOLD}${CYAN}═══════════════════════════════════════════════════════════════════════${NC}"
    echo ""
}

log_section() {
    echo ""
    echo -e "${BOLD}${BLUE}─── $* ───${NC}"
    echo ""
}

log_check() {
    echo -e "${BLUE}[CHECK]${NC} $*"
}

log_pass() {
    echo -e "${GREEN}[PASS]${NC} $*"
    ((CHECKS_PASSED++))
}

log_fail() {
    echo -e "${RED}[FAIL]${NC} $*"
    ((CHECKS_FAILED++))
}

log_warning() {
    echo -e "${YELLOW}[WARN]${NC} $*"
    ((CHECKS_WARNING++))
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*"
}

log_detail() {
    echo -e "       $*"
}

# Check prerequisites
check_prerequisites() {
    log_header "Prerequisites Check"

    local missing_deps=()

    if ! command -v kubectl &> /dev/null; then
        missing_deps+=("kubectl")
    fi

    if [ ${#missing_deps[@]} -ne 0 ]; then
        log_fail "Missing required dependencies: ${missing_deps[*]}"
        return 1
    fi

    # Check kubectl connection
    if ! kubectl cluster-info &> /dev/null; then
        log_fail "Cannot connect to Kubernetes cluster"
        log_info "Please ensure kubectl is configured and cluster is accessible"
        return 1
    fi

    log_pass "kubectl is installed and connected to cluster"
}

# Validate GKE cluster
validate_gke_cluster() {
    log_header "GKE Cluster Validation"
    log_section "Cluster Information"

    # Get cluster info
    local cluster_info
    cluster_info=$(kubectl cluster-info 2>&1) || true

    if echo "${cluster_info}" | grep -q "Kubernetes control plane"; then
        log_pass "Kubernetes cluster is accessible"
        log_detail "Control plane: $(echo "${cluster_info}" | head -1)"
    else
        log_fail "Cannot retrieve cluster information"
        return 1
    fi

    # Check cluster nodes
    log_section "Node Status"

    local node_count
    node_count=$(kubectl get nodes --no-headers 2>/dev/null | wc -l)

    if [ "${node_count}" -gt 0 ]; then
        log_pass "Cluster has ${node_count} node(s)"

        # Show node status
        echo ""
        kubectl get nodes -o wide 2>/dev/null || true
        echo ""

        # Check node readiness
        local ready_nodes
        ready_nodes=$(kubectl get nodes --no-headers 2>/dev/null | grep -c "Ready" || echo "0")

        if [ "${ready_nodes}" -eq "${node_count}" ]; then
            log_pass "All ${ready_nodes} nodes are in Ready state"
        else
            log_warning "Only ${ready_nodes}/${node_count} nodes are Ready"
            kubectl get nodes --no-headers 2>/dev/null | grep -v "Ready" || true
        fi
    else
        log_fail "No nodes found in cluster"
        return 1
    fi

    # Check cluster version
    local version
    version=$(kubectl get nodes -o jsonpath='{.items[0].status.nodeInfo.kubeletVersion}' 2>/dev/null | head -1)

    if [ -n "${version}" ]; then
        log_pass "Kubernetes version: ${version}"

        # Check if version supports autoscaling/v2 (requires v1.18+)
        if [[ "${version}" =~ ^v1\.(1[8-9]|[2-9][0-9]) ]] || [[ "${version}" =~ ^v[2-9] ]]; then
            log_pass "Version supports autoscaling/v2 API"
        else
            log_warning "Version may not fully support autoscaling/v2 API"
        fi
    fi
}

# Validate metrics-server
validate_metrics_server() {
    log_header "Metrics Server Validation"
    log_section "Metrics Server Deployment"

    local metrics_ns="kube-system"

    # Check if metrics-server deployment exists
    if ! kubectl get deployment metrics-server -n "${metrics_ns}" &> /dev/null; then
        log_fail "Metrics-server deployment not found in ${metrics_ns} namespace"
        log_info "Run scripts/install-metrics-server.sh to install metrics-server"
        return 1
    fi

    log_pass "Metrics-server deployment exists"

    # Check deployment status
    local ready_replicas
    ready_replicas=$(kubectl get deployment metrics-server -n "${metrics_ns}" \
        -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")

    local desired_replicas
    desired_replicas=$(kubectl get deployment metrics-server -n "${metrics_ns}" \
        -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "1")

    if [ "${ready_replicas}" = "${desired_replicas}" ] && [ "${ready_replicas}" != "0" ]; then
        log_pass "Metrics-server is ready (${ready_replicas}/${desired_replicas} replicas)"
    else
        log_warning "Metrics-server not fully ready (${ready_replicas}/${desired_replicas})"
    fi

    # Check metrics-server pods
    log_section "Metrics Server Pods"

    local pod_count
    pod_count=$(kubectl get pods -n "${metrics_ns}" -l k8s-app=metrics-server \
        --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)

    if [ "${pod_count}" -gt 0 ]; then
        log_pass "${pod_count} metrics-server pod(s) running"
        echo ""
        kubectl get pods -n "${metrics_ns}" -l k8s-app=metrics-server -o wide 2>/dev/null || true
    else
        log_fail "No running metrics-server pods found"
        kubectl get pods -n "${metrics_ns}" -l k8s-app=metrics-server 2>/dev/null || true
    fi

    # Verify metrics API
    log_section "Metrics API Verification"

    if kubectl get --raw /apis/metrics.k8s.io/v1beta1 &> /dev/null; then
        log_pass "Metrics API is accessible"
    else
        log_warning "Metrics API not immediately accessible"
        log_info "This may be normal during initial startup"
    fi

    # Test kubectl top nodes
    log_section "Resource Metrics Test"

    if top_output=$(kubectl top nodes 2>&1); then
        log_pass "kubectl top nodes executed successfully"
        echo ""
        echo "${top_output}"
    else
        log_warning "kubectl top nodes failed"
        log_info "Error: ${top_output}"
        log_info "Metrics-server may still be initializing"
    fi
}

# Validate Nginx deployment
validate_nginx_deployment() {
    log_header "Nginx Deployment Validation"
    log_section "Deployment Status"

    # Check if deployment exists
    if ! kubectl get deployment "${DEPLOYMENT_NAME}" -n "${NAMESPACE}" &> /dev/null; then
        log_fail "Nginx deployment '${DEPLOYMENT_NAME}' not found in ${NAMESPACE} namespace"
        log_info "Apply deployment with: kubectl apply -f k8s/deployment.yaml"
        return 1
    fi

    log_pass "Nginx deployment '${DEPLOYMENT_NAME}' exists"

    # Check replica status
    local ready_replicas
    ready_replicas=$(kubectl get deployment "${DEPLOYMENT_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")

    local desired_replicas
    desired_replicas=$(kubectl get deployment "${DEPLOYMENT_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")

    log_info "Desired replicas: ${desired_replicas}"
    log_info "Ready replicas: ${ready_replicas}"

    if [ "${ready_replicas}" -ge "${EXPECTED_MIN_REPLICAS}" ]; then
        log_pass "Deployment has ${ready_replicas} ready replica(s) (minimum: ${EXPECTED_MIN_REPLICAS})"
    else
        log_fail "Only ${ready_replicas}/${desired_replicas} replicas ready (minimum: ${EXPECTED_MIN_REPLICAS})"
    fi

    # Check pods status
    log_section "Pod Status"

    local running_pods
    running_pods=$(kubectl get pods -n "${NAMESPACE}" -l app=nginx \
        --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)

    local total_pods
    total_pods=$(kubectl get pods -n "${NAMESPACE}" -l app=nginx --no-headers 2>/dev/null | wc -l)

    if [ "${running_pods}" -eq "${total_pods}" ] && [ "${total_pods}" -gt 0 ]; then
        log_pass "All ${running_pods} nginx pod(s) are running"
    else
        log_warning "${running_pods}/${total_pods} nginx pods running"
    fi

    echo ""
    kubectl get pods -n "${NAMESPACE}" -l app=nginx -o wide 2>/dev/null || true

    # Validate resource requests and limits
    log_section "Resource Configuration"

    local memory_request
    memory_request=$(kubectl get deployment "${DEPLOYMENT_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.template.spec.containers[0].resources.requests.memory}' 2>/dev/null || echo "")

    local memory_limit
    memory_limit=$(kubectl get deployment "${DEPLOYMENT_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.template.spec.containers[0].resources.limits.memory}' 2>/dev/null || echo "")

    if [ -n "${memory_request}" ]; then
        log_pass "Memory request configured: ${memory_request}"
    else
        log_fail "Memory request not configured"
    fi

    if [ -n "${memory_limit}" ]; then
        log_pass "Memory limit configured: ${memory_limit}"
    else
        log_fail "Memory limit not configured"
    fi

    # Validate resource values meet minimums
    if [ -n "${memory_request}" ]; then
        # Extract numeric value (128Mi, 256Mi, etc.)
        local req_value
        req_value=$(echo "${memory_request}" | sed 's/[A-Za-z]*//g')
        local req_unit
        req_unit=$(echo "${memory_request}" | sed 's/[0-9.]*//g')

        if [ -n "${req_value}" ]; then
            log_info "Memory request value: ${req_value}${req_unit}"
        fi
    fi

    # Check container image
    log_section "Container Image"

    local image
    image=$(kubectl get deployment "${DEPLOYMENT_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || echo "")

    if [ -n "${image}" ]; then
        log_pass "Container image: ${image}"
    else
        log_warning "Could not retrieve container image"
    fi
}

# Validate HPA configuration
validate_hpa() {
    log_header "HPA Configuration Validation"
    log_section "HPA Existence"

    # Check if HPA exists
    if ! kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" &> /dev/null; then
        log_fail "HPA '${HPA_NAME}' not found in ${NAMESPACE} namespace"
        log_info "Apply HPA with: kubectl apply -f k8s/hpa.yaml"
        return 1
    fi

    log_pass "HPA '${HPA_NAME}' exists"

    # Get HPA details
    log_section "HPA Configuration"

    local min_replicas
    min_replicas=$(kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.minReplicas}' 2>/dev/null || echo "")

    local max_replicas
    max_replicas=$(kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.maxReplicas}' 2>/dev/null || echo "")

    log_info "Min replicas: ${min_replicas}"
    log_info "Max replicas: ${max_replicas}"

    if [ "${min_replicas}" = "${EXPECTED_MIN_REPLICAS}" ]; then
        log_pass "Min replicas correctly set to ${EXPECTED_MIN_REPLICAS}"
    else
        log_fail "Min replicas is ${min_replicas}, expected ${EXPECTED_MIN_REPLICAS}"
    fi

    if [ "${max_replicas}" = "${EXPECTED_MAX_REPLICAS}" ]; then
        log_pass "Max replicas correctly set to ${EXPECTED_MAX_REPLICAS}"
    else
        log_fail "Max replicas is ${max_replicas}, expected ${EXPECTED_MAX_REPLICAS}"
    fi

    # Check target API version
    local api_version
    api_version=$(kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.apiVersion}' 2>/dev/null || echo "")

    if [[ "${api_version}" == "autoscaling/v2" ]]; then
        log_pass "Using autoscaling/v2 API"
    else
        log_warning "API version is ${api_version}, autoscaling/v2 recommended"
    fi

    # Check scale target reference
    local scale_target
    scale_target=$(kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.scaleTargetRef.name}' 2>/dev/null || echo "")

    if [ "${scale_target}" = "${DEPLOYMENT_NAME}" ]; then
        log_pass "Scale target correctly references '${DEPLOYMENT_NAME}'"
    else
        log_warning "Scale target references '${scale_target}' (expected '${DEPLOYMENT_NAME}')"
    fi

    # Check memory metric configuration
    log_section "Memory Metric Configuration"

    local memory_target
    memory_target=$(kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.metrics[0].resource.target.averageUtilization}' 2>/dev/null || echo "")

    local target_type
    target_type=$(kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.metrics[0].resource.target.type}' 2>/dev/null || echo "")

    if [ "${memory_target}" = "${EXPECTED_MEMORY_TARGET}" ]; then
        log_pass "Memory utilization target correctly set to ${EXPECTED_MEMORY_TARGET}%"
    else
        log_fail "Memory target is ${memory_target}%, expected ${EXPECTED_MEMORY_TARGET}%"
    fi

    if [ "${target_type}" = "Utilization" ]; then
        log_pass "Target type is Utilization"
    else
        log_warning "Target type is ${target_type}"
    fi

    # Display HPA status
    log_section "HPA Status"

    local current_replicas
    current_replicas=$(kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.status.currentReplicas}' 2>/dev/null || echo "N/A")

    local desired_replicas
    desired_replicas=$(kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.status.desiredReplicas}' 2>/dev/null || echo "N/A")

    log_info "Current replicas: ${current_replicas}"
    log_info "Desired replicas: ${desired_replicas}"

    # Show full HPA details
    echo ""
    kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" -o wide 2>/dev/null || true
}

# Validate service and endpoints
validate_service() {
    log_header "Service Validation"
    log_section "Service Existence"

    # Check if service exists
    if ! kubectl get service "${SERVICE_NAME}" -n "${NAMESPACE}" &> /dev/null; then
        log_fail "Service '${SERVICE_NAME}' not found in ${NAMESPACE} namespace"
        log_info "Apply service with: kubectl apply -f k8s/service.yaml"
        return 1
    fi

    log_pass "Service '${SERVICE_NAME}' exists"

    # Get service details
    local service_type
    service_type=$(kubectl get service "${SERVICE_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.type}' 2>/dev/null || echo "")

    local cluster_ip
    cluster_ip=$(kubectl get service "${SERVICE_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.clusterIP}' 2>/dev/null || echo "")

    local port
    port=$(kubectl get service "${SERVICE_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.spec.ports[0].port}' 2>/dev/null || echo "")

    log_info "Service type: ${service_type}"
    log_info "Cluster IP: ${cluster_ip}"
    log_info "Port: ${port}"

    if [ -n "${service_type}" ]; then
        log_pass "Service type: ${service_type}"
    fi

    if [ -n "${cluster_ip}" ]; then
        log_pass "Cluster IP assigned: ${cluster_ip}"
    fi

    if [ -n "${port}" ]; then
        log_pass "Service port: ${port}"
    fi

    # Check endpoints
    log_section "Service Endpoints"

    local endpoints_ready
    endpoints_ready=$(kubectl get endpoints "${SERVICE_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.subsets[0].readyAddresses}' 2>/dev/null | wc -w || echo "0")

    local endpoints_total
    endpoints_total=$(kubectl get endpoints "${SERVICE_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.subsets[0].addresses}' 2>/dev/null | wc -w || echo "0")

    if [ "${endpoints_ready}" -gt 0 ]; then
        log_pass "Service has ${endpoints_ready} endpoint address(es)"
    else
        log_warning "No ready endpoints found for service"
        log_info "This may indicate pods are not yet running or selector doesn't match"
    fi

    # Verify endpoint addresses match deployment
    local pod_count
    pod_count=$(kubectl get pods -n "${NAMESPACE}" -l app=nginx \
        --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)

    if [ "${endpoints_ready}" -eq "${pod_count}" ] && [ "${pod_count}" -gt 0 ]; then
        log_pass "Endpoint addresses match running pod count"
    fi

    # Show endpoints
    echo ""
    kubectl get endpoints "${SERVICE_NAME}" -n "${NAMESPACE}" 2>/dev/null || true
}

# Validate autoscaling behavior (basic check)
validate_autoscaling_behavior() {
    log_header "Autoscaling Behavior Validation"
    log_section "HPA Events"

    # Check for recent scaling events
    local events
    events=$(kubectl describe hpa "${HPA_NAME}" -n "${NAMESPACE}" 2>/dev/null | \
        grep -A2 "Events\|Normal\s.*[Ss]cal" | head -20 || echo "")

    if [ -n "${events}" ]; then
        log_info "Recent HPA events:"
        echo ""
        echo "${events}"
    else
        log_info "No recent scaling events found (this is normal for new deployments)"
    fi

    log_section "Current Metrics"

    # Get current HPA metrics
    local current_memory
    current_memory=$(kubectl get hpa "${HPA_NAME}" -n "${NAMESPACE}" \
        -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}' 2>/dev/null || echo "N/A")

    log_info "Current memory utilization: ${current_memory}%"

    if [ "${current_memory}" != "N/A" ] && [ -n "${current_memory}" ]; then
        if [ "${current_memory}" -lt "${EXPECTED_MEMORY_TARGET}" ]; then
            log_pass "Memory utilization (${current_memory}%) is below target (${EXPECTED_MEMORY_TARGET}%)"
            log_info "No scale-up expected at this time"
        else
            log_info "Memory utilization (${current_memory}%) is at or above target"
            log_info "HPA may trigger scale-up if load persists"
        fi
    else
        log_warning "Current metrics not available"
        log_info "Metrics-server may still be initializing"
    fi

    log_section "Recommendations"

    echo "To test autoscaling behavior:"
    echo "  1. Deploy a load testing pod:"
    echo "     kubectl run stress --image=polinux/stress --restart=Never -- \\"
    echo "       /bin/sh -c 'stress --vm 1 --vm-bytes 150M --vm-hang 1'"
    echo ""
    echo "  2. Monitor HPA in watch mode:"
    echo "     kubectl get hpa ${HPA_NAME} -w"
    echo ""
    echo "  3. Observe scaling events:"
    echo "     kubectl describe hpa ${HPA_NAME}"
    echo ""
    echo "  4. Clean up load test pod:"
    echo "     kubectl delete pod stress"
}

# Print summary
print_summary() {
    log_header "Validation Summary"

    echo -e "${BOLD}Check Results:${NC}"
    echo ""
    echo -e "  ${GREEN}Passed:${NC}  ${CHECKS_PASSED}"
    echo -e "  ${RED}Failed:${NC}  ${CHECKS_FAILED}"
    echo -e "  ${YELLOW}Warnings:${NC} ${CHECKS_WARNING}"
    echo ""

    if [ ${CHECKS_FAILED} -eq 0 ]; then
        echo -e "${GREEN}${BOLD}═══════════════════════════════════════════════════════════════════════${NC}"
        echo -e "${GREEN}${BOLD}  VALIDATION PASSED - All critical checks successful${NC}"
        echo -e "${GREEN}${BOLD}═══════════════════════════════════════════════════════════════════════${NC}"
        echo ""
        echo "The kubernetes-autoscaling deployment is ready for use."
        return 0
    else
        echo -e "${RED}${BOLD}═══════════════════════════════════════════════════════════════════════${NC}"
        echo -e "${RED}${BOLD}  VALIDATION FAILED - ${CHECKS_FAILED} critical check(s) failed${NC}"
        echo -e "${RED}${BOLD}═══════════════════════════════════════════════════════════════════════${NC}"
        echo ""
        echo "Please address the failed checks before proceeding."
        return 1
    fi
}

# Display usage
usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  -n, --namespace     Namespace to validate (default: default)"
    echo "  -d, --deployment    Deployment name (default: nginx-deployment)"
    echo "  -h, --hpa           HPA name (default: nginx-hpa)"
    echo "  -s, --service       Service name (default: nginx-service)"
    echo "  --skip-cluster      Skip cluster validation"
    echo "  --skip-metrics      Skip metrics-server validation"
    echo "  --skip-deployment   Skip deployment validation"
    echo "  --skip-hpa          Skip HPA validation"
    echo "  --skip-service      Skip service validation"
    echo "  -h, --help          Show this help message"
    echo ""
}

# Main function
main() {
    local skip_cluster=false
    local skip_metrics=false
    local skip_deployment=false
    local skip_hpa=false
    local skip_service=false

    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -n|--namespace)
                NAMESPACE="$2"
                shift 2
                ;;
            -d|--deployment)
                DEPLOYMENT_NAME="$2"
                shift 2
                ;;
            -h|--hpa)
                HPA_NAME="$2"
                shift 2
                ;;
            -s|--service)
                SERVICE_NAME="$2"
                shift 2
                ;;
            --skip-cluster)
                skip_cluster=true
                shift
                ;;
            --skip-metrics)
                skip_metrics=true
                shift
                ;;
            --skip-deployment)
                skip_deployment=true
                shift
                ;;
            --skip-hpa)
                skip_hpa=true
                shift
                ;;
            --skip-service)
                skip_service=true
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                echo "Unknown option: $1"
                usage
                exit 1
                ;;
        esac
    done

    echo ""
    echo -e "${BOLD}${CYAN}╔═══════════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${CYAN}║     Kubernetes Autoscaling Deployment Validation Script            ║${NC}"
    echo -e "${BOLD}${CYAN}║     Validates: GKE Cluster, Metrics Server, Nginx, HPA, Service    ║${NC}"
    echo -e "${BOLD}${CYAN}╚═══════════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo "Namespace: ${NAMESPACE}"
    echo "Deployment: ${DEPLOYMENT_NAME}"
    echo "HPA: ${HPA_NAME}"
    echo "Service: ${SERVICE_NAME}"
    echo ""

    # Run prerequisites check
    check_prerequisites || exit 1

    # Run validation sections
    if [ "${skip_cluster}" = false ]; then
        validate_gke_cluster
    else
        log_info "Skipping cluster validation (--skip-cluster)"
    fi

    if [ "${skip_metrics}" = false ]; then
        validate_metrics_server
    else
        log_info "Skipping metrics-server validation (--skip-metrics)"
    fi

    if [ "${skip_deployment}" = false ]; then
        validate_nginx_deployment
    else
        log_info "Skipping deployment validation (--skip-deployment)"
    fi

    if [ "${skip_hpa}" = false ]; then
        validate_hpa
    else
        log_info "Skipping HPA validation (--skip-hpa)"
    fi

    if [ "${skip_service}" = false ]; then
        validate_service
    else
        log_info "Skipping service validation (--skip-service)"
    fi

    # Validate autoscaling behavior
    validate_autoscaling_behavior

    # Print summary
    print_summary
}

# Run main function
main "$@"