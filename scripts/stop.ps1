# Stop the cluster (keeps everything).   .\scripts\stop.ps1 -Reset  deletes the cluster completely.
param([switch]$Reset)
Set-Location (Join-Path $PSScriptRoot "..")
$Cluster = "aidevops"
if (Test-Path .env) { $l = Get-Content .env | Where-Object { $_ -match '^CLUSTER_NAME=' } | Select-Object -Last 1; if ($l) { $Cluster = $l.Substring(13).Trim() } }
if ($Reset) { k3d cluster delete $Cluster; Write-Host "Cluster deleted." }
else { k3d cluster stop $Cluster; Write-Host "Cluster stopped. Start again with .\scripts\start.ps1" }
