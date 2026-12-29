"""
Synex ServerHub - Main Application
"""

import os
import sys
import json
import yaml
from pathlib import Path
from datetime import datetime

from lib.config import Config
from lib.i18n import I18n
from lib.logger import Logger
from lib.ui import UI
from lib.validator import Validator

class ServerHub:
    """Main ServerHub application"""

    def __init__(self, cli_mode=False):
        """
        Initialize ServerHub

        Args:
            cli_mode: If True, skip UI initialization for CLI usage
        """
        self.config = Config()
        self.i18n = I18n()
        self.logger = Logger("serverhub")
        self.cli_mode = cli_mode

        # UI is only needed for interactive mode
        if not cli_mode:
            self.ui = UI()
        else:
            self.ui = None

        self.validator = Validator()

        # Module management
        self.available_modules = {}
        self.installed_modules = {}

        self.logger.info(f"ServerHub initialized (mode: {'CLI' if cli_mode else 'TUI'})")

        # Pre-load modules when running from command line
        if cli_mode:
            self._load_available_modules()
            self._load_installed_modules()
    
    def run(self):
        """Main application loop"""
        # Check root access
        if not self.validator.check_root():
            self.ui.show_error(self.i18n.get('errors.root_required'))
            return
        
        # Log system info
        arch = self.validator.check_system_architecture()
        self.logger.info(f"System architecture: {arch}")
        
        # Load modules and installed list
        self._load_available_modules()
        self._load_installed_modules()
        
        # Main loop
        while True:
            choice = self.ui.main_menu()
            
            if choice == "install":
                self._install_module_flow()
            elif choice == "list":
                self._list_installed_modules()
            elif choice == "remove":
                self._remove_module_flow()
            elif choice == "update":
                self._update_modules_flow()
            elif choice == "settings":
                self._settings_flow()
            elif choice == "exit":
                self.logger.info("ServerHub exited by user")
                break
            else:
                break
    
    def _load_available_modules(self):
        """Load all available modules from modules directory"""
        self.available_modules = {}
        modules_path = self.config.MODULES_PATH
        
        if not modules_path.exists():
            self.logger.warning(f"Modules path does not exist: {modules_path}")
            return
        
        # Scan all subdirectories
        for module_dir in modules_path.iterdir():
            if not module_dir.is_dir():
                continue
            
            module_file = module_dir / "module.yaml"
            
            if not module_file.exists():
                self.logger.warning(f"No module.yaml in {module_dir.name}")
                continue
            
            try:
                with open(module_file, 'r', encoding='utf-8') as f:
                    module_data = yaml.safe_load(f)
                
                # Add module ID and path
                module_data['id'] = module_dir.name
                module_data['path'] = str(module_dir)
                
                self.available_modules[module_dir.name] = module_data
                self.logger.debug(f"Loaded module: {module_dir.name}")
                
            except Exception as e:
                self.logger.error(f"Error loading module {module_dir.name}: {e}")
        
        self.logger.info(f"Loaded {len(self.available_modules)} available modules")
    
    def _load_installed_modules(self):
        """Load list of installed modules"""
        installed_file = self.config.INSTALLED_FILE
        
        if not installed_file.exists():
            self.installed_modules = {}
            return
        
        try:
            with open(installed_file, 'r') as f:
                self.installed_modules = json.load(f)
            
            self.logger.info(f"Loaded {len(self.installed_modules)} installed modules")
        
        except Exception as e:
            self.logger.error(f"Error loading installed modules: {e}")
            self.installed_modules = {}
    
    def _save_installed_modules(self):
        """Save installed modules list to file"""
        try:
            with open(self.config.INSTALLED_FILE, 'w') as f:
                json.dump(self.installed_modules, f, indent=2)
            
            return True
        
        except Exception as e:
            self.logger.error(f"Error saving installed modules: {e}")
            return False
    
    def _get_categories(self):
        """
        Get unique categories from available modules
        
        Returns:
            List of (category_id, name_lang, description_lang) tuples
        """
        categories = {}
        lang = self.i18n.current_lang
        
        for module_id, module_data in self.available_modules.items():
            if 'category' not in module_data:
                continue
            
            cat = module_data['category']
            cat_id = cat.get('id', 'other')
            
            if cat_id not in categories:
                name_key = f'name_{lang}'
                desc_key = f'description_{lang}'
                
                categories[cat_id] = (
                    cat_id,
                    cat.get(name_key, cat.get('name_en', cat_id)),
                    cat.get(desc_key, cat.get('description_en', ''))
                )
        
        # Sort by category name
        return sorted(categories.values(), key=lambda x: x[1])
    
    def _get_modules_by_category(self, category_id):
        """
        Get modules for a specific category
        
        Args:
            category_id: Category identifier
        
        Returns:
            List of module dictionaries
        """
        modules = []
        
        for module_id, module_data in self.available_modules.items():
            if 'category' not in module_data:
                continue
            
            if module_data['category'].get('id') == category_id:
                modules.append(module_data)
        
        # Sort by module name
        return sorted(modules, key=lambda x: x.get('name', ''))
    
    def _install_module_flow(self):
        """Complete flow for installing a module"""
        while True:
            # Step 1: Select category
            categories = self._get_categories()
            
            if not categories:
                self.ui.show_error("No modules available")
                return
            
            category_id = self.ui.select_category(categories)
            
            if not category_id:
                return  # User cancelled (ESC) - back to main menu
            
            # Get category name for display
            category_name = next(
                (cat[1] for cat in categories if cat[0] == category_id),
                category_id
            )
            
            # Step 2: Select module (with back navigation)
            while True:
                modules = self._get_modules_by_category(category_id)
                
                if not modules:
                    self.ui.show_error(f"No modules in category: {category_name}")
                    break  # Back to category selection
                
                selected_module = self.ui.select_module(modules, category_name)
                
                if selected_module == "__back__":
                    break  # Back to category selection
                
                if not selected_module:
                    return  # User cancelled (ESC) - back to main menu
                
                # Check if already installed — offer reinstall (data is preserved)
                if selected_module['id'] in self.installed_modules:
                    reinstall = self.ui.confirm(
                        self.i18n.get('install.reinstall_message',
                                      module=selected_module['name']),
                        title=self.i18n.get('install.reinstall_title',
                                            module=selected_module['name'])
                    )
                    if not reinstall:
                        continue  # User declined, stay in module selection
                    # User confirmed: fall through to the normal install flow.
                
                # Step 3: Show module info and confirm
                if not self.ui.show_module_info(selected_module):
                    continue  # User said no, stay in module selection
                
                # Step 4: Check module dependencies first
                missing_modules = []
                if 'dependencies' in selected_module and 'modules' in selected_module['dependencies']:
                    for dep_module_id in selected_module['dependencies']['modules']:
                        if dep_module_id not in self.installed_modules:
                            missing_modules.append(dep_module_id)
                
                # If missing module dependencies, offer to install them first
                if missing_modules:
                    dep_names = []
                    for dep_id in missing_modules:
                        if dep_id in self.available_modules:
                            dep_names.append(self.available_modules[dep_id].get('name', dep_id))
                        else:
                            dep_names.append(dep_id)
                    
                    message = f"{selected_module['name']} requires:\n\n"
                    message += "\n".join([f"  • {name}" for name in dep_names])
                    message += "\n\nInstall dependencies first?"
                    
                    if self.ui.confirm(message, title="Missing Dependencies"):
                        # Install dependencies one by one
                        for dep_id in missing_modules:
                            if dep_id not in self.available_modules:
                                self.ui.show_error(f"Dependency module not found: {dep_id}")
                                continue  # Stay in module selection to try again
                            
                            dep_module = self.available_modules[dep_id]
                            
                            self.logger.info(f"Installing dependency: {dep_module['name']}")
                            
                            # Show brief info
                            self.ui.show_info(
                                f"Installing required dependency:\n\n{dep_module['name']}",
                                title="Dependency Installation"
                            )
                            
                            # Validate dependency requirements
                            dep_validation = self.validator.validate_module(dep_module)
                            
                            if not dep_validation['can_install']:
                                self.ui.show_validation_results(dep_validation)
                                self.ui.show_error(
                                    f"Cannot install dependency: {dep_module['name']}\n\n"
                                    f"Installation of {selected_module['name']} cancelled."
                                )
                                continue  # Stay in module selection
                            
                            # Warn if dependency has warnings but continue
                            if dep_validation['has_warnings']:
                                if not self.ui.show_validation_results(dep_validation):
                                    self.ui.show_error(
                                        f"Dependency installation cancelled: {dep_module['name']}\n\n"
                                        f"Installation of {selected_module['name']} cancelled."
                                    )
                                    continue  # Stay in module selection
                            
                            # Install dependency
                            self._install_module(dep_module)
                            
                            # Reload installed modules to check success
                            self._load_installed_modules()
                            
                            # Check if installation succeeded
                            if dep_id not in self.installed_modules:
                                self.ui.show_error(
                                    f"Failed to install dependency: {dep_module['name']}\n\n"
                                    f"Cannot proceed with {selected_module['name']}"
                                )
                                continue  # Stay in module selection
                        
                        # All dependencies installed successfully
                        self.ui.show_success(
                            f"Dependencies installed successfully!\n\n"
                            f"Continuing with {selected_module['name']}..."
                        )
                    else:
                        self.logger.info("User declined to install dependencies")
                        continue  # Stay in module selection
                
                # Step 5: Validate system requirements (of the main module)
                self.logger.info(f"Validating requirements for {selected_module['name']}")
                
                validation_result = self.validator.validate_module(selected_module)
                
                # Show validation results and get user decision
                if not self.ui.show_validation_results(validation_result):
                    self.logger.info("Installation cancelled after validation")
                    continue  # Stay in module selection
                
                # Step 6: Install module
                self._install_module(selected_module)
                return  # Exit after installation
    
    def _install_module(self, module):
        """
        Install a module
        
        Args:
            module: Module dictionary
        """
        module_name = module['name']
        module_id = module['id']
        
        self.logger.info(f"Starting installation of {module_name}")
        
        # Create installation log
        log_file = self.logger.create_install_log(module_id)
        
        try:
            # Prepare installation record
            install_record = {
                'installed_at': datetime.now().isoformat(),
                'version': module.get('version', 'unknown'),
                'module_path': module['path'],
                'changes': {
                    'users_created': [],
                    'directories_created': [],
                    'files_created': [],
                    'packages_installed': [],
                    'services_enabled': [],
                    'firewall_rules': []
                }
            }
            
            # Execute installation script
            install_script = Path(module['path']) / module.get('install_script', 'install.sh')
            
            if not install_script.exists():
                raise FileNotFoundError(f"Install script not found: {install_script}")
            # Import installer
            from lib.installer import Installer
            installer = Installer(ui=self.ui if not self.cli_mode else None)
            
            # Progress callback (CLI only; TUI uses live command boxes)
            def progress_callback(step, percent):
                if self.cli_mode:
                    print(f"  [{percent}%] {step}")
            
            # Install module
            result = installer.install(
                module=module,
                progress_callback=progress_callback
            )
            
            if not result['success']:
                raise Exception(result['message'])
            
            # Update installation record with changes
            install_record['changes'] = result['changes']
            
            # Save installation record
            self.installed_modules[module_id] = install_record
            self._save_installed_modules()

            # Show success in TUI mode
            if not self.cli_mode:
                success_message = self.i18n.get('install.success', module=module_name)

                # Add post-install information (credentials, etc.)
                if 'post_install_info' in module:
                    post_info = module['post_install_info']

                    if 'credentials_file' in post_info:
                        success_message += f"\n\nCredentials: {post_info['credentials_file']}"

                    if 'message' in post_info:
                        success_message += f"\n{post_info['message']}"

                # Legacy: Support old access_info format
                if 'access_info' in module:
                    access = module['access_info']
                    success_message += "\n\nAccess Information:"

                    if 'url' in access:
                        success_message += f"\nURL: {access['url']}"
                    if 'default_user' in access:
                        success_message += f"\nUser: {access['default_user']}"
                    if 'default_password' in access:
                        success_message += f"\nPassword: {access['default_password']}"
                    if 'config_file' in access:
                        success_message += f"\nConfig: {access['config_file']}"

                self.ui.show_installation_result(
                    success=True,
                    module_name=module_name,
                    message=success_message,
                    log_file=log_file
                )

            self.logger.info(f"Successfully installed {module_name}")
        
        except Exception as e:
            error_message = str(e)
            self.logger.error(f"Installation failed: {error_message}")

            # Create error log
            error_file = self.logger.create_error_log(module_id, error_message)

            if not self.cli_mode:
                self.ui.show_installation_result(
                    success=False,
                    module_name=module_name,
                    message=self.i18n.get('install.failed') + f"\n\n{error_message}",
                    log_file=error_file
                )
            else:
                raise
    
    def _list_installed_modules(self):
        """Show list of installed modules"""
        if not self.installed_modules:
            self.ui.show_info(self.i18n.get('list_installed.no_modules'))
            return
        
        # Prepare module info list
        modules_info = []
        
        for module_id, install_data in self.installed_modules.items():
            # Try to get module name from available modules
            if module_id in self.available_modules:
                name = self.available_modules[module_id].get('name', module_id)
            else:
                name = module_id
            
            modules_info.append({
                'id': module_id,
                'name': name,
                'version': install_data.get('version', 'unknown'),
                'installed_at': install_data.get('installed_at', 'unknown')
            })
        
        # Show list (currently just displays, could be enhanced to allow selection for details)
        selected = self.ui.list_installed_modules(modules_info)
        
        # Could add detail view here if user selects a module
    
    def _remove_module_flow(self):
        """Complete flow for removing a module"""
        if not self.installed_modules:
            self.ui.show_info(self.i18n.get('list_installed.no_modules'))
            return
        
        # Show installed modules and let user select one
        modules_info = []
        
        for module_id, install_data in self.installed_modules.items():
            if module_id in self.available_modules:
                name = self.available_modules[module_id].get('name', module_id)
            else:
                name = module_id
            
            modules_info.append({
                'id': module_id,
                'name': name,
                'version': install_data.get('version', 'unknown'),
                'installed_at': install_data.get('installed_at', 'unknown')
            })
        
        selected_id = self.ui.list_installed_modules(modules_info)
        
        if not selected_id:
            return  # User cancelled
        
        # Get module name
        module_name = next(
            (m['name'] for m in modules_info if m['id'] == selected_id),
            selected_id
        )
        
        # Confirm uninstallation
        proceed, keep_data = self.ui.confirm_uninstall(module_name)
        
        if not proceed:
            return
        
        # Uninstall module
        self._uninstall_module(selected_id, keep_data)
    
    def _uninstall_module(self, module_id, keep_data):
        """
        Uninstall a module
        
        Args:
            module_id: Module identifier
            keep_data: Whether to keep user data
        """
        if module_id not in self.installed_modules:
            if not self.cli_mode:
                self.ui.show_error(f"Module {module_id} is not installed")
                return
            else:
                raise ValueError(f"Module {module_id} is not installed")

        install_record = self.installed_modules[module_id]
        install_record['module_id'] = module_id  # Add module_id to record

        # Get module info if available
        module = self.available_modules.get(module_id)
        module_name = module.get('name', module_id) if module else module_id

        self.logger.info(f"Starting uninstallation of {module_name}")

        # Import uninstaller
        from lib.uninstaller import Uninstaller
        uninstaller = Uninstaller(ui=self.ui if not self.cli_mode else None)

        # Progress callback (CLI only; TUI uses live command boxes)
        def progress_callback(step, percent):
            if self.cli_mode:
                print(f"  [{percent}%] {step}")
        
        # Uninstall
        result = uninstaller.uninstall(
            module=module,
            install_record=install_record,
            keep_data=keep_data,
            progress_callback=progress_callback
        )

        if result['success']:
            del self.installed_modules[module_id]
            self._save_installed_modules()

            if not self.cli_mode:
                success_message = self.i18n.get('uninstall.success', module=module_name)

                if keep_data:
                    success_message += "\n\nUser data and configuration were preserved."

                self.ui.show_success(success_message)

            self.logger.info(f"Successfully uninstalled {module_name}")
        else:
            if not self.cli_mode:
                self.ui.show_error(result['message'])
            else:
                raise Exception(result['message'])

            self.logger.error(f"Uninstallation failed: {result['message']}")
    
    def _update_modules_flow(self):
        """Check for module updates"""
        self.ui.show_info("Update functionality will be implemented in future versions")
    
    def _settings_flow(self):
        """Settings menu"""
        new_settings = self.ui.show_settings_menu()
        
        if not new_settings:
            return  # User cancelled
        
        # Apply new settings
        for key, value in new_settings.items():
            self.config.set(key, value)
        
        # Save configuration
        if self.config.save():
            # Update i18n if language changed
            if new_settings.get('language') != self.i18n.current_lang:
                self.i18n.set_language(new_settings['language'])
            
            self.ui.show_success("Settings saved successfully")
        else:
            self.ui.show_error("Failed to save settings")
