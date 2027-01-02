#!/bin/sh
# Version: 2.5
set -e
for bin in nft uci awk logger grep sed; do command -v "$bin" >/dev/null 2>&1 || { echo "Нет: $bin"; exit 1; }; done
nft list tables >/dev/null 2>&1 || { echo "nftables не запущен"; exit 1; }
detect_zapret2_base() {
    [ -d "/opt/zapret2" ] && echo "/opt/zapret2" && return
    for f in /etc/init.d/zapret2 /etc/init.d/zapret; do
        [ -f "$f" ] && B=$(grep -E '^[[:space:]]*ZAPRET_BASE=' "$f" | head -n1 | cut -d'=' -f2 | tr -d '"'\'' ') && [ -d "$B" ] && echo "$B" && return
    done
    [ -d "/opt/zapret" ] && echo "/opt/zapret" && return
    echo "/opt/zapret2"
}
ZAPRET_BASE=$(detect_zapret2_base)
[ -d "$ZAPRET_BASE/init.d/openwrt/custom.d" ] && CUSTOM_DIR="$ZAPRET_BASE/init.d/openwrt/custom.d" || CUSTOM_DIR="$ZAPRET_BASE/custom.d"
mkdir -p "$CUSTOM_DIR" /etc/hotplug.d/dhcp /usr/share/ucitrack /usr/share/luci/menu.d /usr/share/rpcd/acl.d /www/luci-static/resources/view/zapret2_exclusions
[ -f /etc/config/zapret_exclusions ] || printf "config exclusions 'config'\n\toption auto_iot '1'\n" > /etc/config/zapret_exclusions
uci -q get zapret_exclusions.config.auto_iot >/dev/null 2>&1 || { uci set zapret_exclusions.config.auto_iot='1'; uci commit zapret_exclusions; }

cat << 'EOF' > /usr/bin/update-zapret2-exclusions.sh
#!/bin/sh
# Version: 2.5
TAG="zapret2-exclusions"

detect_zapret2_base() {
    [ -d "/opt/zapret2" ] && echo "/opt/zapret2" && return
    for init_f in /etc/init.d/zapret2 /etc/init.d/zapret; do
        if [ -f "$init_f" ]; then
            BASE_DIR=$(grep -E '^[[:space:]]*ZAPRET_BASE=' "$init_f" | head -n 1 | cut -d'=' -f2 | tr -d '"'\'' ')
            [ -n "$BASE_DIR" ] && [ -d "$BASE_DIR" ] && echo "$BASE_DIR" && return
        fi
    done
    [ -d "/opt/zapret" ] && echo "/opt/zapret" && return
    echo "/opt/zapret2"
}

ZAPRET_BASE=$(detect_zapret2_base)
[ -d "$ZAPRET_BASE/init.d/openwrt/custom.d" ] && CUSTOM_DIR="$ZAPRET_BASE/init.d/openwrt/custom.d" || CUSTOM_DIR="$ZAPRET_BASE/custom.d"
mkdir -p "$CUSTOM_DIR"
TARGET_SCRIPT="$CUSTOM_DIR/50-exclusions.sh"

DESYNC_MARK=""
for cfg in "$ZAPRET_BASE/config" /opt/zapret2/config /opt/zapret/config; do
    if [ -f "$cfg" ]; then
        MARK_VAL=$(sh -c '. "$1" >/dev/null 2>&1; printf "%s" "$DESYNC_MARK"' _ "$cfg" 2>/dev/null)
        echo "$MARK_VAL" | grep -Eq '^0x[0-9a-fA-F]{1,8}$' && [ "$MARK_VAL" != "0x0" ] && DESYNC_MARK="$MARK_VAL" && break
    fi
done
[ -z "$DESYNC_MARK" ] && DESYNC_MARK="0x40000000"

AUTO_IOT=$(uci -q get zapret_exclusions.config.auto_iot)
[ -z "$AUTO_IOT" ] && AUTO_IOT="1"
IOT_MACS=""

if [ "$AUTO_IOT" = "1" ]; then
    H1="xiaomi|miio|zhimi|yeelight|roborock|aqara|lumi|dreame|viomi"
    H2="tuya|ty-wr|techlife|aliosthings|lwip|wlan0|esp_|espressif"
    H3="sonoff|ewelink|shelly|tasmota|smart|plug|bulb|lamp|switch"
    H4="relay|sensor|vacuum|camera|ipc|broadlink|midea|haier|tapo"
    H5="yandex-presence|yandex-station|alice|kitfort|polaris|redmond"
    H6="tinkoff|sber|salute|zigbee|matter|homekit|kasa|meross|govee"
    H7="switchbot|lifx|netatmo|^[0-9]{7,12}$"
    HREG="${H1}|${H2}|${H3}|${H4}|${H5}|${H6}|${H7}"

    EX1="tv-station|android|iphone|ipad|ipod|galaxy|pixel|redmi-note"
    EX2="poco|oneplus|realme|honor|huawei-p|huawei-mate|windows|imac"
    EX3="desktop|laptop|macbook|komputer|pc-|playstation|xbox|nintendo"
    EXCLUDE_HREG="${EX1}|${EX2}|${EX3}|steamdeck"

    O1="80:64:7c|d8:c8:0c|e4:ae:e4|c4:82:e1|c0:f8:53|00:33:7a|b4:0e:cf"
    O2="f8:17:2d|e4:fe:43|5c:4e:ee|2c:cc:7a|60:3d:61|1c:ea:ac|cc:4d:75"
    O3="24:0a:c4|30:ae:a4|84:f3:eb|cc:50:e3|dc:4f:22|ec:fa:bc|5c:cf:7f"
    O4="a4:cf:12|b4:e6:2d|c4:4f:33|d8:f1:5b|48:3f:da|8c:aa:b5|94:b9:7e"
    O5="c8:c9:a3|e8:db:84|f4:cf:a2|10:d5:61|18:fe:34|2c:f4:32|3c:71:bf"
    O6="60:01:94|68:c6:3a|80:7d:3a|a0:20:a6|bc:dd:c2|d8:a0:1d|50:02:91"
    O7="7c:df:a1|34:86:5d|64:90:c1|7c:9e:bd|84:cc:a8|98:cd:ac|a8:03:2a"
    O8="ac:67:b2|b8:d6:1a|c8:2b:96|d4:8a:fc|e0:98:06|f0:08:d1|fc:f5:c4"
    O9="08:3a:f2|08:b6:1f|08:d1:f9|10:52:1c|10:97:bd|1c:9d:c2|24:4c:ab"
    O10="24:62:ab|24:6f:28|24:b2:de|24:d7:eb|2c:3a:e8|30:83:98|30:c6:f7"
    O11="34:85:18|34:94:54|34:ab:95|3c:61:05|40:22:d8|40:4c:ca|40:91:51"
    O12="40:f5:20|44:17:93|48:27:e2|48:55:19|48:e7:29|4c:11:ae|4c:75:25"
    O13="54:32:04|54:43:b2|58:bf:25|60:55:f9|64:b7:08|64:e8:33|68:67:25"
    O14="68:b6:b3|70:04:1d|70:b8:f6|78:21:84|78:e3:6d|7c:87:ce|80:64:6f"
    O15="84:0d:8e|84:f7:03|8c:4b:14|8c:ce:4e|90:38:0c|94:3c:c6|94:b5:55"
    O16="98:f4:ab|9c:9c:1f|a0:76:4e|a0:a3:b3|a0:b7:65|a4:e5:7c|ac:0b:fb"
    O17="b0:a7:32|b0:b2:1c|b4:8a:0a|b8:f0:09|bc:ff:4d|c0:49:ef|c4:5b:be"
    O18="c4:d8:d5|c4:dd:57|c8:f0:9e|cc:db:a7|d4:d4:da|d4:f9:8d|d8:13:2a"
    O19="d8:bc:38|d8:bf:c0|dc:54:75|e0:5a:1b|e0:e2:e6|e4:65:b8|e8:31:cd"
    O20="e8:68:e7|e8:9f:6d|ec:62:60|ec:64:c9|ec:94:cb|f0:9e:9e|f4:12:fa"
    O21="f4:65:0b|f8:b3:b7|fc:b4:67|10:5a:17|18:69:d8|1c:90:ff|24:62:76"
    O22="2c:d2:6b|38:1f:8d|44:23:7c|50:8a:06|68:57:2d|70:89:76|7c:f6:66"
    O23="84:e3:42|a0:92:08|ac:cf:85|b4:e8:42|bc:33:ac|c8:47:8c|d4:a6:51"
    O24="d8:1f:12|dc:03:98|e0:28:61|e8:70:72|f0:03:8c|f8:24:41|04:cf:8c"
    O25="28:6c:07|34:ce:00|54:48:e6|7c:49:eb|78:11:dc|64:90:c1|58:ea:fc"
    O26="50:ec:50|4c:63:71|3c:bd:3e|28:d1:27|14:f6:5a|0c:1d:af|00:9e:c8"
    O27="9c:99:a0|b0:4a:39|c4:0b:cb|d4:97:0b|f0:b4:29|f8:a4:5f|b0:c5:54"
    O28="00:17:88|ec:b5:fa|d0:73:d5|70:ee:50|00:04:4b|34:ea:34|78:0f:77"
    O29="a0:43:b0|c8:f7:42|24:df:a7|50:c7:bf|60:32:b1|68:ff:7b|98:da:c4"
    O30="b0:4e:26|b0:95:75|c0:06:c3|d8:0d:17|e8:48:b8|48:e1:e9|34:29:8f"
    O31="d4:12:43|e0:b9:4d|28:39:5e"
    OREG="^(${O1}|${O2}|${O3}|${O4}|${O5}|${O6}|${O7}|${O8}|${O9}|${O10}|${O11}|${O12}|${O13}|${O14}|${O15}|${O16}|${O17}|${O18}|${O19}|${O20}|${O21}|${O22}|${O23}|${O24}|${O25}|${O26}|${O27}|${O28}|${O29}|${O30}|${O31})"
    RAW_L=""
    if [ -f /tmp/dhcp.leases ]; then
        RAW_L=$(awk '{print tolower($2) " " tolower($4)}' /tmp/dhcp.leases | while read -r m h; do
            echo "$m" | grep -Eq '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || continue
            [ "$m" = "00:00:00:00:00:00" ] && continue
            echo "$h" | grep -Eq "$EXCLUDE_HREG" && continue
            if echo "$h" | grep -Eq "$HREG" || echo "$m" | grep -Eq "$OREG"; then
                echo "$m"
            fi
        done)
    fi

    RAW_S=$(uci show dhcp 2>/dev/null | awk -F'=' '/\.mac=/{i=$1;sub(/\.mac$/,"",i);gsub(/'\''/,"",$2);m[i]=tolower($2)} /\.name=/{i=$1;sub(/\.name$/,"",i);gsub(/'\''/,"",$2);n[i]=tolower($2)} END{for(i in m){split(m[i],a," ");for(k in a)print a[k]" "n[i]}}' | while read -r m h; do
        echo "$m" | grep -Eq '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || continue
        echo "$h" | grep -Eq "$EXCLUDE_HREG" && continue
        if echo "$h" | grep -Eq "$HREG" || echo "$m" | grep -Eq "$OREG"; then
            echo "$m"
        fi
    done)

    IOT_MACS=$(printf "%s\n%s\n" "$RAW_L" "$RAW_S" | sort -u | tr '\n' ' ')
fi

printf "%s\n" "$IOT_MACS" | tr ' ' '\n' | grep -E '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' > /tmp/zapret2_iot_detected.list || true
IGNORE_IOT=$(uci -q get zapret_exclusions.config.ignore_iot_mac | tr 'A-F' 'a-f')
FILTERED_IOT=""
for m in $IOT_MACS; do
    skip=0; for ig in $IGNORE_IOT; do [ "$m" = "$ig" ] && skip=1 && break; done
    [ "$skip" -eq 0 ] && FILTERED_IOT="$FILTERED_IOT $m"
done

ALL_MACS=$(printf "%s %s %s" "$(uci -q get zapret_exclusions.config.mac)" "$(uci -q get zapret_exclusions.config.device_mac)" "$FILTERED_IOT" | tr 'A-F' 'a-f' | tr ' ' '\n' | grep -E '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' | grep -v '^00:00:00:00:00:00$' | sort -u)
RAW_IPS=$(printf "%s %s" "$(uci -q get zapret_exclusions.config.ip)" "$(uci -q get zapret_exclusions.config.device_ip)")
ALL_IPV4=$(echo "$RAW_IPS" | tr ' ' '\n' | grep -E '^([0-9]{1,3}\.){3}[0-9]{1,3}(/[0-9]{1,2})?$' | sort -u)
ALL_IPV6=$(echo "$RAW_IPS" | tr 'A-F' 'a-f' | awk '{for(i=1;i<=NF;i++) if($i~/^[0-9a-f:]+:[0-9a-f:]+(\/[0-9]{1,3})?$/ && $i!~/:::/ && split($i,z,"::")<=2){n=split($i,m,"/");if(n==1||(n==2&&m[2]<=128))print $i}}' | sort -u)

if [ -n "$ALL_MACS" ] || [ -n "$ALL_IPV4" ] || [ -n "$ALL_IPV6" ]; then
    F_MACS=$(echo "$ALL_MACS" | awk 'NF{printf "%s%s",(c++>0?", ":""),$0}')
    F_IPV4=$(echo "$ALL_IPV4" | awk 'NF{printf "%s%s",(c++>0?", ":""),$0}')
    F_IPV6=$(echo "$ALL_IPV6" | awk 'NF{printf "%s%s",(c++>0?", ":""),$0}')
    cat << SCRIPT_EOF > "$TARGET_SCRIPT"
#!/bin/sh
zapret_custom_firewall_nft_flush() { nft list table inet zapret2_exclusions >/dev/null 2>&1 && nft delete table inet zapret2_exclusions 2>/dev/null || true; }
zapret_custom_firewall_nft() {
    local DESYNC_MARK="$DESYNC_MARK" EXCEPT_MAC='$F_MACS' EXCEPT_IPV4='$F_IPV4' EXCEPT_IPV6='$F_IPV6' TMP="/tmp/zapret2_exclusions.nft" ERR=""
    {
        echo "table inet zapret2_exclusions {"
        echo "    chain prerouting {"
        echo "        type filter hook prerouting priority -450; policy accept;"
        [ -n "\$EXCEPT_MAC" ] && echo "        ether saddr { \$EXCEPT_MAC } counter meta mark set meta mark | \$DESYNC_MARK"
        [ -n "\$EXCEPT_IPV4" ] && echo "        ip saddr { \$EXCEPT_IPV4 } counter meta mark set meta mark | \$DESYNC_MARK"
        [ -n "\$EXCEPT_IPV6" ] && echo "        ip6 saddr { \$EXCEPT_IPV6 } counter meta mark set meta mark | \$DESYNC_MARK"
        echo "    }"
        echo "}"
    } > "\$TMP"
    ERR=\$(nft -c -f "\$TMP" 2>&1) || { logger -t zapret2-exclusions "ERROR: \$ERR"; rm -f "\$TMP"; return 1; }
    if nft list table inet zapret2_exclusions >/dev/null 2>&1; then
        ERR=\$({ echo "flush table inet zapret2_exclusions"; cat "\$TMP"; } | nft -f - 2>&1) || { logger -t zapret2-exclusions "ERROR: \$ERR"; rm -f "\$TMP"; return 1; }
    else
        ERR=\$(nft -f "\$TMP" 2>&1) || { logger -t zapret2-exclusions "ERROR: \$ERR"; rm -f "\$TMP"; return 1; }
    fi
    rm -f "\$TMP"
    logger -t zapret2-exclusions "OK: rules applied (mark=\$DESYNC_MARK, auto_iot=$AUTO_IOT)"
}
case "\$(basename "\$0")" in 50-exclusions.sh) zapret_custom_firewall_nft ;; esac
SCRIPT_EOF
    chmod +x "$TARGET_SCRIPT" && "$TARGET_SCRIPT"
else
    rm -f "$TARGET_SCRIPT"
    nft list table inet zapret2_exclusions >/dev/null 2>&1 && nft delete table inet zapret2_exclusions 2>/dev/null || true
    logger -t "$TAG" "OK: exclusions list is empty"
fi


EOF
chmod +x /usr/bin/update-zapret2-exclusions.sh

cat << 'EOF' > /www/luci-static/resources/view/zapret2_exclusions/exclusions.js
'use strict';
'require view';
'require form';
'require fs';
'require uci';

return view.extend({
load: function() {
return Promise.all([
uci.load('zapret_exclusions'),
uci.load('dhcp'),
L.resolveDefault(fs.read('/tmp/dhcp.leases'), ''),
L.resolveDefault(fs.exec('/usr/sbin/nft', ['list', 'table', 'inet', 'zapret2_exclusions']), { code: 1, stdout: '' }),
L.resolveDefault(fs.exec('/sbin/logread', ['-e', 'zapret2-exclusions']), { code: 1, stdout: '' }),
L.resolveDefault(fs.read('/tmp/zapret2_iot_detected.list'), '')
]);
},
render: function(data) {
var leasesRaw = (data[2] || '').trim().split('\n'), devicesByMac = {}, devicesWithoutMac = [];
var nftOut = (data[3] && data[3].code === 0) ? data[3].stdout.trim() : '';
var logLines = (data[4] && data[4].stdout) ? data[4].stdout.trim().split('\n') : [];
var lastLog = logLines.length > 0 ? logLines[logLines.length - 1] : '';
var detectedIotMacs = (data[5] || '').trim().split('\n').map(function(x) { return x.trim().toUpperCase(); }).filter(Boolean);

uci.sections('dhcp', 'host', function(s) {
var macs = Array.isArray(s.mac) ? s.mac : (s.mac ? String(s.mac).trim().split(/\s+/) : []);
if (macs.length > 0) {
macs.forEach(function(m) {
var normMac = m.toUpperCase();
if (normMac) devicesByMac[normMac] = { mac: normMac, ip: s.ip || '', name: s.name || 'Статическое устройство' };
});
} else if (s.ip) {
devicesWithoutMac.push({ mac: '', ip: s.ip, name: s.name || 'Статический IP' });
}
});
leasesRaw.forEach(function(line) {
var parts = line.trim().split(/\s+/);
if (parts.length >= 3) {
var mac = parts[1].toUpperCase(), ip = parts[2], name = (parts[3] && parts[3] !== '*') ? parts[3] : '';
if (!mac || mac === '00:00:00:00:00:00') return;
if (!devicesByMac[mac]) devicesByMac[mac] = { mac: mac, ip: ip, name: name || 'Неизвестное устройство' };
else {
if (ip) devicesByMac[mac].ip = ip;
if (name && (devicesByMac[mac].name === 'Статическое устройство' || devicesByMac[mac].name === 'Неизвестное устройство')) devicesByMac[mac].name = name;
}
}
});
var devices = Object.values(devicesByMac).concat(devicesWithoutMac).sort(function(a, b) {
if (a.ip && b.ip) {
var pa = a.ip.split('.').map(Number), pb = b.ip.split('.').map(Number);
for (var i = 0; i < 4; i++) if (pa[i] !== pb[i]) return pa[i] - pb[i];
} else if (a.ip) return -1; else if (b.ip) return 1;
return (a.name || a.mac).localeCompare(b.name || b.mac);
});
var rawMacList = uci.get('zapret_exclusions', 'config', 'device_mac') || [];
var selectedMacs = (Array.isArray(rawMacList) ? rawMacList : (rawMacList ? String(rawMacList).split(/\s+/) : [])).map(function(m) { return m.toUpperCase(); });
var rawIpList = uci.get('zapret_exclusions', 'config', 'device_ip') || [];
var selectedIps = Array.isArray(rawIpList) ? rawIpList : (rawIpList ? String(rawIpList).split(/\s+/) : []);
var rawIgnoreIot = uci.get('zapret_exclusions', 'config', 'ignore_iot_mac') || [];
var ignoredIotMacs = (Array.isArray(rawIgnoreIot) ? rawIgnoreIot : (rawIgnoreIot ? String(rawIgnoreIot).split(/\s+/) : [])).map(function(m) { return m.toUpperCase(); });
var autoIotEnabled = (uci.get('zapret_exclusions', 'config', 'auto_iot') || '1') === '1';

var m = new form.Map('zapret_exclusions', _('Исключения устройств для Zapret 2'), _('Включите переключатели слева от устройств, трафик которых должен идти в обход Zapret 2 (фильтрация по MAC-адресу).'));
var st = m.section(form.NamedSection, 'config', 'exclusions', _('Статус работы и автопоиск IoT'));
st.anonymous = true;

var stInfo = st.option(form.DummyValue, '_status');
stInfo.rawhtml = true;
stInfo.cfgvalue = function() {
var badge = nftOut
? '<span style="color:#22c55e;font-weight:bold;">● Активно (таблица inet zapret2_exclusions загружена)</span>'
: '<span style="color:#94a3b8;font-weight:bold;">○ Не активно (список исключений пуст или правила не применены)</span>';
var errHtml = (lastLog && lastLog.indexOf('ERROR:') !== -1)
? '<div style="margin-top:6px;padding:6px 10px;border-radius:6px;background:rgba(239,68,68,0.15);color:#ef4444;font-size:12px;">' + lastLog + '</div>'
: (lastLog ? '<div style="margin-top:4px;font-size:11px;opacity:0.75;">Лог: ' + lastLog + '</div>' : '');
var rulesHtml = nftOut
? '<details style="margin-top:6px;"><summary style="cursor:pointer;font-size:12px;opacity:0.85;">Показать активные правила и счётчики пакетов nftables</summary><pre style="margin-top:6px;padding:8px;border-radius:6px;background:rgba(0,0,0,0.2);font-size:11px;overflow-x:auto;">' + nftOut + '</pre></details>'
: '';
return badge + errHtml + rulesHtml;
};

var autoIotOpt = st.option(form.Flag, 'auto_iot', _('Автоматически исключать IoT-устройства'), _('Автоматически определять умные устройства (Xiaomi, Tuya, ESP, Яндекс и др.) по имени и MAC-префиксу.'));
autoIotOpt.default = '1';
autoIotOpt.rmempty = false;
		autoIotOpt.write = function(section_id, formvalue) {
			uci.set('zapret_exclusions', section_id, 'auto_iot', formvalue);
			if (formvalue === '0') {
				uci.unset('zapret_exclusions', section_id, 'ignore_iot_mac');
			}
		};

var s = m.section(form.NamedSection, 'config', 'exclusions', _('Устройства в локальной сети'));
s.anonymous = true;

if (devices.length === 0) {
var empty = s.option(form.DummyValue, '_empty'); empty.rawhtml = true;
empty.cfgvalue = function() { return '<div class="cbi-value-description">' + _('Активных или статических устройств DHCP не найдено.') + '</div>'; };
} else {
devices.forEach(function(dev) {
var useMac = Boolean(dev.mac), idVal = useMac ? dev.mac : dev.ip, optName = 'dev_' + idVal.replace(/[:.]/g, '_');
var isAutoIot = useMac && autoIotEnabled && (detectedIotMacs.indexOf(dev.mac) !== -1);
var isIgnoredIot = useMac && (ignoredIotMacs.indexOf(dev.mac) !== -1);
var titleText = dev.ip ? (dev.name + ' (' + dev.ip + ')') : dev.name;
var descText = useMac ? ('MAC: ' + dev.mac + (isAutoIot && !isIgnoredIot ? ' • [IoT авто]' : '')) : _('Только IP (MAC не задан)');

var flag = s.option(form.Flag, optName, titleText, descText);
flag.rmempty = true;
flag.cfgvalue = function() {
if (useMac) {
if (selectedMacs.indexOf(dev.mac) !== -1 || (dev.ip && selectedIps.indexOf(dev.ip) !== -1)) return '1';
if (isAutoIot && !isIgnoredIot) return '1';
return '0';
}
return selectedIps.indexOf(dev.ip) !== -1 ? '1' : '0';
};
flag.write = function(section_id, formvalue) {
if (useMac) {
var idx = selectedMacs.indexOf(dev.mac), igIdx = ignoredIotMacs.indexOf(dev.mac);
if (formvalue === '1') {
if (igIdx !== -1) ignoredIotMacs.splice(igIdx, 1);
if (!isAutoIot && idx === -1) selectedMacs.push(dev.mac);
} else {
if (idx !== -1) selectedMacs.splice(idx, 1);
							if (uci.get('zapret_exclusions', 'config', 'auto_iot') !== '0' && isAutoIot && igIdx === -1) ignoredIotMacs.push(dev.mac);
}
selectedMacs.length > 0 ? uci.set('zapret_exclusions', 'config', 'device_mac', selectedMacs) : uci.unset('zapret_exclusions', 'config', 'device_mac');
ignoredIotMacs.length > 0 ? uci.set('zapret_exclusions', 'config', 'ignore_iot_mac', ignoredIotMacs) : uci.unset('zapret_exclusions', 'config', 'ignore_iot_mac');
if (dev.ip) {
var ipIdx = selectedIps.indexOf(dev.ip);
if (ipIdx !== -1) { selectedIps.splice(ipIdx, 1); selectedIps.length > 0 ? uci.set('zapret_exclusions', 'config', 'device_ip', selectedIps) : uci.unset('zapret_exclusions', 'config', 'device_ip'); }
}
} else {
var ipIdxOnly = selectedIps.indexOf(dev.ip);
if (formvalue === '1' && ipIdxOnly === -1) selectedIps.push(dev.ip); else if (formvalue !== '1' && ipIdxOnly !== -1) selectedIps.splice(ipIdxOnly, 1);
selectedIps.length > 0 ? uci.set('zapret_exclusions', 'config', 'device_ip', selectedIps) : uci.unset('zapret_exclusions', 'config', 'device_ip');
}
};
flag.remove = function() {
if (useMac) {
var idx = selectedMacs.indexOf(dev.mac);
if (idx !== -1) selectedMacs.splice(idx, 1);
selectedMacs.length > 0 ? uci.set('zapret_exclusions', 'config', 'device_mac', selectedMacs) : uci.unset('zapret_exclusions', 'config', 'device_mac');
if (isAutoIot) {
var igIdx = ignoredIotMacs.indexOf(dev.mac);
if (igIdx === -1) ignoredIotMacs.push(dev.mac);
uci.set('zapret_exclusions', 'config', 'ignore_iot_mac', ignoredIotMacs);
}
}
if (dev.ip) { var ipIdx = selectedIps.indexOf(dev.ip); if (ipIdx !== -1) selectedIps.splice(ipIdx, 1); selectedIps.length > 0 ? uci.set('zapret_exclusions', 'config', 'device_ip', selectedIps) : uci.unset('zapret_exclusions', 'config', 'device_ip'); }
};
});
}

s = m.section(form.NamedSection, 'config', 'exclusions', _('Дополнительные исключения (вручную)'));
s.anonymous = true;
var oMac = s.option(form.DynamicList, 'mac', _('Список MAC-адресов')); oMac.datatype = 'macaddr'; oMac.placeholder = 'AA:BB:CC:DD:EE:FF';
var oIp = s.option(form.DynamicList, 'ip', _('Список IPv4 / IPv6 адресов или подсетей')); oIp.datatype = 'ipaddr'; oIp.placeholder = '192.168.1.50 или 2001:db8::/64';

return m.render().then(function(mapEl) {
var style = E('style', {}, [
'#z2-devices-grid .cbi-section-node { display: grid !important; grid-template-columns: repeat(auto-fill, minmax(360px, 1fr)) !important; gap: 10px 14px !important; }',
'#z2-devices-grid .cbi-section-node > .cbi-value { display: flex !important; flex-direction: row !important; flex-wrap: nowrap !important; align-items: center !important; justify-content: flex-start !important; margin: 0 !important; padding: 10px 14px !important; border: 1px solid rgba(128,128,128,0.25) !important; border-radius: 8px !important; background: rgba(128,128,128,0.05) !important; box-sizing: border-box !important; min-width: 0 !important; }',
'#z2-devices-grid .cbi-section-node > .cbi-value::before, #z2-devices-grid .cbi-section-node > .cbi-value::after { display: none !important; }',
'#z2-devices-grid .cbi-section-node > .cbi-value > .cbi-value-field { order: -1 !important; float: none !important; flex: 0 0 auto !important; width: auto !important; margin: 0 12px 0 0 !important; padding: 0 !important; display: flex !important; align-items: center !important; }',
'#z2-devices-grid .cbi-section-node > .cbi-value > .cbi-value-title { order: 1 !important; float: none !important; flex: 1 1 auto !important; width: auto !important; min-width: 0 !important; max-width: none !important; text-align: left !important; padding: 0 !important; margin: 0 !important; line-height: 1.35 !important; font-size: 13px !important; overflow-wrap: anywhere !important; word-break: break-word !important; }',
'#z2-devices-grid .cbi-section-node > .cbi-value .cbi-value-description { display: block !important; margin-top: 3px !important; font-size: 11px !important; opacity: 0.75 !important; white-space: nowrap !important; overflow: hidden !important; text-overflow: ellipsis !important; }'
].join('\n'));
var sections = mapEl.querySelectorAll('.cbi-section');
if (sections.length > 1) sections[1].id = 'z2-devices-grid';
mapEl.appendChild(style);
return mapEl;
});
}
});


EOF
printf '#!/bin/sh\n[ "$ACTION" = "add" ] || [ "$ACTION" = "update" ] || exit 0\n[ "$(uci -q get zapret_exclusions.config.auto_iot)" = "1" ] && /usr/bin/update-zapret2-exclusions.sh >/dev/null 2>&1 &\n' > /etc/hotplug.d/dhcp/99-zapret2-iot
chmod +x /etc/hotplug.d/dhcp/99-zapret2-iot
printf '#!/bin/sh /etc/rc.common\nSTART=99\nUSE_PROCD=1\nstart_service() { /usr/bin/update-zapret2-exclusions.sh; }\nreload_service() { /usr/bin/update-zapret2-exclusions.sh; }\nservice_triggers() { procd_add_reload_trigger "zapret_exclusions"; }\n' > /etc/init.d/zapret2_exclusions
chmod +x /etc/init.d/zapret2_exclusions
echo '{"config":"zapret_exclusions","init":"zapret2_exclusions"}' > /usr/share/ucitrack/luci-app-zapret2-exclusions.json
echo '{"admin/services/zapret_exclusions":{"title":"Исключения Zapret 2","order":90,"action":{"type":"view","path":"zapret2_exclusions/exclusions"},"depends":{"acl":["luci-app-zapret2-exclusions"],"uci":{"zapret_exclusions":true}}}}' > /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json
echo '{"luci-app-zapret2-exclusions":{"description":"Access to Zapret 2 device exclusions","read":{"uci":["zapret_exclusions","dhcp"],"file":{"/tmp/dhcp.leases":["read"],"/tmp/zapret2_iot_detected.list":["read"],"/usr/bin/update-zapret2-exclusions.sh":["exec"],"/usr/sbin/nft":["exec"],"/sbin/logread":["exec"]}},"write":{"uci":["zapret_exclusions"],"file":{"/usr/bin/update-zapret2-exclusions.sh":["exec"]}}}}' > /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json
for item in /etc/config/zapret_exclusions /etc/init.d/zapret2_exclusions /etc/hotplug.d/dhcp/99-zapret2-iot /usr/bin/update-zapret2-exclusions.sh /usr/share/ucitrack/luci-app-zapret2-exclusions.json /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json /www/luci-static/resources/view/zapret2_exclusions/ "$CUSTOM_DIR/50-exclusions.sh"; do
    grep -qF "$item" /etc/sysupgrade.conf 2>/dev/null || echo "$item" >> /etc/sysupgrade.conf
done
/etc/init.d/zapret2_exclusions enable
/etc/init.d/zapret2_exclusions start
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd reload 2>/dev/null || /etc/init.d/rpcd restart
echo "Готово! Обновите страницу LuCI (Ctrl+F5)."
