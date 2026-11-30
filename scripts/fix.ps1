# Undo scripts/break: revert that commit in Git. Argo CD rolls the app back.
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
git checkout -q main; git pull -q --rebase
$c = git log --grep='(scripts/break)' -n 1 --format=%H
if (-not $c) { Write-Host "No break commit found."; exit 1 }
git revert --no-edit $c | Out-Null
git push -q
Write-Host "Reverted $($c.Substring(0,7)). Argo CD restores the app within a minute."
