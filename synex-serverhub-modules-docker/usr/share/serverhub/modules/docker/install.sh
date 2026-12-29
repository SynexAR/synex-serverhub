#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing Docker CE..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# 1. VERIFY DOCKER SERVICE
# ============================================
echo "Verifying Docker installation..."

# Docker packages installed by ServerHub
systemctl enable docker
systemctl start docker

# ============================================
# 2. VERIFY INSTALLATION
# ============================================
echo "Verifying Docker..."

# Check Docker version
DOCKER_VERSION=$(docker --version 2>/dev/null || echo "NOT_INSTALLED")

if [[ "$DOCKER_VERSION" == "NOT_INSTALLED" ]]; then
    echo "ERROR: Docker installation failed"
    exit 1
fi

# Check Docker service
if ! systemctl is-active --quiet docker; then
    echo "ERROR: Docker service is not running"
    exit 1
fi

# Test Docker
if ! docker run --rm hello-world >/dev/null 2>&1; then
    echo "WARNING: Docker test failed, but service is running"
fi

# ============================================
# 3. ADD CURRENT USER TO DOCKER GROUP (if not root)
# ============================================
if [ -n "$SUDO_USER" ] && [ "$SUDO_USER" != "root" ]; then
    echo "Adding user $SUDO_USER to docker group..."
    usermod -aG docker "$SUDO_USER"
    track_change "user" "$SUDO_USER added to docker group"
    echo "User $SUDO_USER added to docker group (logout required)"
fi

echo ""
echo "============================================"
echo "Docker CE installed successfully!"
echo "============================================"
echo ""
echo "Docker Version: $DOCKER_VERSION"
echo ""
echo "Verify installation:"
echo "  docker --version"
echo "  docker run hello-world"
echo ""
if [ -n "$SUDO_USER" ] && [ "$SUDO_USER" != "root" ]; then
    echo "Note: User '$SUDO_USER' added to docker group."
    echo "      Logout and login again to use docker without sudo."
fi
echo "============================================"

exit 0
