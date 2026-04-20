#!/usr/bin/env bash
set -euo pipefail

echo "Iniciando despliegue a ECS..."

: "${AWS_REGION:?Debe definir AWS_REGION}"
: "${ECS_CLUSTER_NAME:?Debe definir ECS_CLUSTER_NAME}"
: "${ECS_SERVICE_NAME:?Debe definir ECS_SERVICE_NAME}"
: "${ECS_TASK_FAMILY:?Debe definir ECS_TASK_FAMILY}"
: "${ECS_CONTAINER_NAME:?Debe definir ECS_CONTAINER_NAME}"
: "${IMAGE_URI:?Debe definir IMAGE_URI (producido por build)}"

export ECS_TASK_CPU="${ECS_TASK_CPU:-1024}"
export ECS_TASK_MEMORY="${ECS_TASK_MEMORY:-2048}"
export ECS_LOG_GROUP="${ECS_LOG_GROUP:-/ecs/${ECS_TASK_FAMILY}}"
export ECS_LOG_STREAM_PREFIX="${ECS_LOG_STREAM_PREFIX:-ecs}"
export ECS_APP_PORT="${ECS_APP_PORT:-8000}"
export ECS_HEALTHCHECK_PATH="${ECS_HEALTHCHECK_PATH:-/healthz}"
export ECS_HEALTHCHECK_INTERVAL="${ECS_HEALTHCHECK_INTERVAL:-30}"
export ECS_HEALTHCHECK_TIMEOUT="${ECS_HEALTHCHECK_TIMEOUT:-5}"
export ECS_HEALTHCHECK_RETRIES="${ECS_HEALTHCHECK_RETRIES:-3}"
export ECS_HEALTHCHECK_START_PERIOD="${ECS_HEALTHCHECK_START_PERIOD:-30}"
export APP_PORT="${APP_PORT:-${ECS_APP_PORT}}"
export APP_MODULE="${APP_MODULE:-src.api:app}"
export APP_HEALTHCHECK_PATH="${APP_HEALTHCHECK_PATH:-${ECS_HEALTHCHECK_PATH}}"

: "${ECS_EXECUTION_ROLE_ARN:?Debe definir ECS_EXECUTION_ROLE_ARN}"
: "${ECS_TASK_ROLE_ARN:?Debe definir ECS_TASK_ROLE_ARN}"

TEMPLATE_FILE="${ECS_TASK_DEFINITION_TEMPLATE:-ci/ecs/task-definition.tpl.json}"
OUTPUT_FILE="ci/ecs/task-definition.rendered.json"

if [[ ! -f "$TEMPLATE_FILE" ]]; then
  echo "No se encontró plantilla ECS: $TEMPLATE_FILE"
  exit 1
fi

aws logs create-log-group --region "$AWS_REGION" --log-group-name "$ECS_LOG_GROUP" >/dev/null 2>&1 || true

envsubst < "$TEMPLATE_FILE" > "$OUTPUT_FILE"

TASK_DEF_ARN="$(
  aws ecs register-task-definition \
    --region "$AWS_REGION" \
    --cli-input-json "file://${OUTPUT_FILE}" \
    --query 'taskDefinition.taskDefinitionArn' \
    --output text
)"

echo "Task definition registrada: ${TASK_DEF_ARN}"

aws ecs update-service \
  --region "$AWS_REGION" \
  --cluster "$ECS_CLUSTER_NAME" \
  --service "$ECS_SERVICE_NAME" \
  --task-definition "$TASK_DEF_ARN" \
  --force-new-deployment >/dev/null

if [[ "${ECS_WAIT_STABLE:-true}" == "true" ]]; then
  echo "Esperando estabilidad del servicio ECS..."
  aws ecs wait services-stable \
    --region "$AWS_REGION" \
    --cluster "$ECS_CLUSTER_NAME" \
    --services "$ECS_SERVICE_NAME"
fi

echo "Despliegue ECS completado."
