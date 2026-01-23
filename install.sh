#!/bin/bash

# Sprawdzenie roota
if [ "$EUID" -ne 0 ]; then
  echo "❌ Uruchom jako root (sudo ./install.sh)"
  exit 1
fi

echo "🔧 === INSTALACJA I KONFIGURACJA ==="

# 1. Wstępna instalacja pakietów
echo "📦 Instalacja pakietów bazowych..."
apt-get update -qq
apt-get install -y lighttpd python3 hostapd dnsmasq iptables iptables-persistent > /dev/null

# 2. Czyszczenie i kopiowanie
echo "📂 Kopiowanie plików..."
rm -rf /var/www/html/* /var/www/cgi-bin /var/www/scripts
mkdir -p /var/www/html /var/www/cgi-bin /var/www/scripts

# Kopiowanie Configu
if [ -f "config.inc" ]; then
    cp config.inc /var/www/config.inc
else
    echo "⚠️ Brak config.inc - tworzę domyślny!"
    echo 'IN_INTERFACE="wlan0"' > /var/www/config.inc
    echo 'OUT_INTERFACE="end0"' >> /var/www/config.inc
    echo 'IN_INT_IP="192.168.0.1"' >> /var/www/config.inc
    echo 'AP_SSID="OrangePi_Start"' >> /var/www/config.inc
    echo 'AP_PASS="orange12345"' >> /var/www/config.inc
    echo 'DHCP_RANGE_START="192.168.0.10"' >> /var/www/config.inc
    echo 'DHCP_RANGE_STOP="192.168.0.254"' >> /var/www/config.inc
    echo 'DHCP_DNS_1="1.1.1.1"' >> /var/www/config.inc
    echo 'DHCP_DNS_2="8.8.8.8"' >> /var/www/config.inc
fi

# Kopiowanie reszty folderów
[ -d "scripts" ] && cp -r scripts/* /var/www/scripts/ && chmod +x /var/www/scripts/*.sh
[ -d "cgi-bin" ] && cp -r cgi-bin/* /var/www/cgi-bin/ && chmod +x /var/www/cgi-bin/*.py
[ -d "www/html" ] && cp -r www/html/* /var/www/html/

# 3. Uprawnienia
echo "🔒 Nadawanie uprawnień..."
chown -R www-data:www-data /var/www
# Sudoers dla www-data
sed -i '/www-data.*hostapd.sh/d' /etc/sudoers
echo "www-data ALL=(ALL) NOPASSWD: /var/www/scripts/hostapd.sh" >> /etc/sudoers

# 4. Konfiguracja Lighttpd
echo "⚙️ Konfiguracja Lighttpd..."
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
\$HTTP["url"] =~ "^/cgi-bin/" { cgi.assign = (".py" => "/usr/bin/python3") }
EOF

# ==========================================
# 5. URUCHAMIANIE KONFIGURACJI (TEGO BRAKOWAŁO!)
# ==========================================
echo "🚀 Uruchamianie skryptów konfiguracyjnych ze /var/www/scripts/..."

# A. Ustawienie IP (interfaces_setup.sh lub network_setup.sh)
if [ -f "/var/www/scripts/interfaces_setup.sh" ]; then
    echo "   -> Konfiguracja IP..."
    bash /var/www/scripts/interfaces_setup.sh
elif [ -f "/var/www/scripts/network_setup.sh" ]; then
    bash /var/www/scripts/network_setup.sh
fi

# B. Instalacja i start Hostapd (WiFi)
if [ -f "/var/www/scripts/ap_setup.sh" ]; then
    echo "   -> Startowanie WiFi (ap_setup.sh)..."
    bash /var/www/scripts/ap_setup.sh
elif [ -f "/var/www/scripts/hostapd.sh" ]; then
    echo "   -> Startowanie WiFi (hostapd.sh)..."
    bash /var/www/scripts/hostapd.sh
fi

# C. DHCP (dnsmasq)
if [ -f "/var/www/scripts/dnsmasq.sh" ]; then
    echo "   -> Konfiguracja DHCP..."
    bash /var/www/scripts/dnsmasq.sh
fi

# D. Internet (iptables)
if [ -f "/var/www/scripts/iptables.sh" ]; then
    echo "   -> Konfiguracja Firewall/NAT..."
    bash /var/www/scripts/iptables.sh
fi

# 6. Restart usług
echo "🔄 Restartowanie usług..."
systemctl restart lighttpd
systemctl restart systemd-networkd
systemctl restart hostapd 2>/dev/null || echo "⚠️ Hostapd może potrzebować restartu"

echo "✅ === GOTOWE ==="
echo "Teraz WiFi powinno być widoczne."
echo "Jeśli nie widzisz sieci: sudo reboot"
