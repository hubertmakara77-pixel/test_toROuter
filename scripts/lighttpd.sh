# ... (instalacja pakietów - dodaj python3)
    apt install -y lighttpd python3 lighttpd-mod-openssl

    echo "INFO: Configuring lighttpd..."
    # Włączamy moduł CGI
    lighty-enable-mod cgi
    
    # Konfiguracja CGI dla Pythona
    cat > /etc/lighttpd/conf-available/10-cgi.conf <<- EOF
		server.modules += ( "mod_cgi" )
		cgi.assign = ( ".py"  => "/usr/bin/python3" )
	EOF
    lighty-enable-mod cgi

    # Główny config (PORT 80 jest lepszy dla setupu!)
    cat > /etc/lighttpd/lighttpd.conf <<- EOF
		server.document-root = "/var/www/html"
		server.indexfiles = ( "index.html" )
		server.port = 80
		
		# Przekierowanie błędów 404 na index (dla Captive Portal)
		server.error-handler-404 = "/index.html"
	EOF
    
    systemctl restart lighttpd