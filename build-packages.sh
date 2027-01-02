#!/bin/sh
set -e

PKG_NAME="luci-app-zapret2-exclusions"
VERSION="${1:-2.5.0-r1}"
OUT_DIR="dist"
BUILD_DIR="/tmp/pkg_build"

rm -rf "$OUT_DIR" "$BUILD_DIR"
mkdir -p "$OUT_DIR" "$BUILD_DIR/root" "$BUILD_DIR/control"

# 1. Извлекаем файлы из install.sh во временную корневую папку пакета
sed -E "
  s|mkdir -p /|mkdir -p $BUILD_DIR/root/|g;
  s| > /| > $BUILD_DIR/root/|g;
  s|chmod ([0-9]+) /|chmod \1 $BUILD_DIR/root/|g;
  s|^for bin in .*|true|g;
  s|^nft list tables.*|true|g;
  s|^/etc/init\.d/.*|true|g;
  s|^rm -rf /tmp/.*|true|g;
  s|^if \[ ! -f /etc/config/.*|exit 0|g;
" install.sh > "$BUILD_DIR/extract.sh"

sh "$BUILD_DIR/extract.sh"

# 2. Скрипт настройки после установки (postinst)
cat << 'EOF' > "$BUILD_DIR/control/postinst"
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0

if [ ! -f /etc/config/zapret_exclusions ]; then
    printf "config exclusions 'config'\n\toption auto_iot '1'\n" > /etc/config/zapret_exclusions
fi

/etc/init.d/zapret2_exclusions enable >/dev/null 2>&1 || true
/etc/init.d/zapret2_exclusions start >/dev/null 2>&1 || true

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
exit 0
EOF
chmod 755 "$BUILD_DIR/control/postinst"

# 3. Скрипт очистки при удалении (prerm)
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

# 4. Генерируем ключ и собираем подписанный .APK (для OpenWrt 25+)
openssl ecparam -name prime256v1 -genkey -noout -out "$BUILD_DIR/private.pem"

apk mkpkg \
  --info "name:$PKG_NAME" \
  --info "version:$VERSION" \
  --info "description:LuCI interface for Zapret 2 device exclusions with IoT auto-detection" \
  --info "arch:noarch" \
  --info "license:MIT" \
  --info "url:https://github.com" \
  --files "$BUILD_DIR/root" \
  --script "post-install:$BUILD_DIR/control/postinst" \
  --script "pre-deinstall:$BUILD_DIR/control/prerm" \
  --sign "$BUILD_DIR/private.pem" \
  --output "$OUT_DIR/${PKG_NAME}-${VERSION}.apk"

# 5. Собираем .IPK (для OpenWrt 22.03 / 23.05 / 24.10)
cat << EOF > "$BUILD_DIR/control/control"
Package: $PKG_NAME
Version: $VERSION
Architecture: all
Maintainer: playrusboy
Section: luci
Priority: optional
Description: LuCI interface for Zapret 2 device exclusions with IoT auto-detection
EOF

echo "2.0" > "$BUILD_DIR/debian-binary"
tar -czf "$BUILD_DIR/control.tar.gz" -C "$BUILD_DIR/control" .
tar -czf "$BUILD_DIR/data.tar.gz" -C "$BUILD_DIR/root" .
tar -czf "$OUT_DIR/${PKG_NAME}_${VERSION}_all.ipk" -C "$BUILD_DIR" debian-binary control.tar.gz data.tar.gz

rm -rf "$BUILD_DIR"
ls -lh "$OUT_DIR/"

