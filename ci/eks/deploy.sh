#!/usr/bin/env bash
set -euo pipefail

: "${AWS_REGION:?Debe definir AWS_REGION}"
: "${AWS_ACCOUNT_ID:?Debe definir AWS_ACCOUNT_ID}"
: "${EKS_CLUSTER_NAME:?Debe definir EKS_CLUSTER_NAME}"
: "${K8S_NAMESPACE:?Debe definir K8S_NAMESPACE}"
: "${K8S_DEPLOYMENT_NAME:?Debe definir K8S_DEPLOYMENT_NAME}"
: "${K8S_SERVICE_NAME:?Debe definir K8S_SERVICE_NAME}"
: "${K8S_SERVICE_ACCOUNT:=default}"
: "${K8S_SECRET_NAME:=ia-agente-env}"
: "${K8S_REPLICAS:=1}"
: "${K8S_CPU_REQUEST:=250m}"
: "${K8S_MEMORY_REQUEST:=512Mi}"
: "${K8S_CPU_LIMIT:=1000m}"
: "${K8S_MEMORY_LIMIT:=1Gi}"
: "${K8S_CONTAINER_PORT:=8000}"
: "${APP_PORT:=${K8S_CONTAINER_PORT}}"
: "${APP_MODULE:=src.api:app}"
: "${K8S_HEALTHCHECK_PATH:=/healthz}"

# Cargado desde artifacts dotenv del job de build.
: "${IMAGE_URI:?No se encontró IMAGE_URI. Verifique el job build_push_ecr}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

export IMAGE_URI
export K8S_NAMESPACE
export K8S_DEPLOYMENT_NAME
export K8S_SERVICE_NAME
export K8S_SERVICE_ACCOUNT
export K8S_SECRET_NAME
export K8S_REPLICAS
export K8S_CPU_REQUEST
export K8S_MEMORY_REQUEST
export K8S_CPU_LIMIT
export K8S_MEMORY_LIMIT
export K8S_CONTAINER_PORT
export APP_PORT
export APP_MODULE
export K8S_HEALTHCHECK_PATH

echo "Configurando kubeconfig para cluster EKS ${EKS_CLUSTER_NAME}..."
aws eks update-kubeconfig --name "$EKS_CLUSTER_NAME" --region "$AWS_REGION"

mkdir -p "${PROJECT_DIR}/ci/.rendered"

envsubst < "${PROJECT_DIR}/ci/eks/deployment.tpl.yaml" > "${PROJECT_DIR}/ci/.rendered/deployment.yaml"
envsubst < "${PROJECT_DIR}/ci/eks/service.tpl.yaml" > "${PROJECT_DIR}/ci/.rendered/service.yaml"

echo "Aplicando manifiestos en namespace ${K8S_NAMESPACE}..."
kubectl get namespace "$K8S_NAMESPACE" >/dev/null 2>&1 || kubectl create namespace "$K8S_NAMESPACE"
kubectl -n "$K8S_NAMESPACE" apply -f "${PROJECT_DIR}/ci/.rendered/deployment.yaml"
kubectl -n "$K8S_NAMESPACE" apply -f "${PROJECT_DIR}/ci/.rendered/service.yaml"

echo "Esperando rollout del deployment ${K8S_DEPLOYMENT_NAME}..."
kubectl -n "$K8S_NAMESPACE" rollout status deployment/"$K8S_DEPLOYMENT_NAME" --timeout=300s

echo "Despliegue EKS completado correctamente."
