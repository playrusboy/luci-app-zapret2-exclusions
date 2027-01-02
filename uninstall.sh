#!/bin/sh
set -e

echo "1. Остановка службы и удаление правил nftables..."
if [ -f /etc/init.d/zapret2_exclusions ]; then
    /etc/init.d/zapret2_exclusions stop 2>/dev/null || true
    /etc/init.d/zapret2_exclusions disable 2>/dev/null || true
fi

if command -v nft >/dev/null 2>&1; then
    nft list table inet zapret2_exclusions >/dev/null 2>&1 && nft delete table inet zapret2_exclusions 2>/dev/null || true
fi

echo "2. Удаление скриптов, хуков и файлов LuCI..."
rm -f /etc/init.d/zapret2_exclusions
rm -f /etc/hotplug.d/dhcp/99-zapret2-iot
rm -f /usr/bin/update-zapret2-exclusions.sh
rm -f /usr/share/ucitrack/luci-app-zapret2-exclusions.json
rm -f /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json
rm -f /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json
rm -rf /www/luci-static/resources/view/zapret2_exclusions
rm -f /tmp/zapret2_iot_detected.list /tmp/zapret2_exclusions.nft /tmp/zapret_exclusions.bak

for base in /opt/zapret2 /opt/zapret; do
    rm -f "$base/init.d/openwrt/custom.d/50-exclusions.sh"
    rm -f "$base/custom.d/50-exclusions.sh"
done

echo "3. Очистка /etc/sysupgrade.conf и кэша LuCI..."
if [ -f /etc/sysupgrade.conf ]; then
    grep -Ev 'zapret_exclusions|zapret2_exclusions|update-zapret2-exclusions|50-exclusions\.sh|99-zapret2-iot' /etc/sysupgrade.conf > /tmp/sysupgrade.conf.new || true
    mv /tmp/sysupgrade.conf.new /etc/sysupgrade.conf
fi

# Раскомментируйте строку ниже, если хотите также удалять настройки (списки MAC/IP)
# rm -f /etc/config/zapret_exclusions

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd reload 2>/dev/null || /etc/init.d/rpcd restart 2>/dev/null || true

echo "Удаление завершено! Обновите страницу LuCI (Ctrl+F5)."
