#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing Grafana..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

CRED_FILE="/root/.grafana_credentials"

# ============================================
# 1. DETECT PREVIOUS INSTALLATION
# ============================================
# If the credentials file exists (preserved from a REMOVE_DATA=no
# uninstall, where the package was removed not purged), Grafana's data
# in /var/lib/grafana (dashboards, datasources, users, and any changed
# admin password) is already present. Do not overwrite credentials.
if [ -f "${CRED_FILE}" ]; then
    REINSTALL="yes"
    echo "Existing Grafana credentials found, preserving data and configuration..."
else
    REINSTALL="no"
fi

# ============================================
# 2. ENABLE AND START GRAFANA
# ============================================
echo "Starting Grafana..."

systemctl daemon-reload
systemctl enable grafana-server
systemctl start grafana-server

# Wait for Grafana to be ready
echo "Waiting for Grafana to initialize..."

MAX_WAIT=60
ELAPSED=0
INTERVAL=5

while [ $ELAPSED -lt $MAX_WAIT ]; do
    if curl -s -o /dev/null -w "%{http_code}" http://localhost:3000/api/health 2>/dev/null | grep -q "200"; then
        echo "Grafana is ready!"
        break
    fi
    printf "."
    sleep $INTERVAL
    ELAPSED=$((ELAPSED + INTERVAL))
done

if [ $ELAPSED -ge $MAX_WAIT ]; then
    echo "WARNING: Grafana is still starting. Check with: systemctl status grafana-server"
fi

# ============================================
# 3. SAVE CREDENTIALS (fresh install only)
# ============================================
if [ "$REINSTALL" = "no" ]; then
    SERVER_IP=$(hostname -I | awk '{print $1}')

    if [ -z "$SERVER_IP" ]; then
        SERVER_IP="YOUR_SERVER_IP"
    fi

    cat > "${CRED_FILE}" << EOF
Grafana Installation
=====================

Web Access:
-----------
URL: http://localhost:3000
URL: http://${SERVER_IP}:3000

Default Login:
--------------
Username: admin
Password: admin

IMPORTANT: Grafana will prompt you to change the admin password
on first login. Set a new password immediately.

Configuration:
--------------
Config file: /etc/grafana/grafana.ini
Data directory: /var/lib/grafana
Database: /var/lib/grafana/grafana.db (SQLite, default)
Service: systemctl [status|restart|stop] grafana-server
Logs: journalctl -u grafana-server -f

Data Sources (getting started):
-------------------------------
Grafana connects to multiple data sources. To add one:
  Configuration > Data sources > Add data source
Common sources in a Synex environment:
  - Zabbix (requires the Zabbix plugin: grafana-cli plugins install alexanderzobnin-zabbix-app)
  - Prometheus (URL of your Prometheus server, default port 9090)
  - PostgreSQL / MySQL databases

Post-Installation Recommendations:
-----------------------------------
1. Change the admin password on first login (Grafana enforces this).
2. For production, place Grafana behind a reverse proxy with HTTPS
   and set the root_url in /etc/grafana/grafana.ini.
3. Consider configuring an SMTP server in grafana.ini for email
   alerts and invitations.

=====================
EOF

    chmod 600 "${CRED_FILE}"
    track_change "file" "${CRED_FILE}"
fi

# ============================================
# 4. VERIFY INSTALLATION
# ============================================
echo "Verifying installation..."

if ! systemctl is-active --quiet grafana-server; then
    echo "ERROR: Grafana service is not running"
    journalctl -u grafana-server --no-pager -n 20
    exit 1
fi

SERVER_IP=$(hostname -I | awk '{print $1}')

echo ""
echo "============================================"
if [ "$REINSTALL" = "no" ]; then
    echo "Grafana installed successfully!"
else
    echo "Grafana reinstalled successfully (data preserved)!"
fi
echo "============================================"
echo ""
echo "Access Grafana at:"
echo "  http://localhost:3000"
echo "  http://${SERVER_IP}:3000"
echo ""
if [ "$REINSTALL" = "no" ]; then
    echo "Default login: admin / admin (change on first login)"
    echo "Credentials info saved to: ${CRED_FILE}"
else
    echo "Your existing login and data were preserved."
fi
echo "============================================"

exit 0
