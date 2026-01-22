#!/bin/bash

# 1. Sprawdzenie czy jesteś rootem
if [ "$EUID" -ne 0 ]; then
  echo "BŁĄD: Uruchom ten skrypt przez sudo!"
  exit 1
fi

echo "--- [1/6] Aktualizacja listy pakietów ---"
apt update

echo "--- [2/6] Nadawanie uprawnień skryptom ---"
chmod +x scripts/*.sh

echo "--- [3/6] Uruchamianie konfiguracji systemowej ---"
# Kolejność jest WAŻNA!

# a) Konfiguracja interfejsów (IP statyczne)
bash scripts/interfaces_setup.sh

# b) DHCP i DNS
bash scripts/dnsmasq.sh

# c) Firewall i Internet (NAT)
# Upewnij się, że w scripts/iptables.sh dodałeś "sysctl -p" jak pisałem wcześniej!
bash scripts/iptables.sh

# d) Serwer WWW i SSL
bash scripts/lighttpd.sh

# e) Access Point (WiFi)
# Używamy ap_setup.sh zamiast hostapd.sh, bo zawiera poprawki (fix) dla chipu Unisoc
bash scripts/ap_setup.sh

echo "--- [4/6] Instalacja Dashboardu WWW ---"
mkdir -p /var/www/html/cgi-bin

# Kopiowanie plików strony
# UWAGA: Twój lighttpd.sh szuka pliku "index.lighttpd.html", więc zmieniamy nazwę przy kopiowaniu
cp index.html /var/www/html/index.lighttpd.html
cp -r www/* /var/www/html/ 2>/dev/null || true # Kopiuje resztę plików (np. style, obrazki) jeśli są

# Instalacja Backend'u (Python API)
cp cgi-bin/router_api.py /var/www/html/cgi-bin/router_api.py
chmod +x /var/www/html/cgi-bin/router_api.py

echo "--- [5/6] Konfiguracja CGI (Python) i Uprawnienia ---"

# Włączamy moduł CGI w serwerze lighttpd (jeśli nie jest włączony)
lighty-enable-mod cgi 2>/dev/null

# Konfiguracja, żeby pliki .py były uruchamiane przez Pythona
cat > /etc/lighttpd/conf-available/10-cgi.conf <<EOF
server.modules += ( "mod_cgi" )
cgi.assign = ( ".py"  => "/usr/bin/python3" )
EOF
lighty-enable-mod cgi

# Kopiowanie pliku konfiguracyjnego w bezpieczne miejsce
# Skrypt www będzie szukał go w ../config.inc względem cgi-bin, czyli w /var/www/html/config.inc
# Ale dla bezpieczeństwa lepiej trzymać go w /var/www/ lub systemowym folderze.
# Dostosujmy to do Twojego skryptu Pythona (on szuka 2 katalogi wyżej).

# Kopiujemy config do głównego katalogu serwera, ale blokujemy do niego dostęp z zewnątrz w lighttpd (domyślnie)
# Lepszą opcją jest trzymanie go tam, gdzie skrypt Pythona go szuka.
# Twój skrypt Pythona: os.path.dirname(os.path.dirname(os.path.dirname(...))) -> czyli szuka w katalogu nadrzędnym www.
# Umieśćmy go w /var/www/config.inc

cp config.inc /var/www/config.inc

# NADAWANIE UPRAWNIEŃ (Kluczowe dla zapisu hasła WiFi)
chown www-data:www-data /var/www/config.inc
chmod 664 /var/www/config.inc

# Dostosowanie ścieżki w router_api.py (jeśli trzeba) - Twój skrypt szuka dobrze, jeśli config jest w /var/www/

echo "--- [6/6] Restart usług i Finalizacja ---"
# Wymuszenie włączenia forwardowania pakietów (dla pewności)
sysctl -w net.ipv4.ip_forward=1 > /dev/null

systemctl restart systemd-networkd
systemctl restart lighttpd
systemctl restart dnsmasq
systemctl restart hostapd

echo "============================================="
echo " INSTALACJA ZAKOŃCZONA SUKCESEM!"
echo "============================================="
echo " 1. WiFi SSID: (z pliku config.inc)"
echo " 2. Adres Panelu: https://192.168.0.1"
echo "    (Zaakceptuj ostrzeżenie o certyfikacie)"
echo "============================================="
