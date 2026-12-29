#!/bin/bash
set -e

echo "Building synex-serverhub-lamp package..."

# Clean
rm -rf debian/synex-serverhub-modules-lamp
rm -f ../synex-serverhub-modules-lamp*

# Build
dpkg-buildpackage -us -uc

echo ""
echo "Package built!"
echo "Install with: sudo apt install ../synex-serverhub-modules-lamp_x.x.x_all.deb"
