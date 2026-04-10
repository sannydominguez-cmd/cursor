# 📖 MANUAL DEVOPS - TRAZA TERRITORIAL (PARTE 2)

> Continuación directa del runbook: este bloque corresponde a las páginas 11 a 20 y está listo para ubicarse justo debajo de la Página 10.

## 📄 PÁGINA 11: Terraform - Módulo de Kubernetes Add-ons
**Explicación:** Una vez creado el cluster, Terraform automatiza la instalación de las herramientas de operaciones usando el proveedor de Helm. Aquí instalamos el External Secrets Operator, Prometheus/Grafana y Loki.  
**Código Funcional (`modules/kubernetes-addons/main.tf`):**
```hcl
resource "kubernetes_namespace" "monitoring" { metadata { name = "monitoring" } }
resource "kubernetes_namespace" "external_secrets" { metadata { name = "external-secrets" } }
resource "kubernetes_namespace" "territorial_tt" { metadata { name = "territorial-tt" } }

resource "helm_release" "external_secrets" {
  name       = "external-secrets"
  repository = "https://charts.external-secrets.io"
  chart      = "external-secrets"
  namespace  = kubernetes_namespace.external_secrets.metadata[0].name
  version    = "0.9.11"
  set { name = "installCRDs", value = "true" }
}

resource "helm_release" "kube_prometheus_stack" {
  name       = "kube-prometheus-stack"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  namespace  = kubernetes_namespace.monitoring.metadata[0].name
  version    = "56.6.2"
  set { name = "grafana.service.type", value = "LoadBalancer" }
}

resource "helm_release" "loki_stack" {
  name       = "loki"
  repository = "https://grafana.github.io/helm-charts"
  chart      = "loki-stack"
  namespace  = kubernetes_namespace.monitoring.metadata[0].name
  version    = "2.10.2"
  set { name = "grafana.enabled", value = "false" }
  set { name = "promtail.enabled", value = "true" }
}
```

---

## 📄 PÁGINA 12: Terraform - El Orquestador Principal (Main)
**Explicación:** El archivo `main.tf` en la raíz del repositorio une todas las piezas. Llama al módulo de VPC, le pasa esos datos al módulo de EKS, y una vez que EKS termina (`depends_on`), instala los addons de Kubernetes.  
**Código Funcional (`main.tf`):**
```hcl
module "vpc" {
  source       = "./modules/vpc"
  cluster_name = var.cluster_name
}

module "eks" {
  source              = "./modules/eks"
  cluster_name        = var.cluster_name
  vpc_id              = module.vpc.vpc_id
  private_subnets     = module.vpc.private_subnets
  gitlab_deployer_arn = var.gitlab_deployer_arn
  admin_user_arn      = var.admin_user_arn
}

module "kubernetes_addons" {
  source     = "./modules/kubernetes-addons"
  depends_on = [module.eks]
}
```

---

## 📄 PÁGINA 13: Pipeline de Infraestructura (GitLab CI para Terraform)
**Explicación:** Este pipeline ejecuta Terraform de forma segura. Valida el código, crea un plan de ejecución (para ver qué va a cambiar en AWS) y espera a que un humano apruebe manualmente el "Apply" desde la interfaz de GitLab antes de crear recursos.  
**Código Funcional (`.gitlab-ci.yml` - Infraestructura):**
```yaml
stages: [validate, plan, apply, destroy]
image: hashicorp/terraform:1.7

before_script:
  - terraform init

validate:
  stage: validate
  script:
    - terraform fmt -check
    - terraform validate

plan:
  stage: plan
  script:
    - terraform plan -out=tfplan
  artifacts:
    paths: [tfplan]

apply:
  stage: apply
  script:
    - terraform apply -auto-approve tfplan
  rules:
    - if: $CI_COMMIT_BRANCH == "main"
      when: manual # Requiere clic humano
```

---

## 📄 PÁGINA 14: Nuevo Proyecto - "Front Territorial Layer Admin"
**Explicación:** Expandimos la plataforma agregando un segundo microservicio (el panel administrativo de capas). Creamos sus archivos de Kubernetes asegurándonos de cambiar el nombre (`tt-layer-admin`) para no sobreescribir el mapa existente, y expusimos su propio LoadBalancer.  
**Código Funcional (`k8s/layer-admin.yaml`):**
```yaml
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: tt-layer-admin
  namespace: territorial-tt
spec:
  replicas: 2
  selector:
    matchLabels:
      app: tt-layer-admin
  template:
    metadata:
      labels:
        app: tt-layer-admin
    spec:
      containers:
      - name: tt-layer-admin
        image: IMAGE_URL_FE:IMAGE_TAG_FE
        ports:
        - containerPort: 3000
---
apiVersion: v1
kind: Service
metadata:
  name: tt-layer-admin-service
  namespace: territorial-tt
  annotations:
    service.beta.kubernetes.io/aws-load-balancer-type: "nlb"
spec:
  selector:
    app: tt-layer-admin
  ports:
    - protocol: TCP
      port: 80
      targetPort: 3000
  type: LoadBalancer
```

---

## 📄 PÁGINA 15: Pipeline de Aplicación Optimizado (Layers)
**Explicación:** Se adaptó el pipeline CI/CD de desarrollo. El cambio más crítico que salvó el pipeline de fallar silenciosamente fue inyectar `entrypoint: [""]` en la imagen de AWS CLI. También se automatizó la inyección de variables en el YAML con `sed`.  
**Código Funcional (Fragmento del Stage Deploy - `.gitlab-ci.yml`):**
```yaml
.despliegue_eks:
  image:
    name: amazon/aws-cli:latest
    entrypoint: [""] # 🔥 FIX CRÍTICO: Evita error de formato en GitLab
  before_script:
    - curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
    - chmod +x ./kubectl && mv ./kubectl /usr/local/bin/kubectl
    - aws eks update-kubeconfig --region $AWS_REGION --name $EKS_CLUSTER_NAME
  script:
    - kubectl create namespace $K8S_NAMESPACE --dry-run=client -o yaml | kubectl apply -f -
    - sed -i "s|IMAGE_TAG_FE|$VER_ARTEFACTO|g" k8s/layer-admin.yaml
    - sed -i "s|IMAGE_URL_FE|$IMAGEN_DOCKER|g" k8s/layer-admin.yaml
    - kubectl apply -f k8s/layer-admin.yaml
```

---

## 📄 PÁGINA 16: Next.js - Configuración para Docker (Standalone)
**Explicación:** Para que la imagen de Docker pese megabytes en lugar de gigabytes, Next.js debe compilarse en modo "Standalone". Esto empaqueta únicamente lo necesario para correr en producción.  
**Código Funcional (`next.config.ts`):**
```typescript
import type { NextConfig } from 'next';

const nextConfig: NextConfig = {
  typescript: { ignoreBuildErrors: true },
  eslint: { ignoreDuringBuilds: true },
  images: {
    remotePatterns: [
      { protocol: 'https', hostname: 'www.arcgis.com', pathname: '/sharing/**' },
      // ... otros dominios permitidos
    ],
  },
  output: 'standalone', # 🔥 CLAVE PARA CONTENEDORES
};

export default nextConfig;
```

---

## 📄 PÁGINA 17: Dockerfile Profesional y Seguro (Multi-stage)
**Explicación:** Este Dockerfile divide el trabajo: "Builder" instala dependencias y compila; "Runner" solo ejecuta el código compilado usando un usuario sin privilegios (`nextjs`).  
*Se corrigió la copia de `package-lock.json` y la ruta del `.env` en producción.*  
**Código Funcional (`Dockerfile`):**
```dockerfile
# Stage 1: Builder
FROM node:22-alpine AS builder
RUN apk add --no-cache python3 make g++ ghostscript graphicsmagick
WORKDIR /app
COPY package.json package-lock.json* ./
RUN npm install
COPY . .
COPY ./.env /app/.env
RUN npm run build

# Stage 2: Runner
FROM node:22-alpine AS runner
RUN apk add --no-cache ghostscript graphicsmagick
WORKDIR /app
ENV NODE_ENV production
RUN addgroup --system --gid 1001 nodejs && adduser --system --uid 1001 nextjs
COPY --from=builder /app/public ./public
COPY --from=builder /app/package.json ./package.json
COPY --from=builder /app/.next/standalone ./
COPY --from=builder /app/.next/static ./.next/static
COPY --from=builder /app/.env ./.env
RUN chown -R nextjs:nodejs /app
USER nextjs
EXPOSE 3000
CMD ["node", "server.js"]
```

---

## 📄 PÁGINA 18: Troubleshooting - Error de Build en Next.js (Log)
**Explicación:** Durante el primer despliegue del proyecto Layers, el pipeline falló en la etapa de compilación (`npm run build`). El log de GitLab indicó que el error ocurría al recolectar los datos de las páginas estáticas.  
**Análisis del Error:**
```text
#16 64.60 Error: COOKIE_DOMAIN environment variable is required in production
#16 64.60     at 15183 (.next/server/app/api/auth/[...nextauth]/route.js...)
#16 64.61 > Build error occurred
#16 ERROR: executor failed running [/bin/sh -c npm run build]: exit code: 1
```

---

## 📄 PÁGINA 19: Causa Raíz - NextAuth y Variables de Entorno
**Explicación:** Next.js ejecuta parte del código backend durante el proceso de *build* (pre-renderizado). Si el módulo de autenticación (NextAuth) requiere obligatoriamente ciertas variables de entorno para funcionar (como `COOKIE_DOMAIN`), y el contenedor Docker no las tiene en el archivo `.env` en el momento de hacer `npm run build`, la compilación abortará con un *Exit Code 1*.

---

## 📄 PÁGINA 20: Solución Definitiva (Secretos AWS y Script)
**Explicación:** La solución a la caída del build por variables faltantes requiere validar la cadena de suministro de los secretos:
1. **AWS Secrets Manager:** Ir a la consola de AWS e inyectar manualmente la variable faltante (ej. `"COOKIE_DOMAIN": "localhost"`) en el secreto del entorno correspondiente (`/dev/territorial/layers...`).
2. **Script de Preparación:** Asegurarse de que el script `.cicd/preparacion_despliegue.sh` que se ejecuta en GitLab CI efectivamente consulte AWS Secrets Manager y escriba las variables obtenidas en un archivo físico llamado `.env` en la raíz de `/app` antes de que el Dockerfile inicie el proceso de Build.
