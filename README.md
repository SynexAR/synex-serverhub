# synex-serverhub

ServerHub: modular server application framework for Synex, available on both Server and desktop editions. The core provides the text interface and module management; each application is a separate module package with its `module.yaml` and install, uninstall and optional pre-install scripts.

| Package | Version |
|---|---|
| `synex-serverhub-core` | 1.4.2 |
| `synex-serverhub-modules-docker` | 1.0.0 |
| `synex-serverhub-modules-freeipa` | 1.0.1 |
| `synex-serverhub-modules-glpi` | 1.0.4 |
| `synex-serverhub-modules-grafana` | 1.0.0 |
| `synex-serverhub-modules-keycloak` | 1.0.0 |
| `synex-serverhub-modules-lamp` | 1.1.0 |
| `synex-serverhub-modules-mattermost` | 1.0.0 |
| `synex-serverhub-modules-netdata` | 1.0.1 |
| `synex-serverhub-modules-nextcloud` | 1.1.0 |
| `synex-serverhub-modules-nginx-proxy-manager` | 1.0.0 |
| `synex-serverhub-modules-odoo` | 1.1.0 |
| `synex-serverhub-modules-prometheus` | 1.0.0 |
| `synex-serverhub-modules-zabbix` | 1.1.0 |

Each directory is a separate Debian source package, built with its own `build.sh`. Published versions are tagged as `<package>/v<version>`.

## License

GPL-3.0-or-later. See `LICENSE`.
