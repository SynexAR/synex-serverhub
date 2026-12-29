"""
Logging system for ServerHub
"""

import os
import logging
import sys
from datetime import datetime
from pathlib import Path
from .config import Config

class Logger:
    """Logging handler"""
    
    def __init__(self, module_name="serverhub"):
        """Initialize logger"""
        self.config = Config()
        self.module_name = module_name
        self.logger = self._setup_logger()
    
    def _setup_logger(self):
        """Setup logging configuration"""
        logger = logging.getLogger(self.module_name)
        
        # Set level
        level = self.config.get('log_level', 'info').upper()
        logger.setLevel(getattr(logging, level, logging.INFO))
        
        # Clear existing handlers
        logger.handlers = []
        
        # Console handler
        console_handler = logging.StreamHandler(sys.stdout)
        console_handler.setLevel(logging.INFO)
        console_format = logging.Formatter(
            '%(levelname)s: %(message)s'
        )
        console_handler.setFormatter(console_format)
        logger.addHandler(console_handler)
        
        # File handler
        try:
            file_handler = logging.FileHandler(self.config.MAIN_LOG)
            file_handler.setLevel(logging.DEBUG)
            file_format = logging.Formatter(
                '%(asctime)s - %(name)s - %(levelname)s - %(message)s'
            )
            file_handler.setFormatter(file_format)
            logger.addHandler(file_handler)

            # Restrict to root only (log may contain credentials
            # printed by module install scripts).
            try:
                os.chmod(self.config.MAIN_LOG, 0o600)
            except OSError:
                pass
        except Exception as e:
            print(f"Warning: Could not create log file: {e}")
        
        return logger
    
    def debug(self, message):
        """Log debug message"""
        self.logger.debug(message)
    
    def info(self, message):
        """Log info message"""
        self.logger.info(message)
    
    def warning(self, message):
        """Log warning message"""
        self.logger.warning(message)
    
    def error(self, message):
        """Log error message"""
        self.logger.error(message)
    
    def critical(self, message):
        """Log critical message"""
        self.logger.critical(message)
    
    def create_install_log(self, module_name):
        """Create installation-specific log file"""
        timestamp = datetime.now().strftime("%Y%m%d-%H%M%S")
        log_file = self.config.INSTALL_LOG_DIR / f"{module_name}-{timestamp}.log"
        
        try:
            handler = logging.FileHandler(log_file)
            handler.setLevel(logging.DEBUG)
            format = logging.Formatter(
                '%(asctime)s - %(levelname)s - %(message)s'
            )
            handler.setFormatter(format)
            self.logger.addHandler(handler)

            # Restrict to root only (may contain credentials).
            try:
                os.chmod(log_file, 0o600)
            except OSError:
                pass

            return log_file
        except Exception as e:
            self.error(f"Could not create installation log: {e}")
            return None
    
    def create_error_log(self, module_name, error_message):
        """Create error log file"""
        timestamp = datetime.now().strftime("%Y%m%d-%H%M%S")
        error_file = self.config.ERROR_LOG_DIR / f"{module_name}-{timestamp}.error"
        
        try:
            with open(error_file, 'w') as f:
                f.write(f"Error occurred at: {timestamp}\n")
                f.write(f"Module: {module_name}\n")
                f.write(f"\n{error_message}\n")

            # Restrict to root only (may contain sensitive info).
            try:
                os.chmod(error_file, 0o600)
            except OSError:
                pass

            return error_file
        except Exception as e:
            self.error(f"Could not create error log: {e}")
            return None
