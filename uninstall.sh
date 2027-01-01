#!/bin/sh

echo "1. Остановка и отключение службы..."
/etc/init.d/zapret2_exclusions stop 2>/dev/null
/etc/init.d/zapret2_exclusions disable 2>/dev/null

echo "2. Удаление собственной таблицы nftables..."
nft delete table inet zapret2_exclusions 2>/dev/null

echo "3. Удаление хука фаервола..."
uci -q delete firewall.zapret2_exclusions
uci commit firewall

echo "4. Удаление файлов модуля..."
rm -f /etc/init.d/zapret2_exclusions \
      /usr/bin/update-zapret2-exclusions.sh \
      /opt/zapret2/init.d/openwrt/custom.d/50-exclusions.sh \
      /opt/zapret/init.d/openwrt/custom.d/50-exclusions.sh \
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

echo "6. Очистка кэша LuCI..."
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart
/etc/init.d/uhttpd restart

echo "Готово! Модуль исключений полностью удалён."
