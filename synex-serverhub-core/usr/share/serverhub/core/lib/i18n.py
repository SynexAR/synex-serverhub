"""
Internationalization system for ServerHub
"""

import os
import locale
import yaml
from pathlib import Path
from .config import Config

class I18n:
    """Translation handler"""
    
    def __init__(self):
        """Initialize i18n system"""
        self.config = Config()
        self.current_lang = self._detect_language()
        self.translations = self._load_translations()
    
    def _detect_language(self):
        """Detect system language"""
        # Check config first
        config_lang = self.config.get('language', 'auto')
        
        if config_lang != 'auto':
            return config_lang
        
        # Auto-detect from system
        try:
            system_locale = locale.getdefaultlocale()[0]
            if system_locale and system_locale.startswith('es_'):
                return 'es'
        except Exception:
            pass
        
        # Check LANG environment variable
        lang_env = os.getenv('LANG', '')
        if lang_env.startswith('es_'):
            return 'es'
        
        # Default to English
        return 'en'
    
    def _load_translations(self):
        """Load translation files"""
        translations = {}
        
        for lang in ['en', 'es']:
            lang_file = self.config.I18N_PATH / f"{lang}.yaml"
            
            if lang_file.exists():
                try:
                    with open(lang_file, 'r', encoding='utf-8') as f:
                        translations[lang] = yaml.safe_load(f)
                except Exception as e:
                    print(f"Warning: Could not load {lang} translations: {e}")
                    translations[lang] = {}
            else:
                translations[lang] = {}
        
        return translations
    
    def get(self, key, **kwargs):
        """
        Get translated string
        
        Args:
            key: Translation key (e.g., 'main_menu.title')
            **kwargs: Format arguments for string interpolation
        
        Returns:
            Translated string
        """
        # Get translation for current language
        lang_data = self.translations.get(self.current_lang, {})
        
        # Navigate through nested keys
        keys = key.split('.')
        value = lang_data
        
        for k in keys:
            if isinstance(value, dict):
                value = value.get(k)
            else:
                break
        
        # Fallback to English if not found
        if value is None and self.current_lang != 'en':
            lang_data = self.translations.get('en', {})
            value = lang_data
            for k in keys:
                if isinstance(value, dict):
                    value = value.get(k)
                else:
                    break
        
        # Fallback to key if still not found
        if value is None:
            value = key
        
        # Format string with arguments
        if kwargs and isinstance(value, str):
            try:
                value = value.format(**kwargs)
            except (KeyError, ValueError):
                pass
        
        return value
    
    def set_language(self, lang):
        """Change current language"""
        if lang in self.translations:
            self.current_lang = lang
            self.config.set('language', lang)
            self.config.save()
            return True
        return False
    
    def get_available_languages(self):
        """Get list of available languages"""
        return list(self.translations.keys())
