#!/bin/bash

# Sprawdzenie roota
if [ "$EUID" -ne 0 ]; then
  echo "❌ Uruchom jako root (sudo ./install.sh)"
  exit 1
fi

echo "🔧 === INSTALACJA Z TWOICH PLIKÓW ==="

# 1. Włączanie IP Forwarding (Internet)
echo "🌐 Konfiguracja sieci (IP Forwarding)..."
echo "net.ipv4.ip_forward=1" > /etc/sysctl.d/ip_forward.conf
sysctl -p /etc/sysctl.d/ip_forward.conf > /dev/null
iptables -t nat -A POSTROUTING -o end0 -j MASQUERADE 2>/dev/null

# 2. Instalacja pakietów
echo "📦 Instalacja pakietów (lighttpd, python3, hostapd)..."
apt-get update -qq
apt-get install -y lighttpd python3 hostapd dnsmasq iptables iptables-persistent > /dev/null

# 3. Przygotowanie folderów systemowych
echo "📂 Czyszczenie starych katalogów w /var/www/..."
rm -rf /var/www/html/*
rm -rf /var/www/cgi-bin
rm -rf /var/www/scripts
# Tworzymy strukturę
mkdir -p /var/www/html
mkdir -p /var/www/cgi-bin
mkdir -p /var/www/scripts

# 4. KOPIOWANIE TWOICH PLIKÓW (Kluczowy moment)
echo "📂 Kopiowanie plików ze źródła..."

# Kopiuj Config
if [ -f "config.inc" ]; then
    cp config.inc /var/www/config.inc
else
    echo "⚠️ Brak pliku config.inc! Stwórz go."
fi

# Kopiuj Skrypty (.sh)
if [ -d "scripts" ]; then
    cp -r scripts/* /var/www/scripts/
    chmod +x /var/www/scripts/*.sh
else
    echo "❌ Błąd: Brak folderu 'scripts'!"
    exit 1
fi

# Kopiuj Backend (Python)
if [ -d "cgi-bin" ]; then
    cp -r cgi-bin/* /var/www/cgi-bin/
    chmod +x /var/www/cgi-bin/*.py
else
    echo "❌ Błąd: Brak folderu 'cgi-bin'!"
    exit 1
fi

# Kopiuj Frontend (HTML)
if [ -d "www/html" ]; then
    cp -r www/html/* /var/www/html/
else
    echo "⚠️ Ostrzeżenie: Brak folderu 'www/html'. Strona może nie działać."
fi

# 5. Uprawnienia (Żeby www-data mógł czytać pliki)
echo "🔒 Nadawanie uprawnień..."
chown -R www-data:www-data /var/www
chmod 664 /var/www/config.inc

# 6. Sudoers (Pozwolenie skryptom na restart WiFi)
echo "🔑 Konfiguracja sudoers..."
# Usuń starą regułę jeśli jest, dodaj nową
sed -i '/www-data.*hostapd.sh/d' /etc/sudoers
echo "www-data ALL=(ALL) NOPASSWD: /var/www/scripts/hostapd.sh" >> /etc/sudoers

# 7. Konfiguracja Lighttpd (Żeby widział CGI i Twoje pliki)
echo "⚙️ Konfiguracja serwera Lighttpd..."
cat << EOF > /etc/lighttpd/lighttpd.conf
server.modules = (
    "mod_access",
    "mod_alias",
    "mod_compress",
    "mod_redirect",
    "mod_cgi"
)

server.document-root        = "/var/www/html"
server.errorlog             = "/var/log/lighttpd/error.log"
server.pid-file             = "/run/lighttpd.pid"
server.username             = "www-data"
server.groupname            = "www-data"
server.port                 = 80

index-file.names            = ( "index.html" )

# Obsługa CGI (Pythona)
alias.url += ( "/cgi-bin/" => "/var/www/cgi-bin/" )
\$HTTP["url"] =~ "^/cgi-bin/" {
    cgi.assign = ( ".py" => "/usr/bin/python3" )
}
EOF

# 8. Restart usług
echo "🔄 Restartowanie usług..."
systemctl restart lighttpd
# Opcjonalnie uruchom skrypty startowe od razu (np. iptables)
/var/www/scripts/iptables.sh || true

echo "✅ === GOTOWE ==="
echo "Pliki skopiowane z Twoich folderów do /var/www/."
echo "Strona dostępna pod IP routera."
