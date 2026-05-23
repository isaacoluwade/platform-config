#!/usr/bin/env bash
# Usage: ./install-argocd.sh <cluster-name>
#
# One-shot ArgoCD bootstrap. Run once per fresh EKS cluster.
# After this, ArgoCD reconciles itself + everything else from `platform-config`.

set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: $0 <cluster-name>"
  exit 1
fi

CLUSTER_NAME="$1"
ARGOCD_VERSION="2.10.4"
NAMESPACE="argocd"

CURRENT_CONTEXT="$(kubectl config current-context)"
echo "Bootstrapping ArgoCD on cluster: $CURRENT_CONTEXT"
read -p "Confirm cluster context: $CURRENT_CONTEXT (y/n)? " confirm
[ "$confirm" = "y" ] || { echo "Aborted."; exit 1; }

# 1. Namespace
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# 2. Helm install
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update argo

helm upgrade --install argocd argo/argo-cd \
  --version "$ARGOCD_VERSION" \
  --namespace "$NAMESPACE" \
  --values "$(dirname "$0")/argocd-values.yaml" \
  --set "global.clusterName=${CLUSTER_NAME}" \
  --wait --timeout 10m

# 3. Wait for ArgoCD components to be Ready
kubectl rollout status -n "$NAMESPACE" deployment/argocd-server --timeout=5m
kubectl rollout status -n "$NAMESPACE" statefulset/argocd-application-controller --timeout=5m

# 4. Apply ArgoCD-self (ArgoCD reconciles ArgoCD)
kubectl apply -f "$(dirname "$0")/argocd-application.yaml"

# 5. Apply root app-of-apps (ArgoCD reconciles applicationsets/)
kubectl apply -f "$(dirname "$0")/root-application.yaml"

# 6. Print initial admin password
echo ""
echo "ArgoCD installed. Initial admin password:"
kubectl get -n "$NAMESPACE" secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
echo ""
echo "Log in via 'argocd login' or the web UI at the argocd-server LoadBalancer."
echo "Change the password immediately. Configure SSO."
