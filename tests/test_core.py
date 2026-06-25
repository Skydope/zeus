import os
import sys
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))
import json
import pytest
from core import load_config, save_config, AuthManager, write_activity_log

def test_load_save_config(tmp_path):
    config_file = tmp_path / "test_config.json"
    
    # Sobreescribimos la variable global CONFIG_FILE en core.py para la prueba
    import core
    original_config_file = core.CONFIG_FILE
    core.CONFIG_FILE = str(config_file)
    
    config = load_config()
    assert config["version"] == "5.0.2"
    
    config["version"] = "6.0"
    save_config(config)
    
    config2 = load_config()
    assert config2["version"] == "6.0"
    
    core.CONFIG_FILE = original_config_file

def test_auth_manager():
    config = {
        "security": {
            "max_login_attempts": 3,
            "lockout_duration_seconds": 10
        },
        "paths": {
            "log_file": "test_activity.log"
        }
    }
    
    auth = AuthManager(config)
    assert auth.attempts == 0
    
    # Fallos
    auth.register_attempt(False)
    assert auth.attempts == 1
    locked, delay = auth.check_lockout()
    assert locked == False
    
    auth.register_attempt(False)
    assert auth.attempts == 2
    locked, delay = auth.check_lockout()
    assert locked == True
    assert delay == 4  # 2^2
    
    auth.register_attempt(False)
    assert auth.attempts == 3
    locked, delay = auth.check_lockout()
    assert locked == True
    assert delay == 10  # Max lockout duration
    
    # Exito
    auth.register_attempt(True)
    assert auth.attempts == 0
    
    if os.path.exists("test_activity.log"):
        os.remove("test_activity.log")
