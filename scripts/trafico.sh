#!/bin/bash
GW=$(kubectl get svc istio-ingressgateway -n istio-system -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
echo "Gateway: $GW"
for i in $(seq 1 200); do
  curl -s -o /dev/null -w "GET productos %{http_code}\n" "http://$GW/api/productos"
  curl -s -o /dev/null -w "POST pedido %{http_code}\n" -X POST "http://$GW/pedidos" \
    -H "Content-Type: application/json" \
    -d "{\"producto_id\": $((RANDOM % 4 + 1)), \"cantidad\": 1}"
  sleep 1
done