#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Installing Netdata..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# 1. VERIFY NETDATA SERVICE
# ============================================
echo "Verifying Netdata installation..."

# Netdata packages installed by ServerHub
systemctl enable netdata
systemctl start netdata

# Give the agent a moment to start up
sleep 5

# ============================================
# 2. VERIFY INSTALLATION
# ============================================
echo "Verifying Netdata..."

# Check Netdata service
if ! systemctl is-active --quiet netdata; then
    echo "ERROR: Netdata service is not running"
    exit 1
fi

# Test the local dashboard
if ! curl -s -o /dev/null -w "%{http_code}" http://localhost:19999 | grep -q "200"; then
    echo "WARNING: Netdata dashboard not responding yet on port 19999"
    echo "         The agent may still be starting; check http://localhost:19999 shortly."
else
    echo "Netdata dashboard is responding on port 19999"
fi

# ============================================
# 3. GET SERVER IP
# ============================================
SERVER_IP=$(hostname -I | awk '{print $1}')

if [ -z "$SERVER_IP" ]; then
    SERVER_IP="YOUR_SERVER_IP"
fi

# ============================================
# 4. FINAL MESSAGE
# ============================================
echo ""
echo "============================================"
echo "Netdata installed successfully!"
echo "============================================"
echo ""
echo "Dashboard Access (local, no login required):"
echo "  http://localhost:19999"
echo "  http://${SERVER_IP}:19999"
echo ""
echo "Netdata monitors this server in real time:"
echo "  - CPU, RAM, disk and network (per-second metrics)"
echo "  - Hardware sensors and temperature"
echo "  - systemd services and journal logs"
echo "  - Docker containers (auto-detected)"
echo "  - Databases and applications (auto-detected)"
echo ""
echo "Configuration directory: /etc/netdata"
echo "Manage with: sudo systemctl [status|restart] netdata"
echo ""
echo "Note: The dashboard runs locally and stores all metrics"
echo "      on this server. No cloud account is required."
echo "============================================"

exit 0
