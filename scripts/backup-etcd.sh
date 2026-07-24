#!/usr/bin/env bash
###############################################################################
# backup-etcd.sh — snapshot etcd and ship it to S3.
#
# etcd holds the entire cluster state. Losing it without a snapshot means
# rebuilding every namespace, Secret and CRD by hand. Run this on a schedule
# (systemd timer or CronJob), not only before upgrades.
#
#   sudo ./backup-etcd.sh prod        # run on a control plane node
###############################################################################
set -euo pipefail

ENVIRONMENT="${1:-prod}"
BUCKET="${ETCD_BACKUP_BUCKET:-ivolve-${ENVIRONMENT}-backup}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
SNAPSHOT="/tmp/etcd-snapshot-${STAMP}.db"

readonly ENDPOINTS="https://127.0.0.1:2379"
readonly CACERT="/etc/kubernetes/pki/etcd/ca.crt"
readonly CERT="/etc/kubernetes/pki/etcd/server.crt"
readonly KEY="/etc/kubernetes/pki/etcd/server.key"

command -v etcdctl >/dev/null \
    || { echo "etcdctl not found — run this on a control plane node" >&2; exit 1; }

echo "Snapshotting etcd"
ETCDCTL_API=3 etcdctl \
    --endpoints="$ENDPOINTS" \
    --cacert="$CACERT" --cert="$CERT" --key="$KEY" \
    snapshot save "$SNAPSHOT"

# A snapshot that has not been verified is not a backup. Check it before
# trusting it, and before the only copy of the good one ages out.
ETCDCTL_API=3 etcdctl --write-out=table snapshot status "$SNAPSHOT"

SIZE="$(stat -c%s "$SNAPSHOT")"
(( SIZE > 1024 )) || { echo "snapshot is implausibly small (${SIZE} bytes)" >&2; exit 1; }

echo "Uploading to s3://$BUCKET/etcd/"
aws s3 cp "$SNAPSHOT" "s3://$BUCKET/etcd/etcd-snapshot-${STAMP}.db" \
    --sse aws:kms \
    --storage-class STANDARD_IA

rm -f "$SNAPSHOT"

echo "Done: s3://$BUCKET/etcd/etcd-snapshot-${STAMP}.db"
echo "Restore procedure: docs/runbooks.md#etcd-restore"
