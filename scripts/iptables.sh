#!/bin/bash

install=true

while getopts "D" flg; do
	case "${flg}" in
		D) install=false ;;
	esac
done

source $(dirname "$0")/../config.inc

if $install; then
	echo "INFO: Installing iptables"
	# Pre-konfiguracja, aby instalacja nie pytała o zapisanie reguł (robimy to sami)
	echo "iptables-persistent iptables-persistent/autosave_v4 boolean false" | debconf-set-selections
	echo "iptables-persistent iptables-persistent/autosave_v6 boolean false" | debconf-set-selections
	
	apt install -y iptables iptables-persistent
	if [ $? -ne 0 ]; then
		echo "ERROR: failed to install iptables"
		exit 1
	fi

	# 1. Wyczyszczenie starych reguł (bezpieczniej na start)
	iptables -F
	iptables -t nat -F

	# 2. Polityka domyślna: Blokuj wszystko, co nie jest dozwolone
	iptables -P INPUT DROP
	iptables -P FORWARD DROP
	iptables -P OUTPUT ACCEPT

	# 3. Zezwól na ruch lokalny (loopback) - ważne dla procesów systemowych
	iptables -A INPUT -i lo -j ACCEPT
	
	# 4. Zezwól na DHCP (klient prosi o IP) na interfejsie LAN
	iptables -A INPUT -i ${IN_INTERFACE} -p udp --dport 67:68 --sport 67:68 -j ACCEPT
	
	# 5. Zezwól na DNS i NTP (internet dla routera) na interfejsie WAN
	iptables -A INPUT -i ${OUT_INTERFACE} -p udp --sport 53 -m conntrack --ctstate ESTABLISHED -j ACCEPT
	iptables -A INPUT -i ${OUT_INTERFACE} -p udp --sport 123 -m conntrack --ctstate ESTABLISHED -j ACCEPT
    # Zezwól na powroty połączeń TCP (np. router pobiera aktualizacje)
    iptables -A INPUT -i ${OUT_INTERFACE} -p tcp -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

	# 6. Zezwól na WSZYSTKO z sieci lokalnej (LAN -> Router)
	# Dzięki temu działa Twój Dashboard (port 80/443), SSH i DNS
	iptables -A INPUT -i ${IN_INTERFACE} -j ACCEPT

	# 7. FORWARDING (Przekazywanie ruchu LAN -> Internet)
	# Pozwól wyjść z LAN do Internetu
	iptables -A FORWARD -i ${IN_INTERFACE} -o ${OUT_INTERFACE} -j ACCEPT
	# Pozwól wrócić z Internetu do LAN (tylko dla nawiązanych połączeń)
	iptables -A FORWARD -i ${OUT_INTERFACE} -o ${IN_INTERFACE} -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

	# 8. MASKARADA (NAT) - Kluczowe dla działania Internetu na urządzeniach
	iptables -t nat -A POSTROUTING -o ${OUT_INTERFACE} -j MASQUERADE

	# Zapisz reguły, aby przetrwały restart
	iptables-save > /etc/iptables/rules.v4

	# 9. Włącz przekazywanie pakietów (IP Forwarding)
	echo "INFO: Enabling IP Forwarding..."
	cat > /etc/sysctl.d/ip_forward.conf <<- EOF
		net.ipv4.ip_forward=1
	EOF
	# --- POPRAWKA: Załaduj to ustawienie natychmiast ---
	sysctl -p /etc/sysctl.d/ip_forward.conf

	echo "INFO: iptables configured and saved"
else
	# Deinstalacja / Czyszczenie
	iptables -F
	iptables -t nat -F
	iptables -P INPUT ACCEPT
	iptables -P FORWARD ACCEPT
	rm -f /etc/sysctl.d/ip_forward.conf
	# Wyłącz forwarding przy odinstalowaniu
	sysctl -w net.ipv4.ip_forward=0
	
	apt purge -y --auto-remove iptables iptables-persistent
	echo "INFO: iptables uninstalled"
fi
