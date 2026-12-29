"""
User Interface using Dialog for ServerHub
"""

import dialog
import os
import subprocess
from pathlib import Path
from .config import Config
from .i18n import I18n
from .logger import Logger

class UI:
    """Dialog-based user interface"""

    def __init__(self):
        """Initialize UI"""
        self.config = Config()
        self.i18n = I18n()
        self.logger = Logger("ui")

        # Initialize dialog
        self.d = dialog.Dialog(dialog="dialog")
        self.d.set_background_title(self.i18n.get('app_title'))

        # Screen size
        self.height = 20
        self.width = 70

    def show_error(self, message, title=None):
        """Show error message"""
        if title is None:
            title = self.i18n.get('errors.title')

        self.d.msgbox(message, height=10, width=60, title=title)
        self.logger.error(message)

    def show_info(self, message, title=None):
        """Show information message"""
        if title is None:
            title = self.i18n.get('common.ok')

        self.d.msgbox(message, height=10, width=60, title=title)

    def show_success(self, message, title=None):
        """Show success message"""
        if title is None:
            title = self.i18n.get('common.ok')

        self.d.msgbox(message, height=10, width=60, title=title)

    def confirm(self, message, title=None):
        """
        Show confirmation dialog

        Returns:
            True if user confirms, False otherwise
        """
        if title is None:
            title = self.i18n.get('common.confirm')

        code = self.d.yesno(
            message,
            height=10,
            width=60,
            title=title,
            yes_label=self.i18n.get('common.yes_btn'),
            no_label=self.i18n.get('common.no_btn')
        )

        return code == self.d.OK

    def main_menu(self):
        """
        Show main menu

        Returns:
            Selected option or None if exit
        """
        choices = [
            ("install", self.i18n.get('main_menu.install')),
            ("list", self.i18n.get('main_menu.list')),
            ("remove", self.i18n.get('main_menu.remove')),
            ("update", self.i18n.get('main_menu.update')),
            ("settings", self.i18n.get('main_menu.settings')),
            ("exit", self.i18n.get('main_menu.exit'))
        ]

        code, tag = self.d.menu(
            self.i18n.get('main_menu.title'),
            choices=choices,
            height=self.height,
            width=self.width,
            menu_height=6,
            cancel_label=self.i18n.get('main_menu.exit')
        )

        if code == self.d.OK:
            return tag

        return "exit"

    def select_category(self, categories):
        """
        Show category selection menu

        Args:
            categories: List of (id, name_lang, description_lang) tuples

        Returns:
            Selected category id or None
        """
        if not categories:
            self.show_error(self.i18n.get('categories.no_modules'))
            return None

        choices = [(cat[0], cat[1]) for cat in categories]

        code, tag = self.d.menu(
            self.i18n.get('categories.title'),
            choices=choices,
            height=self.height,
            width=self.width,
            menu_height=min(len(choices), 10),
            cancel_label=self.i18n.get('common.back')
        )

        if code == self.d.OK:
            return tag

        return None

    def select_module(self, modules, category_name):
        """
        Show module selection menu
    
        Args:
            modules: List of module dictionaries
            category_name: Category name for title
    
        Returns:
            Selected module dict, "__back__" to go back, or None if cancelled
        """
        if not modules:
            self.show_error(self.i18n.get('modules.no_modules'))
            return None
    
        # Get current language
        lang = self.i18n.current_lang
    
        choices = []
        for mod in modules:
            # Get translated description
            desc_key = f"description_{lang}"
            description = mod.get(desc_key, mod.get('description_en', ''))
    
            choices.append((
                mod['id'],
                f"{mod['name']} - {description}"
            ))
    
        code, tag = self.d.menu(
            f"{self.i18n.get('modules.title')} - {category_name}",
            choices=choices,
            height=self.height,
            width=self.width,
            menu_height=min(len(choices), 10),
            extra_button=True,
            extra_label=self.i18n.get('common.back'),
            cancel_label=self.i18n.get('common.main_menu')
        )
    
        if code == self.d.OK:
            # Find and return the selected module
            for mod in modules:
                if mod['id'] == tag:
                    return mod
        elif code == self.d.EXTRA:
            return "__back__"
    
        return None

    def show_module_info(self, module):
        """
        Show detailed module information before installation

        Args:
            module: Module dictionary

        Returns:
            True if user wants to proceed, False otherwise
        """
        lang = self.i18n.current_lang

        # Build info text
        info_lines = [
            f"Name: {module['name']}",
            f"Version: {module.get('version', 'N/A')}",
            f"Category: {module.get('category', {}).get(f'name_{lang}', 'N/A')}",
            "",
            f"Description:",
            module.get(f'description_{lang}', module.get('description_en', 'N/A')),
            "",
        ]

        # Requirements
        if 'requirements' in module:
            req = module['requirements']
            info_lines.append("Requirements:")

            if 'min_ram' in req:
                info_lines.append(f"  RAM: {req['min_ram']}")
            if 'min_disk' in req:
                info_lines.append(f"  Disk: {req['min_disk']}")

            info_lines.append("")

        # Dependencies
        if 'dependencies' in module and 'system' in module['dependencies']:
            deps = module['dependencies']['system']
            info_lines.append(f"System packages required: {len(deps)}")
            info_lines.append("")

        info_text = "\n".join(info_lines)

        code = self.d.yesno(
            info_text,
            height=20,
            width=70,
            title=self.i18n.get('install.confirm', module=module['name']),
            yes_label=self.i18n.get('install.title'),
            no_label=self.i18n.get('common.cancel')
        )

        return code == self.d.OK

    def show_validation_results(self, validation_result):
        """
        Show system validation results with CRITICAL/WARNING separation

        Args:
            validation_result: Dict from validator.validate_module() containing:
                - 'results': List of (check_name, level, passed, message) tuples
                - 'can_install': Boolean
                - 'has_warnings': Boolean

        Returns:
            True if user wants to proceed, False otherwise
        """
        results = validation_result['results']
        can_install = validation_result['can_install']
        has_warnings = validation_result['has_warnings']

        # Separate by level
        critical_passed = []
        critical_failed = []
        warning_passed = []
        warning_failed = []
        info_items = []

        for check_name, level, passed, message in results:
            if level == 'critical':
                if passed:
                    critical_passed.append((check_name, message))
                else:
                    critical_failed.append((check_name, message))
            elif level == 'warning':
                if passed:
                    warning_passed.append((check_name, message))
                else:
                    warning_failed.append((check_name, message))
            else:  # info
                info_items.append((check_name, message))

        lines = [self.i18n.get('validation.checking'), ""]

        # Show passed critical checks
        if critical_passed:
            for check_name, message in critical_passed:
                lines.append(f"✓ {check_name}: {message}")

        # Show passed warning checks
        if warning_passed:
            for check_name, message in warning_passed:
                lines.append(f"✓ {check_name}: {message}")

        # Show failed checks
        if critical_failed or warning_failed:
            lines.append("")

            # Critical failures
            if critical_failed:
                lines.append("━━━ CRITICAL ISSUES ━━━")
                lines.append("")
                for check_name, message in critical_failed:
                    lines.append(f"✗ {check_name}")
                    lines.append(f"  {message}")
                    lines.append("")

            # Warnings
            if warning_failed:
                lines.append("━━━ WARNINGS ━━━")
                lines.append("")
                for check_name, message in warning_failed:
                    lines.append(f"⚠ {check_name}")
                    lines.append(f"  {message}")
                    lines.append("")

        text = "\n".join(lines)

        # If CRITICAL failures, show error and block
        if not can_install:
            lines.append("━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
            lines.append("Installation CANNOT proceed.")
            lines.append("Fix critical issues above.")

            text = "\n".join(lines)

            self.d.msgbox(
                text,
                height=24,
                width=75,
                title=self.i18n.get('validation.failed')
            )
            return False

        # If only warnings, ask for confirmation
        if has_warnings:
            lines.append("━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
            lines.append("Installation CAN proceed but")
            lines.append("may fail or not work properly.")
            lines.append("")
            lines.append("Continue anyway?")

            text = "\n".join(lines)

            code = self.d.yesno(
                text,
                height=24,
                width=75,
                title="Validation Warnings",
                yes_label=self.i18n.get('common.yes_btn'),
                no_label=self.i18n.get('common.no_btn')
            )

            return code == self.d.OK

        # All passed
        self.d.msgbox(
            text,
            height=18,
            width=75,
            title=self.i18n.get('validation.passed')
        )
        return True

    def show_progress(self, title, text, percent):
        """
        Show progress gauge

        Args:
            title: Progress title
            text: Current step description
            percent: Progress percentage (0-100)
        """
        self.d.gauge_start(text, title=title, percent=percent)

    def update_progress(self, text, percent):
        """Update progress gauge"""
        self.d.gauge_update(percent, text, update_text=True)

    def stop_progress(self):
        """Stop progress gauge"""
        self.d.gauge_stop()

    def show_installation_result(self, success, module_name, message, log_file=None):
        """
        Show installation result

        Args:
            success: True if installation succeeded
            module_name: Module name
            message: Result message
            log_file: Path to log file (optional)
        """
        if success:
            title = self.i18n.get('install.success', module=module_name)
        else:
            title = self.i18n.get('install.failed')

        text = message

        if log_file:
            text += f"\n\n{self.i18n.get('install.view_log')}:\n{log_file}"

        self.d.msgbox(text, height=15, width=70, title=title)

    def list_installed_modules(self, modules):
        """
        Show list of installed modules

        Args:
            modules: List of installed module info dictionaries

        Returns:
            Selected module id or None
        """
        if not modules:
            self.show_info(self.i18n.get('list_installed.no_modules'))
            return None

        choices = []
        for mod in modules:
            info = self.i18n.get(
                'list_installed.module_info',
                name=mod['name'],
                version=mod.get('version', 'N/A'),
                date=mod.get('installed_at', 'N/A')[:10]
            )
            choices.append((mod['id'], info))

        code, tag = self.d.menu(
            self.i18n.get('list_installed.title'),
            choices=choices,
            height=self.height,
            width=self.width,
            menu_height=min(len(choices), 10),
            cancel_label=self.i18n.get('common.back')
        )

        if code == self.d.OK:
            return tag

        return None

    def confirm_uninstall(self, module_name):
        """
        Confirm module uninstallation

        Args:
            module_name: Module name

        Returns:
            (proceed, keep_data) tuple
        """
        # First confirmation
        proceed = self.confirm(
            self.i18n.get('uninstall.confirm_message', module=module_name),
            title=self.i18n.get('uninstall.confirm', module=module_name)
        )

        if not proceed:
            return (False, False)

        # Ask about keeping data
        keep_data = self.confirm(
            self.i18n.get('uninstall.keep_data'),
            title=self.i18n.get('uninstall.title')
        )

        return (True, keep_data)

    def show_settings_menu(self):
        """
        Show settings menu with submenu navigation
    
        Returns:
            Dictionary of settings or None if cancelled
        """
        # Get current settings
        current_lang = self.config.get('language', 'auto')
        current_log = self.config.get('log_level', 'info')
        
        # Track changes (start with current values)
        new_settings = {
            'language': current_lang,
            'log_level': current_log
        }
        
        while True:
            # Build settings menu showing current values
            choices = [
                ("language", f"{self.i18n.get('settings.language')}: {new_settings['language']}"),
                ("log_level", f"{self.i18n.get('settings.log_level')}: {new_settings['log_level']}"),
                ("", ""),  # Separator
                ("save", self.i18n.get('settings.save'))
            ]
            
            code, tag = self.d.menu(
                self.i18n.get('settings.title'),
                choices=choices,
                height=14,
                width=60,
                menu_height=4,
                cancel_label=self.i18n.get('common.back')
            )
            
            if code != self.d.OK:
                return None  # User cancelled - discard changes
            
            # Handle user selection
            if tag == "language":
                # Show language submenu
                lang_choices = [
                    ("auto", "Auto-detect"),
                    ("en", "English"),
                    ("es", "Español")
                ]
                
                code, lang = self.d.menu(
                    self.i18n.get('settings.language'),
                    choices=lang_choices,
                    height=12,
                    width=50,
                    menu_height=3,
                    title=self.i18n.get('settings.title'),
                    cancel_label=self.i18n.get('common.back')
                )
                
                if code == self.d.OK:
                    new_settings['language'] = lang
                # If cancelled, just return to settings menu (no change)
            
            elif tag == "log_level":
                # Show log level submenu
                log_choices = [
                    ("debug", "Debug"),
                    ("info", "Info"),
                    ("warning", "Warning"),
                    ("error", "Error")
                ]
                
                code, log_level = self.d.menu(
                    self.i18n.get('settings.log_level'),
                    choices=log_choices,
                    height=12,
                    width=50,
                    menu_height=4,
                    title=self.i18n.get('settings.title'),
                    cancel_label=self.i18n.get('common.back')
                )
                
                if code == self.d.OK:
                    new_settings['log_level'] = log_level
                # If cancelled, just return to settings menu (no change)
            
            elif tag == "save":
                # User wants to save - return the modified settings
                return new_settings
            
            # Loop continues - return to settings menu with updated values displayed

    def input_text(self, title, message, default=""):
        """
        Show text input dialog

        Args:
            title: Dialog title
            message: Input prompt
            default: Default value

        Returns:
            Input text or None if cancelled
        """
        code, text = self.d.inputbox(
            message,
            height=10,
            width=60,
            title=title,
            init=default
        )

        if code == self.d.OK:
            return text

        return None

    def show_text_file(self, filepath, title=None):
        """
        Show text file content in scrollable box

        Args:
            filepath: Path to text file
            title: Dialog title
        """
        if title is None:
            title = str(filepath)

        try:
            with open(filepath, 'r') as f:
                content = f.read()

            self.d.textbox(
                str(filepath),
                height=20,
                width=80,
                title=title
            )
        except Exception as e:
            self.show_error(f"Could not read file: {e}")

    def run_command_box(self, cmd, title, env=None, cwd=None):
        """
        Execute a command showing its output live inside a dialog box.

        The command's stdout and stderr are streamed into a dialog
        progressbox, which closes automatically when the command finishes.

        Args:
            cmd: Command as a list (e.g. ['apt-get', 'install', '-y', 'curl'])
                 or a string when shell=True style is needed via ['bash', '-c', '...']
            title: Title shown on the box
            env: Optional environment dict for the subprocess
            cwd: Optional working directory for the subprocess

        Returns:
            Process return code (int). 0 means success.
        """
        read_fd, write_fd = os.pipe()

        try:
            proc = subprocess.Popen(
                cmd,
                stdout=write_fd,
                stderr=subprocess.STDOUT,
                env=env,
                cwd=cwd,
                close_fds=True
            )

            # Close the write end in the parent so the box sees EOF
            # when the child process finishes.
            os.close(write_fd)
            write_fd = None

            # Stream the output into the gray box (auto-closes on EOF)
            self.d.progressbox(
                fd=read_fd,
                title=title,
                height=25,
                width=90
            )

            # Wait for the process to finish and get its exit code
            proc.wait()

            return proc.returncode

        finally:
            # Clean up file descriptors
            try:
                os.close(read_fd)
            except OSError:
                pass
            if write_fd is not None:
                try:
                    os.close(write_fd)
                except OSError:
                    pass
