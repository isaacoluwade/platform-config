# Observability

Four pillars: metrics, logs, traces, profiles. The platform ships the first
three by default; profiling is opt-in per workload (Pyroscope sidecar, not
yet wired).

## Stack

| Pillar  | Component                       | Backend                        |
|---------|---------------------------------|--------------------------------|
| Metrics | Prometheus (kube-prometheus-stack) | TSDB on PV (50Gi)            |
| Alerts  | AlertManager + Operator routing | PagerDuty + Slack              |
| Logs    | OpenTelemetry Collector (DaemonSet) → AWS for Fluent Bit | CloudWatch Logs |
| Traces  | OpenTelemetry Collector → Tempo | Grafana Tempo (S3-backed)      |
| Dashboards | Grafana 10                   | Sidecar-loaded ConfigMaps      |

## SLOs

Every tenant gets a 99.9% availability SLO over a 30-day window by default.
The platform itself runs against:

- EKS API: 99.95% / 5min (pages on 5min downtime)
- Platform Ingress: < 5% 5xx over 5min (pages)
- Velero: backups within last 2h (pages on 15m)
- Cert-Manager: certs renew > 14d before expiry (medium)
- ECR replication: < 30min lag (medium)

Multi-window multi-burn-rate alerting: 1h/5m at 14× burn-rate pages
("fast burn"); 6h/30m at 6× tickets ("slow burn"). See `slo-rules/tenant-slo-burn-rate.yaml`.

## Where to add new alerts

- Platform-wide → `slo-rules/<topic>.yaml` (PrometheusRule with `release: kube-prometheus-stack` label).
- Tenant-specific → tenant's own AlertmanagerConfig in their namespace (they self-service).
- Tenant SLO recording rules → already generic in `slo-rules/tenant-slo-burn-rate.yaml`.

## Dashboard authoring

- Drop a `.json` into `grafana-dashboards/`.
- Add to `kustomization.yaml` `configMapGenerator.files` with the right `grafana_folder` annotation.
- Sidecar picks it up within ~30s.
- Use the platform-provided datasource UIDs (`prometheus`, `tempo`, `cloudwatch`).

## OpenTelemetry routing

The OTel Collector DaemonSet receives:
- OTLP/grpc on `:4317` (in-cluster trace + metric clients)
- OTLP/http on `:4318`
- Forwarded logs from Fluent Bit on `:24224`

It exports:
- Traces → Tempo (in-cluster)
- Logs → CloudWatch (via the IRSA SA in the collector chart)
- Metrics → Prometheus remote-write (only application metrics; node/pod metrics go straight to Prometheus)
