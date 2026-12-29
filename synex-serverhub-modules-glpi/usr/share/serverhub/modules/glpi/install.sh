#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing GLPI 11.0..."

# Generate random database password (no /+= to keep it clean for config/URLs)
DB_PASSWORD=$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-24)

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# 1. PACKAGES INSTALLED BY SERVERHUB
# ============================================
echo "Packages will be installed by ServerHub..."

# Verify Apache and MariaDB are running
systemctl enable apache2
systemctl start apache2
systemctl enable mariadb
systemctl start mariadb

# ============================================
# 2. CONFIGURE APACHE
# ============================================
echo "Configuring Apache..."

# Set ServerName
if ! grep -q "ServerName localhost" /etc/apache2/apache2.conf; then
    echo "ServerName localhost" >> /etc/apache2/apache2.conf
    track_change "file" "/etc/apache2/apache2.conf"
fi

# Create VirtualHost
cat > /etc/apache2/sites-available/000-default.conf << 'EOF'
<VirtualHost *:80>
    ServerAdmin webmaster@localhost
    DocumentRoot /var/www/synex/glpi/public

    <Directory /var/www/synex/glpi/public>
        Require all granted
        RewriteEngine On
        RewriteCond %{REQUEST_FILENAME} !-f
        RewriteRule ^(.*)$ index.php [QSA,L]
        Options -Indexes
    </Directory>

    ErrorLog ${APACHE_LOG_DIR}/error.log
    CustomLog ${APACHE_LOG_DIR}/access.log combined
</VirtualHost>
EOF
track_change "file" "/etc/apache2/sites-available/000-default.conf"

# Enable rewrite module
a2enmod rewrite
track_change "file" "/etc/apache2/mods-enabled/rewrite.load"

systemctl restart apache2

# ============================================
# 3. DOWNLOAD AND INSTALL GLPI
# ============================================
echo "Downloading GLPI 11.0.0..."

mkdir -p /var/www/synex
track_change "directory" "/var/www/synex"

wget -q --show-progress -O- https://github.com/glpi-project/glpi/releases/download/11.0.8/glpi-11.0.8.tgz | tar -zxv -C /var/www/synex >/dev/null
track_change "directory" "/var/www/synex/glpi"

# ============================================
# 4. MOVE DIRECTORIES (preserve existing user data)
# ============================================
echo "Configuring GLPI directories..."

# If files/ was preserved from a previous install, keep it.
# Otherwise, move the fresh one from the extracted tarball.
if [ -d /var/www/synex/files ]; then
    echo "Existing files/ directory found, preserving user data..."
    rm -rf /var/www/synex/glpi/files
else
    mv /var/www/synex/glpi/files /var/www/synex/
fi
track_change "directory" "/var/www/synex/files"

# Same logic for config/
if [ -d /var/www/synex/config ]; then
    echo "Existing config/ directory found, preserving configuration..."
    rm -rf /var/www/synex/glpi/config
else
    mv /var/www/synex/glpi/config /var/www/synex/
fi
track_change "directory" "/var/www/synex/config"

# Create directory structure (idempotent, only creates what's missing)
mkdir -p /var/www/synex/files/{_cache,_cron,_dumps,_graphs,_lock,_log,_pictures,_plugins,_rss,_sessions,_tmp,_uploads}

# ============================================
# 5. CREATE DOWNSTREAM.PHP
# ============================================
cat > /var/www/synex/glpi/inc/downstream.php << 'EOF'
<?php
define('GLPI_CONFIG_DIR', '/var/www/synex/config/');

if (file_exists(GLPI_CONFIG_DIR . '/local_define.php')) {
   require_once GLPI_CONFIG_DIR . '/local_define.php';
}
EOF
track_change "file" "/var/www/synex/glpi/inc/downstream.php"

# ============================================
# 6. CREATE LOCAL_DEFINE.PHP
# ============================================
cat > /var/www/synex/config/local_define.php << 'EOF'
<?php
define('GLPI_VAR_DIR', '/var/www/synex/files');
define('GLPI_DOC_DIR',        GLPI_VAR_DIR);
define('GLPI_CRON_DIR',       GLPI_VAR_DIR . '/_cron');
define('GLPI_DUMP_DIR',       GLPI_VAR_DIR . '/_dumps');
define('GLPI_GRAPH_DIR',      GLPI_VAR_DIR . '/_graphs');
define('GLPI_LOCK_DIR',       GLPI_VAR_DIR . '/_lock');
define('GLPI_PICTURE_DIR',    GLPI_VAR_DIR . '/_pictures');
define('GLPI_PLUGIN_DOC_DIR', GLPI_VAR_DIR . '/_plugins');
define('GLPI_RSS_DIR',        GLPI_VAR_DIR . '/_rss');
define('GLPI_SESSION_DIR',    GLPI_VAR_DIR . '/_sessions');
define('GLPI_TMP_DIR',        GLPI_VAR_DIR . '/_tmp');
define('GLPI_UPLOAD_DIR',     GLPI_VAR_DIR . '/_uploads');
define('GLPI_CACHE_DIR',      GLPI_VAR_DIR . '/_cache');
define('GLPI_LOG_DIR',        GLPI_VAR_DIR . '/_log');
EOF
track_change "file" "/var/www/synex/config/local_define.php"

# ============================================
# 7. SET PERMISSIONS
# ============================================
echo "Setting permissions..."

chown -R root:root /var/www/synex/glpi
chown -R www-data:www-data /var/www/synex/files
chown -R www-data:www-data /var/www/synex/config
chown -R www-data:www-data /var/www/synex/glpi/marketplace

find /var/www/synex/ -type d -exec chmod 755 {} \;
find /var/www/synex/ -type f -exec chmod 644 {} \;

# ============================================
# 8. CONFIGURE MARIADB
# ============================================

# Detect a previous installation by the preserved DB config file.
# If it exists, the database, user and credentials are already in
# place and working together — do not touch them.
if [ -f /var/www/synex/config/config_db.php ]; then
    echo "Existing GLPI database configuration found, preserving database and credentials..."
else
    echo "Configuring database..."

    # Create database and user
    mysql -e "CREATE DATABASE IF NOT EXISTS glpi CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
    mysql -e "DROP USER IF EXISTS 'glpi'@'localhost';"
    mysql -e "CREATE USER 'glpi'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';"
    mysql -e "GRANT ALL PRIVILEGES ON glpi.* TO 'glpi'@'localhost' WITH GRANT OPTION;"

    # Configure timezone
    mariadb-tzinfo-to-sql /usr/share/zoneinfo 2>/dev/null | mysql mysql
    mysql -e "GRANT SELECT ON mysql.time_zone_name TO 'glpi'@'localhost';"
    mysql -e "FLUSH PRIVILEGES;"

    # Save credentials
    CRED_FILE="/root/.glpi_credentials"
    cat > "${CRED_FILE}" << EOF
GLPI 11.0 Database Credentials
================================
Database: glpi
User: glpi
Password: ${DB_PASSWORD}
================================

Access GLPI at: http://localhost
Follow the web installer to complete setup.
EOF
    chmod 600 "${CRED_FILE}"
    track_change "file" "${CRED_FILE}"
fi

# ============================================
# 9. VERIFY INSTALLATION
# ============================================
echo "Verifying installation..."

# Test Apache
if ! curl -s http://localhost >/dev/null; then
    echo "ERROR: Apache is not responding"
    exit 1
fi

# Test MariaDB (only on a fresh install, where we know the password).
# On a reinstall with preserved data, the real password lives in the
# preserved config_db.php and we intentionally did not change it.
if [ ! -f /var/www/synex/config/config_db.php ]; then
    if ! mysql -uglpi -p"${DB_PASSWORD}" -e "SELECT 1;" >/dev/null 2>&1; then
        echo "ERROR: Database access failed"
        exit 1
    fi
fi

# Test GLPI files
if [ ! -f /var/www/synex/glpi/public/index.php ]; then
    echo "ERROR: GLPI files not found"
    exit 1
fi

# ============================================
# 10. FINAL SERVICE RESTART
# ============================================

# Restart Apache
systemctl restart apache2

echo ""
echo "============================================"
echo "GLPI 11.0 installed successfully!"
echo "============================================"
echo ""
echo "Access Information:"
echo "  URL: http://localhost"
echo "  Database: glpi"
echo "  DB User: glpi"
echo "  DB Password: ${DB_PASSWORD}"
echo ""
echo "Credentials saved to: ${CRED_FILE}"
echo ""
echo "Complete the installation through the web interface."
echo "============================================"

exit 0
