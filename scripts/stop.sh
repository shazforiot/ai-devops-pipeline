#!/usr/bin/env bash
# Stop the cluster (keeps everything).  ./scripts/stop.sh --reset  deletes the cluster completely.
set -euo pipefail
cd "$(dirname "$0")/.."
CLUSTER="$(grep -E '^CLUSTER_NAME=' .env 2>/dev/null | cut -d= -f2 | tr -d '\r')"; CLUSTER="${CLUSTER:-aidevops}"
if [ "${1:-}" = "--reset" ]; then k3d cluster delete "$CLUSTER"; echo "Cluster deleted."
else k3d cluster stop "$CLUSTER"; echo "Cluster stopped. Start again with ./scripts/start.sh"; fi
