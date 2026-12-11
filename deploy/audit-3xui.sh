#!/usr/bin/env bash
# audit-3xui.sh v2026-12-11.1 — аудит сервера 3x-ui.
# Собирает состояние системы/файрвола/портов/сервисов. Секреты (uuid, ключи, токены) маскируются.
# Запуск: bash /root/audit-3xui.sh | tee /root/audit-out.txt
set -u

MASK() {
  sed -E \
    -e 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/UUID-X/g' \
    -e 's/[A-Za-z0-9+\/]{40,}={0,2}/B64-X/g' \
    -e 's/\b[0-9a-f]{24,}\b/HEX-X/g'
}
B() { echo "=================================================="; }

B; echo "1. СИСТЕМА"
hostname; uname -r; uptime | sed 's/load average.*/(load)/'
grep -E "^(NAME|VERSION)=" /etc/os-release
echo "IPv4: $(curl -4 -s --max-time 5 ifconfig.me 2>/dev/null || echo 'н/д')"
free -h | awk 'NR<=2'
df -h / | tail -1

B; echo "2. UFW (IPv4)"
ufw status numbered 2>/dev/null | grep -v "(v6)"

B; echo "3. СЛУШАЮЩИЕ ПОРТЫ (только внешние)"
ss -tulnp 2>/dev/null | grep -vE "127\.0\.0\.1|\[::1\]" | MASK

B; echo "4. SSH"
sshd -T 2>/dev/null | grep -iE "^(port |allowusers|denyusers|maxstartups|persourcemaxstartups|passwordauthentication|permitrootlogin)"
echo "-- последние входы:"
last -a -n 8 2>/dev/null | head -10
N=$(grep -c "Failed password" /var/log/auth.log 2>/dev/null); N=${N:-0}
echo "-- failed password в текущем auth.log: $N"
echo "-- топ-5 источников брутфорса:"
grep "Failed password" /var/log/auth.log 2>/dev/null | grep -oE "from [0-9.]+" | awk '{print $2}' | sort | uniq -c | sort -rn | head -5

B; echo "5. FAIL2BAN"
fail2ban-client status sshd 2>/dev/null | sed -n '1,8p'

B; echo "6. СЕРВИСЫ"
for s in x-ui xray nginx hysteria fail2ban ufw awg-quick; do
  printf "%-12s %s\n" "$s:" "$(systemctl is-active "$s" 2>/dev/null)"
done
ps aux | grep -E "[h]ysteria|[m]tg|[a]mnezia|[x]ray|[n]ginx: master" | awk '{print $11, $12, $13}' | MASK

B; echo "7. X-UI (маскировано)"
x-ui setting -show 2>/dev/null | MASK || /usr/local/x-ui/x-ui setting -show 2>/dev/null | MASK
echo "-- инбаунды (port / protocol / tag / аккаунтов):"
if command -v jq >/dev/null 2>&1 && [ -f /usr/local/x-ui/bin/config.json ]; then
  jq -r '.inbounds[] | "\(.port)\t\(.protocol)\t\(.tag)\t\(.settings.accounts // [] | length)"' /usr/local/x-ui/bin/config.json 2>/dev/null | MASK
else
  echo "jq или /usr/local/x-ui/bin/config.json недоступны — инбаунды хранятся в БД x-ui"
fi

B; echo "8. NGINX (vhosts)"
nginx -T 2>/dev/null | grep -E "^\s*(server_name|listen)\s" | sed 's/^[[:space:]]*//' | sort -u | MASK

B; echo "9. СЕРТИФИКАТЫ"
ls /etc/letsencrypt/live/ 2>/dev/null || echo "letsencrypt нет"

B; echo "10. AMNEZIAWG"
awg show 2>/dev/null | MASK || echo "awg нет/не запущен"

B; echo "КОНЕЦ АУДИТА"
