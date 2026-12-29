#!/bin/bash
set -e

echo "Building synex-serverhub-modules-zabbix package..."

# Clean
rm -rf debian/synex-serverhub-modules-zabbix
rm -f ../synex-serverhub-modules-zabbix_*.deb

# Build
dpkg-buildpackage -us -uc

echo ""
echo "Package built!"
echo "Install with: sudo apt install ../synex-serverhub-modules-zabbix_x.x.x_all.deb"
