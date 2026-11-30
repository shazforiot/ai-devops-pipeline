# Break the app on purpose, the GitOps way: delete its database setting in Git and push.
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
git checkout -q main; git pull -q --rebase
$f = "k8s/app/deployment.yaml"
$text = Get-Content $f -Raw
if ($text -notmatch "name: SHOP_DB_PATH") { Write-Host "Already broken (SHOP_DB_PATH is gone). Run .\scripts\fix.ps1"; exit 1 }
$text = $text -replace '(?s)\r?\n *# --- database setting.*?\r?\n *- name: SHOP_DB_PATH\r?\n *value: /data/shop.db', ''
[IO.File]::WriteAllText((Resolve-Path $f), $text)
git commit -qam "chore: tidy env vars (scripts/break)"
git push -q
Write-Host "Pushed a broken deployment. Argo CD picks it up within a minute. Watch: kubectl get pods -n shop -w"
