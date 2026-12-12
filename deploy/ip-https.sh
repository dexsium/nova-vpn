#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
ip="$1"
unit=/etc/systemd/system/nova-https.service
dir=/etc/nova-https
binary=/opt/nova-agent/https
test "$(id -u)" = 0
test "$(uname -m)" = x86_64
command -v openssl curl ip ss systemctl >/dev/null
ip -o -4 addr show | awk '{print $4}' | cut -d/ -f1 | grep -Fxq "$ip"
curl --noproxy '*' -fsS --max-time 4 http://127.0.0.1:17891/healthz | grep -q '"ok":true'
test -z "$(ss -lntH 'sport = :17892')"
test ! -e "$unit" && test ! -e "$dir" && test ! -e "$binary" || exit 1
if id nova-https >/dev/null 2>&1 || systemctl cat nova-https.service >/dev/null 2>&1; then exit 1;fi
ss -lnt > ports.before
docker ps --format '{{.Names}}' > containers.before || true
useradd --system --user-group --home-dir /nonexistent --shell /usr/sbin/nologin nova-https
rollback(){
 systemctl disable --now nova-https.service >/dev/null 2>&1 || true
 if test -f "$unit";then mv "$unit" ./disabled.service;fi
 if test -f "$binary";then mv "$binary" ./disabled.bin;fi
 if test -d "$dir";then mv "$dir" ./disabled-config;fi
 systemctl daemon-reload
 userdel nova-https || true
}
trap rollback ERR
install -d -m 0750 -o root -g nova-https "$dir"
openssl req -new -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -subj '/CN=Nova diagnostics' -days 365 -sha256 -addext "subjectAltName=IP:$ip" \
  -addext 'basicConstraints=critical,CA:FALSE' -addext 'extendedKeyUsage=serverAuth' \
  -addext 'keyUsage=critical,digitalSignature' -keyout "$dir/leaf.key" -out "$dir/leaf.pem" 2>/dev/null
printf "NOVA_IP=%s\n" "$ip" > "$dir/listen"
chown root:nova-https "$dir/leaf.key" "$dir/leaf.pem"
chmod 0640 "$dir/leaf.key" "$dir/leaf.pem"
install -m 0755 nova-https "$binary"
install -m 0644 nova-https.service "$unit"
systemctl daemon-reload
systemctl enable --now nova-https.service
sleep 1
systemctl is-active --quiet nova-https
curl --noproxy '*' --cacert "$dir/leaf.pem" --max-time 6 -fsS "https://$ip:17892/nova-diagnostics/healthz" | grep -q '"ok":true'
curl --noproxy '*' -fsS --max-time 4 http://127.0.0.1:17891/healthz | grep -q '"ok":true'
docker ps --format '{{.Names}}' > containers.after || true
diff -q containers.before containers.after
trap - ERR
echo "HTTPS active, containers unchanged"
