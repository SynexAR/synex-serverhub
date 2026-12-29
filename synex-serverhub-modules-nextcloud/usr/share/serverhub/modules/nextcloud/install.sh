#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing Nextcloud..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

NC_DIR="/var/www/html/nextcloud"
NC_CONFIG="${NC_DIR}/config/config.php"

# ============================================
# 1. DETECT PREVIOUS INSTALLATION
# ============================================
# Nextcloud creates config/config.php once it is installed. If it exists
# (preserved from a REMOVE_DATA=no uninstall), the database, the admin
# user and the data directory are already in place and working together.
# Do not recreate the database, re-run the installer, or overwrite
# credentials.
if [ -f "${NC_CONFIG}" ]; then
    REINSTALL="yes"
    echo "Existing Nextcloud installation found, preserving data and configuration..."
else
    REINSTALL="no"
    # Generate random passwords (no /+= to keep config and connections valid)
    DB_PASSWORD=$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-24)
    NC_ADMIN_USER="admin"
    NC_ADMIN_PASS=$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-24)
fi

# ============================================
# 2. VERIFY SERVICES
# ============================================
echo "Verifying services..."

systemctl enable apache2
systemctl start apache2
systemctl enable mariadb
systemctl start mariadb

# ============================================
# 3. CREATE DATABASE AND USER (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Creating database..."

    mysql -e "CREATE DATABASE IF NOT EXISTS nextcloud CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;"
    mysql -e "DROP USER IF EXISTS 'nextcloud'@'localhost';"
    mysql -e "CREATE USER 'nextcloud'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';"
    mysql -e "GRANT ALL PRIVILEGES ON nextcloud.* TO 'nextcloud'@'localhost';"
    mysql -e "FLUSH PRIVILEGES;"
else
    echo "Preserving existing database..."
fi

# ============================================
# 4. DOWNLOAD AND EXTRACT NEXTCLOUD
# ============================================
# The application code is always (re)deployed. On a reinstall, the
# preserved config/ and data/ directories are kept and merged back.
# NOTE: the temporary location is on the same filesystem (/var/www),
# not /tmp, because /tmp is tmpfs (RAM) on Debian 13 and moving a large
# data/ directory there would consume RAM.
echo "Downloading Nextcloud..."

cd /var/www/html

wget -q --show-progress https://download.nextcloud.com/server/releases/latest.zip

# On reinstall, preserve config/ and data/ before extracting over them
if [ "$REINSTALL" = "yes" ]; then
    echo "Preserving existing config and data..."
    mkdir -p /var/www/.nextcloud-preserve
    mv "${NC_DIR}/config" /var/www/.nextcloud-preserve/config
    if [ -d "${NC_DIR}/data" ]; then
        mv "${NC_DIR}/data" /var/www/.nextcloud-preserve/data
    fi
    rm -rf "${NC_DIR}"
fi

# Extract fresh application code
unzip -q latest.zip
track_change "directory" "${NC_DIR}"

# Restore preserved config/ and data/ on reinstall
if [ "$REINSTALL" = "yes" ]; then
    rm -rf "${NC_DIR}/config"
    mv /var/www/.nextcloud-preserve/config "${NC_DIR}/config"
    if [ -d /var/www/.nextcloud-preserve/data ]; then
        rm -rf "${NC_DIR}/data"
        mv /var/www/.nextcloud-preserve/data "${NC_DIR}/data"
    fi
    rmdir /var/www/.nextcloud-preserve 2>/dev/null || true
    echo "Config and data restored"
fi

# Set permissions
chown -R www-data:www-data nextcloud/
find nextcloud/ -type f -exec chmod 644 {} \;
find nextcloud/ -type d -exec chmod 755 {} \;

# Remove zip
rm -f latest.zip

# ============================================
# 5. CONFIGURE APACHE
# ============================================
echo "Configuring Apache..."

cat > /etc/apache2/sites-available/nextcloud.conf << 'EOF'
<VirtualHost *:80>
    ServerName localhost
    DocumentRoot /var/www/html/nextcloud

    <Directory /var/www/html/nextcloud>
        AllowOverride All
        Require all granted
    </Directory>

    ErrorLog ${APACHE_LOG_DIR}/nextcloud_error.log
    CustomLog ${APACHE_LOG_DIR}/nextcloud_access.log combined
</VirtualHost>
EOF
track_change "file" "/etc/apache2/sites-available/nextcloud.conf"

# Enable required Apache modules
a2enmod rewrite
a2enmod headers
a2enmod env
a2enmod dir
a2enmod mime

# Enable Nextcloud site
a2ensite nextcloud.conf

# Disable default site
a2dissite 000-default.conf

# Reload Apache
systemctl reload apache2

# ============================================
# 6. INSTALL NEXTCLOUD VIA OCC (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Installing Nextcloud via command line..."

    cd "${NC_DIR}"

    sudo -u www-data php occ maintenance:install \
        --database "mysql" \
        --database-name "nextcloud" \
        --database-user "nextcloud" \
        --database-pass "${DB_PASSWORD}" \
        --admin-user "${NC_ADMIN_USER}" \
        --admin-pass "${NC_ADMIN_PASS}"
else
    echo "Skipping installer (Nextcloud already installed)..."
fi

# ============================================
# 7. CONFIGURE TRUSTED DOMAINS
# ============================================
# Always run: the server IP may have changed, and Nextcloud blocks
# access from untrusted domains.
echo "Configuring trusted domains..."

SERVER_IP=$(hostname -I | awk '{print $1}')

cd "${NC_DIR}"

sudo -u www-data php occ config:system:set trusted_domains 1 --value="${SERVER_IP}"
sudo -u www-data php occ config:system:set trusted_domains 2 --value="127.0.0.1"
sudo -u www-data php occ config:system:set trusted_domains 3 --value="::1"

# ============================================
# 8. ADDITIONAL OPTIMIZATIONS
# ============================================
echo "Applying optimizations..."

sudo -u www-data php occ config:system:set memcache.local --value="\\OC\\Memcache\\APCu"

# ============================================
# 9. SAVE CREDENTIALS (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    CRED_FILE="/root/.nextcloud_credentials"

    cat > "${CRED_FILE}" << EOF
Nextcloud Installation Credentials
===================================

Web Interface Access:
---------------------
URL: http://localhost/
URL: http://${SERVER_IP}/

Admin Credentials:
------------------
Admin User: ${NC_ADMIN_USER}
Admin Password: ${NC_ADMIN_PASS}

Database Information:
---------------------
Database: nextcloud
DB User: nextcloud
DB Password: ${DB_PASSWORD}

Configuration:
--------------
Install directory: ${NC_DIR}
Config file: ${NC_DIR}/config/config.php
Data directory: ${NC_DIR}/data
Command line tool: sudo -u www-data php ${NC_DIR}/occ

Post-Installation Recommendations:
-----------------------------------
1. Change the admin password after first login.

2. Trusted domains:
   Access by IP is already configured. If you add a domain name,
   register it as a trusted domain:
   sudo -u www-data php ${NC_DIR}/occ config:system:set trusted_domains 4 --value="your.domain.com"

3. Reverse proxy with SSL (production):
   For production, place Nextcloud behind Nginx/Apache with HTTPS
   and add the domain to trusted_domains.

4. Background jobs:
   For better performance, configure cron instead of AJAX:
   Settings > Administration > Basic settings > Background jobs

===================================
IMPORTANT: Change the admin password after first login!
===================================
EOF

    chmod 600 "${CRED_FILE}"
    track_change "file" "${CRED_FILE}"
fi

# ============================================
# 10. VERIFY INSTALLATION
# ============================================
echo "Verifying installation..."

# Test Apache
if ! curl -s http://localhost/index.php/login >/dev/null; then
    echo "WARNING: Nextcloud may not be fully accessible yet"
fi

# Test database connection (fresh install only, where we know the password)
if [ "$REINSTALL" = "no" ]; then
    if ! mysql -unextcloud -p"${DB_PASSWORD}" nextcloud -e "SELECT 1;" >/dev/null 2>&1; then
        echo "ERROR: Database connection failed"
        exit 1
    fi
fi

# Test Nextcloud files
if [ ! -f "${NC_DIR}/occ" ]; then
    echo "ERROR: Nextcloud files not found"
    exit 1
fi

# ============================================
# 11. FINAL SERVICE RESTART
# ============================================
echo "Restarting Apache..."
systemctl restart apache2

echo ""
echo "============================================"
if [ "$REINSTALL" = "no" ]; then
    echo "Nextcloud installed successfully!"
else
    echo "Nextcloud reinstalled successfully (data preserved)!"
fi
echo "============================================"
echo ""
echo "Access Nextcloud:"
echo "  http://localhost/"
echo "  http://${SERVER_IP}/"
echo ""
if [ "$REINSTALL" = "no" ]; then
    echo "Admin User: ${NC_ADMIN_USER}"
    echo "Admin Password: see /root/.nextcloud_credentials"
    echo ""
    echo "Credentials saved to: /root/.nextcloud_credentials"
    echo ""
    echo "IMPORTANT: Change the admin password after first login!"
else
    echo "Your existing admin user, data and configuration were preserved."
fi
echo "============================================"

exit 0
