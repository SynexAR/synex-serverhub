#!/bin/bash
set -e

echo "Uninstalling LAMP Stack..."

# Check if we should remove data
REMOVE_DATA="${REMOVE_DATA:-no}"

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

# 1. Stop services
echo "Stopping services..."
systemctl stop apache2 2>/dev/null || true
systemctl stop mysql 2>/dev/null || true
systemctl stop mariadb 2>/dev/null || true

# 2. Disable services
echo "Disabling services..."
systemctl disable apache2 2>/dev/null || true
systemctl disable mysql 2>/dev/null || true
systemctl disable mariadb 2>/dev/null || true

# 3. Remove packages
# Apache/PHP are always purged (config is regenerated on install).
# MariaDB handling depends on REMOVE_DATA:
#   - no:  remove (keeps /var/lib/mysql so databases survive a reinstall)
#   - yes: purge (cleans dpkg state and config for a fully clean reinstall)
echo "Removing packages..."
apt-get -y -q -o Dpkg::Options::="--force-confdef" \
           -o Dpkg::Options::="--force-confold" \
           purge apache2 apache2-utils apache2-bin \
           php php-mysql php-cli php-curl php-gd php-mbstring \
           php-xml php-zip libapache2-mod-php 2>&1 || true

if [ "$REMOVE_DATA" = "yes" ]; then
    # Purge MariaDB completely (removes package, config and dpkg state)
    apt-get -y -q purge mariadb-server mariadb-client mysql-common mariadb-common 2>&1 || true
else
    # Remove but keep data so a reinstall recovers the databases
    apt-get -y -q remove mariadb-server mariadb-client mysql-common 2>&1 || true
fi

# 4. Autoremove dependencies
echo "Removing unused dependencies..."
apt-get -y -q autoremove 2>&1 || true
apt-get -y -q autoclean 2>&1 || true

# 5. Remove configuration and data
if [ "$REMOVE_DATA" = "yes" ]; then
    echo "Removing configuration and data..."

    # Remove Apache config
    rm -rf /etc/apache2

    # Remove web content (preserve /var/www itself, only clear contents)
    rm -rf /var/www/*

    # Remove MariaDB data (config already handled by purge above)
    rm -rf /var/lib/mysql
    rm -rf /etc/mysql

    # Remove logs
    rm -rf /var/log/apache2
    rm -rf /var/log/mysql

    # Remove credentials
    rm -f /root/.mysql_password

    echo "All data and configuration removed"
else
    echo "Keeping databases and web content"
    echo ""
    echo "LAMP packages were removed, but MariaDB data and your web"
    echo "content were preserved so a reinstall recovers everything:"
    echo "  Databases (data preserved in /var/lib/mysql)"
    echo "  Web content in /var/www/"
    echo ""
    echo "To remove this data manually:"
    echo "  sudo apt-get purge mariadb-server mariadb-client mysql-common mariadb-common"
    echo "  sudo rm -rf /var/www/* /etc/mysql /var/lib/mysql"
    echo "  sudo rm -f /root/.mysql_password"
fi

echo ""
echo "LAMP Stack uninstalled successfully!"
exit 0
