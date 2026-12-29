#!/bin/bash
set -e

echo "Installing LAMP Stack..."

# Get module info from environment
MODULE_PATH="${SERVERHUB_MODULE_PATH}"
MODULE_NAME="${SERVERHUB_MODULE_NAME}"

# Track changes for ServerHub
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

PASSWORD_FILE="/root/.mysql_password"

# Detect a previous installation by the preserved password file.
# If it exists, MariaDB and its root password are already in place
# (preserved from a REMOVE_DATA=no uninstall) and must not be changed.
if [ -f "${PASSWORD_FILE}" ]; then
    REINSTALL="yes"
    MYSQL_ROOT_PASSWORD=$(grep -oP 'MySQL Root Password: \K.*' "${PASSWORD_FILE}")
    echo "Existing MySQL password file found, preserving database and credentials..."
else
    REINSTALL="no"
    MYSQL_ROOT_PASSWORD=$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-24)
fi

# 1. Pre-configure MySQL (non-interactive) — only on a fresh install
if [ "$REINSTALL" = "no" ]; then
    echo "Configuring MySQL..."
    debconf-set-selections <<< "mysql-server mysql-server/root_password password ${MYSQL_ROOT_PASSWORD}"
    debconf-set-selections <<< "mysql-server mysql-server/root_password_again password ${MYSQL_ROOT_PASSWORD}"
fi

# 2. Verify services are running
echo "Verifying packages..."
systemctl status apache2 >/dev/null 2>&1 || systemctl start apache2
systemctl status mariadb >/dev/null 2>&1 || systemctl start mariadb

# 3. Configure Apache
echo "Configuring Apache..."

# Enable required modules
a2enmod rewrite
a2enmod ssl
track_change "file" "/etc/apache2/mods-enabled/rewrite.load"
track_change "file" "/etc/apache2/mods-enabled/ssl.load"

# Create default virtual host
VHOST_FILE="/etc/apache2/sites-available/000-default.conf"

cat > "${VHOST_FILE}" <<'EOF'
<VirtualHost *:80>
    ServerAdmin webmaster@localhost
    DocumentRoot /var/www/html

    <Directory /var/www/html>
        Options Indexes FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>

    ErrorLog ${APACHE_LOG_DIR}/error.log
    CustomLog ${APACHE_LOG_DIR}/access.log combined
</VirtualHost>
EOF

track_change "file" "${VHOST_FILE}"

# Create PHP info file only on a fresh install (don't recreate if the
# user deleted it for security, and don't overwrite existing content)
if [ "$REINSTALL" = "no" ]; then
    PHP_INFO="/var/www/html/info.php"
    cat > "${PHP_INFO}" <<'EOF'
<?php
phpinfo();
?>
EOF
    chmod 644 "${PHP_INFO}"
    track_change "file" "${PHP_INFO}"
fi

# 4. Secure MySQL installation — only on a fresh install
if [ "$REINSTALL" = "no" ]; then
    echo "Securing MySQL..."

    mysql -uroot -p"${MYSQL_ROOT_PASSWORD}" <<-EOF
        DELETE FROM mysql.user WHERE User='';
        DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1');
        DROP DATABASE IF EXISTS test;
        DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';
        FLUSH PRIVILEGES;
EOF

    # Save MySQL root password
    echo "MySQL Root Password: ${MYSQL_ROOT_PASSWORD}" > "${PASSWORD_FILE}"
    chmod 600 "${PASSWORD_FILE}"
    track_change "file" "${PASSWORD_FILE}"
fi

# 5. Configure PHP
echo "Configuring PHP..."

# Detect the active PHP version for Apache (Trixie ships PHP 8.4)
PHP_INI=$(ls /etc/php/*/apache2/php.ini 2>/dev/null | head -n1)

if [ -n "${PHP_INI}" ] && [ -f "${PHP_INI}" ]; then
    sed -i 's/upload_max_filesize = .*/upload_max_filesize = 64M/' "${PHP_INI}"
    sed -i 's/post_max_size = .*/post_max_size = 64M/' "${PHP_INI}"
    sed -i 's/memory_limit = .*/memory_limit = 256M/' "${PHP_INI}"
    sed -i 's/max_execution_time = .*/max_execution_time = 300/' "${PHP_INI}"

    track_change "file" "${PHP_INI}"
fi

# 6. Restart services
echo "Restarting services..."
systemctl restart apache2
systemctl restart mariadb

# 7. Verify installation
echo "Verifying installation..."

# Test Apache
if curl -s http://localhost >/dev/null; then
    echo "Apache is responding"
else
    echo "Apache test failed"
    exit 1
fi

# Test MySQL (only on fresh install, where we know the password)
if [ "$REINSTALL" = "no" ]; then
    if mysql -uroot -p"${MYSQL_ROOT_PASSWORD}" -e "SELECT 1;" >/dev/null 2>&1; then
        echo "MySQL is accessible"
    else
        echo "MySQL test failed"
        exit 1
    fi
fi

# Test PHP
if php -v >/dev/null 2>&1; then
    echo "PHP is installed"
else
    echo "PHP test failed"
    exit 1
fi

echo ""
echo "LAMP Stack installed successfully!"
echo ""
echo "Access Information:"
echo "  Web Server: http://localhost"
if [ "$REINSTALL" = "no" ]; then
    echo "  PHP Info: http://localhost/info.php"
fi
echo "  MySQL Root Password: see ${PASSWORD_FILE}"
echo ""
echo "Default document root: /var/www/html"
