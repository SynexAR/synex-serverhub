#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling Grafana..."

REMOVE_DATA="${REMOVE_DATA:-no}"

# ============================================
# 1. STOP AND DISABLE SERVICE
# ============================================
echo "Stopping Grafana service..."
systemctl stop grafana-server 2>/dev/null || true
systemctl disable grafana-server 2>/dev/null || true

# ============================================
# 2. REMOVE PACKAGE
# ============================================
# Grafana handling depends on REMOVE_DATA:
#   - no:  remove (keeps /var/lib/grafana so dashboards, datasources,
#          users and the changed admin password survive a reinstall)
#   - yes: purge (cleans dpkg state and config for a fully clean reinstall)
echo "Removing package..."

if [ "$REMOVE_DATA" = "yes" ]; then
    apt-get -y -q purge grafana 2>&1 || true
else
    apt-get -y -q remove grafana 2>&1 || true
fi

apt-get -y -q autoremove 2>&1 || true
apt-get -y -q autoclean 2>&1 || true

# ============================================
# 3. REMOVE REPOSITORY
# ============================================
echo "Removing Grafana repository..."
rm -f /etc/apt/sources.list.d/grafana.sources
rm -f /etc/apt/keyrings/grafana.gpg
apt-get -qq update 2>&1 || true

# ============================================
# 4. REMOVE CONFIGURATION AND DATA
# ============================================
rm -rf /var/lib/grafana/plugins-bundled

if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing all Grafana data and configuration..."

    # Remove Grafana data and config (package already purged above)
    rm -rf /var/lib/grafana
    rm -rf /etc/grafana
    rm -rf /var/log/grafana

    # Remove credentials
    rm -f /root/.grafana_credentials

    echo "All data and configuration removed"
else
    echo "Keeping Grafana data and configuration"
    echo ""
    echo "Grafana package was removed, but your data was preserved so a"
    echo "reinstall recovers everything:"
    echo "  /var/lib/grafana  (dashboards, datasources, users, database)"
    echo "  /etc/grafana      (configuration)"
    echo "  /root/.grafana_credentials"
    echo ""
    echo "To remove all data manually:"
    echo "  sudo apt-get purge grafana"
    echo "  sudo rm -rf /var/lib/grafana /etc/grafana"
    echo "  sudo rm -f /root/.grafana_credentials"
fi

echo ""
echo "Grafana uninstalled successfully!"
exit 0
