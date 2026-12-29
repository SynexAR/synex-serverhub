#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Uninstalling GLPI 11.0..."

REMOVE_DATA="${REMOVE_DATA:-no}"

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
# Apache/PHP are always purged (config is regenerated on install).
# MariaDB handling depends on REMOVE_DATA:
#   - no:  remove (keeps /var/lib/mysql so the database survives a reinstall)
#   - yes: purge (cleans dpkg state and config for a fully clean reinstall)
echo "Removing packages..."

apt-get -y -q -o Dpkg::Options::="--force-confdef" \
           -o Dpkg::Options::="--force-confold" \
           purge apache2 apache2-utils apache2-bin libapache2-mod-php \
           php php-soap php-cas php-apcu php-cli php-common \
           php-curl php-gd php-ldap php-mysql php-xmlrpc \
           php-xml php-mbstring php-bcmath php-intl php-zip \
           php-redis php-bz2 2>&1 || true

if [ "$REMOVE_DATA" = "yes" ]; then
    # Purge MariaDB completely (removes package, config and dpkg state)
    apt-get -y -q purge mariadb-server mariadb-client mysql-common mariadb-common 2>&1 || true
else
    # Remove but keep data so a reinstall recovers the database
    apt-get -y -q remove mariadb-server mariadb-client mysql-common 2>&1 || true
fi

apt-get -y -q autoremove 2>&1 || true
apt-get -y -q autoclean 2>&1 || true

# ============================================
# 4. REMOVE APPLICATION CODE (always)
# ============================================
echo "Removing GLPI application code..."

# The application code is always removed; user data (files, config)
# and the database are only removed when REMOVE_DATA=yes.
rm -rf /var/www/synex/glpi

# ============================================
# 5. REMOVE CONFIGURATION AND DATA
# ============================================
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing GLPI user data and configuration..."

    # Remove GLPI user data and config
    rm -rf /var/www/synex/files
    rm -rf /var/www/synex/config
    rm -rf /var/www/synex

    # Remove Apache config
    rm -rf /etc/apache2

    # Remove MariaDB data (config already handled by purge above)
    rm -rf /etc/mysql
    rm -rf /var/lib/mysql

    # Remove credentials
    rm -f /root/.glpi_credentials

    # Remove logs
    rm -rf /var/log/apache2
    rm -rf /var/log/mysql

    echo "All data and configuration removed"
else
    echo "Keeping GLPI user data and configuration"
    echo ""
    echo "GLPI application code was removed, but your data was preserved:"
    echo "  /var/www/synex/files   (attachments, documents)"
    echo "  /var/www/synex/config  (configuration)"
    echo "  Database 'glpi' (MariaDB)"
    echo ""
    echo "To remove this data manually:"
    echo "  sudo apt-get purge mariadb-server mariadb-client mysql-common mariadb-common"
    echo "  sudo rm -rf /var/www/synex /etc/mysql /var/lib/mysql"
    echo "  sudo rm -f /root/.glpi_credentials"
fi

echo ""
echo "GLPI 11.0 uninstalled successfully!"
exit 0
