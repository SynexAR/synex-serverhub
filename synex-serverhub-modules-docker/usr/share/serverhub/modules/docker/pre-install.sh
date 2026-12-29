#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Pre-installation: Setting up Docker CE repository..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# REMOVE CONFLICTING PACKAGES
# ============================================
echo "Removing conflicting packages..."

for pkg in docker.io docker-doc docker-compose podman-docker containerd runc; do
    apt-get remove -y $pkg 2>/dev/null || true
done

# ============================================
# ADD DOCKER GPG KEY
# ============================================
echo "Adding Docker GPG key..."

# Ensure keyrings directory exists
install -m 0755 -d /etc/apt/keyrings
track_change "directory" "/etc/apt/keyrings"

# Download and install GPG key
curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
track_change "file" "/etc/apt/keyrings/docker.asc"

# ============================================
# ADD DOCKER REPOSITORY
# ============================================
echo "Adding Docker repository..."

# Add repository
echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian \
  $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
  tee /etc/apt/sources.list.d/docker.list > /dev/null

track_change "file" "/etc/apt/sources.list.d/docker.list"

# Update package lists
apt-get -qq update

echo "Docker CE repository configured successfully"
exit 0
