#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling Docker CE..."

REMOVE_DATA="${REMOVE_DATA:-no}"

# ============================================
# 1. STOP SERVICES
# ============================================
echo "Stopping Docker service..."
systemctl stop docker 2>/dev/null || true
systemctl stop containerd 2>/dev/null || true

# ============================================
# 2. DISABLE SERVICES
# ============================================
echo "Disabling services..."
systemctl disable docker 2>/dev/null || true
systemctl disable containerd 2>/dev/null || true

# ============================================
# 3. REMOVE PACKAGES
# ============================================
echo "Removing Docker packages..."

apt-get -y -q -o Dpkg::Options::="--force-confdef" \
           -o Dpkg::Options::="--force-confold" \
           purge docker-ce docker-ce-cli containerd.io \
           docker-buildx-plugin docker-compose-plugin 2>&1 || true

apt-get -y -q autoremove 2>&1 || true
apt-get -y -q autoclean 2>&1 || true

# ============================================
# 4. REMOVE REPOSITORY
# ============================================
echo "Removing Docker repository..."

rm -f /etc/apt/sources.list.d/docker.list
rm -f /etc/apt/keyrings/docker.asc

apt-get -qq update 2>&1 || true

# ============================================
# 5. REMOVE DATA
# ============================================
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing Docker data..."

    # Remove Docker data directory
    rm -rf /var/lib/docker
    rm -rf /var/lib/containerd

    # Remove configuration
    rm -rf /etc/docker

    echo "All Docker data and configuration removed"
else
    echo "Keeping Docker data and images"
    echo "To remove manually:"
    echo "  sudo rm -rf /var/lib/docker"
    echo "  sudo rm -rf /var/lib/containerd"
fi

echo ""
echo "Docker CE uninstalled successfully!"
exit 0
