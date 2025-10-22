# LND Channel Backup Instructions

- Configure the Samba (SMB) location (e.g., //server/share/folder) and credentials in the service settings after installation.
- Start the service
- The service will automatically back up the `channel.backup` file from LND to the specified SMB location at startup and whenever the `channel.backup` file changes.

# Notes

The LND channel.backup file is only updated when you open or close lightning channels. If you do not open or close lightning channels regularly, it is expected that the backup file (and thus the last backup time) will not change frequently.
