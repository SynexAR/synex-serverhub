# ServerHub Core

ServerHub is a modular server management system designed to simplify the installation and management of server applications through an intuitive interface and powerful CLI.

## Features

- **Dual Interface**: Interactive TUI (Text User Interface) and full-featured CLI
- **Dynamic Module System**: Automatically detects and manages available modules
- **Comprehensive Installation Tracking**: Detailed logs and rollback support
- **Multi-language Support**: English and Spanish (extensible)
- **Dependency Management**: Automatic resolution and installation of dependencies
- **Safe Uninstallation**: Option to preserve user data during removal

## Installation

Install the core package using dpkg:

```bash
sudo dpkg -i synex-serverhub-core.deb
```

## Usage

### Interactive Mode (TUI)

Launch ServerHub without arguments to enter interactive mode:

```bash
sudo serverhub
```

### Command-Line Interface (CLI)

ServerHub provides a complete CLI for automation and scripting:

#### Display Help
```bash
serverhub --help
serverhub --version
```

#### List Available Modules
```bash
serverhub list-modules
serverhub list-modules --category web
serverhub list-modules --json
```

#### List Installed Modules
```bash
serverhub list-installed
serverhub list-installed --json
```

#### View Module Information
```bash
serverhub info <module-id>
serverhub info nextcloud
```

#### Install a Module
```bash
serverhub install <module-id>
serverhub install nextcloud -y          # Skip confirmation
```

#### Remove a Module
```bash
serverhub remove <module-id>
serverhub remove nextcloud --keep-data  # Preserve user data
serverhub remove nextcloud -y           # Skip confirmation
```

#### Search Modules
```bash
serverhub search <query>
serverhub search database
```

#### List Categories
```bash
serverhub categories
```

### CLI Options

- `--json` - Output results in JSON format
- `--quiet` / `-q` - Suppress non-error output
- `--verbose` - Enable detailed output
- `-y` / `--yes` - Auto-confirm prompts (non-interactive)

## System Requirements

- **OS**: Debian-based Linux distribution
- **Privileges**: Root access required
- **Python**: 3.8 or higher
- **Dependencies**: python3-yaml

## Directory Structure

```
/usr/share/serverhub/
├── core/               # Core application code
│   ├── lib/           # Library modules
│   │   ├── cli.py     # CLI handler
│   │   ├── config.py  # Configuration management
│   │   ├── i18n.py    # Internationalization
│   │   ├── installer.py
│   │   ├── logger.py
│   │   ├── ui.py      # TUI interface
│   │   ├── uninstaller.py
│   │   └── validator.py
│   └── serverhub.py   # Main application
├── modules/           # Module definitions
└── i18n/              # Translation files

/etc/serverhub/        # Configuration files
/var/lib/serverhub/    # Installation records
/var/log/serverhub/    # Application logs
```

## Configuration

Configuration file: `/etc/serverhub/serverhub.conf`

```yaml
language: auto          # auto, en, es
log_level: info
log_retention_days: 30
auto_update_check: true
```

## Logging

ServerHub maintains detailed logs:

- **Main log**: `/var/log/serverhub/serverhub.log`
- **Installation logs**: `/var/log/serverhub/installations/`
- **Error logs**: `/var/log/serverhub/errors/`

## Exit Codes

| Code | Description |
|------|-------------|
| 0    | Success |
| 1    | General error |
| 2    | Invalid arguments |
| 3    | Module not found |
| 4    | Insufficient permissions |
| 130  | Interrupted by user (Ctrl+C) |

## Development

### Building from Source

```bash
# Navigate to project directory
cd /path/to/ServerHub/core

# Build package
dpkg-deb -b build synex-serverhub-core.deb
```

### Project Structure

```
core/
├── build/             # Build directory
│   └── usr/
│       ├── bin/
│       │   └── serverhub
│       └── share/serverhub/
├── .gitignore
└── README.md
```

## License

This project is licensed under the GNU General Public License v3.0 (GPL-3.0).

Copyright © 2025 Synex.

## Support

For issues, questions, or contributions, please contact the development team.

---

**Note**: This is the core package. Modules are distributed separately and must be installed independently.
