#!/bin/sh
set -eu

# Página web mínima servida por nginx en tcp/80.
# Alpine trae un sitio por defecto que devuelve 404 a propósito; se reemplaza
# por uno mínimo que sirve el índice del laboratorio.
mkdir -p /run/nginx /var/lib/nginx/html /var/www/localhost/htdocs
printf '%s\n' '<h1>Servidor web de laboratorio</h1>' > /var/lib/nginx/html/index.html
printf '%s\n' '<h1>Servidor web de laboratorio</h1>' > /var/www/localhost/htdocs/index.html
cat > /etc/nginx/http.d/default.conf <<'CONF'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /var/lib/nginx/html;
    index index.html;
    location / {
        try_files $uri $uri/ =404;
    }
}
CONF
nginx

# SSH real en tcp/22 (solo se valida el banner y la versión).
ssh-keygen -A >/dev/null 2>&1
/usr/sbin/sshd -D -e >/var/log/sshd.log 2>&1 &

# Servicios con banner propio en 21, 23, 4444 y 8080.
python3 /opt/banners.py >/var/log/banners.log 2>&1 &

wait
