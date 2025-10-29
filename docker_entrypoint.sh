#!/bin/bash

set -e

# Set up signal handlers
trap 'echo "Received shutdown signal, exiting..."; exit 0' SIGTERM SIGINT

BACKUP_FILE="channel.backup"
LOCAL_BACKUP="/mnt/lnd/data/chain/bitcoin/mainnet/${BACKUP_FILE}"
STATS_FILE="/app/data/start9/stats.yaml"
STATUS_FILE="/app/data/start9/last_backup_status"
WATCH_DIR=$(dirname "$LOCAL_BACKUP")
LAST_KNOWN_HASH=""
IS_COPYING=0  # concurrency guard to avoid overlapping uploads

# Read SMB connection info from config.yaml
FULL_SMB_PATH=$(yq e '.smb_path' /app/data/start9/config.yaml)
SMB_USER=$(yq e '.smb_user' /app/data/start9/config.yaml)
SMB_PASS=$(yq e '.smb_password' /app/data/start9/config.yaml)

# Default to empty if missing
FULL_SMB_PATH=${FULL_SMB_PATH:-""}

# Validate configuration early
if [[ -z "$FULL_SMB_PATH" || "$FULL_SMB_PATH" == "null" ]]; then
  echo "ERROR: SMB path not configured"
  update_stats "Configuration Error - SMB path missing"
  exit 1
fi

if [[ -z "$SMB_USER" || "$SMB_USER" == "null" ]]; then
  echo "ERROR: SMB username not configured"
  update_stats "Configuration Error - SMB user missing"
  exit 1
fi

if [[ -z "$SMB_PASS" || "$SMB_PASS" == "null" ]]; then
  echo "ERROR: SMB password not configured"
  update_stats "Configuration Error - SMB password missing"
  exit 1
fi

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

# Function to test SMB connection
test_smb_connection() {
  echo "Testing SMB connection to $SMB_SHARE..."
  if smbclient "$SMB_SHARE" "$SMB_PASS" -U "$SMB_USER" -c "ls" >/dev/null 2>&1; then
    echo "SMB connection test successful"
    return 0
  else
    echo "SMB connection test failed"
    return 1
  fi
}

# Function to wait for SMB connection
wait_for_smb_connection() { 
  while true; do
    if test_smb_connection; then
      echo "SMB connection established, proceeding..."
      return 0
    else
      echo "Cannot connect to SMB share. Retrying in 30 seconds..."
      update_stats "Waiting for SMB" "Cannot connect to SMB share"
      # Update status file to indicate connection failure
      echo "0" > "$STATUS_FILE"
      sleep 30
    fi
  done
}

# Function to update stats file
update_stats() {
  local status="$1"
  local error_detail="${2:-}"
  local timestamp=$(date '+%Y-%m-%d %H:%M:%S UTC')
  
  # Create status message without timestamp for health check
  if [[ -n "$error_detail" ]]; then
    status_message="$status ($error_detail)"
  else
    status_message="$status"
  fi
  
  cat > "$STATS_FILE" << EOF
version: 2
data:
  "Last backup status":
    type: string
    value: "$status_message"
    description: "Current backup status"
    copyable: false
    qr: false
    masked: false
  "Last backup time":
    type: string
    value: "$timestamp"
    description: "Last backup attempt time"
    copyable: false
    qr: false
    masked: false
EOF
}

# Function to perform the copy
copy_backup() {
  local quiet_mode="${1:-0}"  # pass 1 to suppress non-essential logs when no work is needed

  if [ "$IS_COPYING" -eq 1 ]; then
    return
  fi
  IS_COPYING=1

  if [ ! -f "$LOCAL_BACKUP" ]; then
    if [ "$quiet_mode" -ne 1 ]; then
      echo "Backup file not found: $LOCAL_BACKUP"
    fi
    update_stats "Error" "Backup file not found"
    IS_COPYING=0
    return
  fi

  # Calculate current file hash
  CURRENT_HASH=$(sha256sum "$LOCAL_BACKUP" | cut -d' ' -f1)
  
  # If unchanged and quiet, just exit silently; if not quiet, log skip
  if [ "$CURRENT_HASH" = "$LAST_KNOWN_HASH" ]; then
    if [ "$quiet_mode" -ne 1 ]; then
      echo "File hash unchanged ($CURRENT_HASH). Skipping upload."
    fi
    IS_COPYING=0
    return
  fi

  # Keep uploading until the file hash doesn't change during upload
  while true; do
    echo "Copying ${LOCAL_BACKUP} to ${SMB_SHARE}/${SMB_DEST}/${BACKUP_FILE}..."
    
    # Calculate SHA256 hash before upload
    HASH_BEFORE=$(sha256sum "$LOCAL_BACKUP" | cut -d' ' -f1)
    echo "File hash before upload: $HASH_BEFORE"

    if [ -n "$SMB_DEST" ]; then
      CMD="recurse; mkdir ${SMB_DEST}; cd ${SMB_DEST}; put ${LOCAL_BACKUP} ${BACKUP_FILE}"
    else
      CMD="put ${LOCAL_BACKUP} ${BACKUP_FILE}"
    fi

    # Perform the upload
    error_msg=$(smbclient "$SMB_SHARE" "$SMB_PASS" -U "$SMB_USER" -c "${CMD}" 2>&1)
    if [ $? -eq 0 ]; then
      echo "Upload completed successfully."
      
      # Calculate SHA256 hash after upload to check if file changed during upload
      HASH_AFTER=$(sha256sum "$LOCAL_BACKUP" | cut -d' ' -f1)      
      if [ "$HASH_BEFORE" = "$HASH_AFTER" ]; then
        echo "Hash verification passed. Upload is complete."
        # Update the last known hash after successful upload
        LAST_KNOWN_HASH="$HASH_AFTER"
        # Update stats file with successful backup
        update_stats "Success"
        # Write success status to status file
        echo "1" > "$STATUS_FILE"
        break
      else
        echo "File changed during upload (hash mismatch). Retrying upload..."
      fi
    else
      # Extract just the error message from the output
      error_msg=$(echo "$error_msg" | tail -1 | sed 's/.*: //')
      if [ -z "$error_msg" ]; then
        error_msg="Unknown SMB error"
      fi
      
      echo "Upload failed: $error_msg"
      echo "Retrying in 30 seconds..."
      update_stats "Failed" "$error_msg"
      echo "0" > "$STATUS_FILE"
      sleep 30
    fi
  done
  IS_COPYING=0
}

# Startup
echo "Starting LND backup watcher..."

update_stats "Starting"

# Test SMB connection before proceeding
echo "Checking SMB connection..."
wait_for_smb_connection

# Initialize status file (0 = no successful backup yet)
echo "0" > "$STATUS_FILE"

# Initial backup if file exists
if [ -f "$LOCAL_BACKUP" ]; then
  echo "Performing initial backup..."
  copy_backup
fi

# Watch for changes
echo "Starting file watcher..."
while true; do
  if [ -d "$WATCH_DIR" ]; then
    # Use timeout so we do a silent periodic check even if no events fire
    EVENT=$(inotifywait -t 3600 -e close_write,create,move "$WATCH_DIR" --format '%w%f' 2>/dev/null || true)
    if [ -n "$EVENT" ]; then
      if [ "$EVENT" = "$LOCAL_BACKUP" ]; then
        echo "Detected change in $LOCAL_BACKUP (event: $EVENT)"
        sleep 1
        copy_backup
      fi
    else
      # Timeout: attempt backup in quiet mode (will only log if an upload actually happens)
      copy_backup 1
    fi
  else
    echo "Directory not found: $WATCH_DIR. Retrying..."
    update_stats "Waiting" "LND directory not available"
    sleep 10
  fi
done
