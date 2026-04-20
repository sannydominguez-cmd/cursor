# CI/CD GitLab para IA_agente (ECS + EKS)

Este directorio contiene los activos para construir la imagen del servicio `IA_agente` y desplegarla en AWS ECS o AWS EKS desde GitLab CI.

## Estructura

- `.gitlab-ci.yml`: pipeline principal (validación, build y deploy).
- `agent/Dockerfile`: imagen del servicio Python/FastAPI.
- `ci/ecs/task-definition.tpl.json`: plantilla de task definition para ECS Fargate.
- `ci/ecs/deploy.sh`: despliegue a ECS.
- `ci/eks/deployment.tpl.yaml`: plantilla de deployment para Kubernetes.
- `ci/eks/service.tpl.yaml`: plantilla de service para Kubernetes.
- `ci/eks/deploy.sh`: despliegue a EKS.

## Variables requeridas en GitLab

### Build (ECR)

- `AWS_REGION`
- `AWS_ACCOUNT_ID`
- `ECR_REPOSITORY` (opcional, por defecto `ia_agente`)
- `AWS_ACCESS_KEY_ID` y `AWS_SECRET_ACCESS_KEY` **o** `AWS_ROLE_ARN_BUILD` (OIDC)

### Deploy ECS

- `ECS_CLUSTER_NAME`
- `ECS_SERVICE_NAME`
- `ECS_TASK_FAMILY`
- `ECS_CONTAINER_NAME`
- `ECS_EXECUTION_ROLE_ARN`
- `ECS_TASK_ROLE_ARN`
- `AWS_ACCESS_KEY_ID` y `AWS_SECRET_ACCESS_KEY` **o** `AWS_ROLE_ARN_ECS` (OIDC)

Opcionales recomendadas:

- `ECS_TASK_CPU` (default `1024`)
- `ECS_TASK_MEMORY` (default `2048`)
- `ECS_APP_PORT` (default `8000`)
- `ECS_HEALTHCHECK_PATH` (default `/healthz`)
- `APP_MODULE` (default `src.api:app`)

### Deploy EKS

- `EKS_CLUSTER_NAME`
- `K8S_NAMESPACE`
- `K8S_DEPLOYMENT_NAME`
- `K8S_SERVICE_NAME`
- `AWS_ACCESS_KEY_ID` y `AWS_SECRET_ACCESS_KEY` **o** `AWS_ROLE_ARN_EKS` (OIDC)

Opcionales recomendadas:

- `K8S_SERVICE_ACCOUNT` (default `default`)
- `K8S_SECRET_NAME` (default `ia-agente-env`)
- `K8S_REPLICAS` (default `1`)
- `K8S_CONTAINER_PORT` (default `8000`)
- `K8S_HEALTHCHECK_PATH` (default `/healthz`)
- `APP_MODULE` (default `src.api:app`)
- `K8S_CPU_REQUEST`, `K8S_MEMORY_REQUEST`, `K8S_CPU_LIMIT`, `K8S_MEMORY_LIMIT`

## Secretos de aplicación (EKS)

El deployment incluye:

```yaml
envFrom:
  - secretRef:
      name: ${K8S_SECRET_NAME}
```

Debes crear ese secret en el namespace correspondiente con las variables de runtime del agente (`OPENAI_API_KEY`, `DB_*`, `S3_*`, `CHROMA_*`, etc).

Ejemplo:

```bash
kubectl -n ia-agente create secret generic ia-agente-env \
  --from-literal=OPENAI_API_KEY=xxxx \
  --from-literal=OPENAI_BASE_URL=https://api.openai.com/v1
```

## Ejecución del pipeline

1. Commit a rama de trabajo para ejecutar `validar` y `build`.
2. En rama por defecto (`main`), ejecutar manualmente:
   - `deploy_ecs` para ECS
   - `deploy_eks` para EKS

> Ambos jobs de despliegue son manuales para evitar despliegues accidentales.
