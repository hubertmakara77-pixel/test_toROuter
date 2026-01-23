#!/bin/bash

# --- 0. Sprawdzenie ROOTa ---
if [ ! "$UID" -eq 0 ]; then
    echo "URUCHOM JAKO ROOT: sudo bash install.sh"
    exit 1
fi

echo "--- START: Instalacja Routera (Wersja Poprawiona) ---"

# --- 1. Naprawa plików (Zastępuje brakujące dos2unix) ---
echo "[1/8] Naprawianie formatowania plików (CRLF -> LF)..."
# Używamy sed, bo jest w każdym systemie, a dos2unix trzeba instalować
sed -i 's/\r$//' scripts/*.sh 2>/dev/null
sed -i 's/\r$//' cgi-bin/router_api.py 2>/dev/null
sed -i 's/\r$//' *.py 2>/dev/null
chmod +x scripts/*.sh

# --- 2. Instalacja Pakietów ---
echo "[2/8] Aktualizacja i instalacja pakietów..."
apt-get update
# Dodajemy net-tools dla komendy 'ifconfig' i 'netstat'
apt-get install -y lighttpd python3 hostapd dnsmasq iptables netfilter-persistent lighttpd-mod-openssl net-tools

# --- 3. Konfiguracja Serwera WWW (Lighttpd) ---
echo "[3/8] Konfiguracja Lighttpd..."
systemctl stop lighttpd

# Tworzymy config, który pozwala na CGI wewnątrz folderu html
cat > /etc/lighttpd/lighttpd.conf <<EOF
server.modules = (
    "mod_indexfile",
    "mod_access",
    "mod_alias",
    "mod_redirect",
    "mod_cgi",
    "mod_openssl"
)

server.document-root    = "/var/www/html"
server.upload-dirs      = ( "/var/cache/lighttpd/uploads" )
server.errorlog         = "/var/log/lighttpd/error.log"
server.pid-file         = "/run/lighttpd.pid"
server.username         = "www-data"
server.groupname        = "www-data"
server.port             = 80

# Obsługa plików index
index-file.names        = ( "index.html", "index.lighttpd.html" )

# Obsługa Pythona
cgi.assign              = ( ".py" => "/usr/bin/python3" )

# Włączenie SSL (opcjonalne, odkomentuj jeśli masz certyfikaty)
# \$SERVER["socket"] == ":443" {
#     ssl.engine = "enable"
#     ssl.pemfile = "/etc/lighttpd/lighttpd.pem"
# }

include_shell "/usr/share/lighttpd/create-mime.conf.pl"
include "/etc/lighttpd/conf-enabled/*.conf"
EOF

# Włączamy moduł CGI
lighty-enable-mod cgi 2>/dev/null

# --- 4. Instalacja Strony WWW ---
echo "[4/8] Kopiowanie plików strony..."
rm -rf /var/www/html/*
mkdir -p /var/www/html/cgi-bin

# Kopiowanie (obsługa różnych struktur folderów)
if [ -d "www/html" ]; then 
    cp -r www/html/* /var/www/html/
elif [ -d "www" ]; then 
    cp -r www/* /var/www/html/
else 
    cp index.html /var/www/html/ 2>/dev/null
fi

# Upewniamy się, że index jest na miejscu
if [ -f "index.html" ]; then
    cp index.html /var/www/html/index.html
fi

# --- 5. Instalacja Backend (Python) ---
echo "[5/8] Instalacja Backend API..."
# Kopiujemy do /var/www/html/cgi-bin/ bo tam szuka go Twój HTML
if [ -f "cgi-bin/router_api.py" ]; then
    cp cgi-bin/router_api.py /var/www/html/cgi-bin/router_api.py
elif [ -f "router_api.py" ]; then
    cp router_api.py /var/www/html/cgi-bin/router_api.py
fi

# Naprawa skryptu Pythona w miejscu docelowym
sed -i 's/\r$//' /var/www/html/cgi-bin/router_api.py
sed -i 's/DEV_MODE = True/DEV_MODE = False/g' /var/www/html/cgi-bin/router_api.py
chmod +x /var/www/html/cgi-bin/router_api.py

# --- 6. Uprawnienia (SUDO dla www-data) ---
echo "[6/8] Nadawanie uprawnień specjalnych..."
cat > /etc/sudoers.d/router-web-ui << EOF
www-data ALL=(ALL) NOPASSWD: /usr/bin/systemctl restart hostapd
www-data ALL=(ALL) NOPASSWD: /usr/bin/systemctl restart dnsmasq
www-data ALL=(ALL) NOPASSWD: /usr/bin/ip
www-data ALL=(ALL) NOPASSWD: /usr/bin/tee
www-data ALL=(ALL) NOPASSWD: /usr/bin/cp
www-data ALL=(ALL) NOPASSWD: /usr/bin/chmod
EOF
chmod 0440 /etc/sudoers.d/router-web-ui

# Uprawnienia do plików www
chown -R www-data:www-data /var/www/html
chmod -R 755 /var/www/html
# Uprawnienia do configu hostapd (żeby python mógł czytać)
chmod 644 /etc/hostapd/hostapd.conf 2>/dev/null

# --- 7. Uruchamianie Systemu ---
echo "[7/8] Uruchamianie usług sieciowych..."

# Uruchamiamy Twoje skrypty
if [ -d "scripts" ]; then
    bash scripts/interfaces_setup.sh 2>/dev/null
    bash scripts/dnsmasq.sh 2>/dev/null
    # Ważne: ap_setup.sh jest lepszy niż hostapd.sh bo ma fix dla Unisoc
    if [ -f "scripts/ap_setup.sh" ]; then
        bash scripts/ap_setup.sh 2>/dev/null
    else
        bash scripts/hostapd.sh 2>/dev/null
    fi
    bash scripts/iptables.sh 2>/dev/null
fi

# --- 8. FIX INTERNETU (NAT) ---
echo "[8/8] Włączanie Internetu..."
# Wymuszamy przekazywanie pakietów
echo "net.ipv4.ip_forward=1" > /etc/sysctl.d/99-ip-forward.conf
sysctl -p /etc/sysctl.d/99-ip-forward.conf

# Wymuszamy maskaradę na interfejsie kablowym (wykrywanie eth0 lub end0)
WAN_IFACE=$(ip -o link show | awk -F': ' '{print $2}' | grep -v "lo\|wlan\|tun" | head -n1)
if [ -z "$WAN_IFACE" ]; then WAN_IFACE="end0"; fi

echo "Wykryto interfejs WAN: $WAN_IFACE"
iptables -t nat -A POSTROUTING -o $WAN_IFACE -j MASQUERADE
netfilter-persistent save 2>/dev/null

# Restart wszystkiego
systemctl restart systemd-networkd
systemctl restart hostapd
systemctl restart dnsmasq
systemctl restart lighttpd

echo "=========================================="
echo " GOTOWE! Adres panelu: http://192.168.0.1"
echo "=========================================="
