#!/bin/bash

# Configure APT for non-interactive mode
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export APT_LISTCHANGES_FRONTEND=none

set -e

echo "Pre-installation: Setting up Zabbix repository..."

# Track changes
track_change() {
    echo "SERVERHUB_TRACK: $1: $2"
}

# ============================================
# DOWNLOAD ZABBIX REPOSITORY PACKAGE
# ============================================
echo "Downloading Zabbix repository package..."

cd /tmp
wget -q https://repo.zabbix.com/zabbix/7.0/debian/pool/main/z/zabbix-release/zabbix-release_latest_7.0+debian13_all.deb
track_change "file" "/tmp/zabbix-release_latest_7.0+debian13_all.deb"

# ============================================
# INSTALL REPOSITORY PACKAGE
# ============================================
echo "Installing Zabbix repository..."

dpkg -i zabbix-release_latest_7.0+debian13_all.deb
track_change "file" "/etc/apt/sources.list.d/zabbix.list"

# Clean up
rm -f /tmp/zabbix-release_latest_7.0+debian13_all.deb

# Update package lists
apt-get -qq update

echo "Zabbix repository configured successfully"
exit 0
