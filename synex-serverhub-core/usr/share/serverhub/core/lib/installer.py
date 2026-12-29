"""
Installation engine for ServerHub modules
"""

import os
import subprocess
import json
from pathlib import Path
from datetime import datetime

from .config import Config
from .i18n import I18n
from .logger import Logger

class Installer:
    """Module installation handler"""
    
    def __init__(self, ui=None):
        """Initialize installer"""
        self.ui = ui
        self.config = Config()
        self.i18n = I18n()
        self.logger = Logger("installer")
        
        # Track installation changes
        self.changes = {
            'users_created': [],
            'directories_created': [],
            'files_created': [],
            'packages_installed': [],
            'services_enabled': [],
            'firewall_rules': []
        }
    
    def install(self, module, progress_callback=None):
        """
        Install a module
        
        Args:
            module: Module dictionary with installation info
            progress_callback: Optional callback(step_name, percent)
        
        Returns:
            Dict with:
                - 'success': Boolean
                - 'message': Result message
                - 'changes': Dict of changes made
                - 'log_file': Path to installation log
        """
        module_name = module.get('name', module['id'])
        module_id = module['id']
        
        self.logger.info(f"Installing module: {module_name}")
        
        # Reset changes tracker
        self.changes = {
            'users_created': [],
            'directories_created': [],
            'files_created': [],
            'packages_installed': [],
            'services_enabled': [],
            'firewall_rules': []
        }
        
        # Create installation log
        log_file = self._create_install_log(module_id)
        
        try:
            # Step 0: Execute pre-installation script (if exists)
            pre_install_script = Path(module['path']) / 'pre-install.sh'
            
            if pre_install_script.exists():
                if progress_callback:
                    progress_callback("Running pre-installation setup", 5)
                
                self._execute_pre_install_script(pre_install_script, module)
            
            # Step 1: Install system dependencies (if any)
            if 'dependencies' in module and 'system' in module['dependencies']:
                if progress_callback:
                    progress_callback("Installing system packages", 10)
                
                self._install_system_packages(
                    module['dependencies']['system']
                )
            
            # Step 2: Add external repositories (if any)
            if 'dependencies' in module and 'external_repos' in module['dependencies']:
                if progress_callback:
                    progress_callback("Adding external repositories", 20)
                
                self._add_external_repos(
                    module['dependencies']['external_repos']
                )
            
            # Step 3: Create system users (if any)
            if 'users' in module:
                if progress_callback:
                    progress_callback("Creating system users", 30)
                
                self._create_users(module['users'])
            
            # Step 4: Execute installation script
            install_script = Path(module['path']) / module.get('install_script', 'install.sh')
            
            if not install_script.exists():
                raise FileNotFoundError(f"Installation script not found: {install_script}")
            
            if progress_callback:
                progress_callback("Running installation script", 40)
            
            self._execute_install_script(install_script, module)
            
            # Step 5: Configure firewall (if any)
            if 'firewall' in module and 'ports' in module['firewall']:
                if progress_callback:
                    progress_callback("Configuring firewall", 80)
                
                self._configure_firewall(module['firewall']['ports'])
            
            # Step 6: Enable and start services (if any)
            if 'services' in module:
                if progress_callback:
                    progress_callback("Starting services", 90)
                
                self._manage_services(module['services'])
            
            if progress_callback:
                progress_callback("Installation complete", 100)
            
            self.logger.info(f"Successfully installed {module_name}")
            
            return {
                'success': True,
                'message': f"{module_name} installed successfully",
                'changes': self.changes.copy(),
                'log_file': log_file
            }
        
        except Exception as e:
            error_msg = str(e)
            self.logger.error(f"Installation failed: {error_msg}")
            
            # Create error log
            error_file = self._create_error_log(module_id, error_msg)
            
            return {
                'success': False,
                'message': f"Installation failed: {error_msg}",
                'changes': self.changes.copy(),
                'log_file': error_file
            }
    
    def _install_system_packages(self, packages):
            """
            Install system packages using apt
            
            Args:
                packages: List of package names
            """
            if not packages:
                return
            
            self.logger.info(f"Installing {len(packages)} system packages")
            
            try:
                if self.ui:
                    # TUI mode: show apt output live inside a gray box
                    env = os.environ.copy()
                    env['DEBIAN_FRONTEND'] = 'noninteractive'

                    # Update package list
                    rc = self.ui.run_command_box(
                        ['apt-get', 'update'],
                        title="Updating package lists",
                        env=env
                    )
                    if rc != 0:
                        raise Exception(f"apt-get update failed with code {rc}")

                    # Install packages
                    cmd = ['apt-get', 'install', '-y'] + packages
                    rc = self.ui.run_command_box(
                        cmd,
                        title="Installing system packages",
                        env=env
                    )
                    if rc != 0:
                        raise Exception(f"apt-get install failed with code {rc}")
                else:
                    # CLI mode: original behavior (unchanged)
                    # Update package list
                    self._run_command(['apt-get', 'update'], check=True)
                    
                    # Install packages
                    cmd = ['apt-get', 'install', '-y'] + packages
                    
                    self._run_command(cmd, check=True)
                
                # Track installed packages
                self.changes['packages_installed'].extend(packages)
                
                self.logger.info(f"Installed packages: {', '.join(packages)}")
            
            except subprocess.CalledProcessError as e:
                self.logger.error(f"Failed to install packages: {e}")
                raise Exception(f"Package installation failed: {e}")
    
    def _add_external_repos(self, repos):
        """
        Add external APT repositories
        
        Args:
            repos: List of repository dictionaries
        """
        for repo in repos:
            try:
                repo_name = repo.get('name', 'external')
                repo_url = repo['url']
                repo_key = repo.get('key')
                repo_suite = repo.get('suite', 'stable')
                repo_components = repo.get('components', ['main'])
                
                self.logger.info(f"Adding repository: {repo_name}")
                
                # Add GPG key if provided
                if repo_key:
                    self._run_command([
                        'wget', '-qO-', repo_key,
                        '|', 'apt-key', 'add', '-'
                    ], shell=True, check=True)
                
                # Add repository
                repo_line = f"deb {repo_url} {repo_suite} {' '.join(repo_components)}"
                repo_file = f"/etc/apt/sources.list.d/serverhub-{repo_name.lower().replace(' ', '-')}.list"
                
                with open(repo_file, 'w') as f:
                    f.write(repo_line + '\n')
                
                self.changes['files_created'].append(repo_file)
                
                # Update package list
                self._run_command(['apt-get', 'update'], check=True)
                
                self.logger.info(f"Added repository: {repo_name}")
            
            except Exception as e:
                self.logger.error(f"Failed to add repository {repo_name}: {e}")
                raise Exception(f"Repository setup failed: {e}")
    
    def _create_users(self, users):
        """
        Create system users
        
        Args:
            users: List of user dictionaries
        """
        for user_info in users:
            try:
                username = user_info['name']
                is_system = user_info.get('system', True)
                home_dir = user_info.get('home')
                shell = user_info.get('shell', '/bin/bash')
                groups = user_info.get('groups', [])
                
                self.logger.info(f"Creating user: {username}")
                
                # Check if user already exists
                result = self._run_command(
                    ['id', username],
                    check=False,
                    capture_output=True
                )
                
                if result.returncode == 0:
                    self.logger.warning(f"User {username} already exists, skipping")
                    continue
                
                # Build useradd command
                cmd = ['useradd']
                
                if is_system:
                    cmd.append('--system')
                
                if home_dir:
                    cmd.extend(['--home-dir', home_dir, '--create-home'])
                else:
                    cmd.append('--no-create-home')
                
                cmd.extend(['--shell', shell])
                
                if groups:
                    cmd.extend(['--groups', ','.join(groups)])
                
                cmd.append(username)
                
                self._run_command(cmd, check=True)
                
                self.changes['users_created'].append(username)
                
                self.logger.info(f"Created user: {username}")
            
            except Exception as e:
                self.logger.error(f"Failed to create user {username}: {e}")
                raise Exception(f"User creation failed: {e}")
    
    def _execute_install_script(self, script_path, module):
        """
        Execute module installation script
        
        Args:
            script_path: Path to installation script
            module: Module dictionary
        """
        self.logger.info(f"Executing installation script: {script_path}")
        
        try:
            # Prepare environment variables
            env = os.environ.copy()
            env['SERVERHUB_MODULE_ID'] = module['id']
            env['SERVERHUB_MODULE_NAME'] = module.get('name', module['id'])
            env['SERVERHUB_MODULE_PATH'] = module['path']
            
            # Add module-specific environment variables
            if 'environment' in module:
                env.update(module['environment'])
            
            # Make script executable
            os.chmod(script_path, 0o755)
            
            if self.ui:
                # TUI mode: stream output to a gray box while preserving
                # tracking by teeing the output to a temporary file.
                import tempfile

                tmp = tempfile.NamedTemporaryFile(
                    mode='r',
                    prefix='serverhub-install-',
                    suffix='.log',
                    delete=False
                )
                tmp_path = tmp.name
                tmp.close()

                # pipefail ensures the script's exit code is preserved
                # through the pipe (not masked by tee's exit code).
                shell_cmd = (
                    f"set -o pipefail; "
                    f"/bin/bash {str(script_path)} 2>&1 | tee {tmp_path}"
                )

                returncode = self.ui.run_command_box(
                    ['/bin/bash', '-c', shell_cmd],
                    title=self.i18n.get('install.installing', module=module.get('name', module['id'])),
                    env=env,
                    cwd=str(script_path.parent)
                )

                # Read the captured output for logging and tracking
                try:
                    with open(tmp_path, 'r', encoding='utf-8', errors='replace') as f:
                        output = f.read()
                finally:
                    try:
                        os.remove(tmp_path)
                    except OSError:
                        pass

                # Log output (same as CLI mode)
                if output:
                    self.logger.info(f"Script output:\n{output}")

                if returncode != 0:
                    raise Exception(f"Installation script failed with code {returncode}")

                # Parse installation changes from script output
                self._parse_install_output(output)

            else:
                # CLI mode: original behavior (unchanged)
                result = subprocess.run(
                    ['/bin/bash', str(script_path)],
                    env=env,
                    cwd=script_path.parent,
                    capture_output=True,
                    text=True,
                    timeout=1800  # 30 minutes timeout
                )
                
                # Log output
                if result.stdout:
                    self.logger.info(f"Script output:\n{result.stdout}")
                
                if result.stderr:
                    self.logger.warning(f"Script errors:\n{result.stderr}")
                
                if result.returncode != 0:
                    raise Exception(f"Installation script failed with code {result.returncode}")
                
                # Try to parse installation changes from script output
                self._parse_install_output(result.stdout)
            
            self.logger.info("Installation script completed successfully")
        
        except subprocess.TimeoutExpired:
            raise Exception("Installation script timed out (30 minutes)")
        except Exception as e:
            raise Exception(f"Installation script execution failed: {e}")
    
    def _parse_install_output(self, output):
        """
        Parse installation script output for tracking changes
        
        Args:
            output: Script stdout
        """
        # Look for special markers in output
        # Format: SERVERHUB_TRACK: type: value
        
        for line in output.split('\n'):
            if not line.startswith('SERVERHUB_TRACK:'):
                continue
            
            try:
                _, track_type, value = line.split(':', 2)
                track_type = track_type.strip()
                value = value.strip()
                
                if track_type == 'directory':
                    self.changes['directories_created'].append(value)
                elif track_type == 'file':
                    self.changes['files_created'].append(value)
                elif track_type == 'service':
                    self.changes['services_enabled'].append(value)
                
                self.logger.debug(f"Tracked change: {track_type} - {value}")
            
            except Exception as e:
                self.logger.warning(f"Failed to parse track line: {line} - {e}")
    
    def _configure_firewall(self, ports):
        """
        Configure firewall rules
        
        Only ufw is supported. On systems without ufw (e.g. Synex/Debian
        using nftables via synex-control), ports are not opened
        automatically and must be managed by the user.
        
        Args:
            ports: List of ports (e.g., ["8069/tcp", "5432"])
        """
        for port in ports:
            try:
                # Check if ufw is available
                result = self._run_command(
                    ['which', 'ufw'],
                    check=False,
                    capture_output=True
                )
                
                if result.returncode == 0:
                    # Use ufw
                    self.logger.info(f"Opening firewall port: {port}")
                    self._run_command(['ufw', 'allow', port], check=True)
                    self.changes['firewall_rules'].append(port)
                    self.logger.info(f"Opened port {port} with ufw")
                else:
                    # No ufw: leave firewall management to the user
                    self.logger.info(
                        f"ufw not found; skipping firewall configuration "
                        f"for {port}. Open it manually if needed."
                    )
            
            except Exception as e:
                self.logger.warning(f"Failed to configure firewall for {port}: {e}")
                # Don't fail installation for firewall issues
    
    def _manage_services(self, services):
        """
        Enable and start systemd services
        
        Args:
            services: List of service dictionaries
        """
        for service_info in services:
            try:
                service_name = service_info['name']
                should_enable = service_info.get('enabled', True)
                should_start = service_info.get('started', True)
                
                self.logger.info(f"Managing service: {service_name}")
                
                # Reload systemd
                self._run_command(['systemctl', 'daemon-reload'], check=True)
                
                # Enable service
                if should_enable:
                    self._run_command(['systemctl', 'enable', service_name], check=True)
                    self.changes['services_enabled'].append(service_name)
                    self.logger.info(f"Enabled service: {service_name}")
                
                # Start service
                if should_start:
                    self._run_command(['systemctl', 'start', service_name], check=True)
                    self.logger.info(f"Started service: {service_name}")
                
                # Check service status
                result = self._run_command(
                    ['systemctl', 'is-active', service_name],
                    check=False,
                    capture_output=True
                )
                
                if result.returncode == 0:
                    self.logger.info(f"Service {service_name} is active")
                else:
                    self.logger.warning(f"Service {service_name} is not active")
            
            except Exception as e:
                self.logger.error(f"Failed to manage service {service_name}: {e}")
                raise Exception(f"Service management failed: {e}")
    
    def _run_command(self, cmd, check=False, capture_output=False, shell=False, **kwargs):
        """
        Run a shell command with logging
        
        Args:
            cmd: Command list or string
            check: Raise exception on non-zero exit
            capture_output: Capture stdout/stderr
            shell: Use shell execution
            **kwargs: Additional subprocess arguments
        
        Returns:
            CompletedProcess object
        """
        cmd_str = ' '.join(cmd) if isinstance(cmd, list) else cmd
        self.logger.debug(f"Running command: {cmd_str}")
        
        try:
            result = subprocess.run(
                cmd,
                check=check,
                capture_output=capture_output,
                text=True,
                shell=shell,
                **kwargs
            )
            
            return result
        
        except subprocess.CalledProcessError as e:
            self.logger.error(f"Command failed: {cmd_str}")
            if e.stdout:
                self.logger.error(f"stdout: {e.stdout}")
            if e.stderr:
                self.logger.error(f"stderr: {e.stderr}")
            raise
    
    def _execute_pre_install_script(self, script_path, module):
        """
        Execute pre-installation script (runs BEFORE package installation)
        
        Args:
            script_path: Path to pre-installation script
            module: Module dictionary
        """
        self.logger.info(f"Executing pre-installation script: {script_path}")
        
        try:
            # Prepare environment variables
            env = os.environ.copy()
            env['SERVERHUB_MODULE_ID'] = module['id']
            env['SERVERHUB_MODULE_NAME'] = module.get('name', module['id'])
            env['SERVERHUB_MODULE_PATH'] = module['path']
            
            # Add module-specific environment variables
            if 'environment' in module:
                env.update(module['environment'])
            
            # Make script executable
            os.chmod(script_path, 0o755)
            
            if self.ui:
                # TUI mode: stream output to a gray box while preserving
                # tracking by teeing the output to a temporary file.
                import tempfile

                tmp = tempfile.NamedTemporaryFile(
                    mode='r',
                    prefix='serverhub-preinstall-',
                    suffix='.log',
                    delete=False
                )
                tmp_path = tmp.name
                tmp.close()

                # pipefail ensures the script's exit code is preserved
                # through the pipe (not masked by tee's exit code).
                shell_cmd = (
                    f"set -o pipefail; "
                    f"/bin/bash {str(script_path)} 2>&1 | tee {tmp_path}"
                )

                returncode = self.ui.run_command_box(
                    ['/bin/bash', '-c', shell_cmd],
                    title="Running pre-installation setup",
                    env=env,
                    cwd=str(script_path.parent)
                )

                # Read the captured output for logging and tracking
                try:
                    with open(tmp_path, 'r', encoding='utf-8', errors='replace') as f:
                        output = f.read()
                finally:
                    try:
                        os.remove(tmp_path)
                    except OSError:
                        pass

                # Log output (same as CLI mode)
                if output:
                    self.logger.info(f"Pre-install output:\n{output}")

                if returncode != 0:
                    raise Exception(f"Pre-installation script failed with code {returncode}")

                # Parse tracking from pre-install
                self._parse_install_output(output)

            else:
                # CLI mode: original behavior (unchanged)
                result = subprocess.run(
                    ['/bin/bash', str(script_path)],
                    env=env,
                    cwd=script_path.parent,
                    capture_output=True,
                    text=True,
                    timeout=600  # 10 minutes timeout for pre-install
                )
                
                # Log output
                if result.stdout:
                    self.logger.info(f"Pre-install output:\n{result.stdout}")
                
                if result.stderr:
                    self.logger.warning(f"Pre-install warnings:\n{result.stderr}")
                
                if result.returncode != 0:
                    raise Exception(f"Pre-installation script failed with code {result.returncode}")
                
                # Parse tracking from pre-install
                self._parse_install_output(result.stdout)
            
            self.logger.info("Pre-installation script completed successfully")
        
        except subprocess.TimeoutExpired:
            raise Exception("Pre-installation script timed out (10 minutes)")
        except Exception as e:
            raise Exception(f"Pre-installation script execution failed: {e}")
    
    def _create_install_log(self, module_id):
        """Create installation log file"""
        timestamp = datetime.now().strftime("%Y%m%d-%H%M%S")
        log_file = self.config.INSTALL_LOG_DIR / f"{module_id}-{timestamp}.log"
        
        return log_file
    
    def _create_error_log(self, module_id, error_message):
        """Create error log file"""
        timestamp = datetime.now().strftime("%Y%m%d-%H%M%S")
        error_file = self.config.ERROR_LOG_DIR / f"{module_id}-{timestamp}.error"
        
        try:
            with open(error_file, 'w') as f:
                f.write(f"Error occurred at: {timestamp}\n")
                f.write(f"Module: {module_id}\n")
                f.write(f"\n{error_message}\n")

            # Restrict to root only (may contain sensitive info).
            try:
                os.chmod(error_file, 0o600)
            except OSError:
                pass
            
            return error_file
        except Exception as e:
            self.logger.error(f"Could not create error log: {e}")
            return None
