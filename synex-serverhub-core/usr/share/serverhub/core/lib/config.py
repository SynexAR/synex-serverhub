"""
Configuration management for ServerHub
"""

import os
import json
from pathlib import Path

class Config:
    """Global configuration handler"""
    
    # Base paths
    BASE_PATH = Path("/usr/share/serverhub")
    CORE_PATH = BASE_PATH / "core"
    MODULES_PATH = BASE_PATH / "modules"
    I18N_PATH = BASE_PATH / "i18n"
    
    # System paths
    ETC_PATH = Path("/etc/serverhub")
    VAR_LIB_PATH = Path("/var/lib/serverhub")
    LOG_PATH = Path("/var/log/serverhub")
    
    # Configuration files
    CONFIG_FILE = ETC_PATH / "serverhub.conf"
    INSTALLED_FILE = VAR_LIB_PATH / "installed.json"
    
    # Log files
    MAIN_LOG = LOG_PATH / "serverhub.log"
    INSTALL_LOG_DIR = LOG_PATH / "installations"
    ERROR_LOG_DIR = LOG_PATH / "errors"
    
    def __init__(self):
        """Initialize configuration"""
        self.settings = self._load_config()
        self._ensure_directories()
    
    def _load_config(self):
        """Load configuration from file"""
        if not self.CONFIG_FILE.exists():
            return self._get_default_config()
        
        try:
            with open(self.CONFIG_FILE, 'r') as f:
                import yaml
                return yaml.safe_load(f) or self._get_default_config()
        except Exception:
            return self._get_default_config()
    
    def _get_default_config(self):
        """Get default configuration"""
        return {
            'language': 'auto',  # auto, en, es
            'log_level': 'info',
            'log_retention_days': 30,
            'auto_update_check': True
        }
    
    def _ensure_directories(self):
        """Ensure all required directories exist"""
        directories = [
            self.ETC_PATH,
            self.VAR_LIB_PATH,
            self.LOG_PATH,
            self.INSTALL_LOG_DIR,
            self.ERROR_LOG_DIR,
            self.MODULES_PATH
        ]
        
        for directory in directories:
            directory.mkdir(parents=True, exist_ok=True)
        
        # Restrict log directories to root only (they may contain
        # credentials printed by module install scripts).
        for log_dir in (self.LOG_PATH, self.INSTALL_LOG_DIR, self.ERROR_LOG_DIR):
            try:
                os.chmod(log_dir, 0o700)
            except OSError:
                pass
    
    def get(self, key, default=None):
        """Get configuration value"""
        return self.settings.get(key, default)
    
    def set(self, key, value):
        """Set configuration value"""
        self.settings[key] = value
    
    def save(self):
        """Save configuration to file"""
        try:
            import yaml
            with open(self.CONFIG_FILE, 'w') as f:
                yaml.dump(self.settings, f, default_flow_style=False)
            return True
        except Exception as e:
            print(f"Error saving configuration: {e}")
            return False
