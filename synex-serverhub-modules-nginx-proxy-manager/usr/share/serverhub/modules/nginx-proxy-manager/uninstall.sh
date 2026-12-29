#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling Nginx Proxy Manager..."

REMOVE_DATA="${REMOVE_DATA:-no}"
NPM_DIR="/opt/nginx-proxy-manager"

# ============================================
# 1. STOP AND REMOVE CONTAINERS
# ============================================
echo "Stopping Nginx Proxy Manager..."

if [ -d "${NPM_DIR}" ]; then
    cd "${NPM_DIR}"
    docker compose down 2>/dev/null || true

    # Remove container if still exists
    docker rm -f nginx-proxy-manager 2>/dev/null || true
fi

# ============================================
# 2. REMOVE DOCKER IMAGE (optional)
# ============================================
echo "Removing Docker image..."
docker rmi jc21/nginx-proxy-manager:latest 2>/dev/null || true

# ============================================
# 3. REMOVE INSTALLATION FILES
# ============================================
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing all Nginx Proxy Manager data..."

    rm -rf "${NPM_DIR}"
    rm -f /root/.nginx-proxy-manager_credentials

    echo "All data removed"
else
    echo "Keeping Nginx Proxy Manager data"
    echo ""
    echo "Configuration and data preserved in: ${NPM_DIR}"
    echo ""
    echo "To remove data manually:"
    echo "  sudo rm -rf ${NPM_DIR}"
    echo "  sudo rm -f /root/.nginx-proxy-manager_credentials"
fi

echo ""
echo "Nginx Proxy Manager uninstalled successfully!"
exit 0
