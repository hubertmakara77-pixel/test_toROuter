#!/bin/bash
install=true
while getopts "D" flg; do
    case "${flg}" in
        D) install=false ;;
    esac
done

source $(dirname "$0")/../config.inc

DNSMASQ_CONF="/etc/dnsmasq.d/lan.conf"

if $install; then
    echo "INFO: Installing dnsmasq..."
    apt install -y dnsmasq
    systemctl stop dnsmasq

    # Bazowa konfiguracja
    cat > "${DNSMASQ_CONF}" <<- EOF
		interface=${IN_INTERFACE}
		bind-interfaces
		dhcp-range=${DHCP_RANGE_START},${DHCP_RANGE_STOP},24h
		dhcp-option=3,${IN_INT_IP}
		dhcp-option=6,${IN_INT_IP}
	EOF

    # --- LOGIKA CAPTIVE PORTAL ---
    if [ "$SETUP_COMPLETED" == "false" ]; then
        echo "INFO: CAPTIVE PORTAL MODE (Redirecting DNS)"
        # Przekieruj wszystko na IP routera
        echo "address=/#/${IN_INT_IP}" >> "${DNSMASQ_CONF}"
        # Magiczne domeny dla Android/Apple
        echo "address=/connectivitycheck.gstatic.com/${IN_INT_IP}" >> "${DNSMASQ_CONF}"
        echo "address=/captive.apple.com/${IN_INT_IP}" >> "${DNSMASQ_CONF}"
    else
        echo "INFO: INTERNET MODE (Normal DNS)"
        # Użyj prawdziwych DNSów z configu
        echo "server=${DHCP_DNS_1}" >> "${DNSMASQ_CONF}"
        echo "server=${DHCP_DNS_2}" >> "${DNSMASQ_CONF}"
    fi

    systemctl restart dnsmasq
    echo "INFO: Dnsmasq configured."
else
    apt remove --purge -y dnsmasq
    rm -f "${DNSMASQ_CONF}"
fi