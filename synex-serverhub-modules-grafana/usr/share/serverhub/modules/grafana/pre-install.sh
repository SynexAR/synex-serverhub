#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Pre-installation: Setting up Grafana repository..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# ADD GRAFANA APT REPOSITORY
# ============================================

# Add GPG key
mkdir -p /etc/apt/keyrings
wget -q -O - https://apt.grafana.com/gpg.key | \
    gpg --dearmor -o /etc/apt/keyrings/grafana.gpg
track_change "file" "/etc/apt/keyrings/grafana.gpg"

# Add repository (OSS release channel)
cat > /etc/apt/sources.list.d/grafana.sources << 'EOF'
Types: deb
URIs: https://apt.grafana.com
Suites: stable
Components: main
Signed-By: /etc/apt/keyrings/grafana.gpg
Enabled: Yes
EOF
track_change "file" "/etc/apt/sources.list.d/grafana.sources"

# Update package lists
apt-get -qq update

echo "Grafana repository configured successfully"
exit 0
