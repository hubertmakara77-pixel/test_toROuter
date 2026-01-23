#!/usr/bin/env python3
import json
import subprocess
import os
import sys
import re
import traceback

# --- KONFIGURACJA ---
# Na Orange Pi ustaw False!
DEV_MODE = False 

if DEV_MODE:
    HOSTAPD_CONF = "mock_hostapd.conf"
    # W trybie DEV plik jest obok skryptu lub wyżej
    HOSTAPD_PATH = os.path.abspath(HOSTAPD_CONF)
else:
    # Na Linuxie to są ścieżki absolutne
    HOSTAPD_CONF = "/etc/hostapd/hostapd.conf"
    HOSTAPD_PATH = "/etc/hostapd/hostapd.conf"

def run_command(command):
    """Wykonywanie komend z obsługą trybu testowego"""
    if DEV_MODE:
        if "ip -4" in command:
            return "192.168.100.1"
        print(f"DEBUG COMMAND: {command}", file=sys.stderr)
        return ""
    
    try:
        # shell=True jest wymagane dla potoków i sudo
        result = subprocess.check_output(command, shell=True, text=True)
        return result.strip()
    except subprocess.CalledProcessError:
        return ""

def get_current_config():
    data = {}
    
    # 1. IP
    data['ip_address'] = run_command("ip -4 addr show wlan0 | grep -oP '(?<=inet\s)\d+(\.\d+){3}' | head -n 1") or "---"
    
    # 2. WiFi Config
    data['ssid'] = ""
    data['wifi_pass'] = ""
    
    try:
        if os.path.exists(HOSTAPD_PATH):
            with open(HOSTAPD_PATH, 'r') as f:
                content = f.read()
                # Szukamy wartości w pliku
                ssid_match = re.search(r'^ssid=(.*)', content, re.MULTILINE)
                pass_match = re.search(r'^wpa_passphrase=(.*)', content, re.MULTILINE)
                
                if ssid_match: data['ssid'] = ssid_match.group(1).strip().strip('"')
                if pass_match: data['wifi_pass'] = pass_match.group(1).strip().strip('"')
        else:
            data['ssid'] = "Brak pliku config"
            
    except Exception as e:
        data['ssid'] = f"Error read: {str(e)}"

    # 3. DHCP (Hardcoded na razie, to jest OK)
    data['dhcp_start'] = "192.168.0.10"
    data['dhcp_stop'] = "192.168.0.254"
    data['dns_1'] = "1.1.1.1"
    data['dns_2'] = "8.8.8.8"
    
    return data

def save_wifi_config(ssid, password):
    # Weryfikacja danych
    if not ssid or len(password) < 8:
        return {"status": "error", "message": "Hasło za krótkie (min 8 znaków) lub brak SSID"}

    try:
        # 1. Wczytaj obecny plik (jeśli istnieje)
        lines = []
        if os.path.exists(HOSTAPD_PATH):
            with open(HOSTAPD_PATH, 'r') as f:
                lines = f.readlines()
        else:
            # Domyślny szablon jeśli pliku brak
            lines = [
                "interface=wlan0\n",
                "driver=nl80211\n",
                "hw_mode=g\n",
                "channel=7\n",
                "wmm_enabled=0\n",
                "macaddr_acl=0\n",
                "auth_algs=1\n",
                "ignore_broadcast_ssid=0\n",
                "wpa=2\n",
                "wpa_key_mgmt=WPA-PSK\n",
                "wpa_pairwise=TKIP\n",
                "rsn_pairwise=CCMP\n",
                "ssid=Changeme\n",
                "wpa_passphrase=Changeme\n"
            ]

        # 2. Zapisz nowy content do pliku tymczasowego w /tmp (żeby uniknąć problemów z uprawnieniami w Pythonie)
        # Python jako www-data może pisać do /tmp
        temp_file = "/tmp/hostapd.conf.temp"
        
        with open(temp_file, 'w') as f:
            found_ssid = False
            found_pass = False
            
            for line in lines:
                if line.strip().startswith('ssid='):
                    f.write(f'ssid={ssid}\n')
                    found_ssid = True
                elif line.strip().startswith('wpa_passphrase='):
                    f.write(f'wpa_passphrase={password}\n')
                    found_pass = True
                else:
                    f.write(line)
            
            # Jeśli plik był pusty/nie miał tych linii, dodaj je
            if not found_ssid: f.write(f'ssid={ssid}\n')
            if not found_pass: f.write(f'wpa_passphrase={password}\n')

        # 3. Nadpisz plik docelowy używając SUDO
        if DEV_MODE:
            import shutil
            shutil.move(temp_file, HOSTAPD_PATH)
        else:
            # Kopiujemy z tmp do etc jako root
            run_command(f"sudo cp {temp_file} {HOSTAPD_PATH}")
            # Nadajemy uprawnienia (opcjonalne, ale dobre)
            run_command(f"sudo chmod 644 {HOSTAPD_PATH}")
            # Restart usługi
            run_command("sudo systemctl restart hostapd")
            
        return {"status": "success", "message": "Zapisano i zrestartowano WiFi"}

    except Exception as e:
        return {"status": "error", "message": str(e)}

# --- GŁÓWNA PĘTLA OBSŁUGI ZĄDAŃ ---
print("Content-Type: application/json\n")

try:
    method = os.environ.get("REQUEST_METHOD", "GET")
    
    if method == "GET":
        print(json.dumps(get_current_config()))
        
    elif method == "POST":
        try:
            length = int(os.environ.get('CONTENT_LENGTH', 0))
        except (ValueError, TypeError):
            length = 0
            
        if length > 0:
            body = sys.stdin.read(length)
            try:
                request = json.loads(body)
                action = request.get('action')
                
                if action == 'save_wifi':
                    result = save_wifi_config(request.get('ssid'), request.get('password'))
                    print(json.dumps(result))
                else:
                    print(json.dumps({"status": "error", "message": "Nieznana akcja"}))
            except json.JSONDecodeError:
                print(json.dumps({"status": "error", "message": "Błędny format JSON"}))
        else:
            print(json.dumps({"status": "error", "message": "Puste żądanie"}))

except Exception as e:
    # W razie krytycznego błędu (np. literówka w kodzie)
    print(json.dumps({"status": "critical_error", "message": traceback.format_exc()}))
