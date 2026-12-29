"""
Uninstallation engine for ServerHub modules
"""

import os
import subprocess
import shutil
from pathlib import Path
from datetime import datetime

from .config import Config
from .i18n import I18n
from .logger import Logger

class Uninstaller:
    """Module uninstallation handler"""
    
    def __init__(self, ui=None):
        """Initialize uninstaller"""
        self.ui = ui
        self.config = Config()
        self.i18n = I18n()
        self.logger = Logger("uninstaller")
    
    def uninstall(self, module, install_record, keep_data=False, progress_callback=None):
        """
        Uninstall a module
        
        Args:
            module: Module dictionary (can be None if module no longer available)
            install_record: Installation record with changes tracking
            keep_data: Whether to keep user data and configurations
            progress_callback: Optional callback(step_name, percent)
        
        Returns:
            Dict with:
                - 'success': Boolean
                - 'message': Result message
                - 'log_file': Path to uninstallation log
        """
        module_id = install_record.get('module_id', 'unknown')
        
        if module:
            module_name = module.get('name', module_id)
        else:
            module_name = module_id
        
        self.logger.info(f"Uninstalling module: {module_name}")
        
        # Create uninstallation log
        log_file = self._create_uninstall_log(module_id)
        
        try:
            # Step 1: Execute uninstall script (if exists)
            if module and 'uninstall_script' in module:
                if progress_callback:
                    progress_callback(self.i18n.get('uninstall.running_script'), 10)
                
                self._execute_uninstall_script(
                    module,
                    install_record,
                    keep_data
                )
            
            # Step 2: Stop and disable services
            if 'changes' in install_record and 'services_enabled' in install_record['changes']:
                if progress_callback:
                    progress_callback("Stopping services", 30)
                
                self._stop_services(install_record['changes']['services_enabled'])
            
            # Step 3: Remove firewall rules
            if 'changes' in install_record and 'firewall_rules' in install_record['changes']:
                if progress_callback:
                    progress_callback("Removing firewall rules", 40)
                
                self._remove_firewall_rules(install_record['changes']['firewall_rules'])
            
            # Step 4: Remove files (if not keeping data)
            if not keep_data:
                if progress_callback:
                    progress_callback("Removing files", 50)
                
                if 'changes' in install_record:
                    self._remove_files(install_record['changes'])
            
            # Step 5: Remove users (if not keeping data)
            if not keep_data:
                if progress_callback:
                    progress_callback("Removing users", 70)
                
                if 'changes' in install_record and 'users_created' in install_record['changes']:
                    self._remove_users(install_record['changes']['users_created'])
            
            # Step 6: Remove packages (optional - ask if used by other modules)
            # For now, we skip package removal to avoid breaking dependencies
            if progress_callback:
                progress_callback("Cleaning up", 90)
            
            if progress_callback:
                progress_callback("Uninstallation complete", 100)
            
            self.logger.info(f"Successfully uninstalled {module_name}")
            
            return {
                'success': True,
                'message': f"{module_name} uninstalled successfully",
                'log_file': log_file
            }
        
        except Exception as e:
            error_msg = str(e)
            self.logger.error(f"Uninstallation failed: {error_msg}")
            
            # Create error log
            error_file = self._create_error_log(module_id, error_msg)
            
            return {
                'success': False,
                'message': f"Uninstallation failed: {error_msg}",
                'log_file': error_file
            }
    
    def _execute_uninstall_script(self, module, install_record, keep_data):
        """
        Execute module uninstallation script
        
        Args:
            module: Module dictionary
            install_record: Installation record
            keep_data: Whether to keep user data
        """
        module_path = Path(install_record.get('module_path', module.get('path', '')))
        uninstall_script = module_path / module.get('uninstall_script', 'uninstall.sh')
        
        if not uninstall_script.exists():
            self.logger.warning(f"Uninstall script not found: {uninstall_script}")
            return
        
        self.logger.info(f"Executing uninstallation script: {uninstall_script}")
        
        try:
            # Prepare environment variables
            env = os.environ.copy()
            env['SERVERHUB_MODULE_ID'] = module['id']
            env['SERVERHUB_MODULE_NAME'] = module.get('name', module['id'])
            env['SERVERHUB_MODULE_PATH'] = str(module_path)
            env['REMOVE_DATA'] = 'yes' if not keep_data else 'no'
            
            # Add module-specific environment variables
            if 'environment' in module:
                env.update(module['environment'])
            
            # Make script executable
            os.chmod(uninstall_script, 0o755)
            
            if self.ui:
                # TUI mode: stream output to a gray box while preserving
                # the exit code through the pipe for error detection.
                import tempfile

                tmp = tempfile.NamedTemporaryFile(
                    mode='r',
                    prefix='serverhub-uninstall-',
                    suffix='.log',
                    delete=False
                )
                tmp_path = tmp.name
                tmp.close()

                # pipefail ensures the script's exit code is preserved
                # through the pipe (not masked by tee's exit code).
                shell_cmd = (
                    f"set -o pipefail; "
                    f"/bin/bash {str(uninstall_script)} 2>&1 | tee {tmp_path}"
                )

                returncode = self.ui.run_command_box(
                    ['/bin/bash', '-c', shell_cmd],
                    title=self.i18n.get('uninstall.uninstalling', module=module.get('name', module['id'])),
                    env=env,
                    cwd=str(uninstall_script.parent)
                )

                # Read the captured output for logging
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
                    raise Exception(f"Uninstallation script failed with code {returncode}")

            else:
                # CLI mode: original behavior (unchanged)
                result = subprocess.run(
                    ['/bin/bash', str(uninstall_script)],
                    env=env,
                    cwd=uninstall_script.parent,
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
                    raise Exception(f"Uninstallation script failed with code {result.returncode}")
            
            self.logger.info("Uninstallation script completed successfully")
        
        except subprocess.TimeoutExpired:
            raise Exception("Uninstallation script timed out (30 minutes)")
        except Exception as e:
            raise Exception(f"Uninstallation script execution failed: {e}")
    
    def _stop_services(self, services):
        """
        Stop and disable systemd services
        
        Args:
            services: List of service names
        """
        for service_name in services:
            try:
                self.logger.info(f"Stopping service: {service_name}")
                
                # Stop service
                result = self._run_command(
                    ['systemctl', 'stop', service_name],
                    check=False,
                    capture_output=True
                )
                
                if result.returncode == 0:
                    self.logger.info(f"Stopped service: {service_name}")
                else:
                    self.logger.warning(f"Failed to stop service {service_name}: {result.stderr}")
                
                # Disable service
                result = self._run_command(
                    ['systemctl', 'disable', service_name],
                    check=False,
                    capture_output=True
                )
                
                if result.returncode == 0:
                    self.logger.info(f"Disabled service: {service_name}")
                else:
                    self.logger.warning(f"Failed to disable service {service_name}: {result.stderr}")
                
                # Reload systemd
                self._run_command(['systemctl', 'daemon-reload'], check=False)
            
            except Exception as e:
                self.logger.warning(f"Error managing service {service_name}: {e}")
                # Don't fail uninstallation for service issues
    
    def _remove_firewall_rules(self, ports):
        """
        Remove firewall rules
        
        Only ufw is supported. On systems without ufw (e.g. Synex/Debian
        using nftables via synex-control), firewall rules are not removed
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
                    self.logger.info(f"Removing firewall rule for port: {port}")
                    result = self._run_command(
                        ['ufw', 'delete', 'allow', port],
                        check=False,
                        capture_output=True
                    )
                    
                    if result.returncode == 0:
                        self.logger.info(f"Removed ufw rule for port {port}")
                    else:
                        self.logger.warning(f"Failed to remove ufw rule for {port}")
                else:
                    # No ufw: leave firewall management to the user
                    self.logger.info(
                        f"ufw not found; skipping firewall rule removal "
                        f"for {port}."
                    )
            
            except Exception as e:
                self.logger.warning(f"Error removing firewall rule for {port}: {e}")
                # Don't fail uninstallation for firewall issues
    
    def _remove_files(self, changes):
        """
        Remove files and directories created during installation
        
        Args:
            changes: Changes dictionary with files_created and directories_created
        """
        # Remove individual files first
        if 'files_created' in changes:
            for file_path in changes['files_created']:
                try:
                    path = Path(file_path)
                    
                    if path.exists():
                        if path.is_file():
                            path.unlink()
                            self.logger.info(f"Removed file: {file_path}")
                        elif path.is_symlink():
                            path.unlink()
                            self.logger.info(f"Removed symlink: {file_path}")
                    else:
                        self.logger.debug(f"File not found (already removed?): {file_path}")
                
                except Exception as e:
                    self.logger.warning(f"Failed to remove file {file_path}: {e}")
        
        # Remove directories (in reverse order to handle nested directories)
        if 'directories_created' in changes:
            directories = sorted(changes['directories_created'], reverse=True)
            
            for dir_path in directories:
                try:
                    path = Path(dir_path)
                    
                    if path.exists() and path.is_dir():
                        # Check if directory is empty
                        if not any(path.iterdir()):
                            path.rmdir()
                            self.logger.info(f"Removed empty directory: {dir_path}")
                        else:
                            # Directory not empty - remove with contents
                            shutil.rmtree(path)
                            self.logger.info(f"Removed directory with contents: {dir_path}")
                    else:
                        self.logger.debug(f"Directory not found (already removed?): {dir_path}")
                
                except Exception as e:
                    self.logger.warning(f"Failed to remove directory {dir_path}: {e}")
    
    def _remove_users(self, users):
        """
        Remove system users
        
        Args:
            users: List of usernames
        """
        for username in users:
            try:
                self.logger.info(f"Removing user: {username}")
                
                # Check if user exists
                result = self._run_command(
                    ['id', username],
                    check=False,
                    capture_output=True
                )
                
                if result.returncode != 0:
                    self.logger.debug(f"User {username} does not exist (already removed?)")
                    continue
                
                # Remove user with home directory
                result = self._run_command(
                    ['userdel', '-r', username],
                    check=False,
                    capture_output=True
                )
                
                if result.returncode == 0:
                    self.logger.info(f"Removed user: {username}")
                else:
                    # Try without removing home directory
                    result = self._run_command(
                        ['userdel', username],
                        check=False,
                        capture_output=True
                    )
                    
                    if result.returncode == 0:
                        self.logger.info(f"Removed user {username} (home directory kept)")
                    else:
                        self.logger.warning(f"Failed to remove user {username}: {result.stderr}")
            
            except Exception as e:
                self.logger.warning(f"Error removing user {username}: {e}")
                # Don't fail uninstallation for user removal issues
    
    def _remove_packages(self, packages, check_dependencies=True):
        """
        Remove installed packages (NOT USED BY DEFAULT - too risky)
        
        Args:
            packages: List of package names
            check_dependencies: Check if packages are used by other modules
        """
        # This method is intentionally not called by default
        # Package removal can break other modules or system components
        
        if check_dependencies:
            # Load installed modules and check if any other module uses these packages
            # Implementation would require checking all installed modules
            self.logger.warning("Package removal with dependency check not implemented")
            return
        
        for package in packages:
            try:
                self.logger.info(f"Removing package: {package}")
                
                result = self._run_command(
                    ['apt-get', 'remove', '-y', package],
                    check=False,
                    capture_output=True
                )
                
                if result.returncode == 0:
                    self.logger.info(f"Removed package: {package}")
                else:
                    self.logger.warning(f"Failed to remove package {package}: {result.stderr}")
            
            except Exception as e:
                self.logger.warning(f"Error removing package {package}: {e}")
    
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
    
    def _create_uninstall_log(self, module_id):
        """Create uninstallation log file"""
        timestamp = datetime.now().strftime("%Y%m%d-%H%M%S")
        log_file = self.config.INSTALL_LOG_DIR / f"{module_id}-uninstall-{timestamp}.log"
        
        return log_file
    
    def _create_error_log(self, module_id, error_message):
        """Create error log file"""
        timestamp = datetime.now().strftime("%Y%m%d-%H%M%S")
        error_file = self.config.ERROR_LOG_DIR / f"{module_id}-uninstall-{timestamp}.error"
        
        try:
            with open(error_file, 'w') as f:
                f.write(f"Uninstallation error occurred at: {timestamp}\n")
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
