# Health check: Argo CD apps, pods, the running app version, the AI doctor.
Set-Location (Join-Path $PSScriptRoot "..")
Write-Host "== Argo CD applications =="
kubectl -n argocd get applications -o custom-columns='APP:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision'
Write-Host "`n== Pods =="
kubectl get pods -n shop
kubectl get pods -n ai
Write-Host "`n== Running version =="
try { (Invoke-WebRequest -UseBasicParsing -TimeoutSec 5 http://localhost:8080/version).Content } catch { Write-Host "app not reachable on http://localhost:8080 yet" }
Write-Host "`n== AI doctor (last lines) =="
kubectl logs -n ai deploy/ai-doctor --tail=3
