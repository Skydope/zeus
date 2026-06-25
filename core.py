import os
import json
import time
import hashlib
from datetime import datetime

def expand_path(path_str: str) -> str:
    if not path_str:
        return path_str
    # Allow ~/ to expand to user home
    return os.path.expanduser(path_str)

CONFIG_FILE = expand_path("~/.zeus/zeus_config.json")
DEFAULT_CONFIG = {
    "version": "5.0.2",
    "security": {
        "max_login_attempts": 3,
        "lockout_duration_seconds": 60,
        "authorized_user": ""
    },
    "paths": {
        "hash_file": "~/.zeus/auth.hash",
        "log_file": "~/.zeus/activity.log",
        "recovery_key_file": "~/.zeus/recovery.key",
        "registry_file": "~/.zeus/folders_registry.json"
    }
}

def load_registry(config: dict) -> dict:
    reg_file = expand_path(config["paths"].get("registry_file", "~/.zeus/folders_registry.json"))
    if not os.path.exists(reg_file):
        return {"folders": []}
    try:
        with open(reg_file, 'r', encoding='utf-8') as f:
            return json.load(f)
    except Exception:
        return {"folders": []}

def save_registry(config: dict, registry: dict):
    reg_file = expand_path(config["paths"].get("registry_file", "~/.zeus/folders_registry.json"))
    with open(reg_file, 'w', encoding='utf-8') as f:
        json.dump(registry, f, indent=4)

def load_config() -> dict:
    if not os.path.exists(CONFIG_FILE):
        save_config(DEFAULT_CONFIG)
        return DEFAULT_CONFIG
        
    with open(CONFIG_FILE, 'r', encoding='utf-8') as f:
        return json.load(f)

def save_config(config: dict):
    with open(CONFIG_FILE, 'w', encoding='utf-8') as f:
        json.dump(config, f, indent=4)

def ensure_paths(config: dict):
    paths = config.get("paths", {})
    for k, p in paths.items():
        if p:
            dir_name = os.path.dirname(expand_path(p))
            if dir_name and not os.path.exists(dir_name):
                os.makedirs(dir_name)

def write_activity_log(message: str, log_file: str):
    """Escribe un log con una cadena de hash SHA-256 para prevenir manipulaciones."""
    log_file = expand_path(log_file)
    timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    entry = f"[{timestamp}] {message}"
    
    prev_hash = "GENESIS"
    if os.path.exists(log_file):
        try:
            with open(log_file, 'rb') as f:
                f.seek(0, 2)
                filesize = f.tell()
                # Read last 1024 bytes or whole file if smaller
                block_size = min(1024, filesize)
                if block_size > 0:
                    f.seek(-block_size, 2)
                    data = f.read().decode('utf-8', errors='ignore')
                    lines = [line for line in data.splitlines() if line.strip()]
                    if lines:
                        last_line = lines[-1]
                        if "CHAIN:" in last_line:
                            prev_hash = last_line.split("CHAIN:")[-1].strip()
        except Exception:
            pass
            
    combined = f"{prev_hash}|{entry}"
    chain_hash = hashlib.sha256(combined.encode('utf-8')).hexdigest()
    
    with open(log_file, 'a', encoding='utf-8') as f:
        f.write(f"{entry} | CHAIN:{chain_hash}\n")

class AuthManager:
    def __init__(self, config: dict):
        self.config = config
        self.attempts = 0
        self.max_attempts = config["security"].get("max_login_attempts", 3)
        self.lockout_duration = config["security"].get("lockout_duration_seconds", 60)
        self.log_file = expand_path(config["paths"].get("log_file", "~/.zeus/activity.log"))
        
    def check_lockout(self):
        if self.attempts >= self.max_attempts:
            write_activity_log("Cuenta bloqueada temporalmente", self.log_file)
            return True, self.lockout_duration
        if self.attempts > 1:
            return True, 2 ** self.attempts
        return False, 0
        
    def register_attempt(self, success: bool):
        if success:
            self.attempts = 0
            write_activity_log("Acceso autorizado", self.log_file)
        else:
            self.attempts += 1
            write_activity_log("Intento de acceso fallido", self.log_file)
