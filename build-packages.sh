#!/bin/sh
set -e

VERSION="${1:-2.5.0-r1}"
OUT_DIR="dist"

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

build_variant() {
    local PKG_NAME="$1"
    local SRC_SCRIPT="$2"
    local DESC="$3"
    local DEFAULT_IOT="$4"
    local BUILD_DIR="/tmp/pkg_build_${PKG_NAME}"

    rm -rf "$BUILD_DIR"
    mkdir -p "$BUILD_DIR/root" "$BUILD_DIR/control" "$BUILD_DIR/bin"

    # 1. Заранее создаем все директории пакета и заглушки для утилит роутера
    mkdir -p "$BUILD_DIR/root/etc/config" \
             "$BUILD_DIR/root/etc/hotplug.d/dhcp" \
             "$BUILD_DIR/root/etc/init.d" \
             "$BUILD_DIR/root/usr/bin" \
             "$BUILD_DIR/root/usr/share/ucitrack" \
             "$BUILD_DIR/root/usr/share/luci/menu.d" \
             "$BUILD_DIR/root/usr/share/rpcd/acl.d" \
             "$BUILD_DIR/root/www/luci-static/resources/view/zapret2_exclusions"

    touch "$BUILD_DIR/root/etc/sysupgrade.conf"

    printf '#!/bin/sh\nexit 0\n' > "$BUILD_DIR/bin/uci"
    printf '#!/bin/sh\nexit 0\n' > "$BUILD_DIR/bin/nft"
    printf '#!/bin/sh\nexit 0\n' > "$BUILD_DIR/bin/logger"
    chmod +x "$BUILD_DIR/bin/"*

    # 2. Извлекаем файлы из исходного скрипта во временную корневую папку пакета
    sed -E "
      s| /etc/| $BUILD_DIR/root/etc/|g;
      s| /usr/| $BUILD_DIR/root/usr/|g;
      s| /www/| $BUILD_DIR/root/www/|g;
      s|>/etc/|>$BUILD_DIR/root/etc/|g;
      s|>/usr/|>$BUILD_DIR/root/usr/|g;
      s|>/www/|>$BUILD_DIR/root/www/|g;
      s|mkdir -p /|mkdir -p $BUILD_DIR/root/|g;
      s|\"/etc/|\"$BUILD_DIR/root/etc/|g;
      s|\"/usr/|\"$BUILD_DIR/root/usr/|g;
      s|\"/www/|\"$BUILD_DIR/root/www/|g;
      s|^($BUILD_DIR/root)?/etc/init\.d/.*|true|g;
      s|^rm -rf /tmp/luci-.*|true|g;
    " "$SRC_SCRIPT" > "$BUILD_DIR/extract.sh"

    PATH="$BUILD_DIR/bin:$PATH" sh "$BUILD_DIR/extract.sh"

    # Удаляем временные файлы из образа пакета
    rm -f "$BUILD_DIR/root/etc/config/zapret_exclusions" \
          "$BUILD_DIR/root/etc/sysupgrade.conf"
    rmdir "$BUILD_DIR/root/etc/config" 2>/dev/null || true
    rmdir "$BUILD_DIR/root/etc/hotplug.d/dhcp" 2>/dev/null || true
    rmdir "$BUILD_DIR/root/etc/hotplug.d" 2>/dev/null || true

    # 3. Скрипт настройки после установки (postinst)
    cat << EOF > "$BUILD_DIR/control/postinst"
#!/bin/sh
[ -n "\${IPKG_INSTROOT}" ] && exit 0

if [ ! -f /etc/config/zapret_exclusions ]; then
    printf "config exclusions 'config'\n\toption auto_iot '${DEFAULT_IOT}'\n" > /etc/config/zapret_exclusions
fi

/etc/init.d/zapret2_exclusions enable >/dev/null 2>&1 || true
/etc/init.d/zapret2_exclusions start >/dev/null 2>&1 || true

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
exit 0
EOF
    chmod 755 "$BUILD_DIR/control/postinst"

    # 4. Скрипт очистки при удалении (prerm)
    cat << 'EOF' > "$BUILD_DIR/control/prerm"
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0

/etc/init.d/zapret2_exclusions disable >/dev/null 2>&1 || true
nft delete table inet zapret2_exclusions >/dev/null 2>&1 || true
rm -f /opt/zapret2/init.d/openwrt/custom.d/50-exclusions.sh \
      /opt/zapret2/custom.d/50-exclusions.sh \
      /opt/zapret/init.d/openwrt/custom.d/50-exclusions.sh \
      /opt/zapret/custom.d/50-exclusions.sh \
      /tmp/zapret2_iot_detected.list
exit 0
EOF
    chmod 755 "$BUILD_DIR/control/prerm"

    # 5. Генерируем ключ и собираем подписанный .APK (для OpenWrt 25+)
    openssl ecparam -name prime256v1 -genkey -noout -out "$BUILD_DIR/private.pem"

    apk mkpkg \
      --info "name:$PKG_NAME" \
      --info "version:$VERSION" \
      --info "description:$DESC" \
      --info "arch:noarch" \
      --info "license:MIT" \
      --info "url:https://github.com" \
      --files "$BUILD_DIR/root" \
      --script "post-install:$BUILD_DIR/control/postinst" \
      --script "pre-deinstall:$BUILD_DIR/control/prerm" \
      --sign "$BUILD_DIR/private.pem" \
      --output "$OUT_DIR/${PKG_NAME}-${VERSION}.apk"

    # 6. Собираем .IPK (для OpenWrt 22.03 / 23.05 / 24.10)
    cat << EOF > "$BUILD_DIR/control/control"
Package: $PKG_NAME
Version: $VERSION
Architecture: all
Maintainer: playrusboy
Section: luci
Priority: optional
Description: $DESC
EOF

    echo "2.0" > "$BUILD_DIR/debian-binary"
    tar -czf "$BUILD_DIR/control.tar.gz" -C "$BUILD_DIR/control" .
    tar -czf "$BUILD_DIR/data.tar.gz" -C "$BUILD_DIR/root" .
    tar -czf "$OUT_DIR/${PKG_NAME}_${VERSION}_all.ipk" -C "$BUILD_DIR" debian-binary control.tar.gz data.tar.gz

    rm -rf "$BUILD_DIR"
}

# Собираем полную версию (с авто-IoT)
build_variant \
    "luci-app-zapret2-exclusions" \
    "install.sh" \
    "LuCI interface for Zapret 2 device exclusions with IoT auto-detection" \
    "1"

# Собираем облегченную версию (Lite)
build_variant \
    "luci-app-zapret2-exclusions-lite" \
    "install-lite.sh" \
    "LuCI interface for Zapret 2 device exclusions (Lite version without auto-IoT)" \
    "0"

ls -lh "$OUT_DIR/"

