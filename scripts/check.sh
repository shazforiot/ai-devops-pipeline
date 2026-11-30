#!/usr/bin/env bash
# Health check: cluster, Argo CD apps, pods, the running app version, the AI doctor.
set -uo pipefail
cd "$(dirname "$0")/.."
echo "== Argo CD applications =="
kubectl -n argocd get applications -o custom-columns='APP:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision' 2>/dev/null
echo; echo "== Pods =="
kubectl get pods -n shop -o wide 2>/dev/null | awk '{print $1, $2, $3, $4}' | column -t
kubectl get pods -n ai 2>/dev/null | awk '{print $1, $2, $3, $4}' | column -t
echo; echo "== Running version =="
curl -fsS http://localhost:8080/version 2>/dev/null || echo "app not reachable on http://localhost:8080 yet"
echo; echo; echo "== AI doctor (last lines) =="
kubectl logs -n ai deploy/ai-doctor --tail=3 2>/dev/null || echo "AI doctor not running yet"
