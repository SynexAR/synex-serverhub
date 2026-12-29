#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling Nextcloud..."

REMOVE_DATA="${REMOVE_DATA:-no}"

NC_DIR="/var/www/html/nextcloud"

# ============================================
# 1. STOP SERVICES
# ============================================
echo "Stopping services..."
systemctl stop apache2 2>/dev/null || true
systemctl stop mariadb 2>/dev/null || true

# ============================================
# 2. DISABLE SERVICES
# ============================================
echo "Disabling services..."
systemctl disable apache2 2>/dev/null || true
systemctl disable mariadb 2>/dev/null || true

# ============================================
# 3. REMOVE PACKAGES
# ============================================
# Apache/PHP are always purged (their config is regenerated on install).
# MariaDB handling depends on REMOVE_DATA:
#   - no:  remove (keeps /var/lib/mysql so the database survives a reinstall)
#   - yes: purge (cleans dpkg state and config for a fully clean reinstall)
echo "Removing packages..."

apt-get -y -q -o Dpkg::Options::="--force-confdef" \
           -o Dpkg::Options::="--force-confold" \
           purge apache2 apache2-utils apache2-bin libapache2-mod-php \
           php php-cgi php-mysqli php-pear php-phpseclib php-mysql \
           php-mbstring php-zip php-gd php-curl php-common php-xml \
           php-intl php-bcmath php-gmp php-imagick php-apcu 2>&1 || true

if [ "$REMOVE_DATA" = "yes" ]; then
    apt-get -y -q purge mariadb-server mariadb-client mysql-common mariadb-common 2>&1 || true
else
    apt-get -y -q remove mariadb-server mariadb-client mysql-common 2>&1 || true
fi

apt-get -y -q autoremove 2>&1 || true
apt-get -y -q autoclean 2>&1 || true

# ============================================
# 4. REMOVE APPLICATION CODE (always)
# ============================================
# The application code is always removed. User data (config/ and data/)
# and the database are only removed when REMOVE_DATA=yes.
echo "Removing Nextcloud application code..."

if [ "$REMOVE_DATA" = "yes" ]; then
    # Remove everything including config and data
    rm -rf "${NC_DIR}"
else
    # Remove application code but preserve config/ and data/
    if [ -d "${NC_DIR}" ]; then
        find "${NC_DIR}" -mindepth 1 -maxdepth 1 \
            ! -name 'config' ! -name 'data' -exec rm -rf {} +
    fi
fi

# ============================================
# 5. REMOVE CONFIGURATION AND DATA
# ============================================
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing all data and configuration..."

    # Remove Apache config
    rm -rf /etc/apache2

    # Remove MariaDB data and config (package already purged above)
    rm -rf /etc/mysql
    rm -rf /var/lib/mysql

    # Remove credentials
    rm -f /root/.nextcloud_credentials

    # Remove logs
    rm -rf /var/log/apache2
    rm -rf /var/log/mysql

    echo "All data and configuration removed"
else
    echo "Keeping Nextcloud data and configuration"
    echo ""
    echo "Nextcloud application code was removed, but your data was"
    echo "preserved so a reinstall recovers everything:"
    echo "  ${NC_DIR}/config  (Nextcloud configuration)"
    echo "  ${NC_DIR}/data    (user files)"
    echo "  Database 'nextcloud' (data preserved in /var/lib/mysql)"
    echo "  /root/.nextcloud_credentials"
    echo ""
    echo "To remove all data manually:"
    echo "  sudo apt-get purge mariadb-server mariadb-client mysql-common mariadb-common"
    echo "  sudo rm -rf ${NC_DIR} /etc/mysql /var/lib/mysql"
    echo "  sudo rm -f /root/.nextcloud_credentials"
fi

echo ""
echo "Nextcloud uninstalled successfully!"
exit 0
