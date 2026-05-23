# platform-config architecture

The GitOps source of truth for the MTKP platform. Everything ArgoCD reconciles
across every cluster — addons, tenants, deploys — flows through this repo.

## The mental model

```
                              .---------------------------.
                              |  install-argocd.sh        |   one-shot,
                              |  (bootstrap/)             |   per cluster
                              '-------------+-------------'
                                            |
                              applies the next file
                                            |
                                            v
                              .---------------------------.
                              |  argocd-application.yaml  |   ArgoCD
                              |  (bootstrap/)             |   manages itself
                              '-------------+-------------'
                                            |
                                            v
                              .---------------------------.
                              |  root-application.yaml    |   ArgoCD watches
                              |  (bootstrap/)             |   applicationsets/
                              '-------------+-------------'
                                            |
                       points at applicationsets/  (recurse: false)
                                            |
                  +-------------------------+--------------------------+
                  |                         |                          |
                  v                         v                          v
         .---------------.       .---------------.          .------------------.
         | platform-     |       | tenants       |          | tenant-deploys   |
         | addons        |       | ApplicationSet|          | ApplicationSet   |
         | ApplicationSet|       '-------+-------'          '---------+--------'
         '-------+-------'               |                            |
                 |                       |                            |
                 v                       v                            v
     matrix: clusters/ ×           matrix: clusters/ ×          matrix: clusters/ ×
     platform-addons/              tenants/                     tenants/
                 |                       |                            |
                 v                       v                            v
        one Application          one Application              one Application
        per (cluster, addon)     per (cluster, tenant)        per (cluster, tenant)
                 |                       |                            |
                 v                       v                            v
        renders kustomization    renders tenant-charts/tenant   syncs the tenant's
        + Helm values            with the tenant's YAML         deploy repo
```

Four files in `bootstrap/` get the system going. Everything else is reconciled
by ArgoCD against this repo.

## The cascade

1. **`bootstrap/install-argocd.sh`** runs once per cluster. It installs ArgoCD
   via Helm using `bootstrap/argocd-values.yaml`. Bootstraps the cluster's
   ArgoCD control plane.

2. **`bootstrap/argocd-application.yaml`** is the self-managed Application —
   ArgoCD watches its own chart and reconciles upgrades from this repo. After
   the bootstrap script applies this once, every future ArgoCD change is a PR.

3. **`bootstrap/root-application.yaml`** is the "App of Apps." It points at
   `applicationsets/`. Whenever a new ApplicationSet lands in that directory,
   the root Application picks it up. Adds a new layer of fan-out without
   touching the bootstrap files.

4. **`applicationsets/platform-addons.yaml`** generates one Application per
   `(cluster, addon)`. The matrix generator combines `clusters/*.yaml` with
   `platform-addons/*/`. Eleven addons × four clusters = 44 Applications.

5. **`applicationsets/tenants.yaml`** generates one Application per
   `(cluster, tenant)`. Matrix: `clusters/*.yaml × tenants/*.yaml`. Each
   Application renders the tenant chart at `tenant-charts/tenant/` with the
   tenant's `.tenant.*` values block.

6. **`applicationsets/tenant-deploys.yaml`** is the runtime fan-out. For each
   tenant, it spawns an Application that watches the tenant's deploy repo.
   The tenant pushes manifests; ArgoCD reconciles them into the tenant
   namespace. (Note: the tenant chart also renders an Application directly
   per-tenant. Either path works; the ApplicationSet version is used when the
   platform team wants a per-cluster override.)

## Sync-wave ordering

ArgoCD's sync-wave annotation controls the order resources reconcile within a
single sync. Resources at lower waves apply first; ArgoCD waits for each wave
to become Healthy before proceeding.

The convention this repo uses:

| Wave | Addon / resource | Why this slot |
| ---: | --- | --- |
| **-5** | Root Application | The bootstrap entry point. |
| **-3** | cert-manager | Other addons request certs from it. CRDs install first. |
| **-2** | calico | NetworkPolicy enforcement has to land before any tenant pod. |
| **-1** | external-secrets, external-dns, aws-load-balancer-controller, metrics-server | Core controllers other workloads depend on. |
|  **0** | istio (base + istiod), reloader, aws-for-fluent-bit | Standalone — no hard dependencies. |
| **+1** | istio-gateway, kube-prometheus-stack | Need istiod / need ServiceMonitors registered. |
| **+2** | karpenter (controller) | Needs core addons; provisions nodes for the rest. |
| **+3** | karpenter NodePool/EC2NodeClass, tenant Applications, tenant ExternalSecrets, tenant Ingress | Everything that depends on a working platform. |

Inside a single addon's kustomization, sub-resources also use waves. For
example, `external-secrets` installs the chart at wave -1 and applies the
`ClusterSecretStore` at wave 0 — the CRD has to exist before the CR.

## What lives where

| Directory | What it holds | Reconciled by |
| --- | --- | --- |
| `bootstrap/` | One-shot install scripts + root Application | Manual (the operator runs `install-argocd.sh`) |
| `applicationsets/` | The three ApplicationSets | `root-application.yaml` |
| `clusters/` | One file per cluster — name, server, environment, region, domainSuffix | Matrix generator input only; never reconciled |
| `platform-addons/` | One directory per addon, each with `kustomization.yaml` + `values.yaml` (+ extras) | `platform-addons` ApplicationSet |
| `tenants/` | One file per tenant. The `.example` file is a template | `tenants` ApplicationSet (matrix input) |
| `tenant-charts/tenant/` | The Helm chart that materializes a tenant. Templates render namespace, RBAC, NetworkPolicies, ResourceQuota, ExternalSecret, Ingress, AppProject, Application | `tenants` ApplicationSet (Helm source) |
| `.github/workflows/` | PR validation + ArgoCD diff | GitHub Actions |
| `docs/` | This file + onboarding guides | Humans |

## What this repo doesn't hold

- **Tenant workload manifests.** Those live in the tenant's `tenant-<name>-deploy`
  repo. ArgoCD reconciles them via the per-tenant Application.
- **Cluster infrastructure.** EKS, VPC, IAM roles, Route 53 zones live in
  Terraform (Project 9.1 / `mtkp-platform-live`).
- **Image content.** Container images live in ECR; this repo only references
  them via Deployment manifests in tenant deploy repos.
- **Secret values.** AWS Secrets Manager holds values; ExternalSecret CRDs in
  the cluster project them into Kubernetes Secrets.

## The promotion model

A platform change (new addon, addon upgrade, tenant onboarding) flows:

```
PR opens → validate.yaml CI runs → argocd-diff.yaml posts diff → review → merge
        → root Application reconciles → ApplicationSet picks up new file
        → Application(s) reconcile in dev → operator promotes to staging → prod
```

Promotion is `git push` to a branch ArgoCD watches for that cluster (or, more
commonly, the same `main` branch with cluster-scoped ApplicationSet selectors).
The cluster manifest in `clusters/*.yaml` is the join key.

## Reading order for new operators

1. `README.md` — the top-level "how to add a tenant" / "how to add an addon"
2. `bootstrap/install-argocd.sh` — what the first hand on the system does
3. `applicationsets/platform-addons.yaml` — see one matrix generator end-to-end
4. `platform-addons/external-secrets/` — see a representative addon
5. `tenant-charts/tenant/templates/` — see how one tenant becomes ~10 resources
6. `.github/workflows/validate.yaml` — how the CI catches errors before merge
