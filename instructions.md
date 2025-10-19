# LND Channel Backup Instructions

- Configure the Samba (SMB) location (e.g., //server/share) and credentials in the service settings after installation.
- Start the service
- The service will automatically back up the `channel.backup` file from LND to the specified SMB location at startup and whenever the `channel.backup` file changes.

