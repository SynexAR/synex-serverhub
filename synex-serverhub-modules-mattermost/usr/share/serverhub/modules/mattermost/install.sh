#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

# Mattermost version (update this when releasing a new module version)
MM_VERSION="11.8.2"
MM_SHA256="de6d1ba83207ce6948588f851aa8ebdc15c3dfb21633867b67e9c822f960fd6d"

echo "Installing Mattermost ${MM_VERSION}..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# 1. VERIFY POSTGRESQL SERVICE
# ============================================
echo "Verifying PostgreSQL..."

systemctl enable postgresql
systemctl start postgresql

# ============================================
# 2. DETECT PREVIOUS INSTALLATION / SETUP DATABASE
# ============================================
# If the mattermost database already exists (preserved from a
# REMOVE_DATA=no uninstall, where PostgreSQL was removed not purged),
# reuse it with its existing password (read from the preserved
# credentials file). Otherwise, create it fresh.
if sudo -u postgres psql -lqt | cut -d'|' -f1 | grep -qw mattermost; then
    REINSTALL="yes"
    echo "Existing Mattermost database found, preserving data..."

    # Read the existing DB password from the preserved credentials file
    if [ -f /root/.mattermost_credentials ]; then
        DB_PASSWORD=$(grep -oP 'DB Password: \K.*' /root/.mattermost_credentials)
    fi

    if [ -z "$DB_PASSWORD" ]; then
        echo "ERROR: Existing database found but credentials file is missing."
        echo "Cannot recover the database password. Aborting to avoid data loss."
        echo "If you want a clean install, uninstall with REMOVE_DATA=yes first."
        exit 1
    fi
else
    REINSTALL="no"
    echo "Creating database..."

    # Generate random database password (no /+= to keep the connection string valid)
    DB_PASSWORD=$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-24)

    sudo -u postgres psql -c "CREATE DATABASE mattermost;"
    sudo -u postgres psql -c "CREATE USER mmuser WITH PASSWORD '${DB_PASSWORD}';"
    sudo -u postgres psql -c "GRANT ALL PRIVILEGES ON DATABASE mattermost TO mmuser;"
    sudo -u postgres psql -d mattermost -c "GRANT ALL ON SCHEMA public TO mmuser;"
fi

# ============================================
# 3. DOWNLOAD AND VERIFY MATTERMOST
# ============================================
echo "Downloading Mattermost ${MM_VERSION}..."

cd /tmp
wget -q --show-progress -O mattermost.tar.gz \
    "https://releases.mattermost.com/${MM_VERSION}/mattermost-team-${MM_VERSION}-linux-amd64.tar.gz"

# Verify integrity
echo "Verifying download integrity..."
echo "${MM_SHA256}  mattermost.tar.gz" | sha256sum -c
if [ $? -ne 0 ]; then
    echo "ERROR: Checksum verification failed"
    rm -f mattermost.tar.gz
    exit 1
fi

# ============================================
# 4. EXTRACT AND INSTALL
# ============================================
echo "Installing Mattermost..."

tar -xzf mattermost.tar.gz -C /opt/
track_change "directory" "/opt/mattermost"

mkdir -p /opt/mattermost/data

rm -f /tmp/mattermost.tar.gz

# ============================================
# 5. CREATE SYSTEM USER AND SET PERMISSIONS
# ============================================
echo "Creating mattermost system user..."

if ! id mattermost >/dev/null 2>&1; then
    useradd --system --user-group mattermost
    track_change "user" "mattermost"
fi

chown -R mattermost:mattermost /opt/mattermost
chmod -R g+w /opt/mattermost

# ============================================
# 6. CONFIGURE DATABASE CONNECTION
# ============================================
echo "Configuring Mattermost..."

SERVER_IP=$(hostname -I | awk '{print $1}')

if [ -z "$SERVER_IP" ]; then
    SERVER_IP="YOUR_SERVER_IP"
fi

# Set database connection (uses the current DB_PASSWORD, which is either
# freshly generated or read from the preserved credentials on reinstall)
sed -i "s|\"DataSource\": \".*\"|\"DataSource\": \"postgres://mmuser:${DB_PASSWORD}@localhost:5432/mattermost?sslmode=disable\&connect_timeout=10\"|" /opt/mattermost/config/config.json

# Set SiteURL
sed -i "s|\"SiteURL\": \".*\"|\"SiteURL\": \"http://${SERVER_IP}:8065\"|" /opt/mattermost/config/config.json

# ============================================
# 7. CREATE SYSTEMD SERVICE
# ============================================
echo "Creating systemd service..."

cat > /etc/systemd/system/mattermost.service << 'EOF'
[Unit]
Description=Mattermost
After=network.target postgresql.service
BindsTo=postgresql.service

[Service]
Type=notify
WorkingDirectory=/opt/mattermost
User=mattermost
Group=mattermost
ExecStart=/opt/mattermost/bin/mattermost
TimeoutStartSec=3600
KillMode=mixed
Restart=always
RestartSec=10
LimitNOFILE=49152

[Install]
WantedBy=multi-user.target
EOF
track_change "file" "/etc/systemd/system/mattermost.service"

# ============================================
# 8. ENABLE AND START MATTERMOST
# ============================================
echo "Starting Mattermost..."

systemctl daemon-reload
systemctl enable mattermost
systemctl start mattermost
track_change "service" "mattermost"

# Wait for Mattermost to start (first run migrates the database)
echo "Waiting for Mattermost to initialize (this can take up to a minute)..."
sleep 45

# ============================================
# 9. SAVE CREDENTIALS (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    CRED_FILE="/root/.mattermost_credentials"

    cat > "${CRED_FILE}" << EOF
Mattermost ${MM_VERSION} Installation
======================================

Web Access:
-----------
URL: http://localhost:8065
URL: http://${SERVER_IP}:8065

First Steps:
------------
1. Open the URL in your browser.
2. The FIRST user you create becomes the System Administrator.
3. Create your admin account and your first team.

Database Information:
---------------------
Database: mattermost
DB User: mmuser
DB Password: ${DB_PASSWORD}
Connection: postgres://mmuser:***@localhost:5432/mattermost

Configuration:
--------------
Install directory: /opt/mattermost
Config file: /opt/mattermost/config/config.json
Data directory: /opt/mattermost/data
Service: systemctl [status|restart|stop] mattermost

Post-Installation Recommendations:
-----------------------------------
1. Email notifications (SMTP):
   Not configured by default. To enable email (invitations,
   password reset, notifications), go to:
   System Console > Environment > SMTP
   You will need your own mail server or provider credentials.

2. Disable open registration (security):
   After creating your admin and users, disable open sign-up at:
   System Console > Authentication > Signup
   This prevents anyone with the URL from registering.

3. Reverse proxy with SSL (production):
   For production use, place Mattermost behind Nginx with HTTPS
   and update the SiteURL accordingly. Never expose port 8065
   directly to the internet in production.

======================================
EOF

    chmod 600 "${CRED_FILE}"
    track_change "file" "${CRED_FILE}"
fi

# ============================================
# 10. VERIFY INSTALLATION
# ============================================
echo "Verifying installation..."

if ! systemctl is-active --quiet mattermost; then
    echo "ERROR: Mattermost service is not running"
    journalctl -u mattermost --no-pager -n 20
    exit 1
fi

if curl -s -o /dev/null -w "%{http_code}" http://localhost:8065 | grep -q "200\|302"; then
    echo "Mattermost is responding on port 8065"
else
    echo "WARNING: Mattermost may still be initializing; check http://${SERVER_IP}:8065 shortly."
fi

echo ""
echo "============================================"
if [ "$REINSTALL" = "no" ]; then
    echo "Mattermost ${MM_VERSION} installed successfully!"
else
    echo "Mattermost ${MM_VERSION} reinstalled successfully (data preserved)!"
fi
echo "============================================"
echo ""
echo "Access Mattermost:"
echo "  http://localhost:8065"
echo "  http://${SERVER_IP}:8065"
echo ""
echo "The first user you create becomes the System Admin."
echo ""
echo "Credentials saved to: /root/.mattermost_credentials"
echo "============================================"

exit 0
