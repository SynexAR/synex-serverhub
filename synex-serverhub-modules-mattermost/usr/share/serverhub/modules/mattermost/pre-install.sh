#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Pre-installation: Setting up Netdata repository..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# ADD NETDATA APT REPOSITORY
# ============================================

# Add GPG key
curl -fsSL https://repository.netdata.cloud/netdatabot.gpg.key | \
    gpg --dearmor -o /usr/share/keyrings/netdata-archive-keyring.gpg
track_change "file" "/usr/share/keyrings/netdata-archive-keyring.gpg"

# Add repository (Deb822 format, pinned to trixie)
cat > /etc/apt/sources.list.d/netdata.sources << 'EOF'
Types: deb
URIs: http://repository.netdata.cloud/repos/stable/debian/
Suites: trixie/
Signed-By: /usr/share/keyrings/netdata-archive-keyring.gpg
By-Hash: Yes
Enabled: Yes
EOF
track_change "file" "/etc/apt/sources.list.d/netdata.sources"

# Update package lists
apt-get -qq update

echo "Netdata repository configured successfully"
exit 0
