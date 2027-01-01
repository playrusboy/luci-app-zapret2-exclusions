#!/bin/sh

echo "1. Проверка установленного Zapret 2..."
CUSTOM_DIR=$(find /opt /etc /usr -type d -name "custom.d" 2>/dev/null | grep -i "zapret" | head -n 1)
[ -z "$CUSTOM_DIR" ] && CUSTOM_DIR="/opt/zapret2/init.d/openwrt/custom.d"
mkdir -p "$CUSTOM_DIR"

echo "2. Создание конфига исключений..."
if [ ! -f /etc/config/zapret_exclusions ]; then
    cat << 'EOF' > /etc/config/zapret_exclusions
config exclusions 'config'
EOF
fi

echo "3. Создание скрипта генерации правил..."
cat << 'EOF' > /usr/bin/update-zapret2-exclusions.sh
#!/bin/sh
CUSTOM_DIR=$(find /opt /etc /usr -type d -name "custom.d" 2>/dev/null | grep -i "zapret" | head -n 1)
[ -z "$CUSTOM_DIR" ] && CUSTOM_DIR="/opt/zapret2/init.d/openwrt/custom.d"
mkdir -p "$CUSTOM_DIR"
TARGET_SCRIPT="$CUSTOM_DIR/50-exclusions.sh"
IPS_MANUAL=$(uci -q get zapret_exclusions.config.ip)
IPS_DEVICES=$(uci -q get zapret_exclusions.config.device_ip)
ALL_IPS=$(printf "%s %s" "$IPS_MANUAL" "$IPS_DEVICES" | awk '{for(i=1;i<=NF;i++) print $i}' | sort -u)
NFT_TABLE=""
nft list table inet zapret2 >/dev/null 2>&1 && NFT_TABLE="zapret2"
[ -z "$NFT_TABLE" ] && nft list table inet zapret >/dev/null 2>&1 && NFT_TABLE="zapret"
if [ -n "$NFT_TABLE" ]; then
    HANDLES=$(nft -a list chain inet "$NFT_TABLE" postrouting_hook 2>/dev/null | grep "0x40000000" | awk '{print $NF}')
    for h in $HANDLES; do nft delete rule inet "$NFT_TABLE" postrouting_hook handle $h 2>/dev/null; done
fi
if [ -n "$ALL_IPS" ]; then
    FORMATTED_IPS=$(echo "$ALL_IPS" | awk '{printf "%s%s", (NR>1?", ":""), $0}')
    cat << SCRIPT_EOF > "$TARGET_SCRIPT"
#!/bin/sh
EXCEPT_SRC='{ ${FORMATTED_IPS} }'
NFT_TABLE=""
nft list table inet zapret2 >/dev/null 2>&1 && NFT_TABLE="zapret2"
[ -z "\$NFT_TABLE" ] && nft list table inet zapret >/dev/null 2>&1 && NFT_TABLE="zapret"
if [ -n "\$NFT_TABLE" ]; then
    HANDLES=\$(nft -a list chain inet "\$NFT_TABLE" postrouting_hook 2>/dev/null | grep "0x40000000" | awk '{print \$NF}')
    for h in \$HANDLES; do nft delete rule inet "\$NFT_TABLE" postrouting_hook handle \$h 2>/dev/null; done
    nft insert rule inet "\$NFT_TABLE" postrouting_hook ip saddr \$EXCEPT_SRC meta mark set meta mark \| 0x40000000 2>/dev/null
fi
SCRIPT_EOF
    chmod +x "$TARGET_SCRIPT"
else
    rm -f "$TARGET_SCRIPT"
fi
if [ -x /etc/init.d/zapret2 ]; then /etc/init.d/zapret2 restart; elif [ -x /etc/init.d/zapret ]; then /etc/init.d/zapret restart; fi
sleep 2
[ -x "$TARGET_SCRIPT" ] && "$TARGET_SCRIPT"
EOF
chmod +x /usr/bin/update-zapret2-exclusions.sh

echo "4. Создание службы и триггеров..."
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
cat << 'EOF' > /usr/share/ucitrack/luci-app-zapret2-exclusions.json
{"config":"zapret_exclusions","init":"zapret2_exclusions"}
EOF
cat << 'EOF' > /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json
{"admin/services/zapret_exclusions":{"title":"Исключения Zapret 2","order":90,"action":{"type":"view","path":"zapret2_exclusions/exclusions"},"depends":{"acl":["luci-app-zapret2-exclusions"],"uci":{"zapret_exclusions":true}}}}
EOF
cat << 'EOF' > /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json
{"luci-app-zapret2-exclusions":{"description":"Access to Zapret 2 device exclusions","read":{"uci":["zapret_exclusions","dhcp"],"file":{"/tmp/dhcp.leases":["read"],"/usr/bin/update-zapret2-exclusions.sh":["exec"]}},"write":{"uci":["zapret_exclusions"],"file":{"/usr/bin/update-zapret2-exclusions.sh":["exec"]}}}}
EOF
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
		var leasesRaw = (data[2] || '').trim().split('\n');
		var devicesMap = {};
		uci.sections('dhcp', 'host', function(s) {
			if (s.ip) devicesMap[s.ip] = { ip: s.ip, mac: (s.mac || '').toUpperCase(), name: s.name || 'Статический IP' };
		});
		leasesRaw.forEach(function(line) {
			var parts = line.trim().split(/\s+/);
			if (parts.length >= 3) {
				var mac = parts[1].toUpperCase(), ip = parts[2], name = (parts[3] && parts[3] !== '*') ? parts[3] : '';
				if (!devicesMap[ip]) devicesMap[ip] = { ip: ip, mac: mac, name: name || 'Неизвестное устройство' };
				else { if (!devicesMap[ip].mac && mac) devicesMap[ip].mac = mac; if (name && devicesMap[ip].name === 'Статический IP') devicesMap[ip].name = name; }
			}
		});
		var devices = Object.values(devicesMap).sort(function(a, b) {
			var pa = a.ip.split('.').map(Number), pb = b.ip.split('.').map(Number);
			for (var i = 0; i < 4; i++) if (pa[i] !== pb[i]) return pa[i] - pb[i];
			return 0;
		});
		var currentRaw = uci.get('zapret_exclusions', 'config', 'device_ip') || [];
		var selectedList = Array.isArray(currentRaw) ? currentRaw : (currentRaw ? String(currentRaw).split(/\s+/) : []);
		var m, s, o;
		m = new form.Map('zapret_exclusions', _('Исключения устройств для Zapret 2'), _('Включите переключатели слева от устройств в локальной сети, трафик которых должен идти в обход Zapret 2.'));
		s = m.section(form.NamedSection, 'config', 'exclusions', _('Устройства в локальной сети'));
		s.anonymous = true;
		if (devices.length === 0) {
			o = s.option(form.DummyValue, '_empty'); o.rawhtml = true;
			o.cfgvalue = function() { return '<div class="cbi-value-description">' + _('Активных или статических устройств DHCP не найдено.') + '</div>'; };
		} else {
			devices.forEach(function(dev) {
				var optName = 'dev_' + dev.ip.replace(/\./g, '_'), title = dev.name + ' (' + dev.ip + ')', desc = dev.mac ? 'MAC: ' + dev.mac : '';
				var flag = s.option(form.Flag, optName, title, desc); flag.rmempty = true;
				flag.cfgvalue = function() { return selectedList.indexOf(dev.ip) !== -1 ? '1' : '0'; };
				flag.write = function(section_id, formvalue) {
					var idx = selectedList.indexOf(dev.ip);
					if (formvalue === '1' && idx === -1) selectedList.push(dev.ip); else if (formvalue !== '1' && idx !== -1) selectedList.splice(idx, 1);
					if (selectedList.length > 0) uci.set('zapret_exclusions', 'config', 'device_ip', selectedList); else uci.unset('zapret_exclusions', 'config', 'device_ip');
				};
				flag.remove = function(section_id) {
					var idx = selectedList.indexOf(dev.ip); if (idx !== -1) selectedList.splice(idx, 1);
					if (selectedList.length > 0) uci.set('zapret_exclusions', 'config', 'device_ip', selectedList); else uci.unset('zapret_exclusions', 'config', 'device_ip');
				};
			});
		}
		s = m.section(form.NamedSection, 'config', 'exclusions', _('Дополнительные IP-адреса (вручную)'));
		s.anonymous = true;
		o = s.option(form.DynamicList, 'ip', _('Список IP-адресов')); o.datatype = 'ip4addr'; o.placeholder = '192.168.1.50';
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

echo "6. Настройка фаервола и сохранение при sysupgrade..."
TARGET_SCRIPT_PATH="$CUSTOM_DIR/50-exclusions.sh"
uci -q delete firewall.zapret2_exclusions
uci set firewall.zapret2_exclusions=include
uci set firewall.zapret2_exclusions.type='script'
uci set firewall.zapret2_exclusions.path="$TARGET_SCRIPT_PATH"
uci set firewall.zapret2_exclusions.fw4_compatible='1'
uci commit firewall

for item in /etc/config/zapret_exclusions /etc/init.d/zapret2_exclusions /usr/bin/update-zapret2-exclusions.sh /usr/share/ucitrack/luci-app-zapret2-exclusions.json /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json /www/luci-static/resources/view/zapret2_exclusions/ "$TARGET_SCRIPT_PATH"; do
    grep -qF "$item" /etc/sysupgrade.conf 2>/dev/null || echo "$item" >> /etc/sysupgrade.conf
done

/etc/init.d/zapret2_exclusions enable
/etc/init.d/zapret2_exclusions start

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart
/etc/init.d/uhttpd restart
echo "Готово! Обновите страницу LuCI (Ctrl+F5)."
