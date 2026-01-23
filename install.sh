#!/bin/bash

# Sprawdzamy czy jesteś rootem
if [ "$EUID" -ne 0 ]; then
  echo "❌ URUCHOM JAKO ROOT: sudo ./setup_router_final.sh"
  exit 1
fi

echo "🔧 === START NAPRAWY ROUTERA ==="

# 1. Włączanie przekazywania IP (Internet)
echo "🌐 [1/6] Konfiguracja IP Forwarding..."
echo "net.ipv4.ip_forward=1" > /etc/sysctl.d/ip_forward.conf
sysctl -p /etc/sysctl.d/ip_forward.conf > /dev/null
# Włącz NAT w iptables (na wszelki wypadek)
iptables -t nat -A POSTROUTING -o end0 -j MASQUERADE 2>/dev/null

# 2. Instalacja pakietów (jeśli czegoś brakuje)
echo "📦 [2/6] Instalacja pakietów..."
apt-get update -qq
apt-get install -y lighttpd python3 hostapd dnsmasq iptables iptables-persistent > /dev/null

# 3. Czyszczenie starych śmieci i tworzenie folderów
echo "🧹 [3/6] Czyszczenie i tworzenie folderów WWW..."
rm -rf /var/www/cgi-bin
mkdir -p /var/www/html
mkdir -p /var/www/cgi-bin
mkdir -p /var/www/scripts

# 4. Generowanie pliku router_api.py (Wersja bez błędu CGI)
echo "🐍 [4/6] Tworzenie skryptu Python API..."
cat << 'EOF' > /var/www/cgi-bin/router_api.py
#!/usr/bin/env python3
import json
import os
import subprocess
import re
import sys
import traceback

def get_real_ip(interface="wlan0"):
    try:
        result = subprocess.check_output(["ip", "-4", "addr", "show", interface], text=True)
        match = re.search(r"inet ([\d\.]+)", result)
        if match:
            return match.group(1)
    except Exception:
        pass
    return "---"

def read_config(config_file):
    data = {"ssid": "", "wifi_pass": "", "ip_address": "---", "dhcp_start": "", "dhcp_stop": "", "dns_1": "", "dns_2": ""}
    if os.path.exists(config_file):
        with open(config_file, 'r') as f:
            for line in f:
                if "=" in line and not line.strip().startswith("#"):
                    key, value = line.strip().split("=", 1)
                    value = value.strip('"').strip("'")
                    if key == "AP_SSID": data["ssid"] = value
                    elif key == "AP_PASS": data["wifi_pass"] = value
                    elif key == "IN_INT_IP": data["ip_address"] = value
                    elif key == "DHCP_RANGE_START": data["dhcp_start"] = value
                    elif key == "DHCP_RANGE_STOP": data["dhcp_stop"] = value
                    elif key == "DHCP_DNS_1": data["dns_1"] = value
                    elif key == "DHCP_DNS_2": data["dns_2"] = value
    
    if data["ip_address"] == "---": data["ip_address"] = get_real_ip("wlan0")
    return data

def update_config(config_file, reload_script, ssid, password):
    if not os.path.exists(config_file): return False, "Brak pliku config.inc"
    try:
        with open(config_file, 'r') as f: lines = f.readlines()
        new_lines = []
        found = {"AP_SSID": False, "AP_PASS": False}
        for line in lines:
            if line.startswith("AP_SSID="): 
                new_lines.append(f'AP_SSID="{ssid}"\n'); found["AP_SSID"] = True
            elif line.startswith("AP_PASS="): 
                new_lines.append(f'AP_PASS="{password}"\n'); found["AP_PASS"] = True
            else: new_lines.append(line)
        if not found["AP_SSID"]: new_lines.append(f'AP_SSID="{ssid}"\n')
        if not found["AP_PASS"]: new_lines.append(f'AP_PASS="{password}"\n')
        
        with open(config_file, 'w') as f: f.writelines(new_lines)
        subprocess.run(["sudo", reload_script], check=True)
        return True, "Zapisano"
    except Exception as e: return False, str(e)

print("Content-Type: application/json\n")
try:
    BASE = os.path.dirname(os.path.abspath(__file__))
    CONF = os.path.join(BASE, "..", "config.inc")
    SCR = os.path.join(BASE, "..", "scripts", "hostapd.sh")
    
    if os.environ.get('REQUEST_METHOD') == 'POST':
        try: sz = int(os.environ.get('CONTENT_LENGTH', 0))
        except: sz = 0
        body = sys.stdin.read(sz) if sz > 0 else sys.stdin.read()
        pl = json.loads(body) if body else {}
        if pl.get('action') == 'save_wifi':
            ok, msg = update_config(CONF, SCR, pl.get('ssid'), pl.get('password'))
            print(json.dumps({"status": "success" if ok else "error", "message": msg}))
        else: print(json.dumps({"status": "error", "message": "Nieznana akcja"}))
    else:
        print(json.dumps(read_config(CONF)))
except Exception as e:
    print(json.dumps({"status": "error", "message": str(e)}))
EOF

# 5. Konfiguracja serwera Lighttpd (musi być poprawna)
echo "⚙️ [5/6] Konfiguracja Lighttpd..."
cat << EOF > /etc/lighttpd/lighttpd.conf
server.modules = ("mod_access", "mod_alias", "mod_compress", "mod_redirect", "mod_cgi")
server.document-root = "/var/www/html"
server.errorlog = "/var/log/lighttpd/error.log"
server.pid-file = "/run/lighttpd.pid"
server.username = "www-data"
server.groupname = "www-data"
server.port = 80
index-file.names = ("index.html")

alias.url += ("/cgi-bin/" => "/var/www/cgi-bin/")
\$HTTP["url"] =~ "^/cgi-bin/" {
    cgi.assign = (".py" => "/usr/bin/python3")
}
EOF

# 6. Naprawa uprawnień i config.inc
echo "🔒 [6/6] Finalizowanie uprawnień..."
if [ ! -f /var/www/config.inc ]; then
    echo 'IN_INTERFACE="wlan0"' > /var/www/config.inc
    echo 'AP_SSID="OrangePi_Start"' >> /var/www/config.inc
    echo 'AP_PASS="orange1234"' >> /var/www/config.inc
    echo 'IN_INT_IP="192.168.0.1"' >> /var/www/config.inc
fi

# Pozwól www-data restartować WiFi bez hasła
if ! grep -q "www-data ALL=(ALL) NOPASSWD" /etc/sudoers; then
    echo "www-data ALL=(ALL) NOPASSWD: /var/www/scripts/hostapd.sh" >> /etc/sudoers
fi

# Kopiowanie index.html jeśli istnieje w folderze obok
if [ -f "index.html" ]; then
    cp index.html /var/www/html/index.html
    echo "✅ Skopiowano Twój plik index.html"
else
    if [ ! -f "/var/www/html/index.html" ]; then
        echo "<h1>Dziala! Wgraj swoj index.html</h1>" > /var/www/html/index.html
        echo "⚠️ Nie znaleziono index.html - utworzono tymczasowy."
    fi
fi

# Uprawnienia absolutne - to naprawia błędy 403
chown -R www-data:www-data /var/www
chmod +x /var/www/cgi-bin/router_api.py
chmod 664 /var/www/config.inc

systemctl restart lighttpd

echo "✅ === GOTOWE! ==="
echo "Wejdź na: http://192.168.0.1 (lub sprawdź IP: hostname -I)"
