#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling FreeIPA Server..."

REMOVE_DATA="${REMOVE_DATA:-no}"
FREEIPA_DIR="/opt/freeipa"
FREEIPA_DATA="/opt/freeipa-data"

# ============================================
# 1. STOP AND REMOVE CONTAINERS
# ============================================
echo "Stopping FreeIPA container..."

if [ -d "${FREEIPA_DIR}" ]; then
    cd "${FREEIPA_DIR}"
    docker compose down 2>/dev/null || true
    docker rm -f freeipa 2>/dev/null || true
fi

# ============================================
# 2. REMOVE DOCKER IMAGES
# ============================================
echo "Removing FreeIPA Docker image..."

docker rmi freeipa/freeipa-server:almalinux-10 2>/dev/null || true

# ============================================
# 3. REMOVE FILES AND DATA
# ============================================
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing all FreeIPA data..."
    rm -rf "${FREEIPA_DATA}"
    rm -rf "${FREEIPA_DIR}"

    # Remove credentials (data is being fully removed)
    rm -f /root/.freeipa_credentials

    echo "All data removed"
else
    echo "Removing configuration (preserving data)..."
    rm -f "${FREEIPA_DIR}/docker-compose.yml"
    echo ""
    echo "NOTE: FreeIPA data and credentials preserved."
    echo "  Data: ${FREEIPA_DATA}"
    echo "  Credentials: /root/.freeipa_credentials"
    echo "To remove all data manually: rm -rf ${FREEIPA_DATA} ${FREEIPA_DIR}"
fi

# ============================================
# 4. FINAL NOTES
# ============================================
echo ""
echo "FreeIPA Server has been uninstalled"
echo ""
echo "NOTE: Docker was NOT removed."
echo "To uninstall Docker, use ServerHub."
echo ""
echo "NOTE: If clients were joined to this domain, they will need"
echo "to be manually removed with: sudo ipa-client-install --uninstall"
