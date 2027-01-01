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
IPS=$(uci -q get zapret_exclusions.config.ip)

# Определяем имя таблицы nftables (zapret2 или zapret)
NFT_TABLE=""
nft list table inet zapret2 >/dev/null 2>&1 && NFT_TABLE="zapret2"
[ -z "$NFT_TABLE" ] && nft list table inet zapret >/dev/null 2>&1 && NFT_TABLE="zapret"

if [ -n "$NFT_TABLE" ]; then
    HANDLES=$(nft -a list chain inet "$NFT_TABLE" postrouting_hook 2>/dev/null | grep "0x40000000" | awk '{print $NF}')
    for h in $HANDLES; do
        nft delete rule inet "$NFT_TABLE" postrouting_hook handle $h 2>/dev/null
    done
fi

if [ -n "$IPS" ]; then
    FORMATTED_IPS=$(echo "$IPS" | awk '{for(i=1;i<=NF;i++) printf "%s%s", (i>1?", ":""), $i}')
    cat << SCRIPT_EOF > "$TARGET_SCRIPT"
#!/bin/sh
# Custom nfqws2 script
EXCEPT_SRC='{ ${FORMATTED_IPS} }'

NFT_TABLE=""
nft list table inet zapret2 >/dev/null 2>&1 && NFT_TABLE="zapret2"
[ -z "\$NFT_TABLE" ] && nft list table inet zapret >/dev/null 2>&1 && NFT_TABLE="zapret"

if [ -n "\$NFT_TABLE" ]; then
    HANDLES=\$(nft -a list chain inet "\$NFT_TABLE" postrouting_hook 2>/dev/null | grep "0x40000000" | awk '{print \$NF}')
    for h in \$HANDLES; do
        nft delete rule inet "\$NFT_TABLE" postrouting_hook handle \$h 2>/dev/null
    done
    nft insert rule inet "\$NFT_TABLE" postrouting_hook ip saddr \$EXCEPT_SRC meta mark set meta mark \| 0x40000000 2>/dev/null
fi
SCRIPT_EOF
    chmod +x "$TARGET_SCRIPT"
else
    rm -f "$TARGET_SCRIPT"
fi

if [ -x /etc/init.d/zapret2 ]; then
    /etc/init.d/zapret2 restart
elif [ -x /etc/init.d/zapret ]; then
    /etc/init.d/zapret restart
fi

sleep 2
[ -x "$TARGET_SCRIPT" ] && "$TARGET_SCRIPT"
EOF
chmod +x /usr/bin/update-zapret2-exclusions.sh

echo "4. Создание системной службы и триггеров..."
cat << 'EOF' > /etc/init.d/zapret2_exclusions
#!/bin/sh /etc/rc.common

START=99
USE_PROCD=1

start_service() {
    /usr/bin/update-zapret2-exclusions.sh
}

reload_service() {
    /usr/bin/update-zapret2-exclusions.sh
}

service_triggers() {
    procd_add_reload_trigger "zapret_exclusions"
}
EOF
chmod +x /etc/init.d/zapret2_exclusions

mkdir -p /usr/share/ucitrack /usr/share/luci/menu.d /usr/share/rpcd/acl.d /www/luci-static/resources/view/zapret2_exclusions

cat << 'EOF' > /usr/share/ucitrack/luci-app-zapret2-exclusions.json
{
	"config": "zapret_exclusions",
	"init": "zapret2_exclusions"
}
EOF

echo "5. Создание веб-интерфейса LuCI..."
cat << 'EOF' > /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json
{
	"admin/services/zapret_exclusions": {
		"title": "Исключения Zapret 2",
		"order": 90,
		"action": {
			"type": "view",
			"path": "zapret2_exclusions/exclusions"
		},
		"depends": {
			"acl": [ "luci-app-zapret2-exclusions" ],
			"uci": { "zapret_exclusions": true }
		}
	}
}
EOF

cat << 'EOF' > /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json
{
	"luci-app-zapret2-exclusions": {
		"description": "Access to Zapret 2 device exclusions",
		"read": {
			"uci": [ "zapret_exclusions" ],
			"file": {
				"/tmp/dhcp.leases": [ "read" ],
				"/usr/bin/update-zapret2-exclusions.sh": [ "exec" ]
			}
		},
		"write": {
			"uci": [ "zapret_exclusions" ],
			"file": {
				"/usr/bin/update-zapret2-exclusions.sh": [ "exec" ]
			}
		}
	}
}
EOF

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
			L.resolveDefault(fs.read('/tmp/dhcp.leases'), '')
		]);
	},

	render: function(data) {
		var leases = (data[1] || '').trim().split('\n');
		var m, s, o;

		m = new form.Map('zapret_exclusions', _('Исключения устройств для Zapret 2'),
			_('Выберите устройства в локальной сети, трафик которых должен идти в обход Zapret 2.'));

		s = m.section(form.NamedSection, 'config', 'exclusions', _('Список исключений'));
		s.anonymous = true;

		o = s.option(form.DynamicList, 'ip', _('IP-адреса устройств'));
		o.datatype = 'ip4addr';

		leases.forEach(function(line) {
			var parts = line.trim().split(/\s+/);
			if (parts.length >= 3) {
				var mac = parts[1];
				var ip = parts[2];
				var name = (parts[3] && parts[3] !== '*') ? parts[3] : '';
				var label = name ? (ip + ' (' + name + ' - ' + mac + ')') : (ip + ' (' + mac + ')');
				o.value(ip, label);
			}
		});

		return m.render();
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

for item in \
    /etc/config/zapret_exclusions \
    /etc/init.d/zapret2_exclusions \
    /usr/bin/update-zapret2-exclusions.sh \
    /usr/share/ucitrack/luci-app-zapret2-exclusions.json \
    /usr/share/luci/menu.d/luci-app-zapret2-exclusions.json \
    /usr/share/rpcd/acl.d/luci-app-zapret2-exclusions.json \
    /www/luci-static/resources/view/zapret2_exclusions/ \
    "$TARGET_SCRIPT_PATH"
do
    grep -qF "$item" /etc/sysupgrade.conf 2>/dev/null || echo "$item" >> /etc/sysupgrade.conf
done

/etc/init.d/zapret2_exclusions enable
/etc/init.d/zapret2_exclusions start

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart
/etc/init.d/uhttpd restart
echo "Готово! Обновите страницу LuCI (Ctrl+F5)."
