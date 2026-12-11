# EP3 DOY0101: Microservicios en EKS con Istio, Kiali y CloudWatch

**Integrantes:** Sofía Huichulef - Bastián Millañir
**Repositorio:** https://github.com/sofiahui/ev2-devops

## 1. Descripción

Se despliegan en Amazon EKS los microservicios `ms-pedidos` (Python) y `ms-productos` (Java), desarrollados en la EP2. Para eso se usan sus imágenes publicadas en GHCR por el pipeline CI/CD. Se incorpora la malla de servicios Istio, se observa con Kiali y Prometheus, y se complementa con AWS CloudWatch Container Insights.

**Trazabilidad:** commit → pipeline CI/CD (EP2) → imagen en GHCR → despliegue en EKS → observación en Kiali y CloudWatch.

## 2. Arquitectura

```mermaid
flowchart LR
  U[Cliente / trafico.sh] --> GW[Istio Ingress Gateway<br/>LoadBalancer]
  subgraph EKS[EKS: ep3-cluster]
    subgraph NS[namespace ep3 - sidecar Istio]
      P[ms-pedidos x2] --> PR[ms-productos x1]
    end
    GW --> P
    GW --> PR
    PROM[Prometheus] -. métricas de la malla .-> NS
    K[Kiali<br/>LoadBalancer :20001] --> PROM
    CW[CloudWatch agent + Fluent Bit] -. CPU, memoria, logs .-> NS
  end
  CW --> CWC[AWS CloudWatch<br/>Container Insights]
```

## 3. Estructura del repositorio

| Ruta | Contenido |
|---|---|
| `eks/cluster.yaml` | Configuración del clúster para eksctl |
| `k8s/00-namespace.yaml` | Namespace `ep3` con inyección de sidecar |
| `k8s/ms-productos.yaml`, `k8s/ms-pedidos.yaml` | Deployments y Services |
| `k8s/istio-gateway.yaml` | Gateway y VirtualService de Istio |
| `scripts/trafico.sh` | Generador de tráfico |
| `evidencias-ep3/` | Capturas de la EP3 |

## 4. Clúster EKS (IE1)

- Clúster `ep3-cluster` en `us-east-1`, con Kubernetes 1.35.
- 3 nodos `t3.medium` en un managed node group.
- Usa el rol existente `LabRole` como rol del clúster y de los nodos, sin crear roles IAM nuevos.
- NAT Gateway desactivado para reducir costos (los nodos quedan en subredes públicas).
- Addons: `vpc-cni`, `coredns`, `kube-proxy` y `amazon-cloudwatch-observability`.

```bash
eksctl create cluster -f eks/cluster.yaml
kubectl get nodes
```

![Nodos Ready](evidencias-ep3/nodos.png)

## 5. Istio y microservicios (IE2)

- Istio 1.32 instalado con el perfil `default`.
- El namespace `ep3` tiene la etiqueta `istio-injection=enabled`, así que cada pod lleva su sidecar (READY `2/2`).
- Rutas del Gateway: `/api/productos` va a `ms-productos` y `/pedidos` va a `ms-pedidos`.
- `ms-pedidos` llama internamente a `ms-productos`.

```bash
istioctl install --set profile=default -y
kubectl apply -f k8s/
kubectl get pods -n ep3
```

![Pods con sidecar](evidencias-ep3/pods-ep3.png)

## 6. Observabilidad de la malla: Kiali y Prometheus (IE3)

- Prometheus y Kiali se instalaron desde los ejemplos de Istio 1.32.
- Kiali se expuso con un Service tipo LoadBalancer en el puerto 20001.
- El tráfico se generó con `scripts/trafico.sh`, que incluye errores intencionales: el producto 4 no existe (404) y el stock se agota (409).

```bash
kubectl patch svc kiali -n istio-system -p '{"spec":{"type":"LoadBalancer"}}'
kubectl get svc kiali -n istio-system
```

![Kiali expuesto con LoadBalancer](evidencias-ep3/kiali-loadbalancer.png)

![Kiali recién instalado, sin tráfico](evidencias-ep3/kiali-instalado.png)

**Resultados observados:**

| Métrica | Valor |
|---|---|
| Tráfico | 0,76 solicitudes por segundo |
| Éxito / error | 61,84% / 38,16% (todos los errores son 4xx, ningún 5xx) |
| Latencia de ms-pedidos | 45,60 ms |
| Latencia de ms-productos | 4,91 ms |

![Resumen Kiali](evidencias-ep3/kiali-resumen.png)

![Grafo Kiali](evidencias-ep3/kiali-grafo.png)

![Tráfico saliente del Ingress Gateway](evidencias-ep3/kiali-gateway.png)

![Arista Gateway → ms-productos](evidencias-ep3/kiali-arista.png)

## 7. Observabilidad de infraestructura: CloudWatch (IE4)

Container Insights se habilitó con el addon `amazon-cloudwatch-observability`, que instala el CloudWatch Agent y Fluent Bit.

| Métrica | Uso real | Reservado |
|---|---|---|
| CPU del clúster | 4% | 49% |
| Memoria del clúster | 25% | 34% |

Pods: 24 de 24 listos. Nodos: 3 disponibles.

Los logs de los contenedores están en `/aws/containerinsights/ep3-cluster/application`.

![Container Insights](evidencias-ep3/cloudwatch-cluster.png)

![Pods](evidencias-ep3/cloudwatch-pods.png)

![Logs](evidencias-ep3/cloudwatch-logs.png)

## 9. Operación responsable y costos (IE6)

**Medidas aplicadas:**

- NAT Gateway desactivado.
- Instancias `t3.medium`.
- Todo se creó, usó y borró el mismo día.

**Limpieza, en orden:**

```bash
kubectl delete -f k8s/
kubectl delete -f .../kiali.yaml
kubectl delete -f .../prometheus.yaml
istioctl uninstall --purge -y
eksctl delete cluster -f eks/cluster.yaml --wait
# borrado de los log groups /aws/containerinsights/ep3-cluster/*
```

![Desinstalación de Istio](evidencias-ep3/limpieza-istio.png)

![Borrado del clúster](evidencias-ep3/limpieza-cluster.png)

**Verificación:** clústeres, instancias, balanceadores (ELB y ELBv2), volúmenes, NAT Gateways y log groups, todos con resultado vacío.

![Verificación de limpieza](evidencias-ep3/limpieza-verificacion.png)

**Costo estimado:**

| Recurso | Precio aprox. por hora |
|---|---|
| Plano de control EKS | US$0,10 |
| 3 × t3.medium | ≈ US$0,125 |
| 2 balanceadores | ≈ US$0,05 |
| **Total** | **≈ US$0,28 por hora**; por [X] horas ≈ US$[X] |


## 10. Uso de Inteligencia Artificial

**Herramienta:** Claude (Anthropic).

**Uso:** guía de pasos, manifiestos YAML base, diagnóstico de errores durante el despliegue y armado de este README a partir de nuestro borrador para que se viera con formato bonito y mucho más profesional.

**Cita:** [formato https://bibliotecas.duoc.cl/ia]


# EP2 DevOps - Pipeline CI/CD

Integrantes: Sofía Huichulef - Bastián Millañir
Docente: Patricio Escobar

## El proyecto

Tenemos dos microservicios. ms-productos está hecho en Java con Spring Boot y maneja los productos y el stock. ms-pedidos está hecho en Python con FastAPI y crea los pedidos, para eso le pregunta a ms-productos si hay stock y lo descuenta.

Delante de los dos hay un nginx que hace de gateway, así que todo entra por el puerto 8080.

## Contenedores

Cada microservicio tiene su Dockerfile. El de Java compila en una etapa y después copia solo el jar a una imagen más liviana.

## Pipeline

El pipeline está en .github/workflows/ci-cd.yml y corre cada vez que hacemos push o un pull request a main.

Si todo pasa, se construyen las imágenes Docker y se suben a GitHub Container Registry.

Al final se hace el despliegue con Docker Compose dentro de GitHub Actions y se prueban los endpoints con curl para ver que todo responde.

## Calidad

Pusimos como regla que la cobertura de los tests no puede bajar de 80%. Si baja, el pipeline falla. En Java eso está en el pom.xml y en Python en el pytest.ini.

## Seguridad

Dependabot revisa una vez por semana si hay dependencias nuevas y abre pull requests solo.

Snyk revisa las dependencias y el código. Si encuentra algo alto o crítico, el pipeline se bloquea, no se construye ni se despliega nada y se crea un issue avisando.

Nos pasó en la primera ejecución, Snyk encontró vulnerabilidades en Spring Boot. Actualizamos la versión, después apareció otra en jackson-databind, la corregimos y recién ahí el pipeline pasó completo.

El token de Snyk está guardado en los secrets de GitHub.

## Trazabilidad

Cada cambio queda en un commit y cada commit dispara el pipeline, que guarda sus logs y reportes. Las imágenes se etiquetan con el SHA del commit, así sabemos de qué código salió cada una. Cuando la seguridad falla queda un issue, y lo cerramos indicando el commit que lo arregló.

## Docker Compose

En el docker-compose.yml está el gateway, ms-productos y dos réplicas de ms-pedidos. Los servicios esperan a que el otro esté sano antes de partir, tienen límite de CPU y memoria y se reinician solos si se caen.

Los datos se guardan en memoria, así que cada réplica de ms-pedidos tiene sus propios pedidos.

## Cómo ejecutarlo

```bash
docker compose up -d --build
curl http://localhost:8080/api/productos
docker compose down
```

## Evidencia

Las capturas del pipeline y del despliegue están en evidencias/evidencia-ep2.pdf.

## Uso de IA

Usamos Claude como apoyo para armar el código y entender algunos errores del pipeline.

## Reflexiones

Bastián Millañir: Anteriormente ya había creado CI/CD para despliegue automatizado, pero nunca me ha servido por completo el proceso al primer intento. Siempre me he encontrado con errores y esta vez no fue la excepción. Aprendí a resolver problemas de seguridad y a configurar correctamente el pipeline para que funcione de manera eficiente.

Sofía Huichulef: En mi caso, nunca había trabajado con CI/CD y fue un desafío aprender a configurar el pipeline y entender cómo funcionan los microservicios. Aprendí sobre la importancia de la cobertura de los archivos de tests y cómo automatizar el despliegue con actions de github. Además no conocía la herramienta Snyk y me pareció útil para mantener la seguridad de las dependencias y del código. Dependabot también me pareció una herramienta útil para mantener las dependencias actualizadas, lo había visto antes en códigos y repositorios pero nunca había trabajado con esa herramienta.