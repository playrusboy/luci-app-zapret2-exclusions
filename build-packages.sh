#!/bin/sh
set -e

PKG_NAME="luci-app-zapret2-exclusions"
PKG_VER="2.5.1-r1"
PKG_ARCH="all"
BUILD_DIR="./build_apk"
PKG_ROOT="$BUILD_DIR/root"
SCRIPTS_DIR="$BUILD_DIR/scripts"
OUT_DIR="./dist"

rm -rf "$BUILD_DIR"
mkdir -p "$PKG_ROOT" "$SCRIPTS_DIR" "$OUT_DIR"

# 1. Копируем файлы проекта в структуру корневой ФС роутера
# (Адаптируйте пути слева, если ваши файлы лежат в подпапке root/ или files/)
[ -d "./root" ] && cp -a ./root/* "$PKG_ROOT/"
[ -d "./htdocs" ] && mkdir -p "$PKG_ROOT/www" && cp -a ./htdocs/* "$PKG_ROOT/www/"
[ -d "./luasrc" ] && mkdir -p "$PKG_ROOT/usr/lib/lua/luci" && cp -a ./luasrc/* "$PKG_ROOT/usr/lib/lua/luci/"

# Если файлы лежат прямо в корне репозитория (как в install.sh):
[ -d "./etc" ] && cp -a ./etc "$PKG_ROOT/"
[ -d "./usr" ] && cp -a ./usr "$PKG_ROOT/"
[ -d "./www" ] && cp -a ./www "$PKG_ROOT/"

# Выставляем права на исполнение для скриптов внутри пакета
chmod -R 755 "$PKG_ROOT/etc/init.d/" 2>/dev/null || true
chmod -R 755 "$PKG_ROOT/etc/hotplug.d/" 2>/dev/null || true
chmod -R 755 "$PKG_ROOT/usr/bin/" 2>/dev/null || true

# 2. Генерируем скрипт post-install (выполняется сразу после установки .apk)
cat << 'EOF' > "$SCRIPTS_DIR/post-install"
#!/bin/sh
# Применяем права доступа LuCI и меню
rm -rf /tmp/luci-indexcache /tmp/luci-modulecache/* 2>/dev/null
/etc/init.d/rpcd restart 2>/dev/null

# Включаем и запускаем службу исключений
for svc in /etc/init.d/*zapret2*exclusion*; do
    if [ -x "$svc" ]; then
        "$svc" enable 2>/dev/null
        "$svc" restart 2>/dev/null
    fi
done

# Имитируем DHCP-события для уже подключенных устройств, чтобы авто-IoT сработал сразу
if [ -f /tmp/dhcp.leases ]; then
    for hp in /etc/hotplug.d/dhcp/*zapret2*; do
        if [ -x "$hp" ]; then
            awk '{print $2, $3, $4}' /tmp/dhcp.leases | while read mac ip host; do
                ACTION="add" MACADDR="$mac" IPADDR="$ip" HOSTNAME="$host" "$hp" 2>/dev/null
            done
        fi
    done
fi

exit 0
EOF
chmod 755 "$SCRIPTS_DIR/post-install"

# 3. Генерируем скрипт pre-deinstall (очистка правил при удалении пакета)
cat << 'EOF' > "$SCRIPTS_DIR/pre-deinstall"
#!/bin/sh
for svc in /etc/init.d/*zapret2*exclusion*; do
    if [ -x "$svc" ]; then
        "$svc" stop 2>/dev/null
        "$svc" disable 2>/dev/null
    fi
done
nft delete table inet zapret2_exclusions 2>/dev/null || true
exit 0
EOF
chmod 755 "$SCRIPTS_DIR/pre-deinstall"

# 4. Собираем .apk пакет через apk mkpkg
SIGN_OPT=""
[ -f "./private-key.pem" ] && SIGN_OPT="--sign ./private-key.pem"

apk mkpkg \
    --info "name:$PKG_NAME" \
    --info "version:$PKG_VER" \
    --info "arch:$PKG_ARCH" \
    --info "description:LuCI interface and auto-IoT exclusions for Zapret 2" \
    --info "license:MIT" \
    --script "post-install:$SCRIPTS_DIR/post-install" \
    --script "pre-deinstall:$SCRIPTS_DIR/pre-deinstall" \
    $SIGN_OPT \
    --files "$PKG_ROOT" \
    --output "$OUT_DIR/${PKG_NAME}-${PKG_VER}.apk"

echo "Сборка завершена: $OUT_DIR/${PKG_NAME}-${PKG_VER}.apk"

