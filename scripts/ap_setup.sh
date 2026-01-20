#!/bin/bash
install=true
while getopts "D" flg; do
    case "${flg}" in
        D) install=false ;;
    esac
done

# Ładujemy config
source $(dirname "$0")/../config.inc

if $install; then
    echo "INFO: Installing hostapd..."
    apt install -y hostapd

    echo "INFO: Configuring hostapd..."
    # Tutaj używamy zmiennych z config.inc zamiast wpisywać na sztywno
    cat > /etc/hostapd/hostapd.conf <<- EOF
		interface=${IN_INTERFACE}
		hw_mode=g
		channel=6
		ieee80211d=1
		country_code=PL
		
		ssid=${AP_SSID}
		auth_algs=1
		wpa=2
		wpa_key_mgmt=WPA-PSK
		rsn_pairwise=CCMP
		wpa_passphrase=${AP_PASS}
		
		ieee80211n=1
		wmm_enabled=1
		ht_capab=[HT20]
		beacon_int=100
		dtim_period=2
		tx_queue_data2_burst=2
	EOF

    echo 'DAEMON_CONF="/etc/hostapd/hostapd.conf"' > /etc/default/hostapd

    # Twój fix na Unisoc (zostawiamy go, bo jest ważny!)
    echo "INFO: Creating Unisoc WiFi fix..."
    cat > /usr/local/bin/unisoc-wifi-fix.sh <<- 'EOF'
		#!/bin/bash
		IFACE="wlan0"
		for i in {1..10}; do
		    if ip link show $IFACE > /dev/null 2>&1; then break; fi
		    sleep 1
		done
		iw dev $IFACE set power_save off 2>/dev/null
		ip link set $IFACE txqueuelen 100 2>/dev/null
		ip link set $IFACE up 2>/dev/null
		exit 0
	EOF
    chmod +x /usr/local/bin/unisoc-wifi-fix.sh

    # Serwis systemd dla fixa
    cat > /etc/systemd/system/unisoc-wifi-fix.service <<- EOF
		[Unit]
		Description=Apply Unisoc WiFi stability fixes
		Before=hostapd.service
		[Service]
		Type=oneshot
		ExecStart=/usr/local/bin/unisoc-wifi-fix.sh
		RemainAfterExit=yes
		[Install]
		WantedBy=multi-user.target
	EOF

    systemctl daemon-reload
    systemctl enable --now unisoc-wifi-fix.service
    
    # Wyłączamy konflikty
    systemctl stop systemd-networkd
    pkill -9 wpa_supplicant

    # Startujemy
    systemctl unmask hostapd
    systemctl enable hostapd
    systemctl restart hostapd
    echo "INFO: AP Setup Complete (${AP_SSID})"
else
    systemctl stop hostapd
    apt purge -y --auto-remove hostapd
    rm -f /usr/local/bin/unisoc-wifi-fix.sh
fi