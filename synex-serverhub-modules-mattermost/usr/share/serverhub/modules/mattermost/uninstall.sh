#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling Mattermost..."

REMOVE_DATA="${REMOVE_DATA:-no}"

# ============================================
# 1. STOP AND DISABLE SERVICES
# ============================================
echo "Stopping services..."
systemctl stop mattermost 2>/dev/null || true
systemctl disable mattermost 2>/dev/null || true

# Remove systemd unit
rm -f /etc/systemd/system/mattermost.service
systemctl daemon-reload 2>/dev/null || true

# ============================================
# 2. REMOVE PACKAGES
# ============================================
# PostgreSQL handling depends on REMOVE_DATA:
#   - no:  remove (keeps /var/lib/postgresql so the database survives)
#   - yes: purge (cleans dpkg state, config and data completely)
echo "Removing packages..."

if [ "$REMOVE_DATA" = "yes" ]; then
    # Drop database first (while PostgreSQL is still running)
    systemctl start postgresql 2>/dev/null || true
    sleep 2
    sudo -u postgres psql -c "DROP DATABASE IF EXISTS mattermost;" 2>/dev/null || true
    sudo -u postgres psql -c "DROP USER IF EXISTS mmuser;" 2>/dev/null || true
    systemctl stop postgresql 2>/dev/null || true

    apt-get -y -q purge postgresql postgresql-contrib postgresql-common \
               postgresql-client-common 2>&1 || true
else
    systemctl stop postgresql 2>/dev/null || true
    apt-get -y -q remove postgresql postgresql-contrib 2>&1 || true
fi

apt-get -y -q autoremove 2>&1 || true
apt-get -y -q autoclean 2>&1 || true

# ============================================
# 3. REMOVE MATTERMOST FILES (always)
# ============================================
echo "Removing Mattermost files..."
rm -rf /opt/mattermost

# Remove mattermost system user
if id mattermost >/dev/null 2>&1; then
    userdel mattermost 2>/dev/null || true
fi

# ============================================
# 4. REMOVE CONFIGURATION AND DATA
# ============================================
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing all data and configuration..."

    # Remove PostgreSQL data
    rm -rf /etc/postgresql
    rm -rf /var/lib/postgresql
    rm -rf /var/log/postgresql

    # Remove credentials
    rm -f /root/.mattermost_credentials

    echo "All data and configuration removed"
else
    echo "Keeping database and credentials"
    echo ""
    echo "Mattermost files were removed, but the database and credentials"
    echo "were preserved so a reinstall recovers everything:"
    echo "  Database 'mattermost' (in /var/lib/postgresql)"
    echo "  /root/.mattermost_credentials"
    echo ""
    echo "To remove all data manually:"
    echo "  sudo apt-get purge postgresql postgresql-contrib postgresql-common"
    echo "  sudo rm -rf /var/lib/postgresql /etc/postgresql"
    echo "  sudo rm -f /root/.mattermost_credentials"
fi

echo ""
echo "Mattermost uninstalled successfully!"
exit 0
