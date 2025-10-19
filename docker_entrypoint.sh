#!/bin/bash
set -e

BACKUP_FILE="channel.backup"
LOCAL_BACKUP="/mnt/lnd/data/chain/bitcoin/mainnet/${BACKUP_FILE}"
WATCH_DIR=$(dirname "$LOCAL_BACKUP")

# Read SMB connection info from config.yaml
FULL_SMB_PATH=$(yq e '.smb_path' /app/data/start9/config.yaml)
SMB_USER=$(yq e '.smb_user' /app/data/start9/config.yaml)
SMB_PASS=$(yq e '.smb_password' /app/data/start9/config.yaml)

# Default to empty if missing
FULL_SMB_PATH=${FULL_SMB_PATH:-""}

# Split FULL_SMB_PATH into SMB_SHARE and SMB_DEST ---
if [[ "$FULL_SMB_PATH" == //*/*/* ]]; then
  TMP="${FULL_SMB_PATH#//}"              # remove leading //
  SERVER="${TMP%%/*}"                    # extract server
  AFTER_SERVER="${TMP#*/}"               # remove server
  SHARE="${AFTER_SERVER%%/*}"            # extract share
  SUBPATH="${AFTER_SERVER#*/}"           # extract rest (subpath)
  SMB_SHARE="//${SERVER}/${SHARE}"
  SMB_DEST="${SUBPATH}"
  if [ "$SMB_DEST" = "$AFTER_SERVER" ]; then
    SMB_DEST=""
  fi
else
  # Path only includes server/share
  SMB_SHARE="$FULL_SMB_PATH"
  SMB_DEST=""
fi

# Function to perform the copy
copy_backup() {
  echo "Detected change, copying ${LOCAL_BACKUP} to ${SMB_SHARE}/${SMB_DEST}/${BACKUP_FILE}..."

  if [ ! -f "$LOCAL_BACKUP" ]; then
    echo "Backup file not found: $LOCAL_BACKUP"
    return
  fi

  if [ -n "$SMB_DEST" ]; then
    CMD="recurse; mkdir ${SMB_DEST}; cd ${SMB_DEST}; put ${LOCAL_BACKUP} ${BACKUP_FILE}"
  else
    CMD="put ${LOCAL_BACKUP} ${BACKUP_FILE}"
  fi

  smbclient "$SMB_SHARE" "$SMB_PASS" -U "$SMB_USER" -c "${CMD}" && \
    echo "Upload complete." || \
    echo "Upload failed."
}

# Startup
echo "Starting LND backup watcher..."

# Initial backup if file exists
if [ -f "$LOCAL_BACKUP" ]; then
  echo "Performing initial backup..."
  copy_backup
fi
  
# Watch for changes
while true; do
  if [ -d "$WATCH_DIR" ]; then
    # Watch for file create, modify, or move events
    echo "Watching for changes in $LOCAL_BACKUP..."
    EVENT=$(inotifywait -e close_write,create,move "$WATCH_DIR" --format '%w%f' 2>/dev/null)
    if [ "$EVENT" = "$LOCAL_BACKUP" ]; then
      echo "Detected change in $LOCAL_BACKUP (event: $EVENT)"
      copy_backup
    fi
  else
    echo "Directory not found: $WATCH_DIR. Retrying..."
    sleep 10
  fi
done
