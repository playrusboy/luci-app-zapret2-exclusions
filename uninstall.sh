#!/bin/sh

echo "1. Остановка службы и очистка правил nftables..."
/etc/init.d/zapret2_exclusions stop 2>/dev/null
/etc/init.d/zapret2_exclusions disable 2>/dev/null

# Удаляем новую таблицу исключений (по MAC и IP в prerouting)
nft delete table inet zapret2_exclusions 2>/dev/null

# Определяем DESYNC_MARK и подчищаем правила старой версии из postrouting_hook
DESYNC_MARK=""
for cfg in /opt/zapret2/config /opt/zapret/config; do
    if [ -f "$cfg" ]; then
        MARK_VAL=$(grep -E '^[[:space:]]*DESYNC_MARK=' "$cfg" | tail -n 1 | cut -d'=' -f2 | tr -d '"'\'' ')
        [ -n "$MARK_VAL" ] && DESYNC_MARK="$MARK_VAL" && break
    fi
done
[ -z "$DESYNC_MARK" ] && DESYNC_MARK="0x40000000"

for tbl in zapret2 zapret; do
    if nft list table inet "$tbl" >/dev/null 2>&1; then
        for h in $(nft -a list chain inet "$tbl" postrouting_hook 2>/dev/null | grep "$DESYNC_MARK" | awk '{print $NF}'); do
            nft delete rule inet "$tbl" postrouting_hook handle $h 2>/dev/null
        done
    fi
done

echo "2. Удаление секции фаервола..."
uci -q delete firewall.zapret2_exclusions
uci commit firewall

echo "3. Удаление файлов LuCI, конфигов и скриптов..."
CUSTOM_DIR=$(find /opt /etc /usr -type d -name "custom.d" 2>/dev/null | grep -i "zapret" | head -n 1)
[ -z "$CUSTOM_DIR" ] && CUSTOM_DIR="/opt/zapret2/init.d/openwrt/custom.d"
TARGET_SCRIPT_PATH="$CUSTOM_DIR/50-exclusions.sh"

rm -f "$TARGET_SCRIPT_PATH" \
      /opt/zapret2/init.d/openwrt/custom.d/50-exclusions.sh \
      /opt/zapret/init.d/openwrt/custom.d/50-exclusions.sh \
      /etc/config/zapret_exclusions \
      /etc/init.d/zapret2_exclusions \
      /usr/bin/update-zapret2-exclusions.sh \
      /usr/share/ucitrack/luci-app-zapret2-exclusions.json \
      /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json \
      /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json

rm -rf /www/luci-static/resources/view/zapret2_exclusions

echo "4. Очистка /etc/sysupgrade.conf..."
if [ -f /etc/sysupgrade.conf ]; then
    grep -vE 'zapret_exclusions|zapret2_exclusions|50-exclusions\.sh' /etc/sysupgrade.conf > /tmp/sysupgrade.conf.tmp
    mv /tmp/sysupgrade.conf.tmp /etc/sysupgrade.conf
fi

echo "5. Перезапуск служб и очистка кэша LuCI..."
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart
/etc/init.d/uhttpd restart

if [ -x /etc/init.d/zapret2 ]; then
    /etc/init.d/zapret2 restart
elif [ -x /etc/init.d/zapret ]; then
    /etc/init.d/zapret restart
fi

echo "Удаление завершено! Обновите страницу LuCI (Ctrl+F5)."
