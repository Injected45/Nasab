#!/usr/bin/env bash
# Nightly backup: MySQL dump + narration audio, copied off-site, 30-day retention.
# Cron (as the deploy user):  15 2 * * *  /var/www/nasab/backend/deploy/backup.sh
#
# Requires: ~/.my.cnf with [mysqldump] user/password (never put passwords here),
# and rclone configured with a remote named in BACKUP_REMOTE (e.g. "b2:nasab-backups").

set -euo pipefail

APP_DIR="${APP_DIR:-/var/www/nasab/backend}"
DB_NAME="${DB_NAME:-nasab}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/nasab}"
BACKUP_REMOTE="${BACKUP_REMOTE:?set BACKUP_REMOTE, e.g. b2:nasab-backups}"
KEEP_DAYS="${KEEP_DAYS:-30}"

stamp="$(date +%F)"
mkdir -p "$BACKUP_DIR"

# Consistent InnoDB snapshot without locking the tables.
mysqldump --single-transaction --routines --default-character-set=utf8mb4 "$DB_NAME" \
  | gzip -9 > "$BACKUP_DIR/db-$stamp.sql.gz"

tar -czf "$BACKUP_DIR/narrations-$stamp.tar.gz" -C "$APP_DIR/storage/app/private" narrations

rclone copy "$BACKUP_DIR" "$BACKUP_REMOTE" --include "*-$stamp.*"

find "$BACKUP_DIR" -type f -mtime +"$KEEP_DAYS" -delete
rclone delete "$BACKUP_REMOTE" --min-age "${KEEP_DAYS}d"

echo "backup $stamp ok"
