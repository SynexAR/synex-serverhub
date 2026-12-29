#!/bin/bash
set -e

echo "Building synex-serverhub-modules-odoo package..."

# Clean
rm -rf debian/synex-serverhub-modules-odoo
rm -f ../synex-serverhub-modules-odoo_*.deb

# Build
dpkg-buildpackage -us -uc

echo ""
echo "Package built!"
echo "Install with: sudo apt install ../synex-serverhub-modules-odoo_x.x.x_all.deb"
