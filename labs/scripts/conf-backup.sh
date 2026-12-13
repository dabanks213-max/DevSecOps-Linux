#!/bin/bash
# conf-backup.sh — archive *.conf files into a timestamped tarball.
# Usage: ./conf-backup.sh [SRC_DIR] [DEST_DIR]   (defaults: /etc /backup)
#
# Lessons lived:
#   - compute STAMP once (a run crossing midnight must not split names)
#   - mkdir -p the dirs FIRST; don't assume they exist
#   - set -e + 2>/dev/null = silent death if a dir is missing (note 2.8)
set -euo pipefail

SRC="${1:-/etc}"
DEST="${2:-/backup}"
STAMP="$(date +%F)"            # compute ONCE
STAGING="$(mktemp -d)"         # clean staging area

mkdir -p "$DEST"              # make the destination first

# copy matching files preserving their paths into staging
find "$SRC" -type f -name '*.conf' -exec cp --parents {} "$STAGING" \;

tar czf "$DEST/conf-backup-$STAMP.tar.gz" -C "$STAGING" .
rm -rf "$STAGING"

echo "Backup written to $DEST/conf-backup-$STAMP.tar.gz"
