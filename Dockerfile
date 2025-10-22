FROM alpine:3.22

# Install only what we need
RUN apk add --no-cache bash samba-client inotify-tools yq

# Create directories
RUN mkdir -p /mnt/smb /mnt/lnd /app/data

# Copy the watch script and health check script
COPY --chmod=755 docker_entrypoint.sh /usr/local/bin/docker_entrypoint.sh
COPY --chmod=755 health_check.sh /usr/local/bin/health_check.sh

# Environment variables
ENV SMB_PATH="//server/share/path"
ENV SMB_USER="user"
ENV SMB_PASS="password"

# Run watcher
CMD ["/usr/local/bin/docker_entrypoint.sh"]