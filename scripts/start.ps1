# One command: local Kubernetes cluster + Argo CD + the app + the AI doctor (Windows PowerShell).
# Usage: .\scripts\start.ps1
$ErrorActionPreference = "Continue"   # native tools (docker, kubectl) report errors by exit code
Set-Location (Join-Path $PSScriptRoot "..")

function Need($cmd, $hint) { if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { Write-Host "Missing: $cmd. $hint"; exit 1 } }
Need docker  "Install Docker Desktop."
Need k3d     "Install: winget install k3d.k3d   (or: choco install k3d)"
Need kubectl "Install: winget install Kubernetes.kubectl"
Need git     "Install: winget install Git.Git"
docker info *> $null
if ($LASTEXITCODE -ne 0) { Write-Host "Docker is not running. Start Docker Desktop and wait for 'Engine running'."; exit 1 }

# 1. Settings
if (-not (Test-Path .env)) { Copy-Item .env.example .env; Write-Host "Created .env (edit it to switch the AI provider or add Discord)." }
function Get-EnvValue($name) {
  $line = Get-Content .env | Where-Object { $_ -match "^$name=" } | Select-Object -Last 1
  if ($line) { return $line.Substring($name.Length + 1).Trim() } else { return "" }
}
$Cluster = Get-EnvValue "CLUSTER_NAME"; if (-not $Cluster) { $Cluster = "aidevops" }
$Argo = Get-EnvValue "ARGOCD_VERSION"; if (-not $Argo) { $Argo = "v3.6.1" }

# 2. Which Git repo should Argo CD watch? Your fork (the one you cloned).
$RepoUrl = (git remote get-url origin) -replace '^git@github.com:', 'https://github.com/'
if ($RepoUrl -match 'shazforiot/') { Write-Host "NOTE: this is the original repo. Fork it on GitHub and clone YOUR fork, so CI can deploy to your cluster." }
Write-Host "Argo CD will watch: $RepoUrl"

# 3. Local Kubernetes cluster (k3s in Docker). Ports: app 8080, Argo CD 9080
k3d cluster list $Cluster *> $null
if ($LASTEXITCODE -ne 0) {
  k3d cluster create $Cluster --agents 0 -p "8080:30080@server:0" -p "9080:30090@server:0" --k3s-arg "--disable=traefik@server:0" --wait
  if ($LASTEXITCODE -ne 0) { exit 1 }
} else { k3d cluster start $Cluster | Out-Null }
kubectl config use-context "k3d-$Cluster" | Out-Null

# 4. First version of the app: build it here and load it into the cluster (later versions come from CI)
docker build -q -t shop-api:local . | Out-Null
k3d image import shop-api:local -c $Cluster | Out-Null
Write-Host "App image shop-api:local loaded into the cluster."

# 5. Argo CD (GitOps): install, plain-http UI on port 9080, check Git every 60 s
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f - | Out-Null
kubectl apply -n argocd --server-side --force-conflicts -f "https://raw.githubusercontent.com/argoproj/argo-cd/$Argo/manifests/install.yaml" | Out-Null
kubectl apply -f k8s/argocd/settings.yaml | Out-Null
kubectl -n argocd patch svc argocd-server --patch-file k8s/argocd/server-nodeport.yaml | Out-Null
kubectl -n argocd rollout restart deploy/argocd-server statefulset/argocd-application-controller | Out-Null
Write-Host "Waiting for Argo CD..."
kubectl -n argocd rollout status deploy/argocd-server --timeout=300s | Out-Null

# 6. Secrets for the AI doctor (from .env, never from Git)
foreach ($ns in "shop", "ai") { kubectl create namespace $ns --dry-run=client -o yaml | kubectl apply -f - | Out-Null }
kubectl -n ai create secret generic ai-settings `
  --from-literal=AI_PROVIDER="$(Get-EnvValue AI_PROVIDER)" --from-literal=AI_MODEL="$(Get-EnvValue AI_MODEL)" `
  --from-literal=ANTHROPIC_API_KEY="$(Get-EnvValue ANTHROPIC_API_KEY)" --from-literal=OPENAI_API_KEY="$(Get-EnvValue OPENAI_API_KEY)" `
  --from-literal=DISCORD_WEBHOOK_URL="$(Get-EnvValue DISCORD_WEBHOOK_URL)" `
  --dry-run=client -o yaml | kubectl apply -f - | Out-Null
kubectl -n ai rollout restart deploy/ai-doctor 2>$null | Out-Null

# 7. Tell Argo CD what to deploy: k8s/app (the shop) and ai/ (Ollama + AI doctor) from your repo
(Get-Content k8s/argocd/apps.yaml -Raw) -replace '__REPO_URL__', $RepoUrl | kubectl apply -f - | Out-Null
Write-Host "Waiting for the app (Argo CD syncs from Git)..."
foreach ($i in 1..60) { kubectl -n shop get deploy shop-api *> $null; if ($LASTEXITCODE -eq 0) { break }; Start-Sleep 5 }
kubectl -n shop rollout status deploy/shop-api --timeout=300s | Out-Null

$b64 = kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}'
$Pass = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
Write-Host ""
Write-Host "PIPELINE CLUSTER IS READY"
Write-Host "  Shop app     http://localhost:8080"
Write-Host "  Argo CD      http://localhost:9080    user: admin   password: $Pass"
Write-Host "  AI doctor    kubectl logs -n ai deploy/ai-doctor -f      (first start downloads the AI model, ~2 GB)"
Write-Host ""
Write-Host "Next:  .\scripts\check.ps1   then open a pull request (see README, Step 4)"
