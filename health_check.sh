#!/bin/bash

STATUS_FILE="/app/data/start9/last_backup_status"
STATS_FILE="/app/data/start9/stats.yaml"

# Check if the status file exists
if [ ! -f "$STATUS_FILE" ]; then
    echo "Backup status unknown - no backup attempts yet"
    exit 1
fi

# Read the status from the file
STATUS=$(cat "$STATUS_FILE" 2>/dev/null || echo "0")

# Get additional context from stats file if available
LAST_BACKUP_STATUS=""
if [ -f "$STATS_FILE" ]; then
    LAST_BACKUP_STATUS=$(yq e '.data["Last backup status"].value' "$STATS_FILE" 2>/dev/null || echo "")
fi

# Check the status and output appropriate message
if [ "$STATUS" = "1" ]; then
    exit 0
else
    if [ -n "$LAST_BACKUP_STATUS" ]; then
        echo "Last backup failed or incomplete: $LAST_BACKUP_STATUS" >&2
    else
        echo "Last backup failed or incomplete" >&2
    fi
    exit 1
fi