# 📖 MANUAL DEVOPS - TRAZA TERRITORIAL (PARTE 1)

## 📄 PÁGINA 1: Introducción y Arquitectura Base
**Explicación:** Este documento resume la construcción, configuración y solución de problemas de la infraestructura Cloud-Native para el proyecto "Traza Territorial". La arquitectura está basada en Amazon Web Services (AWS), utilizando Amazon EKS (Kubernetes) como orquestador de contenedores, GitLab CI/CD para los pipelines de integración y despliegue continuo, y una suite de observabilidad basada en Grafana, Prometheus, Loki y AWS CloudWatch. El objetivo principal fue pasar de despliegues manuales o en plataformas PaaS (como Elastic Beanstalk) a una infraestructura madura, escalable y gestionada como código.

---

## 📄 PÁGINA 2: Exposición Pública del Frontend (LoadBalancer)
**Explicación:** Originalmente, el frontend estaba oculto dentro del cluster (ClusterIP). Para que el mapa pudiera ser visto desde internet, modificamos el servicio de Kubernetes para usar un balanceador de carga nativo de AWS (Network Load Balancer).
**Código Final Funcional (`tt-frontend.yaml` - fragmento del Service):**
```yaml
---
# 2. Service Público del Frontend
apiVersion: v1
kind: Service
metadata:
  name: tt-frontend-service
  namespace: territorial-tt
  annotations:
    # Le dice a AWS que cree un Network Load Balancer (más rápido y moderno)
    service.beta.kubernetes.io/aws-load-balancer-type: "nlb"
spec:
  selector:
    app: tt-frontend
  ports:
    - protocol: TCP
      port: 80
      targetPort: 3000
  type: LoadBalancer
```
*Comando para obtener la URL pública:* `kubectl get svc tt-frontend-service -n territorial-tt`

---

## 📄 PÁGINA 3: Estrategia de CI/CD (Diagrama del Pipeline)
**Explicación:** El pipeline de GitLab fue diseñado con inteligencia para separar el trabajo de los desarrolladores del trabajo de producción. Si el código va a `develop` o `main`, se despliega en el entorno de desarrollo automáticamente. Si se crea un Tag de release (`release-v...`), se activa un flujo estricto hacia Staging que valida la autorización del usuario.
**Diagrama (Mermaid):**
```mermaid
graph LR
    subgraph Stage: build-sonar
        Sonar[build-sonar]
    end
    subgraph Stage: compilar
        BuildDev[construir-publicar-dev]
        BuildStg[construir-publicar-staging]
    end
    subgraph Stage: precheck
        PrecheckStg[validar_autor_release_tag]
    end
    subgraph Stage: desplegar
        DeployDev[desplegar-eks-dev]
        DeployStg[desplegar-eks-staging]
    end

    BuildDev ==>|Rama: develop / main| DeployDev
    BuildStg -.->|Tag: release-v*| DeployStg
    PrecheckStg -.->|Tag: release-v*| DeployStg
```

---

## 📄 PÁGINA 4: Hoja de Ruta de Red: NGINX, Traefik e Istio
**Explicación:** Aunque el `LoadBalancer` resuelve el problema inicial, es costoso mantener uno por cada microservicio. Documentamos la ruta de evolución arquitectónica:
* **Corto Plazo (Ingress Controllers):** Usar NGINX o Traefik. Crean un único punto de entrada (un solo LoadBalancer que cobra AWS) y enrutan el tráfico a diferentes apps según la URL (ej. `/api` al backend, `/` al frontend). También manejan los certificados SSL.
* **Largo Plazo (Service Mesh):** Usar Istio. Se utiliza cuando hay normativas de seguridad estrictas (Zero-Trust). Implementa mTLS (encriptación entre contenedores), observabilidad detallada y permite despliegues avanzados como "Canary Releases". Reemplaza a NGINX con su propio `Istio Ingress Gateway`.

---

## 📄 PÁGINA 5: Troubleshooting - Recuperar Acceso a EKS
**Explicación:** Al cambiar de un cluster viejo a uno nuevo (`eks-tools` o `eks-poc-queretaro`), `kubectl` arrojaba el error *"the server has asked for the client to provide credentials"*. Esto se resolvió actualizando el contexto de conexión local para que AWS CLI generara un nuevo token temporal.
**Comandos Funcionales:**
```bash
# 1. Actualizar el contexto de Kubernetes apuntando al cluster correcto
aws eks update-kubeconfig --region us-east-1 --name eks-tools

# 2. (Solución Cloud) Si persistía, se debía agregar el Access Entry en AWS:
# AWS Console -> EKS -> Cluster -> Access -> Crear Access Entry para el IAM User con política 'AmazonEKSClusterAdminPolicy'.
```

---

## 📄 PÁGINA 6: Limpieza de Cluster - Eliminando Recursos Duplicados
**Explicación:** Detectamos que existían múltiples instalaciones de monitoreo consumiendo recursos, algunas en estado `CrashLoopBackOff` por meses (como un viejo Loki). Se procedió a desinstalar los charts manuales de Helm y borrar los namespaces huérfanos, dejando únicamente el stack oficial unificado (`kube-prometheus-stack`).
**Comandos Funcionales:**
```bash
# 1. Identificar pods conflictivos
kubectl get pods -A | grep grafana
kubectl get pods -A | grep loki

# 2. Desinstalar releases viejos de Helm
helm uninstall grafana -n grafana
helm uninstall loki -n loki

# 3. Eliminar los namespaces para liberar discos (PVCs) atascados
kubectl delete namespace grafana
kubectl delete namespace loki
```

---

## 📄 PÁGINA 7: Exposición y Acceso Seguro a Grafana
**Explicación:** Una vez que nos quedamos con el Grafana correcto (el del `kube-prometheus-stack` en el namespace `monitoring`), cambiamos su servicio al vuelo a `LoadBalancer` mediante un parche, y extrajimos la contraseña de administrador autogenerada por Kubernetes desde sus secretos encriptados.
**Comandos Funcionales:**
```bash
# 1. Convertir el servicio a LoadBalancer rápidamente sin editar YAMLs
kubectl patch svc kube-prometheus-stack-grafana -n monitoring -p '{"spec": {"type": "LoadBalancer"}}'

# 2. Obtener la URL Pública de AWS
kubectl get svc kube-prometheus-stack-grafana -n monitoring

# 3. Extraer y desencriptar el password del usuario 'admin'
kubectl get secret -n monitoring kube-prometheus-stack-grafana -o jsonpath="{.data.admin-password}" | base64 --decode ; echo
```

---

## 📄 PÁGINA 8: Observabilidad Híbrida - Integración CloudWatch y Loki
**Explicación:** Al abrir Grafana, los paneles de ECS no mostraban datos ("No data"). Se corrigieron las configuraciones del dashboard estableciendo una conexión con dos fuentes de datos (Data Sources) distintas:
* **Para EKS (Kubernetes):** Usamos **Loki** + Promtail. Captura los logs de los Pods (ej. namespace `territorial-tt`).
* **Para ECS (Servidores AWS):** Agregamos **CloudWatch** como Data Source en Grafana.
**Solución Aplicada al Dashboard:**
1. Se ajustó el filtro de tiempo de "Last 30 days" a "Last 1 hour" para evitar Timeouts de la API de AWS.
2. Se seleccionó un `service` en las variables superiores del Dashboard para que las gráficas de CPU/Memoria supieran qué buscar.
3. Se editó el panel de "Application Logs", cambiando el Data Source de `loki` a `CloudWatch` y apuntando al Log Group del backend de ECS.

---

## 📄 PÁGINA 9: Infraestructura como Código (IaC) - Preparando Terraform
**Explicación:** Para profesionalizar la infraestructura y hacerla replicable, se migró la creación del cluster a Terraform dentro del repositorio `core-devops`. El archivo de proveedores configura la conexión a AWS y prepara los accesos dinámicos para instalar Helm y Kubernetes.
**Código Funcional (`providers.tf`):**
```hcl
terraform {
  required_version = ">= 1.3.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
    helm = { source = "hashicorp/helm", version = "~> 2.12" }
    kubernetes = { source = "hashicorp/kubernetes", version = "~> 2.24" }
  }
}
provider "aws" { region = var.aws_region }

# Proveedores se autentican usando el cluster recién creado
provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_name]
  }
}
```

---

## 📄 PÁGINA 10: Terraform - Redes (VPC) y Módulo EKS
**Explicación:** Se definió la red altamente disponible y el orquestador EKS, habilitando el nuevo modo `API_AND_CONFIG_MAP` de AWS para evitar los dolores de cabeza con los permisos, inyectando directamente los `access_entries` para el usuario de GitLab y el Administrador.
**Código Funcional (`modules/eks/main.tf` - fragmento vital):**
```hcl
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "20.2.0"
  cluster_name    = var.cluster_name
  cluster_version = "1.31"
  vpc_id                         = var.vpc_id
  subnet_ids                     = var.private_subnets
  cluster_endpoint_public_access = true

  # Modo Moderno de permisos
  enable_cluster_creator_admin_permissions = true
  authentication_mode                      = "API_AND_CONFIG_MAP"

  # Nodos
  eks_managed_node_groups = {
    nodos_principales = {
      min_size = 2, max_size = 4, desired_size = 2, instance_types = ["t3.medium"]
    }
  }

  # Permisos IAM hacia EKS
  access_entries = {
    gitlab_deployer = {
      principal_arn = var.gitlab_deployer_arn
      policy_associations = {
        admin = { policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy", access_scope = { type = "cluster" } }
      }
    }
  }
}
```
