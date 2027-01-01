#!/bin/sh

set -e

for bin in nft uci awk logger; do
    if ! command -v "$bin" >/dev/null 2>&1; then
        echo "Ошибка: не найдена обязательная утилита '$bin'"
        exit 1
    fi
done

detect_zapret2_base() {
    if [ -d "/opt/zapret2" ]; then
        echo "/opt/zapret2"
        return
    fi
    if [ -f "/etc/init.d/zapret2" ]; then
        BASE_DIR=$(grep -E '^[[:space:]]*ZAPRET_BASE=' /etc/init.d/zapret2 | head -n 1 | cut -d'=' -f2 | tr -d '"'\'' ')
        if [ -n "$BASE_DIR" ] && [ -d "$BASE_DIR" ]; then
            echo "$BASE_DIR"
            return
        fi
    fi
    if [ -d "/opt/zapret" ]; then
        echo "/opt/zapret"
        return
    fi
    echo "/opt/zapret2"
}

ZAPRET_BASE=$(detect_zapret2_base)
if [ -d "$ZAPRET_BASE/init.d/openwrt/custom.d" ] || [ -d "$ZAPRET_BASE/init.d/openwrt" ]; then
    CUSTOM_DIR="$ZAPRET_BASE/init.d/openwrt/custom.d"
else
    CUSTOM_DIR="$ZAPRET_BASE/custom.d"
fi

echo "1. Каталог Zapret: $ZAPRET_BASE (хуки: $CUSTOM_DIR)"
mkdir -p "$CUSTOM_DIR"

echo "2. Проверка конфигурации UCI..."
if [ -f /etc/config/zapret_exclusions ]; then
    cp -f /etc/config/zapret_exclusions /tmp/zapret_exclusions.bak
else
    printf "config exclusions 'config'\n" > /etc/config/zapret_exclusions
fi

# Удаляем устаревший дублирующий include из fw4, если оставался от прошлых версий
if uci -q get firewall.zapret2_exclusions >/dev/null 2>&1; then
    uci delete firewall.zapret2_exclusions
    uci commit firewall
fi

echo "3. Создание генератора правил (v2.2)..."
cat << 'EOF' > /usr/bin/update-zapret2-exclusions.sh
#!/bin/sh

TAG="zapret2-exclusions"

if [ -d "/opt/zapret2" ]; then
    ZAPRET_BASE="/opt/zapret2"
elif [ -f "/etc/init.d/zapret2" ]; then
    BASE_DIR=$(grep -E '^[[:space:]]*ZAPRET_BASE=' /etc/init.d/zapret2 | head -n 1 | cut -d'=' -f2 | tr -d '"'\'' ')
    ZAPRET_BASE="${BASE_DIR:-/opt/zapret2}"
elif [ -d "/opt/zapret" ]; then
    ZAPRET_BASE="/opt/zapret"
else
    ZAPRET_BASE="/opt/zapret2"
fi

if [ -d "$ZAPRET_BASE/init.d/openwrt/custom.d" ] || [ -d "$ZAPRET_BASE/init.d/openwrt" ]; then
    CUSTOM_DIR="$ZAPRET_BASE/init.d/openwrt/custom.d"
else
    CUSTOM_DIR="$ZAPRET_BASE/custom.d"
fi

mkdir -p "$CUSTOM_DIR"
TARGET_SCRIPT="$CUSTOM_DIR/50-exclusions.sh"

# Нативное извлечение DESYNC_MARK из shell-конфигурации Zapret
DESYNC_MARK=""
for cfg in "$ZAPRET_BASE/config" /opt/zapret2/config /opt/zapret/config; do
    if [ -f "$cfg" ]; then
        MARK_VAL=$(sh -c '. "$1" >/dev/null 2>&1; printf "%s" "$DESYNC_MARK"' _ "$cfg" 2>/dev/null)
        case "$MARK_VAL" in 0x[0-9a-fA-F]*) DESYNC_MARK="$MARK_VAL"; break ;; esac
    fi
done
[ -z "$DESYNC_MARK" ] && DESYNC_MARK="0x40000000"

# Строгая валидация MAC, IPv4 и IPv6
ALL_MACS=$(printf "%s %s" "$(uci -q get zapret_exclusions.config.mac)" "$(uci -q get zapret_exclusions.config.device_mac)" | tr 'A-F' 'a-f' | awk '{
    for(i=1;i<=NF;i++) if ($i ~ /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/) print $i
}' | sort -u)

RAW_IPS=$(printf "%s %s" "$(uci -q get zapret_exclusions.config.ip)" "$(uci -q get zapret_exclusions.config.device_ip)")

ALL_IPV4=$(echo "$RAW_IPS" | awk '{
    for(i=1;i<=NF;i++) {
        if ($i ~ /^([0-9]{1,3}\.){3}[0-9]{1,3}(\/([0-9]|[1-2][0-9]|3[0-2]))?$/) {
            split($i, a, "[./]")
            if (a[1]<=255 && a[2]<=255 && a[3]<=255 && a[4]<=255) print $i
        }
    }
}' | sort -u)

ALL_IPV6=$(echo "$RAW_IPS" | tr 'A-F' 'a-f' | awk '{
    for(i=1;i<=NF;i++) {
        if ($i ~ /^[0-9a-f:]+:[0-9a-f:]+(\/([0-9]|[1-9][0-9]|1[0-1][0-9]|12[0-8]))?$/) print $i
    }
}' | sort -u)

if [ -n "$ALL_MACS" ] || [ -n "$ALL_IPV4" ] || [ -n "$ALL_IPV6" ]; then
    FORMATTED_MACS=$(echo "$ALL_MACS" | awk 'NF{printf "%s%s", (c++>0?", ":""), $0}')
    FORMATTED_IPV4=$(echo "$ALL_IPV4" | awk 'NF{printf "%s%s", (c++>0?", ":""), $0}')
    FORMATTED_IPV6=$(echo "$ALL_IPV6" | awk 'NF{printf "%s%s", (c++>0?", ":""), $0}')

    cat << SCRIPT_EOF > "$TARGET_SCRIPT"
#!/bin/sh
# Zapret 2 Exclusions Hook (managed by luci-app-zapret2-exclusions)

zapret_custom_firewall_nft_flush() {
    nft list table inet zapret2_exclusions >/dev/null 2>&1 && nft delete table inet zapret2_exclusions 2>/dev/null
}

zapret_custom_firewall_nft() {
    local DESYNC_MARK="$DESYNC_MARK"
    local EXCEPT_MAC='${FORMATTED_MACS}'
    local EXCEPT_IPV4='${FORMATTED_IPV4}'
    local EXCEPT_IPV6='${FORMATTED_IPV6}'
    local TMP_NFT="/tmp/zapret2_exclusions.nft"

    # Атомарная пересборка таблицы в единой транзакции nftables
    {
        echo "table inet zapret2_exclusions"
        echo "delete table inet zapret2_exclusions"
        echo "table inet zapret2_exclusions {"
        echo "    chain prerouting {"
        echo "        type filter hook prerouting priority -450; policy accept;"
        [ -n "\$EXCEPT_MAC" ] && echo "        ether saddr { \$EXCEPT_MAC } counter meta mark set meta mark | \$DESYNC_MARK"
        [ -n "\$EXCEPT_IPV4" ] && echo "        ip saddr { \$EXCEPT_IPV4 } counter meta mark set meta mark | \$DESYNC_MARK"
        [ -n "\$EXCEPT_IPV6" ] && echo "        ip6 saddr { \$EXCEPT_IPV6 } counter meta mark set meta mark | \$DESYNC_MARK"
        echo "    }"
        echo "}"
    } > "\$TMP_NFT"

    if nft -c -f "\$TMP_NFT" >/dev/null 2>&1; then
        if nft -f "\$TMP_NFT" >/dev/null 2>&1; then
            logger -t zapret2-exclusions "Rules applied atomically (mark=\$DESYNC_MARK)"
        else
            logger -t zapret2-exclusions "Error: failed to apply nft ruleset"
        fi
    else
        logger -t zapret2-exclusions "Error: nft syntax check failed, keeping previous state"
    fi
    rm -f "\$TMP_NFT"
}

# Прямой вызов из procd / update-zapret2-exclusions.sh
case "\$(basename "\$0")" in
    50-exclusions.sh)
        zapret_custom_firewall_nft
        ;;
esac
SCRIPT_EOF
    chmod +x "$TARGET_SCRIPT"
    "$TARGET_SCRIPT"
else
    rm -f "$TARGET_SCRIPT"
    nft list table inet zapret2_exclusions >/dev/null 2>&1 && nft delete table inet zapret2_exclusions 2>/dev/null
    logger -t "$TAG" "Exclusions list is empty, rules cleared"
fi
EOF
chmod +x /usr/bin/update-zapret2-exclusions.sh
echo "4. Создание службы и прав LuCI..."
cat << 'EOF' > /etc/init.d/zapret2_exclusions
#!/bin/sh /etc/rc.common
START=99
USE_PROCD=1
start_service() { /usr/bin/update-zapret2-exclusions.sh; }
reload_service() { /usr/bin/update-zapret2-exclusions.sh; }
service_triggers() { procd_add_reload_trigger "zapret_exclusions"; }
EOF
chmod +x /etc/init.d/zapret2_exclusions

mkdir -p /usr/share/ucitrack /usr/share/luci/menu.d /usr/share/rpcd/acl.d /www/luci-static/resources/view/zapret2_exclusions
echo '{"config":"zapret_exclusions","init":"zapret2_exclusions"}' > /usr/share/ucitrack/luci-app-zapret2-exclusions.json
echo '{"admin/services/zapret_exclusions":{"title":"Исключения Zapret 2","order":90,"action":{"type":"view","path":"zapret2_exclusions/exclusions"},"depends":{"acl":["luci-app-zapret2-exclusions"],"uci":{"zapret_exclusions":true}}}}' > /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json
echo '{"luci-app-zapret2-exclusions":{"description":"Access to Zapret 2 device exclusions","read":{"uci":["zapret_exclusions","dhcp"],"file":{"/tmp/dhcp.leases":["read"],"/usr/bin/update-zapret2-exclusions.sh":["exec"]}},"write":{"uci":["zapret_exclusions"],"file":{"/usr/bin/update-zapret2-exclusions.sh":["exec"]}}}}' > /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json

echo "5. Создание веб-интерфейса LuCI..."
cat << 'EOF' > /www/luci-static/resources/view/zapret2_exclusions/exclusions.js
'use strict';
'require view';
'require form';
'require fs';
'require uci';

return view.extend({
	load: function() {
		return Promise.all([uci.load('zapret_exclusions'), uci.load('dhcp'), L.resolveDefault(fs.read('/tmp/dhcp.leases'), '')]);
	},
	render: function(data) {
		var leasesRaw = (data[2] || '').trim().split('\n'), devicesByMac = {}, devicesWithoutMac = [];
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

		var m = new form.Map('zapret_exclusions', _('Исключения устройств для Zapret 2'), _('Включите переключатели слева от устройств, трафик которых должен идти в обход Zapret 2 (фильтрация по MAC-адресу).'));
		var s = m.section(form.NamedSection, 'config', 'exclusions', _('Устройства в локальной сети'));
		s.anonymous = true;

		if (devices.length === 0) {
			var empty = s.option(form.DummyValue, '_empty'); empty.rawhtml = true;
			empty.cfgvalue = function() { return '<div class="cbi-value-description">' + _('Активных или статических устройств DHCP не найдено.') + '</div>'; };
		} else {
			devices.forEach(function(dev) {
				var useMac = Boolean(dev.mac), idVal = useMac ? dev.mac : dev.ip, optName = 'dev_' + idVal.replace(/[:.]/g, '_');
				var flag = s.option(form.Flag, optName, dev.ip ? (dev.name + ' (' + dev.ip + ')') : dev.name, useMac ? ('MAC: ' + dev.mac) : _('Только IP (MAC не задан)'));
				flag.rmempty = true;
				flag.cfgvalue = function() {
					return useMac ? ((selectedMacs.indexOf(dev.mac) !== -1 || (dev.ip && selectedIps.indexOf(dev.ip) !== -1)) ? '1' : '0') : (selectedIps.indexOf(dev.ip) !== -1 ? '1' : '0');
				};
				flag.write = function(section_id, formvalue) {
					if (useMac) {
						var idx = selectedMacs.indexOf(dev.mac);
						if (formvalue === '1' && idx === -1) selectedMacs.push(dev.mac); else if (formvalue !== '1' && idx !== -1) selectedMacs.splice(idx, 1);
						selectedMacs.length > 0 ? uci.set('zapret_exclusions', 'config', 'device_mac', selectedMacs) : uci.unset('zapret_exclusions', 'config', 'device_mac');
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
					if (useMac) { var idx = selectedMacs.indexOf(dev.mac); if (idx !== -1) selectedMacs.splice(idx, 1); selectedMacs.length > 0 ? uci.set('zapret_exclusions', 'config', 'device_mac', selectedMacs) : uci.unset('zapret_exclusions', 'config', 'device_mac'); }
					if (dev.ip) { var ipIdx = selectedIps.indexOf(dev.ip); if (ipIdx !== -1) selectedIps.splice(ipIdx, 1); selectedIps.length > 0 ? uci.set('zapret_exclusions', 'config', 'device_ip', selectedIps) : uci.unset('zapret_exclusions', 'config', 'device_ip'); }
				};
			});
		}

		s = m.section(form.NamedSection, 'config', 'exclusions', _('Дополнительные исключения (вручную)'));
		s.anonymous = true;
		var oMac = s.option(form.DynamicList, 'mac', _('Список MAC-адресов'));
		oMac.datatype = 'macaddr';
		oMac.placeholder = 'AA:BB:CC:DD:EE:FF';

		var oIp = s.option(form.DynamicList, 'ip', _('Список IPv4 / IPv6 адресов или подсетей'));
		oIp.datatype = 'ipaddr';
		oIp.placeholder = '192.168.1.50 или 2001:db8::/64';

		return m.render().then(function(mapEl) {
			var style = E('style', {}, [
				'#z2-devices-grid .cbi-section-node { display: grid !important; grid-template-columns: repeat(auto-fill, minmax(320px, 1fr)) !important; gap: 10px 16px !important; }',
				'#z2-devices-grid .cbi-section-node > .cbi-value { display: flex !important; flex-direction: row !important; flex-wrap: nowrap !important; align-items: center !important; justify-content: flex-start !important; margin: 0 !important; padding: 10px 14px !important; border: 1px solid rgba(128,128,128,0.25) !important; border-radius: 8px !important; background: rgba(128,128,128,0.05) !important; box-sizing: border-box !important; }',
				'#z2-devices-grid .cbi-section-node > .cbi-value::before, #z2-devices-grid .cbi-section-node > .cbi-value::after { display: none !important; }',
				'#z2-devices-grid .cbi-section-node > .cbi-value > .cbi-value-field { order: -1 !important; float: none !important; flex: 0 0 auto !important; width: auto !important; margin: 0 14px 0 0 !important; padding: 0 !important; display: flex !important; align-items: center !important; }',
				'#z2-devices-grid .cbi-section-node > .cbi-value > .cbi-value-title { order: 1 !important; float: none !important; flex: 1 1 auto !important; width: auto !important; min-width: 0 !important; max-width: none !important; text-align: left !important; padding: 0 !important; margin: 0 !important; line-height: 1.35 !important; }',
				'#z2-devices-grid .cbi-section-node > .cbi-value .cbi-value-description { display: block !important; margin-top: 3px !important; font-size: 11px !important; opacity: 0.75 !important; }'
			].join('\n'));
			var firstSection = mapEl.querySelector('.cbi-section');
			if (firstSection) firstSection.id = 'z2-devices-grid';
			mapEl.appendChild(style);
			return mapEl;
		});
	}
});
EOF

echo "6. Настройка автозапуска и sysupgrade..."
TARGET_SCRIPT_PATH="$CUSTOM_DIR/50-exclusions.sh"
for item in /etc/config/zapret_exclusions /etc/init.d/zapret2_exclusions /usr/bin/update-zapret2-exclusions.sh /usr/share/ucitrack/luci-app-zapret2-exclusions.json /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json /www/luci-static/resources/view/zapret2_exclusions/ "$TARGET_SCRIPT_PATH"; do
    grep -qF "$item" /etc/sysupgrade.conf 2>/dev/null || echo "$item" >> /etc/sysupgrade.conf
done

/etc/init.d/zapret2_exclusions enable
/etc/init.d/zapret2_exclusions start

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd reload 2>/dev/null || /etc/init.d/rpcd restart
echo "Готово! Обновите страницу LuCI (Ctrl+F5)."
