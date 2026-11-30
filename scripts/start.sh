#!/usr/bin/env bash
# One command: local Kubernetes cluster + Argo CD + the app + the AI doctor.   Usage: ./scripts/start.sh
set -euo pipefail
cd "$(dirname "$0")/.."

need() { command -v "$1" >/dev/null || { echo "Missing: $1. $2"; exit 1; }; }
need docker  "Install Docker Desktop (Windows/macOS) or Docker Engine (Linux)."
need k3d     "Install: curl -s https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash"
need kubectl "Install: https://kubernetes.io/docs/tasks/tools/"
need git     "Install Git."
docker info >/dev/null 2>&1 || { echo "Docker is not running. Start Docker Desktop (or: sudo systemctl start docker)."; exit 1; }

# 1. Settings
[ -f .env ] || { cp .env.example .env; echo "Created .env (edit it to switch the AI provider or add Discord)."; }
get() { grep -E "^$1=" .env | tail -n 1 | cut -d= -f2- | tr -d '\r' || true; }
CLUSTER="$(get CLUSTER_NAME)"; CLUSTER="${CLUSTER:-aidevops}"
ARGOCD_VERSION="$(get ARGOCD_VERSION)"; ARGOCD_VERSION="${ARGOCD_VERSION:-v3.6.1}"

# 2. Which Git repo should Argo CD watch? Your fork (the one you cloned).
REPO_URL="$(git remote get-url origin | sed -E 's#^git@github.com:#https://github.com/#')"
case "$REPO_URL" in *shazforiot/*) echo "NOTE: this is the original repo. Fork it on GitHub and clone YOUR fork, so CI can deploy to your cluster.";; esac
echo "Argo CD will watch: $REPO_URL"

# 3. Local Kubernetes cluster (k3s in Docker). Ports: app 8080, Argo CD 9080
if ! k3d cluster list "$CLUSTER" >/dev/null 2>&1; then
  k3d cluster create "$CLUSTER" --agents 0 \
    -p "8080:30080@server:0" -p "9080:30090@server:0" \
    --k3s-arg "--disable=traefik@server:0" --wait
else
  k3d cluster start "$CLUSTER" >/dev/null
fi
kubectl config use-context "k3d-$CLUSTER" >/dev/null

# 4. First version of the app: build it here and load it into the cluster (later versions come from CI)
docker build -q -t shop-api:local . >/dev/null
k3d image import shop-api:local -c "$CLUSTER" >/dev/null
echo "App image shop-api:local loaded into the cluster."

# 5. Argo CD (GitOps): install, plain-http UI on port 9080, check Git every 60 s
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -n argocd --server-side --force-conflicts \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml" >/dev/null
kubectl apply -f k8s/argocd/settings.yaml >/dev/null
kubectl -n argocd patch svc argocd-server --patch-file k8s/argocd/server-nodeport.yaml >/dev/null
kubectl -n argocd rollout restart deploy/argocd-server statefulset/argocd-application-controller >/dev/null 2>&1 || kubectl -n argocd rollout restart deploy/argocd-server >/dev/null
echo "Waiting for Argo CD..."
kubectl -n argocd rollout status deploy/argocd-server --timeout=300s >/dev/null

# 6. Secrets for the AI doctor (from .env, never from Git)
for ns in shop ai; do kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null; done
kubectl -n ai create secret generic ai-settings \
  --from-literal=AI_PROVIDER="$(get AI_PROVIDER)" --from-literal=AI_MODEL="$(get AI_MODEL)" \
  --from-literal=ANTHROPIC_API_KEY="$(get ANTHROPIC_API_KEY)" --from-literal=OPENAI_API_KEY="$(get OPENAI_API_KEY)" \
  --from-literal=DISCORD_WEBHOOK_URL="$(get DISCORD_WEBHOOK_URL)" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n ai rollout restart deploy/ai-doctor >/dev/null 2>&1 || true

# 7. Tell Argo CD what to deploy: k8s/app (the shop) and ai/ (Ollama + AI doctor) from your repo
sed "s#__REPO_URL__#${REPO_URL}#g" k8s/argocd/apps.yaml | kubectl apply -f - >/dev/null
echo "Waiting for the app (Argo CD syncs from Git)..."
for _ in $(seq 1 60); do kubectl -n shop get deploy shop-api >/dev/null 2>&1 && break; sleep 5; done
kubectl -n shop rollout status deploy/shop-api --timeout=300s >/dev/null || true

PASS="$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
cat <<MSG

PIPELINE CLUSTER IS READY
  Shop app     http://localhost:8080
  Argo CD      http://localhost:9080    user: admin   password: ${PASS}
  AI doctor    kubectl logs -n ai deploy/ai-doctor -f      (first start downloads the AI model, ~2 GB)

Next:  ./scripts/check.sh   then open a pull request (see README, Step 4)
MSG
