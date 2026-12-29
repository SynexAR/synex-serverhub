#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling Netdata..."

REMOVE_DATA="${REMOVE_DATA:-no}"

# ============================================
# 1. STOP AND DISABLE SERVICE
# ============================================
echo "Stopping Netdata service..."
systemctl stop netdata 2>/dev/null || true
systemctl disable netdata 2>/dev/null || true

# ============================================
# 2. REMOVE PACKAGES
# ============================================
echo "Removing Netdata packages..."

apt-get -y -q purge \
    'netdata' \
    'netdata-*' \
    2>&1 || true

apt-get -y -q autoremove 2>&1 || true

# ============================================
# 3. REMOVE REPOSITORY CONFIGURATION
# ============================================
echo "Removing Netdata repository..."

rm -f /etc/apt/sources.list.d/netdata.sources
rm -f /usr/share/keyrings/netdata-archive-keyring.gpg

apt-get -qq update 2>&1 || true

# ============================================
# 4. REMOVE DATA (if requested)
# ============================================
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing Netdata data and configuration..."
    rm -rf /etc/netdata
    rm -rf /var/lib/netdata
    rm -rf /var/cache/netdata
    rm -rf /var/log/netdata
    echo "All Netdata data and configuration removed"
else
    echo "Keeping Netdata data and configuration"
    echo "To remove manually:"
    echo "  sudo rm -rf /etc/netdata /var/lib/netdata /var/cache/netdata /var/log/netdata"
fi

echo ""
echo "Netdata uninstalled successfully!"
exit 0
