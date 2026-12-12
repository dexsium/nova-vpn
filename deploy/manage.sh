#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
root=/opt/nova-agent
unit=/etc/systemd/system/nova.service
state=/var/lib/nova-agent
health() { curl -fsS --noproxy '*' --max-time 3 http://127.0.0.1:17891/healthz | grep -q '"ok":true'; }
case "$1" in
 smoke-test) health; exit;;
 pair|list|clean|revoke)
   cd "$state"
   exec runuser -u nova-agent -- env NOVA_ORIGIN="${NOVA_ORIGIN:-}" "$root/current" "$@";;
esac
test "$(id -u)" = 0
restore(){
 systemctl stop nova.service
 if test -f "$root/backup/current"; then
   install -m755 "$root/backup/current" "$root/current"
   install -m644 "$root/backup/nova.service" "$unit"
   systemctl daemon-reload
   systemctl start nova.service
   health
 else
   systemctl disable nova.service
   mv "$unit" "$root/disabled.service"
   systemctl daemon-reload
 fi
}
case "$1" in
 rollback) test -f "$root/managed"; restore; exit;;
 install|upgrade) ;;
 *) exit 2;;
esac
case "$(uname -m)" in x86_64) arch=amd64;; aarch64) arch=arm64;; *) exit 2;; esac
(cd ../.cache/bin && sha256sum --check "nova-$arch.sha256")
if test "$1" = install; then
 test ! -e "$unit" && test ! -e "$root" && test ! -e "$state" || exit 1
 if systemctl cat nova.service >/dev/null 2>&1 || id nova-agent 2>/dev/null; then exit 1; fi
 sockets=$(ss -lntH 'sport = :17891')
 test -z "$sockets"
 useradd --system --user-group --home-dir "$state" --shell /usr/sbin/nologin nova-agent
 install -d -m755 "$root"
 touch "$root/managed"
else
 test -f "$root/managed"
 health
 install -d -m700 "$root/backup"
 cp -p "$unit" "$root/current" "$root/backup/"
 systemctl stop nova.service
 trap restore ERR
 cp -a "$state" "$root/backup/state-$(date +%s)"
fi
ss -lnt > "$root/ports-$(date +%s)"
install -m755 "../.cache/bin/nova-$arch" "$root/current"
install -m644 nova.service "$unit"
trap restore ERR
systemctl daemon-reload
systemctl enable --now nova.service
sleep 2
health
trap - ERR
