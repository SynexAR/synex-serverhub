#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling Prometheus monitoring stack..."

REMOVE_DATA="${REMOVE_DATA:-no}"
PROM_DIR="/opt/prometheus"

# ============================================
# 1. STOP AND REMOVE CONTAINERS
# ============================================
echo "Stopping Prometheus containers..."

if [ -d "${PROM_DIR}" ]; then
    cd "${PROM_DIR}"
    docker compose down 2>/dev/null || true

    # Remove containers if still present
    docker rm -f prometheus alertmanager node-exporter cadvisor blackbox-exporter 2>/dev/null || true
fi

# ============================================
# 2. REMOVE DOCKER IMAGES
# ============================================
echo "Removing Docker images..."

# Only remove each image if no other container is using it
for IMAGE in \
    "prom/prometheus:v3.13.1" \
    "prom/alertmanager:v0.33.1" \
    "prom/node-exporter:v1.12.0" \
    "prom/blackbox-exporter:v0.28.0" \
    "ghcr.io/google/cadvisor:v0.60.5"
do
    IMG_CONTAINERS=$(docker ps -a -q --filter ancestor="${IMAGE}" 2>/dev/null | wc -l)
    if [ "$IMG_CONTAINERS" -eq 0 ]; then
        docker rmi "${IMAGE}" 2>/dev/null || true
    else
        echo "Keeping ${IMAGE} (other containers using it)"
    fi
done

# ============================================
# 3. REMOVE INSTALLATION FILES
# ============================================
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing all Prometheus data and configuration..."

    rm -rf "${PROM_DIR}"
    rm -f /root/.prometheus_credentials

    echo "All data removed (metrics database, configuration, alert rules)"
else
    echo "Keeping Prometheus data and configuration"
    echo ""
    echo "Configuration and metrics preserved in: ${PROM_DIR}"
    echo ""
    echo "This includes:"
    echo "  - Metrics database (TSDB): ${PROM_DIR}/data/prometheus"
    echo "  - Scrape configuration:    ${PROM_DIR}/prometheus.yml"
    echo "  - Alert rules:             ${PROM_DIR}/rules/"
    echo "  - Alertmanager config:     ${PROM_DIR}/alertmanager.yml"
    echo "  - Blackbox config:         ${PROM_DIR}/blackbox.yml"
    echo "  - Info file:               /root/.prometheus_credentials"
    echo ""
    echo "To remove data manually:"
    echo "  sudo rm -rf ${PROM_DIR}"
    echo "  sudo rm -f /root/.prometheus_credentials"
fi

echo ""
echo "============================================"
echo "Prometheus stack uninstalled successfully!"
echo "============================================"
echo ""
echo "NOTE: Docker was NOT removed."
echo "To uninstall Docker, use ServerHub."
echo "============================================"

exit 0
