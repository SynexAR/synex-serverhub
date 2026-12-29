#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling Keycloak..."

REMOVE_DATA="${REMOVE_DATA:-no}"
KC_DIR="/opt/keycloak"

# ============================================
# 1. STOP AND REMOVE CONTAINERS
# ============================================
echo "Stopping Keycloak containers..."

if [ -d "${KC_DIR}" ]; then
    cd "${KC_DIR}"
    docker compose down 2>/dev/null || true

    # Remove containers if still exist
    docker rm -f keycloak keycloak-db 2>/dev/null || true
fi

# ============================================
# 2. REMOVE DOCKER IMAGES
# ============================================
echo "Removing Docker images..."

# Only remove if no other containers are using them
KC_CONTAINERS=$(docker ps -a -q --filter ancestor=quay.io/keycloak/keycloak:26.7.0 2>/dev/null | wc -l)
if [ "$KC_CONTAINERS" -eq 0 ]; then
    docker rmi quay.io/keycloak/keycloak:26.7.0 2>/dev/null || true
else
    echo "Keeping keycloak:26.7.0 image (other containers using it)"
fi

POSTGRES_CONTAINERS=$(docker ps -a -q --filter ancestor=postgres:17 2>/dev/null | wc -l)
if [ "$POSTGRES_CONTAINERS" -eq 0 ]; then
    docker rmi postgres:17 2>/dev/null || true
else
    echo "Keeping postgres:17 image (other containers using it)"
fi

# ============================================
# 3. REMOVE INSTALLATION FILES
# ============================================
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing all Keycloak data..."

    rm -rf "${KC_DIR}"
    rm -f /root/.keycloak_credentials

    echo "All data removed (realm, users, database, configuration)"
else
    echo "Keeping Keycloak data"
    echo ""
    echo "Configuration and data preserved in: ${KC_DIR}"
    echo ""
    echo "This includes:"
    echo "  - PostgreSQL database (realms, users, clients): ${KC_DIR}/db/"
    echo "  - Compose file: ${KC_DIR}/docker-compose.yml"
    echo "  - Environment file: ${KC_DIR}/.env"
    echo "  - Credentials: /root/.keycloak_credentials"
    echo ""
    echo "To remove data manually:"
    echo "  sudo rm -rf ${KC_DIR}"
    echo "  sudo rm -f /root/.keycloak_credentials"
fi

echo ""
echo "============================================"
echo "Keycloak uninstalled successfully!"
echo "============================================"
echo ""
echo "To uninstall dependencies, use ServerHub."
echo "============================================"

exit 0
