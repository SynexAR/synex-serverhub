#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing Zabbix 7.0..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

ZBX_CONF="/etc/zabbix/zabbix_server.conf"

# ============================================
# 1. VERIFY SERVICES
# ============================================
echo "Verifying services..."

systemctl enable postgresql
systemctl start postgresql

# ============================================
# 2. DETECT PREVIOUS INSTALLATION
# ============================================
# If zabbix_server.conf already exists with a DBPassword set (preserved
# from a REMOVE_DATA=no uninstall, where packages were removed not purged),
# the database and its user already exist and match. Do not recreate the
# database, reimport the schema, or regenerate credentials.
if [ -f "${ZBX_CONF}" ] && grep -q "^DBPassword=" "${ZBX_CONF}"; then
    REINSTALL="yes"
    DB_PASSWORD=$(grep -oP '^DBPassword=\K.*' "${ZBX_CONF}")
    echo "Existing Zabbix configuration found, preserving database and credentials..."
else
    REINSTALL="no"
    # Generate random database password (no /+= to keep config/URLs valid)
    DB_PASSWORD=$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-24)
fi

# ============================================
# 3. CREATE DATABASE AND USER (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Creating PostgreSQL database and user..."

    # Clean start (fresh install)
    sudo -u postgres psql -c "DROP DATABASE IF EXISTS zabbix;" 2>/dev/null || true
    sudo -u postgres psql -c "DROP USER IF EXISTS zabbix;" 2>/dev/null || true

    # Create user with generated password
    sudo -u postgres psql -c "CREATE USER zabbix WITH PASSWORD '${DB_PASSWORD}';"

    # Create database
    sudo -u postgres psql -c "CREATE DATABASE zabbix OWNER zabbix;"

    # ============================================
    # 3.1 IMPORT ZABBIX DATABASE SCHEMA
    # ============================================
    echo "Importing Zabbix database schema..."
    zcat /usr/share/zabbix-sql-scripts/postgresql/server.sql.gz | sudo -u zabbix psql zabbix
else
    echo "Preserving existing database (schema and data kept)..."
fi

# ============================================
# 4. CONFIGURE ZABBIX SERVER (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    echo "Configuring Zabbix server..."

    # Set database password (using | as delimiter to avoid issues with special chars)
    sed -i "s|^# DBPassword=.*|DBPassword=${DB_PASSWORD}|" "${ZBX_CONF}"
    track_change "file" "${ZBX_CONF}"
fi

# ============================================
# 5. CONFIGURE NGINX
# ============================================
echo "Configuring Nginx..."

# Set listen port
sed -i 's/^[[:space:]]*#\s*listen.*/        listen          8080;/' /etc/zabbix/nginx.conf

# Set server name
sed -i 's/^[[:space:]]*#\s*server_name.*/        server_name     localhost;/' /etc/zabbix/nginx.conf

track_change "file" "/etc/zabbix/nginx.conf"

# ============================================
# 5.5. GENERATE en_US LOCALE (required by Zabbix frontend)
# ============================================
# The Zabbix web frontend needs the en_US locale to render the
# interface. Generate it (without changing the system locale) so the
# frontend does not warn about a missing locale.
echo "Generating en_US locale for Zabbix frontend..."

localedef -i en_US -f UTF-8 en_US.UTF-8 2>/dev/null || true

if [ -f /etc/locale.gen ]; then
    sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
    locale-gen 2>/dev/null || true
fi

track_change "file" "/etc/locale.gen"

# ============================================
# 6. START AND ENABLE SERVICES
# ============================================
echo "Starting services..."

systemctl restart zabbix-server
systemctl restart zabbix-agent
systemctl restart nginx
systemctl restart php8.4-fpm

systemctl enable zabbix-server
systemctl enable zabbix-agent
systemctl enable nginx
systemctl enable php8.4-fpm

# ============================================
# 7. SAVE CREDENTIALS (fresh install only)
# ============================================
SERVER_IP=$(hostname -I | awk '{print $1}')

if [ "$REINSTALL" = "no" ]; then
    CRED_FILE="/root/.zabbix_credentials"
    cat > "${CRED_FILE}" << EOF
Zabbix 7.0 Installation Credentials
====================================

Web Interface Access:
---------------------
URL: http://localhost:8080
URL: http://${SERVER_IP}:8080

Default Web Credentials:
------------------------
Username: Admin
Password: zabbix

IMPORTANT: Change the Admin password after first login!

Database Information:
---------------------
Database: zabbix
DB User: zabbix
DB Password: ${DB_PASSWORD}
DB Host: localhost
DB Port: 5432

====================================
Complete the web-based setup wizard to finish installation.
====================================
EOF
    chmod 600 "${CRED_FILE}"
    track_change "file" "${CRED_FILE}"
fi

# ============================================
# 8. VERIFY INSTALLATION
# ============================================
echo "Verifying installation..."

if ! systemctl is-active --quiet zabbix-server; then
    echo "WARNING: Zabbix server is not running"
fi

if ! systemctl is-active --quiet zabbix-agent; then
    echo "WARNING: Zabbix agent is not running"
fi

if ! systemctl is-active --quiet nginx; then
    echo "ERROR: Nginx is not running"
    exit 1
fi

if ! curl -s http://localhost:8080 >/dev/null; then
    echo "WARNING: Zabbix web interface may not be accessible yet"
fi

echo ""
echo "============================================"
if [ "$REINSTALL" = "no" ]; then
    echo "Zabbix 7.0 installed successfully!"
else
    echo "Zabbix 7.0 reinstalled successfully (data preserved)!"
fi
echo "============================================"
echo ""
echo "Access Zabbix at:"
echo "  http://localhost:8080"
echo "  http://${SERVER_IP}:8080"
echo ""
echo "Default web credentials:"
echo "  Username: Admin"
echo "  Password: zabbix"
echo ""
echo "Credentials saved to: /root/.zabbix_credentials"
echo ""
echo "IMPORTANT: Complete the web setup wizard and change"
echo "           the Admin password after first login!"
echo "============================================"

exit 0
