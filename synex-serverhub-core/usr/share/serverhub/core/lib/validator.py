"""
System validation for ServerHub
"""

import os
import subprocess
import shutil
import socket
from pathlib import Path
from .config import Config
from .i18n import I18n
from .logger import Logger

class ValidationLevel:
    """Validation severity levels"""
    CRITICAL = "critical"  # Blocks installation
    WARNING = "warning"    # Shows warning but allows continuation
    INFO = "info"         # Informational only

class Validator:
    """System requirements validator"""
    
    def __init__(self):
        """Initialize validator"""
        self.config = Config()
        self.i18n = I18n()
        self.logger = Logger("validator")
    
    def check_root(self):
        """
        Check if running as root
        
        Returns:
            True if running as root, False otherwise
        """
        is_root = os.geteuid() == 0
        
        if not is_root:
            self.logger.error("Not running as root")
        
        return is_root
    
    def validate_module(self, module):
        """
        Validate all requirements for a module
        
        Args:
            module: Module dictionary with requirements
        
        Returns:
            Dict with:
                - 'results': List of (check_name, level, passed, message) tuples
                - 'can_install': Boolean - True if no CRITICAL failures
                - 'has_warnings': Boolean - True if has WARNING failures
        """
        results = []
        
        if 'requirements' not in module:
            return {
                'results': [(
                    "No requirements",
                    ValidationLevel.INFO,
                    True,
                    "No specific requirements defined"
                )],
                'can_install': True,
                'has_warnings': False
            }
        
        requirements = module['requirements']
        
        # CRITICAL: Check required commands
        if 'required_commands' in requirements:
            for command in requirements['required_commands']:
                passed, message = self._check_command(command)
                results.append((
                    f"Command '{command}'",
                    ValidationLevel.CRITICAL,
                    passed,
                    message
                ))
        
        # CRITICAL: Check conflicting packages
        if 'conflicting_packages' in requirements:
            for package in requirements['conflicting_packages']:
                passed, message = self._check_package_conflict(package)
                results.append((
                    f"Conflict: {package}",
                    ValidationLevel.CRITICAL,
                    passed,
                    message
                ))
        
        # WARNING: Check RAM
        if 'min_ram' in requirements:
            passed, message = self._check_ram(requirements['min_ram'])
            results.append((
                "RAM",
                ValidationLevel.WARNING,
                passed,
                message
            ))
        
        # WARNING: Check disk space
        if 'min_disk' in requirements:
            disk_path = requirements.get('min_disk_path', '/')
            passed, message = self._check_disk(
                requirements['min_disk'],
                disk_path
            )
            results.append((
                "Disk Space",
                ValidationLevel.WARNING,
                passed,
                message
            ))
        
        # WARNING: Check required ports
        if 'required_ports' in requirements:
            for port in requirements['required_ports']:
                passed, message = self._check_port(port)
                results.append((
                    f"Port {port}",
                    ValidationLevel.WARNING,
                    passed,
                    message
                ))
        
        # Analyze results
        critical_failures = [
            r for r in results 
            if r[1] == ValidationLevel.CRITICAL and not r[2]
        ]
        
        warning_failures = [
            r for r in results 
            if r[1] == ValidationLevel.WARNING and not r[2]
        ]
        
        return {
            'results': results,
            'can_install': len(critical_failures) == 0,
            'has_warnings': len(warning_failures) > 0
        }
    
    def _check_ram(self, required_ram):
        """
        Check available RAM
        
        Args:
            required_ram: Required RAM (e.g., "4GB", "2048MB")
        
        Returns:
            (passed, message) tuple
        """
        try:
            # Parse required RAM
            required_mb = self._parse_size_to_mb(required_ram)
            
            # Get available RAM from /proc/meminfo
            with open('/proc/meminfo', 'r') as f:
                meminfo = f.read()
            
            # Extract MemTotal
            for line in meminfo.split('\n'):
                if line.startswith('MemTotal:'):
                    # Value is in KB
                    total_kb = int(line.split()[1])
                    available_mb = total_kb // 1024
                    
                    if available_mb >= required_mb:
                        return (
                            True,
                            f"Available: {self._format_mb(available_mb)}, Required: {required_ram}"
                        )
                    else:
                        return (
                            False,
                            f"Insufficient RAM. Required: {required_ram}, Available: {self._format_mb(available_mb)}. Installation may fail or system may be slow."
                        )
            
            return (False, "Could not read memory information")
            
        except Exception as e:
            self.logger.error(f"RAM check failed: {e}")
            return (False, f"Error checking RAM: {e}")
    
    def _check_disk(self, required_disk, path='/'):
        """
        Check available disk space
        
        Args:
            required_disk: Required disk space (e.g., "20GB")
            path: Path to check disk space
        
        Returns:
            (passed, message) tuple
        """
        try:
            # Parse required disk
            required_mb = self._parse_size_to_mb(required_disk)
            
            # Get disk stats
            stat = os.statvfs(path)
            
            # Available space in bytes
            available_bytes = stat.f_bavail * stat.f_frsize
            available_mb = available_bytes // (1024 * 1024)
            
            if available_mb >= required_mb:
                return (
                    True,
                    f"Available: {self._format_mb(available_mb)} at {path}, Required: {required_disk}"
                )
            else:
                return (
                    False,
                    f"Insufficient disk space. Required: {required_disk}, Available: {self._format_mb(available_mb)} at {path}. Installation may fail or run out of space."
                )
        
        except Exception as e:
            self.logger.error(f"Disk check failed: {e}")
            return (False, f"Error checking disk space: {e}")
    
    def _check_port(self, port):
        """
        Check if a port is available
        
        Args:
            port: Port number or "port/protocol" (e.g., "8069" or "8069/tcp")
        
        Returns:
            (passed, message) tuple
        """
        try:
            # Parse port
            if '/' in str(port):
                port_num = int(port.split('/')[0])
            else:
                port_num = int(port)
            
            # Try to bind to the port
            sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            sock.settimeout(1)
            
            result = sock.connect_ex(('localhost', port_num))
            sock.close()
            
            if result != 0:
                # Port is available (connection refused)
                return (True, f"Port {port} is available")
            else:
                # Port is in use
                return (
                    False,
                    f"Port {port} is already in use. Service may fail to start. Check with: netstat -tulpn | grep {port_num}"
                )
        
        except Exception as e:
            self.logger.error(f"Port check failed: {e}")
            return (False, f"Error checking port: {e}")
    
    def _check_command(self, command):
        """
        Check if a command is available in PATH
        
        Args:
            command: Command name
        
        Returns:
            (passed, message) tuple
        """
        try:
            path = shutil.which(command)
            
            if path:
                return (True, f"Command '{command}' found at {path}")
            else:
                return (
                    False,
                    f"Required command '{command}' not found. Install it first: apt install {command}"
                )
        
        except Exception as e:
            self.logger.error(f"Command check failed: {e}")
            return (False, f"Error checking command: {e}")
    
    def _check_package_conflict(self, package):
        """
        Check if a conflicting package is installed
        
        Args:
            package: Package name
        
        Returns:
            (passed, message) tuple
        """
        try:
            # Check if package is installed using dpkg
            result = subprocess.run(
                ['dpkg', '-l', package],
                capture_output=True,
                text=True,
                timeout=5
            )
            
            # If dpkg finds the package and it's installed
            if result.returncode == 0 and 'ii' in result.stdout:
                return (
                    False,
                    f"Conflicting package '{package}' is installed. Remove it first: apt remove {package}"
                )
            else:
                return (True, f"No conflict with package '{package}'")
        
        except subprocess.TimeoutExpired:
            return (False, f"Timeout checking package {package}")
        except Exception as e:
            self.logger.error(f"Package conflict check failed: {e}")
            # If we can't check, assume no conflict
            return (True, f"Could not verify package {package}")
    
    def check_package_installed(self, package):
        """
        Check if a package is installed
        
        Args:
            package: Package name
        
        Returns:
            True if installed, False otherwise
        """
        try:
            result = subprocess.run(
                ['dpkg', '-l', package],
                capture_output=True,
                text=True,
                timeout=5
            )
            
            return result.returncode == 0 and 'ii' in result.stdout
        
        except Exception as e:
            self.logger.error(f"Package check failed: {e}")
            return False
    
    def _parse_size_to_mb(self, size_str):
        """
        Parse size string to MB
        
        Args:
            size_str: Size string (e.g., "4GB", "2048MB", "1TB")
        
        Returns:
            Size in MB
        """
        size_str = size_str.upper().strip()
        
        # Extract number and unit
        number = ''
        unit = ''
        
        for char in size_str:
            if char.isdigit() or char == '.':
                number += char
            else:
                unit += char
        
        try:
            value = float(number)
        except ValueError:
            raise ValueError(f"Invalid size format: {size_str}")
        
        unit = unit.strip()
        
        # Convert to MB
        if unit == 'KB':
            return int(value / 1024)
        elif unit == 'MB':
            return int(value)
        elif unit == 'GB':
            return int(value * 1024)
        elif unit == 'TB':
            return int(value * 1024 * 1024)
        else:
            raise ValueError(f"Unknown unit: {unit}")
    
    def _format_mb(self, mb):
        """
        Format MB to human-readable size
        
        Args:
            mb: Size in MB
        
        Returns:
            Formatted string (e.g., "4.5GB")
        """
        if mb < 1024:
            return f"{mb}MB"
        elif mb < 1024 * 1024:
            gb = mb / 1024
            return f"{gb:.1f}GB"
        else:
            tb = mb / (1024 * 1024)
            return f"{tb:.2f}TB"
    
    def check_system_architecture(self):
        """
        Get system architecture (INFO level - for logging only)
        
        Returns:
            Architecture string (e.g., "amd64", "arm64")
        """
        try:
            result = subprocess.run(
                ['dpkg', '--print-architecture'],
                capture_output=True,
                text=True,
                timeout=5
            )
            
            if result.returncode == 0:
                arch = result.stdout.strip()
                self.logger.info(f"System architecture: {arch}")
                return arch
            
            return "unknown"
        
        except Exception as e:
            self.logger.error(f"Architecture check failed: {e}")
            return "unknown"
    
    def check_internet_connection(self):
        """
        Check if internet connection is available (WARNING level)
        
        Returns:
            (connected, message) tuple
        """
        try:
            # Try to connect to common DNS servers
            sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            sock.settimeout(3)
            
            # Try Google DNS
            result = sock.connect_ex(('8.8.8.8', 53))
            sock.close()
            
            if result == 0:
                return (True, "Internet connection available")
            else:
                return (
                    False,
                    "No internet connection detected. Package downloads may fail."
                )
        
        except Exception as e:
            self.logger.error(f"Internet check failed: {e}")
            return (
                False,
                f"Could not verify internet connection. Package downloads may fail."
            )
