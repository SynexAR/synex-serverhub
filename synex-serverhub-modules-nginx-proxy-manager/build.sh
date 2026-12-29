#!/bin/bash
set -e

echo "Building synex-serverhub-modules-nginx-proxy-manager package..."

# Clean
rm -rf debian/synex-serverhub-modules-nginx-proxy-manager
rm -f ../synex-serverhub-modules-nginx-proxy-manager_*.deb

# Build
dpkg-buildpackage -us -uc -b

echo ""
echo "Package built!"
echo "Install with: sudo apt install ../synex-serverhub-modules-nginx-proxy-manager_1.0.0_all.deb"
