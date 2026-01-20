#!/usr/bin/env python3
import cgi
import cgitb
import json
import subprocess
import sys
import os
import re

cgitb.enable()  # Do debugowania w przeglądarce

CONFIG_FILE = "/opt/router/config.inc"
APPLY_SCRIPT = "sudo /opt/router/scripts/apply_wifi.sh"

print("Content-Type: application/json\n")

def read_config():
    config = {}
    if os.path.exists(CONFIG_FILE):
        with open(CONFIG_FILE, 'r') as f:
            for line in f:
                if '=' in line and not line.startswith('#'):
                    key, value = line.strip().split('=', 1)
                    # Usuwamy cudzysłowy jeśli są
                    config[key] = value.replace('"', '')
    return config

def update_config(key, new_value):
    # Czytamy cały plik
    with open(CONFIG_FILE, 'r') as f:
        lines = f.readlines()
    
    new_lines = []
    key_found = False
    for line in lines:
        if line.startswith(f"{key}="):
            new_lines.append(f'{key}="{new_value}"\n')
            key_found = True
        else:
            new_lines.append(line)
    
    if not key_found:
        new_lines.append(f'{key}="{new_value}"\n')
        
    with open(CONFIG_FILE, 'w') as f:
        f.writelines(new_lines)

def get_system_ip():
    # Pobiera prawdziwe IP z interfejsu (np. wlan0 lub br0)
    try:
        # Zakładam, że br0 lub wlan0 to główny interfejs
        cmd = "hostname -I | awk '{print $1}'"
        ip = subprocess.check_output(cmd, shell=True).decode('utf-8').strip()
        return ip
    except:
        return "Unknown"

# --- Główna logika ---

method = os.environ.get('REQUEST_METHOD', 'GET')

if method == 'GET':
    cfg = read_config()
    response = {
        "ip_address": get_system_ip(),
        "ssid": cfg.get("AP_SSID", ""),
        "wifi_pass": cfg.get("AP_PASS", ""),
        "dhcp_start": cfg.get("DHCP_START", ""),
        "status": "online"
    }
    print(json.dumps(response))

elif method == 'POST':
    try:
        # Pobieranie danych JSON z żądania
        data_in = json.load(sys.stdin)
        
        action = data_in.get('action')
        
        if action == 'save_wifi':
            new_ssid = data_in.get('ssid')
            new_pass = data_in.get('password')
            
            # 1. Zapisz do pliku
            update_config("AP_SSID", new_ssid)
            update_config("AP_PASS", new_pass)
            
            # 2. Zaaplikuj zmiany (restart hostapd)
            # Używamy sudo, bo www-data nie ma praw do restartu usług
            subprocess.Popen(APPLY_SCRIPT.split(), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            
            print(json.dumps({"status": "success", "message": "WiFi updating..."}))
            
        else:
            print(json.dumps({"status": "error", "message": "Unknown action"}))
            
    except Exception as e:
        print(json.dumps({"status": "error", "message": str(e)}))