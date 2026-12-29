"""
CLI Argument Parser and Command Handler for ServerHub
"""

import sys
import argparse
from typing import Optional, Dict, Any


class CLIHandler:
    """Handles command-line argument parsing and execution"""

    VERSION = "1.0.0"

    def __init__(self):
        """Initialize CLI handler"""
        self.parser = self._create_parser()

    def _create_parser(self) -> argparse.ArgumentParser:
        """
        Create and configure argument parser

        Returns:
            Configured ArgumentParser instance
        """
        parser = argparse.ArgumentParser(
            prog='serverhub',
            description='ServerHub - Modular Server Management System',
            epilog='Run without arguments to launch interactive TUI mode'
        )

        # Global options
        parser.add_argument(
            '-v', '--version',
            action='version',
            version=f'ServerHub {self.VERSION}'
        )

        parser.add_argument(
            '--json',
            action='store_true',
            help='Output in JSON format (where applicable)'
        )

        parser.add_argument(
            '-q', '--quiet',
            action='store_true',
            help='Suppress non-error output'
        )

        parser.add_argument(
            '--verbose',
            action='store_true',
            help='Enable verbose output'
        )

        # Subcommands
        subparsers = parser.add_subparsers(
            dest='command',
            help='Available commands'
        )

        # Command: list-modules
        list_modules_parser = subparsers.add_parser(
            'list-modules',
            help='List all available modules',
            aliases=['lm']
        )
        list_modules_parser.add_argument(
            '-c', '--category',
            help='Filter by category ID'
        )

        # Command: list-installed
        subparsers.add_parser(
            'list-installed',
            help='List installed modules',
            aliases=['li', 'installed']
        )

        # Command: categories
        subparsers.add_parser(
            'categories',
            help='List all available categories',
            aliases=['cat']
        )

        # Command: info
        info_parser = subparsers.add_parser(
            'info',
            help='Show detailed information about a module'
        )
        info_parser.add_argument(
            'module_id',
            help='Module identifier'
        )

        # Command: install
        install_parser = subparsers.add_parser(
            'install',
            help='Install a module'
        )
        install_parser.add_argument(
            'module_id',
            help='Module identifier to install'
        )
        install_parser.add_argument(
            '-y', '--yes',
            action='store_true',
            help='Automatic yes to prompts (non-interactive)'
        )
        install_parser.add_argument(
            '--skip-deps',
            action='store_true',
            help='Skip dependency installation (not recommended)'
        )

        # Command: remove/uninstall
        remove_parser = subparsers.add_parser(
            'remove',
            help='Uninstall a module',
            aliases=['uninstall', 'rm']
        )
        remove_parser.add_argument(
            'module_id',
            help='Module identifier to remove'
        )
        remove_parser.add_argument(
            '-y', '--yes',
            action='store_true',
            help='Automatic yes to prompts (non-interactive)'
        )
        remove_parser.add_argument(
            '--keep-data',
            action='store_true',
            help='Keep user data and configuration files'
        )

        # Command: search
        search_parser = subparsers.add_parser(
            'search',
            help='Search for modules by name or description'
        )
        search_parser.add_argument(
            'query',
            help='Search query'
        )

        return parser

    def parse_args(self, args=None) -> Optional[argparse.Namespace]:
        """
        Parse command-line arguments

        Args:
            args: Optional list of arguments (defaults to sys.argv)

        Returns:
            Parsed arguments namespace or None for TUI mode
        """
        try:
            parsed = self.parser.parse_args(args)

            # If no command specified, return None to trigger TUI mode
            if not parsed.command:
                return None

            return parsed

        except SystemExit as e:
            # argparse calls sys.exit on error or --help
            # Re-raise to let it propagate normally
            raise

    def execute(self, args: argparse.Namespace, app) -> int:
        """
        Execute CLI command

        Args:
            args: Parsed arguments
            app: ServerHub application instance

        Returns:
            Exit code (0 = success, non-zero = error)
        """
        try:
            # Map commands to handlers
            command_map = {
                'list-modules': self._cmd_list_modules,
                'lm': self._cmd_list_modules,
                'list-installed': self._cmd_list_installed,
                'li': self._cmd_list_installed,
                'installed': self._cmd_list_installed,
                'categories': self._cmd_categories,
                'cat': self._cmd_categories,
                'info': self._cmd_info,
                'install': self._cmd_install,
                'remove': self._cmd_remove,
                'uninstall': self._cmd_remove,
                'rm': self._cmd_remove,
                'search': self._cmd_search,
            }

            handler = command_map.get(args.command)

            if not handler:
                self._error(f"Unknown command: {args.command}")
                return 2

            return handler(args, app)

        except KeyboardInterrupt:
            if not args.quiet:
                print("\n\nOperation cancelled by user.")
            return 130

        except Exception as e:
            self._error(f"Error: {e}")
            if args.verbose:
                import traceback
                traceback.print_exc()
            return 1

    def _cmd_list_modules(self, args, app) -> int:
        """List all available modules"""
        modules = app.available_modules

        if not modules:
            if not args.quiet:
                print("No modules available.")
            return 0

        # Filter by category if specified
        if args.category:
            modules = {
                mod_id: mod_data
                for mod_id, mod_data in modules.items()
                if mod_data.get('category', {}).get('id') == args.category
            }

            if not modules:
                if not args.quiet:
                    print(f"No modules found in category: {args.category}")
                return 0

        # JSON output
        if args.json:
            import json
            output = []
            for mod_id, mod_data in modules.items():
                output.append({
                    'id': mod_id,
                    'name': mod_data.get('name', 'N/A'),
                    'version': mod_data.get('version', 'N/A'),
                    'category': mod_data.get('category', {}).get('id', 'N/A'),
                    'description': mod_data.get('description', '')
                })
            print(json.dumps(output, indent=2))
        else:
            # Table output
            if not args.quiet:
                print(f"\n{'ID':<20} {'Name':<30} {'Version':<10} {'Category':<15}")
                print("=" * 80)

            for mod_id, mod_data in sorted(modules.items()):
                name = mod_data.get('name', 'N/A')
                version = mod_data.get('version', 'N/A')
                category = mod_data.get('category', {}).get('id', 'N/A')

                print(f"{mod_id:<20} {name:<30} {version:<10} {category:<15}")

            if not args.quiet:
                print(f"\nTotal: {len(modules)} module(s)\n")

        return 0

    def _cmd_list_installed(self, args, app) -> int:
        """List installed modules"""
        installed = app.installed_modules

        if not installed:
            if not args.quiet:
                print("No modules installed.")
            return 0

        # JSON output
        if args.json:
            import json
            output = []
            for mod_id, install_data in installed.items():
                # Get module info if available
                mod_data = app.available_modules.get(mod_id, {})

                output.append({
                    'id': mod_id,
                    'name': mod_data.get('name', mod_id),
                    'version': install_data.get('version', 'N/A'),
                    'installed_at': install_data.get('installed_at', 'N/A')
                })
            print(json.dumps(output, indent=2))
        else:
            # Table output
            if not args.quiet:
                print(f"\n{'ID':<20} {'Name':<30} {'Version':<10} {'Installed':<20}")
                print("=" * 85)

            for mod_id, install_data in sorted(installed.items()):
                # Get module name from available modules if possible
                mod_data = app.available_modules.get(mod_id, {})
                name = mod_data.get('name', mod_id)
                version = install_data.get('version', 'N/A')
                installed_at = install_data.get('installed_at', 'N/A')

                # Format date
                if installed_at != 'N/A':
                    try:
                        from datetime import datetime
                        dt = datetime.fromisoformat(installed_at)
                        installed_at = dt.strftime('%Y-%m-%d %H:%M')
                    except:
                        pass

                print(f"{mod_id:<20} {name:<30} {version:<10} {installed_at:<20}")

            if not args.quiet:
                print(f"\nTotal: {len(installed)} module(s) installed\n")

        return 0

    def _cmd_categories(self, args, app) -> int:
        """List all available categories"""
        categories = {}

        # Extract unique categories from modules
        for mod_id, mod_data in app.available_modules.items():
            if 'category' not in mod_data:
                continue

            cat = mod_data['category']
            cat_id = cat.get('id', 'other')

            if cat_id not in categories:
                categories[cat_id] = {
                    'id': cat_id,
                    'name': cat.get('name_en', cat_id),
                    'description': cat.get('description_en', ''),
                    'count': 0
                }

            categories[cat_id]['count'] += 1

        if not categories:
            if not args.quiet:
                print("No categories available.")
            return 0

        # JSON output
        if args.json:
            import json
            print(json.dumps(list(categories.values()), indent=2))
        else:
            # Table output
            if not args.quiet:
                print(f"\n{'ID':<15} {'Name':<25} {'Modules':<10} {'Description':<40}")
                print("=" * 95)

            for cat_data in sorted(categories.values(), key=lambda x: x['name']):
                print(f"{cat_data['id']:<15} {cat_data['name']:<25} {cat_data['count']:<10} {cat_data['description']:<40}")

            if not args.quiet:
                print(f"\nTotal: {len(categories)} category(ies)\n")

        return 0

    def _cmd_info(self, args, app) -> int:
        """Show detailed module information"""
        module_id = args.module_id

        if module_id not in app.available_modules:
            self._error(f"Module not found: {module_id}")
            return 3

        module = app.available_modules[module_id]

        # JSON output
        if args.json:
            import json
            print(json.dumps(module, indent=2, default=str))
        else:
            # Human-readable output
            print(f"\n{'='*60}")
            print(f"Module: {module.get('name', 'N/A')}")
            print(f"{'='*60}")
            print(f"ID:          {module_id}")
            print(f"Version:     {module.get('version', 'N/A')}")
            print(f"Category:    {module.get('category', {}).get('name_en', 'N/A')}")
            print(f"Description: {module.get('description', 'N/A')}")

            # Dependencies
            if 'dependencies' in module:
                deps = module['dependencies']

                if 'packages' in deps and deps['packages']:
                    print(f"\nPackage Dependencies:")
                    for pkg in deps['packages']:
                        print(f"  - {pkg}")

                if 'modules' in deps and deps['modules']:
                    print(f"\nModule Dependencies:")
                    for mod in deps['modules']:
                        print(f"  - {mod}")

            # Installation status
            if module_id in app.installed_modules:
                install_data = app.installed_modules[module_id]
                print(f"\nStatus:      ✓ INSTALLED")
                print(f"Installed:   {install_data.get('installed_at', 'N/A')}")
            else:
                print(f"\nStatus:      ✗ NOT INSTALLED")

            print(f"{'='*60}\n")

        return 0

    def _cmd_install(self, args, app) -> int:
        """Install a module"""
        module_id = args.module_id

        # Check if module exists
        if module_id not in app.available_modules:
            self._error(f"Module not found: {module_id}")
            if not args.quiet:
                print("\nAvailable modules:")
                for mod_id in sorted(app.available_modules.keys()):
                    print(f"  - {mod_id}")
            return 3

        module = app.available_modules[module_id]

        # Check if already installed
        if module_id in app.installed_modules:
            self._error(f"Module '{module.get('name', module_id)}' is already installed")
            return 1

        # Confirmation
        if not args.yes:
            response = input(f"\nInstall '{module.get('name', module_id)}' (v{module.get('version', 'unknown')})? [y/N]: ")
            if response.lower() not in ['y', 'yes']:
                if not args.quiet:
                    print("Installation cancelled.")
                return 0

        # Check dependencies
        if not args.skip_deps and 'dependencies' in module and 'modules' in module['dependencies']:
            missing_deps = [
                dep for dep in module['dependencies']['modules']
                if dep not in app.installed_modules
            ]

            if missing_deps:
                print(f"\nMissing module dependencies: {', '.join(missing_deps)}")

                if not args.yes:
                    response = input("Install dependencies first? [Y/n]: ")
                    if response.lower() == 'n':
                        print("Installation cancelled.")
                        return 1

                # Install dependencies
                for dep_id in missing_deps:
                    if dep_id not in app.available_modules:
                        self._error(f"Dependency not found: {dep_id}")
                        return 3

                    dep_module = app.available_modules[dep_id]
                    print(f"\nInstalling dependency: {dep_module.get('name', dep_id)}...")

                    try:
                        app._install_module(dep_module)
                        app._load_installed_modules()  # Reload to check success

                        if dep_id not in app.installed_modules:
                            self._error(f"Failed to install dependency: {dep_id}")
                            return 1
                    except Exception as e:
                        self._error(f"Failed to install dependency {dep_id}: {e}")
                        return 1

        # Validate module
        validation = app.validator.validate_module(module)

        if not validation['can_install']:
            self._error(f"Cannot install module: {module.get('name', module_id)}")
            print("\nValidation errors:")
            for error in validation.get('errors', []):
                print(f"  ✗ {error}")
            return 4

        # Warn about validation warnings
        if validation.get('has_warnings') and validation.get('warnings'):
            print("\nWarnings:")
            for warning in validation['warnings']:
                print(f"  ⚠ {warning}")

            if not args.yes:
                response = input("\nContinue anyway? [y/N]: ")
                if response.lower() not in ['y', 'yes']:
                    print("Installation cancelled.")
                    return 0

        # Install
        print(f"\nInstalling {module.get('name', module_id)}...")

        try:
            app._install_module(module)

            if not args.quiet:
                print(f"\n✓ Successfully installed {module.get('name', module_id)}\n")

            return 0

        except Exception as e:
            self._error(f"Installation failed: {e}")
            return 1

    def _cmd_remove(self, args, app) -> int:
        """Remove/uninstall a module"""
        module_id = args.module_id

        # Check if installed
        if module_id not in app.installed_modules:
            self._error(f"Module '{module_id}' is not installed")
            return 3

        # Get module name
        module = app.available_modules.get(module_id, {})
        module_name = module.get('name', module_id)

        # Confirmation
        if not args.yes:
            keep_data_str = " (keeping data)" if args.keep_data else " (removing all data)"
            response = input(f"\nUninstall '{module_name}'{keep_data_str}? [y/N]: ")
            if response.lower() not in ['y', 'yes']:
                if not args.quiet:
                    print("Uninstallation cancelled.")
                return 0

        # Uninstall
        print(f"\nUninstalling {module_name}...")

        try:
            app._uninstall_module(module_id, args.keep_data)

            if not args.quiet:
                print(f"\n✓ Successfully uninstalled {module_name}\n")

            return 0

        except Exception as e:
            self._error(f"Uninstallation failed: {e}")
            return 1

    def _cmd_search(self, args, app) -> int:
        """Search for modules"""
        query = args.query.lower()
        results = {}

        # Search in name and description
        for mod_id, mod_data in app.available_modules.items():
            name = mod_data.get('name', '').lower()
            description = mod_data.get('description', '').lower()

            if query in mod_id.lower() or query in name or query in description:
                results[mod_id] = mod_data

        if not results:
            if not args.quiet:
                print(f"No modules found matching: {query}")
            return 0

        # JSON output
        if args.json:
            import json
            output = []
            for mod_id, mod_data in results.items():
                output.append({
                    'id': mod_id,
                    'name': mod_data.get('name', 'N/A'),
                    'version': mod_data.get('version', 'N/A'),
                    'description': mod_data.get('description', '')
                })
            print(json.dumps(output, indent=2))
        else:
            # Table output
            if not args.quiet:
                print(f"\nSearch results for: '{query}'")
                print(f"\n{'ID':<20} {'Name':<30} {'Version':<10}")
                print("=" * 65)

            for mod_id, mod_data in sorted(results.items()):
                name = mod_data.get('name', 'N/A')
                version = mod_data.get('version', 'N/A')

                print(f"{mod_id:<20} {name:<30} {version:<10}")

            if not args.quiet:
                print(f"\nFound {len(results)} module(s)\n")

        return 0

    def _error(self, message: str):
        """Print error message to stderr"""
        print(f"Error: {message}", file=sys.stderr)
