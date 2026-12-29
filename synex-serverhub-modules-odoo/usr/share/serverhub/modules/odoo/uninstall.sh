#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling Odoo..."

REMOVE_DATA="${REMOVE_DATA:-no}"
ODOO_DIR="/opt/odoo"

# ============================================
# 1. STOP AND REMOVE CONTAINERS
# ============================================
echo "Stopping Odoo containers..."

if [ -d "${ODOO_DIR}" ]; then
    cd "${ODOO_DIR}"
    docker compose down 2>/dev/null || true

    # Remove containers if still exist
    docker rm -f odoo odoo-db 2>/dev/null || true
fi

# ============================================
# 2. REMOVE DOCKER IMAGES
# ============================================
echo "Removing Docker images..."

# Only remove if no other containers are using them
ODOO_CONTAINERS=$(docker ps -a -q --filter ancestor=odoo:19.0 2>/dev/null | wc -l)
if [ "$ODOO_CONTAINERS" -eq 0 ]; then
    docker rmi odoo:19.0 2>/dev/null || true
else
    echo "Keeping odoo:18.0 image (other containers using it)"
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
    echo "Removing all Odoo data..."

    rm -rf "${ODOO_DIR}"
    rm -f /root/.odoo_credentials

    echo "All data removed (databases, custom modules, configurations)"
else
    echo "Keeping Odoo data"
    echo ""
    echo "Configuration and data preserved in: ${ODOO_DIR}"
    echo ""
    echo "This includes:"
    echo "  - All databases: ${ODOO_DIR}/db/"
    echo "  - Custom modules: ${ODOO_DIR}/addons/"
    echo "  - Odoo configuration: ${ODOO_DIR}/odoo.conf"
    echo "  - File storage: ${ODOO_DIR}/odoo-data/"
    echo ""
    echo "To remove data manually:"
    echo "  sudo rm -rf ${ODOO_DIR}"
    echo "  sudo rm -f /root/.odoo_credentials"
fi

echo ""
echo "============================================"
echo "Odoo uninstalled successfully!"
echo "============================================"
echo ""
echo "To uninstall dependencies, use ServerHub."
echo "============================================"

exit 0
