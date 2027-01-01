#!/bin/sh

echo "1. Остановка и отключение службы..."
/etc/init.d/zapret2_exclusions stop 2>/dev/null || true
/etc/init.d/zapret2_exclusions disable 2>/dev/null || true

echo "2. Удаление собственной таблицы nftables..."
if nft list table inet zapret2_exclusions >/dev/null 2>&1; then
    nft delete table inet zapret2_exclusions 2>/dev/null || true
fi

echo "3. Очистка возможного хука fw4..."
if uci -q get firewall.zapret2_exclusions >/dev/null 2>&1; then
    uci delete firewall.zapret2_exclusions
    uci commit firewall
fi

echo "4. Динамический поиск и безопасное удаление хука из Zapret..."
ZAPRET_BASE=""
for init_f in /etc/init.d/zapret2 /etc/init.d/zapret; do
    if [ -f "$init_f" ]; then
        ZAPRET_BASE=$(grep -E '^[[:space:]]*ZAPRET_BASE=' "$init_f" | head -n 1 | cut -d'=' -f2 | tr -d '"'\'' ')
        [ -n "$ZAPRET_BASE" ] && break
    fi
done

NFQ_BIN=$(find /opt /etc /usr /root -maxdepth 4 -type f \( -name "nfqws2" -o -name "nfqws" \) 2>/dev/null | head -n 1)
DETECTED_DIR=""
[ -n "$NFQ_BIN" ] && DETECTED_DIR=$(dirname "$(dirname "$NFQ_BIN")")

for base in "$ZAPRET_BASE" "$DETECTED_DIR" /opt/zapret2 /opt/zapret; do
    [ -z "$base" ] && continue
    for sub in init.d/openwrt/custom.d custom.d; do
        HOOK="$base/$sub/50-exclusions.sh"
        if [ -f "$HOOK" ] && grep -q "zapret2_exclusions" "$HOOK" 2>/dev/null; then
            rm -f "$HOOK"
            echo "   Удалён хук: $HOOK"
        fi
    done
done

if [ -f /etc/config/zapret_exclusions ]; then
    cp -f /etc/config/zapret_exclusions /tmp/zapret_exclusions.backup
    echo "   Резервная копия настроек сохранена в /tmp/zapret_exclusions.backup"
fi

rm -f /etc/init.d/zapret2_exclusions \
      /usr/bin/update-zapret2-exclusions.sh \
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

echo "6. Обновление кэша LuCI..."
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd reload 2>/dev/null || /etc/init.d/rpcd restart

echo "Готово! Модуль исключений полностью удалён."

