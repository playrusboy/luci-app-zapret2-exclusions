#!/bin/sh

echo "1. Остановка и отключение службы..."
/etc/init.d/zapret2_exclusions stop 2>/dev/null
/etc/init.d/zapret2_exclusions disable 2>/dev/null

echo "2. Удаление правил из nftables..."
if nft list table inet zapret2 >/dev/null 2>&1; then
    HANDLES=$(nft -a list chain inet zapret2 postrouting_hook 2>/dev/null | grep "0x40000000" | awk '{print $NF}')
    for h in $HANDLES; do
        nft delete rule inet zapret2 postrouting_hook handle $h 2>/dev/null
    done
fi

echo "3. Удаление хука фаервола..."
uci -q delete firewall.zapret2_exclusions
uci commit firewall

echo "4. Удаление файлов модуля..."
rm -f /etc/init.d/zapret2_exclusions \
      /usr/bin/update-zapret2-exclusions.sh \
      /opt/zapret2/init.d/openwrt/custom.d/50-exclusions.sh \
      /usr/share/ucitrack/luci-app-zapret2-exclusions.json \
      /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json \
      /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json \
      /etc/config/zapret_exclusions
rm -rf /www/luci-static/resources/view/zapret2_exclusions

echo "5. Перезапуск служб и очистка кэша LuCI..."
/etc/init.d/zapret2 restart 2>/dev/null
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart
/etc/init.d/uhttpd restart

echo "Готово! Модуль исключений полностью удалён."
