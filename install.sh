#!/bin/bash

if [ "$EUID" -ne 0 ]; then 
  echo "Uruchom przez SUDO!"
  exit
fi

echo "--- Instalacja Routera (Orange Pi Zero 3) ---"

# 1. Tworzenie katalogów
mkdir -p /opt/router/scripts
mkdir -p /var/www/html/cgi-bin

# 2. Kopiowanie plików
rm -f /var/www/html/index.lighttpd.html
cp config.inc /opt/router/
cp scripts/*.sh /opt/router/scripts/
chmod +x /opt/router/scripts/*.sh

cp www/index.html /var/www/html/index.html
cp www/cgi-bin/router_api.py /var/www/html/cgi-bin/
chmod +x /var/www/html/cgi-bin/router_api.py

# 3. Instalacja pakietów
apt-get update
apt-get install -y hostapd dnsmasq lighttpd python3 net-tools

# 4. Konfiguracja WWW (Lighttpd)
lighty-enable-mod cgi
cat > /etc/lighttpd/conf-available/10-cgi.conf <<EOF
server.modules += ( "mod_cgi" )
cgi.assign = ( ".py"  => "/usr/bin/python3" )
EOF
lighty-enable-mod cgi

# Przekierowanie błędów 404 na stronę główną (dla Captive Portal)
echo 'server.error-handler-404 = "/index.html"' >> /etc/lighttpd/lighttpd.conf

# 5. Uprawnienia SUDO dla WWW
chown -R www-data:www-data /opt/router/config.inc
echo "www-data ALL=(ALL) NOPASSWD: /opt/router/scripts/apply_wifi.sh" > /etc/sudoers.d/router-web

# 6. Ustawienie stałego IP na wlan0 (zgodnie z Twoim IN_INT_IP)
# Pobieramy IP z config.inc
source config.inc
cat > /etc/network/interfaces.d/${IN_INTERFACE} <<EOF
auto ${IN_INTERFACE}
iface ${IN_INTERFACE} inet static
    address ${IN_INT_IP}
    netmask 255.255.255.0
EOF

# 7. Start
systemctl restart lighttpd
bash /opt/router/scripts/dnsmasq.sh
bash /opt/router/scripts/ap_setup.sh

echo "--- GOTOWE! ---"
echo "Połącz się z WiFi: ${AP_SSID}"