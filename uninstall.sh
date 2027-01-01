#!/bin/sh

echo "1. Остановка и отключение службы..."
/etc/init.d/zapret2_exclusions stop 2>/dev/null
/etc/init.d/zapret2_exclusions disable 2>/dev/null

echo "2. Удаление правил из nftables..."
for table in zapret2 zapret; do
    if nft list table inet "$table" >/dev/null 2>&1; then
        HANDLES=$(nft -a list chain inet "$table" postrouting_hook 2>/dev/null | grep "0x40000000" | awk '{print $NF}')
        for h in $HANDLES; do
            nft delete rule inet "$table" postrouting_hook handle $h 2>/dev/null
        done
    fi
done

echo "3. Удаление хука фаервола..."
uci -q delete firewall.zapret2_exclusions
uci commit firewall

echo "4. Поиск и удаление файлов модуля..."
CUSTOM_DIR=$(find /opt /etc /usr -type d -name "custom.d" 2>/dev/null | grep -i "zapret" | head -n 1)
[ -z "$CUSTOM_DIR" ] && CUSTOM_DIR="/opt/zapret2/init.d/openwrt/custom.d"
TARGET_SCRIPT="$CUSTOM_DIR/50-exclusions.sh"

rm -f /etc/init.d/zapret2_exclusions \
      /usr/bin/update-zapret2-exclusions.sh \
      "$TARGET_SCRIPT" \
      /usr/share/ucitrack/luci-app-zapret2-exclusions.json \
      /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json \
      /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json \
      /etc/config/zapret_exclusions
rm -rf /www/luci-static/resources/view/zapret2_exclusions

echo "5. Очистка записей из /etc/sysupgrade.conf..."
if [ -f /etc/sysupgrade.conf ]; then
    sed -i '/zapret_exclusions/d' /etc/sysupgrade.conf
    sed -i '/zapret2_exclusions/d' /etc/sysupgrade.conf
    sed -i '/update-zapret2-exclusions\.sh/d' /etc/sysupgrade.conf
    sed -i '/50-exclusions\.sh/d' /etc/sysupgrade.conf
fi

echo "6. Перезапуск служб и очистка кэша LuCI..."
if [ -x /etc/init.d/zapret2 ]; then
    /etc/init.d/zapret2 restart 2>/dev/null
elif [ -x /etc/init.d/zapret ]; then
    /etc/init.d/zapret restart 2>/dev/null
fi

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart
/etc/init.d/uhttpd restart

echo "Готово! Модуль исключений полностью удалён."
