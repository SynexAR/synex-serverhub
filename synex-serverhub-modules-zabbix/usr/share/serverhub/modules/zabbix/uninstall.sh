#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling Zabbix 7.0..."

REMOVE_DATA="${REMOVE_DATA:-no}"

# ============================================
# 1. STOP SERVICES
# ============================================
echo "Stopping services..."
systemctl stop zabbix-server 2>/dev/null || true
systemctl stop zabbix-agent 2>/dev/null || true
systemctl stop nginx 2>/dev/null || true
systemctl stop php8.4-fpm 2>/dev/null || true

# ============================================
# 2. DISABLE SERVICES
# ============================================
echo "Disabling services..."
systemctl disable zabbix-server 2>/dev/null || true
systemctl disable zabbix-agent 2>/dev/null || true
systemctl disable nginx 2>/dev/null || true
systemctl disable php8.4-fpm 2>/dev/null || true

# ============================================
# 3. REMOVE PACKAGES
# ============================================
# nginx and php-fpm are purged (config is regenerated on install).
# Zabbix packages and PostgreSQL handling depends on REMOVE_DATA:
#   - no:  remove (keeps /etc/zabbix config and /var/lib/postgresql
#          database so a reinstall recovers everything)
#   - yes: purge (cleans dpkg state, config and data completely)
echo "Removing packages..."

apt-get -y -q -o Dpkg::Options::="--force-confdef" \
           -o Dpkg::Options::="--force-confold" \
           purge nginx php8.4-fpm php8.4-pgsql 2>&1 || true

if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Stopping PostgreSQL and purging everything..."

    # Drop database and user first (while PostgreSQL is still running)
    systemctl start postgresql 2>/dev/null || true
    sleep 2
    sudo -u postgres psql -c "DROP DATABASE IF EXISTS zabbix;" 2>/dev/null || true
    sudo -u postgres psql -c "DROP USER IF EXISTS zabbix;" 2>/dev/null || true
    systemctl stop postgresql 2>/dev/null || true

    # Purge Zabbix packages and PostgreSQL completely
    apt-get -y -q purge zabbix-server-pgsql zabbix-frontend-php \
               zabbix-nginx-conf zabbix-sql-scripts zabbix-agent \
               postgresql-17 postgresql-common postgresql-client-common 2>&1 || true
else
    echo "Removing packages but keeping config and database..."

    # Remove (not purge) Zabbix packages and PostgreSQL: this keeps
    # /etc/zabbix (with DBPassword) and /var/lib/postgresql (the database)
    apt-get -y -q remove zabbix-server-pgsql zabbix-frontend-php \
               zabbix-nginx-conf zabbix-sql-scripts zabbix-agent \
               postgresql-17 2>&1 || true
fi

apt-get -y -q autoremove 2>&1 || true
apt-get -y -q autoclean 2>&1 || true

# ============================================
# 4. REMOVE REPOSITORY
# ============================================
echo "Removing Zabbix repository..."

apt-get -y -q purge zabbix-release 2>&1 || true
rm -f /etc/apt/sources.list.d/zabbix.list
apt-get -qq update 2>&1 || true

# ============================================
# 5. REMOVE CONFIGURATION AND DATA
# ============================================
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing all Zabbix data and configuration..."

    # Remove Zabbix directories
    rm -rf /etc/zabbix
    rm -rf /var/lib/zabbix
    rm -rf /var/log/zabbix

    # Remove PostgreSQL data and config
    rm -rf /var/lib/postgresql
    rm -rf /etc/postgresql

    # Remove nginx/php leftovers
    rm -rf /var/log/nginx

    # Remove credentials
    rm -f /root/.zabbix_credentials

    echo "All data and configuration removed"
else
    echo "Keeping Zabbix configuration and database"
    echo ""
    echo "Zabbix packages were removed, but config and database were"
    echo "preserved so a reinstall recovers everything:"
    echo "  /etc/zabbix              (server config with DB password)"
    echo "  /var/lib/postgresql      (the Zabbix database)"
    echo "  /root/.zabbix_credentials"
    echo ""
    echo "To remove all data manually:"
    echo "  sudo apt-get purge zabbix-server-pgsql postgresql-17"
    echo "  sudo rm -rf /etc/zabbix /var/lib/zabbix /var/lib/postgresql"
    echo "  sudo rm -f /root/.zabbix_credentials"
fi

echo ""
echo "Zabbix 7.0 uninstalled successfully!"
exit 0
