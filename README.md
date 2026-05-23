# platform-config

GitOps source of truth for the MTKP platform. ArgoCD watches this repo. Every
platform addon, every tenant namespace, every Kubernetes manifest the platform
ships flows through here.

## Layout

```
platform-config/
├── applicationsets/        # 3 ApplicationSets: platform-addons, tenants, tenant-deploys
├── platform-addons/        # 11 directories, one per addon
├── tenants/                # one YAML per tenant
├── tenant-charts/tenant/   # the Helm chart that materializes a Tenant
├── bootstrap/              # one-shot ArgoCD install + root Application
├── clusters/               # per-cluster configuration (matrix generator input)
└── .github/workflows/      # PR validation
```

## How to add a new platform addon

1. Create `platform-addons/<name>/` with `kustomization.yaml` and `values-{base,dev,staging,prod,prod-dr}.yaml`.
2. The `applicationsets/platform-addons.yaml` matrix generator picks up the new directory automatically on next sync.
3. Open a PR, get review, merge. ArgoCD reconciles within 3 minutes.

## How to add a new tenant

1. Create `tenants/<tenant-name>.yaml` (use `tenants/_example-tenant.yaml.example` as a template).
2. The `applicationsets/tenants.yaml` generator picks up the new file.
3. Open a PR, get review, merge. The tenant namespace + RBAC + ESO + Ingress materialize within 3 minutes.

## More

- Architecture: [`docs/architecture.md`](docs/architecture.md)
- Bootstrap a new cluster: [`bootstrap/install-argocd.sh`](bootstrap/install-argocd.sh)
- Operators that own tenant lifecycle: see Project 9.5 (replaces the Helm chart in v2).
