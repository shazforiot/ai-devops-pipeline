#!/usr/bin/env bash
# Break the app on purpose, the GitOps way: delete its database setting in Git and push.
# Argo CD deploys the broken version, the pods crash, and the AI doctor explains why.
set -euo pipefail
cd "$(dirname "$0")/.."
git checkout -q main && git pull -q --rebase
grep -q "name: SHOP_DB_PATH" k8s/app/deployment.yaml || { echo "Already broken (SHOP_DB_PATH is gone). Run ./scripts/fix.sh"; exit 1; }
sed -i.bak '/scripts\/break removes/,/value: \/data\/shop.db/d' k8s/app/deployment.yaml && rm -f k8s/app/deployment.yaml.bak
git commit -qam "chore: tidy env vars (scripts/break)"
git push -q
echo "Pushed a broken deployment. Argo CD picks it up within a minute. Watch: kubectl get pods -n shop -w"
