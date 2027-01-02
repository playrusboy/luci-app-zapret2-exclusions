#!/bin/sh
set -e

VERSION="${1:-2.5.1-r1}"
OUT_DIR="dist"
WORK_DIR="/tmp/z2_pkg_workspace"

rm -rf "$OUT_DIR" "$WORK_DIR"
mkdir -p "$OUT_DIR" "$WORK_DIR"

# Подготовка ключа подписи APK (из GitHub Secrets или временный)
if [ -n "$APK_SIGN_KEY" ]; then
    printf "%s\n" "$APK_SIGN_KEY" > "$WORK_DIR/private.pem"
else
    openssl ecparam -name prime256v1 -genkey -noout -out "$WORK_DIR/private.pem"
fi
openssl ec -in "$WORK_DIR/private.pem" -pubout -out "$OUT_DIR/luci-app-zapret2-exclusions.pem.pub" 2>/dev/null

# Функция сборки одного варианта (full или lite)
build_variant() {
    local VARIANT="$1"       # full или lite
    local SRC_SCRIPT="$2"    # install.sh или install-lite.sh
    local PKG_NAME="$3"      # luci-app-zapret2-exclusions или luci-app-zapret2-exclusions-lite
    local DESC="$4"

    if [ ! -f "$SRC_SCRIPT" ]; then
        echo "ПРОПУСК: файл $SRC_SCRIPT не найден."
        return 0
    fi

    echo "=== Сборка $PKG_NAME ($VERSION) из $SRC_SCRIPT ==="
    local BDIR="$WORK_DIR/$VARIANT"
    mkdir -p "$BDIR/root/etc/config" \
             "$BDIR/root/etc/hotplug.d/dhcp" \
             "$BDIR/root/etc/init.d" \
             "$BDIR/root/etc/zapret2/custom.d" \
             "$BDIR/root/usr/bin" \
             "$BDIR/root/usr/share/ucitrack" \
             "$BDIR/root/usr/share/luci/menu.d" \
             "$BDIR/root/usr/share/rpcd/acl.d" \
             "$BDIR/root/www/luci-static/resources/view" \
             "$BDIR/control" \
             "$BDIR/bin"

    touch "$BDIR/root/etc/sysupgrade.conf"

    # Заглушки системных утилит (с сохранением вызовов uci в отдельный файл инициализации)
    cat << EOF > "$BDIR/bin/uci"
#!/bin/sh
echo "uci \$*" >> "$BDIR/uci_commands.txt"
exit 0
EOF
    printf '#!/bin/sh\nexit 0\n' > "$BDIR/bin/logger"
    printf '#!/bin/sh\nexit 0\n' > "$BDIR/bin/nft"
    printf '#!/bin/sh\nexit 0\n' > "$BDIR/bin/service"
    printf '#!/bin/sh\nexit 0\n' > "$BDIR/bin/uclient-fetch"
    chmod +x "$BDIR/bin/"*

    # Извлекаем все файлы из install*.sh
    awk -v root="$BDIR/root" '
    BEGIN { in_eof = 0; end_marker = "" }
    {
        if (in_eof) {
            line = $0
            gsub(/^[ \t]+/, "", line)
            if (line == end_marker) {
                in_eof = 0
                end_marker = ""
            }
            print $0
            next
        }

        if ($0 ~ /<<[ \t]*'\''?[A-Za-z0-9_]+'\''?/) {
            match($0, /<<[ \t]*'\''?[A-Za-z0-9_]+'\''?/)
            m = substr($0, RSTART, RLENGTH)
            gsub(/<<[ \t]*'\''?|'\''?/, "", m)
            in_eof = 1
            end_marker = m
        }

        if ($0 ~ /^[ \t]*(\/etc\/init\.d\/|rm -rf \/tmp\/luci-|nft )/) {
            print "true"
            next
        }

        gsub(/\/etc\//, root "/etc/")
        gsub(/\/usr\//, root "/usr/")
        gsub(/\/www\//, root "/www/")
        gsub(root root, root)

        print $0
    }
    ' "$SRC_SCRIPT" > "$BDIR/extract.sh"

    PATH="$BDIR/bin:$PATH" sh "$BDIR/extract.sh"

    # Проверяем наличие обязательных JSON-файлов LuCI
    if ! find "$BDIR/root/usr/share/luci/menu.d" -name "*.json" | grep -q .; then
        echo "ОШИБКА: JSON меню LuCI не найден в $SRC_SCRIPT!"
        exit 1
    fi
    if ! find "$BDIR/root/usr/share/rpcd/acl.d" -name "*.json" | grep -q .; then
        echo "ОШИБКА: JSON прав ACL не найден в $SRC_SCRIPT!"
        exit 1
    fi

    # Удаляем временный sysupgrade.conf и пустые папки
    rm -f "$BDIR/root/etc/sysupgrade.conf"
    find "$BDIR/root" -type d -empty -delete 2>/dev/null || true

    # Нормализуем окончания строк (защита от CRLF) и выставляем права доступа
    find "$BDIR/root" -type f -exec sed -i 's/\r$//' {} + 2>/dev/null || true
    find "$BDIR/root" -type d -exec chmod 755 {} +
    find "$BDIR/root" -type f -exec chmod 644 {} +
    chmod 755 "$BDIR/root/etc/init.d/"* 2>/dev/null || true
    chmod 755 "$BDIR/root/etc/hotplug.d/dhcp/"* 2>/dev/null || true
    chmod 755 "$BDIR/root/usr/bin/"* 2>/dev/null || true

    # Формируем postinst с учётом отличий Full и Lite
    cat << 'EOF' > "$BDIR/control/postinst"
#!/bin/sh
[ "${IPKG_INSTROOT:-/}" != "/" ] && exit 0

# 1. Гарантируем права на исполнение и чистим кэш LuCI
chmod +x /etc/init.d/*zapret2*exclusion* 2>/dev/null || true
chmod +x /etc/hotplug.d/dhcp/*zapret2* 2>/dev/null || true
chmod +x /usr/bin/*zapret2* 2>/dev/null || true

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
/etc/init.d/uhttpd restart >/dev/null 2>&1 || true

# 2. Создаём дефолтный конфиг, если его ещё нет на роутере
CFG_FILE=$(ls /etc/config/*zapret2*exclusion* 2>/dev/null | head -n 1)
if [ -z "$CFG_FILE" ]; then
    cat << 'CFG' > /etc/config/zapret2_exclusions
config main 'config'
	option enabled '1'
	option auto_iot '1'
CFG
fi

# 3. Включаем и запускаем службу исключений
for svc in /etc/init.d/*zapret2*exclusion*; do
    if [ -x "$svc" ]; then
        "$svc" enable >/dev/null 2>&1 || true
        "$svc" restart >/dev/null 2>&1 || true
    fi
done
EOF

    # Для Full-версии добавляем мгновенный прогон активных DHCP-аренд для авто-IoT
    if [ "$VARIANT" = "full" ]; then
        cat << 'EOF' >> "$BDIR/control/postinst"

# 4. Мгновенное автоопределение уже подключенных IoT-устройств из DHCP
if [ -f /tmp/dhcp.leases ]; then
    for hp in /etc/hotplug.d/dhcp/*zapret2*; do
        if [ -x "$hp" ]; then
            awk '{print $2, $3, $4}' /tmp/dhcp.leases | while read mac ip host; do
                ACTION="add" MACADDR="$mac" IPADDR="$ip" HOSTNAME="$host" "$hp" >/dev/null 2>&1 || true
            done
        fi
    done
    # Повторно обновляем правила nftables после наполнения списка IoT
    for svc in /etc/init.d/*zapret2*exclusion*; do
        [ -x "$svc" ] && "$svc" restart >/dev/null 2>&1 || true
    done
fi
EOF
    fi

    printf "exit 0\n" >> "$BDIR/control/postinst"
    chmod 755 "$BDIR/control/postinst"

    # Скрипт удаления (prerm)
    cat << 'EOF' > "$BDIR/control/prerm"
#!/bin/sh
[ "${IPKG_INSTROOT:-/}" != "/" ] && exit 0

for svc in /etc/init.d/*zapret2*exclusion*; do
    if [ -x "$svc" ]; then
        "$svc" stop >/dev/null 2>&1 || true
        "$svc" disable >/dev/null 2>&1 || true
    fi
done
nft delete table inet zapret2_exclusions >/dev/null 2>&1 || true
rm -f /tmp/zapret2_iot_detected.list
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
exit 0
EOF
    chmod 755 "$BDIR/control/prerm"

    # Сборка .APK (OpenWrt 25+)
    apk mkpkg \
      --info "name:$PKG_NAME" \
      --info "version:$VERSION" \
      --info "description:$DESC" \
      --info "arch:noarch" \
      --info "license:MIT" \
      --info "url:https://github.com" \
      --files "$BDIR/root" \
      --script "post-install:$BDIR/control/postinst" \
      --script "pre-deinstall:$BDIR/control/prerm" \
      --sign "$WORK_DIR/private.pem" \
      --output "$OUT_DIR/${PKG_NAME}-${VERSION}.apk"

    # Сборка .IPK (OpenWrt 22.03 / 23.05 / 24.10 и RouteRich)
    cat << EOF > "$BDIR/control/control"
Package: $PKG_NAME
Version: $VERSION
Architecture: all
Maintainer: playrusboy
Section: luci
Priority: optional
Conflicts: $( [ "$VARIANT" = "full" ] && echo "luci-app-zapret2-exclusions-lite" || echo "luci-app-zapret2-exclusions" )
Description: $DESC
EOF

    echo "2.0" > "$BDIR/debian-binary"
    tar -czf "$BDIR/control.tar.gz" -C "$BDIR/control" .
    tar -czf "$BDIR/data.tar.gz" -C "$BDIR/root" .
    tar -czf "$OUT_DIR/${PKG_NAME}_${VERSION}_all.ipk" -C "$BDIR" debian-binary control.tar.gz data.tar.gz
}

# Запускаем сборку обеих редакций
build_variant "full" "install.sh" "luci-app-zapret2-exclusions" "LuCI interface and auto-IoT exclusions for Zapret 2"
build_variant "lite" "install-lite.sh" "luci-app-zapret2-exclusions-lite" "LuCI interface for Zapret 2 exclusions (Lite, manual only)"

rm -rf "$WORK_DIR"
ls -lh "$OUT_DIR/"

