# Disaster Recovery — operational model

The platform runs active-passive across two AWS regions: us-east-1 primary,
us-west-2 warm standby. DR is exercised, not hoped for.

## Backup

Velero schedules backups against the bucket created by `terraform-aws-velero-backend`:

- `hourly-full-cluster` — every hour at :17, 30-day retention.
- `daily-full-cluster` — daily at 04:23 UTC, 90-day retention.
- `tenant-EXAMPLE` — per-tenant Schedule materialized by the TenantRBAC
  controller from one of the tenants' Tenant CRDs, every 2h, 30-day retention.

Plus the S3 bucket itself has 90-day non-current version retention and
cross-region replication to the DR bucket (configured by the Velero backend
module's `dr_region` input).

## Restore-verification

`velero-schedules/restore-verification-cronjob.yaml` runs weekly. It picks the
latest `platform.mtkp/backup-type=hourly-full` backup, restores into the
isolated `velero-verify-<ts>` namespace, asserts at least one resource came
back, then cleans up.

If the verification fails, `VeleroRestoreVerificationFailed` alert fires.
This is the only signal that prevents "we have backups we've never tested."

## Failover

Two modes:

- **Automatic**: Route 53 health check on prod's `/healthz` fails 3× → failover
  record activates → DNS clients shift to prod-dr's ALB. See
  [the failover runbook](https://github.com/example/mtkp-platform-live/blob/main/docs/runbooks/failover-prod-to-dr.md).
- **Manual**: an operator runs `scripts/dr/force-failover.sh --env prod`
  (in `mtkp-platform-live`). Used during planned maintenance or when the
  health check is itself broken.

## Drills

- **Weekly automated drill** against staging via
  `.github/workflows/break-prod-drill.yml` (Wednesday 18:00 UTC). Disables
  `/healthz` for 5 minutes, then restores.
- **Quarterly prod drill** with humans. See
  [`dr-drill-procedure.md`](https://github.com/example/mtkp-platform-live/blob/main/docs/runbooks/dr-drill-procedure.md)
  in mtkp-platform-live.

## SLOs covering DR readiness

- `VeleroBackupFailed`, `VeleroScheduleStale`, `VeleroRestoreVerificationFailed` — all in `slo-rules/velero-backup.yaml`.
- `ECRReplicationLag` — if container images aren't current in DR, a failover lands on stale code.

## Recovery objectives

- RTO (Recovery Time Objective): 5 min (Route 53 health-check propagation window).
- RPO (Recovery Point Objective): 1 h (the worst-case window between the last
  hourly Velero backup and a failure).

Both are validated by the quarterly drill.
