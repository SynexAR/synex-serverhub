#!/bin/bash
set -e

echo "Building synex-serverhub-modules-glpi package..."

# Clean
rm -rf debian/synex-serverhub-modules-glpi
rm -f ../synex-serverhub-modules-glpi_*

# Build
dpkg-buildpackage -us -uc

echo ""
echo "Package built!"
echo "Install with: sudo apt install ../synex-serverhub-modules-glpi_X.X.X_all.deb"
