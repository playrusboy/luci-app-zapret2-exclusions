# LuCI Zapret 2 Exclusions (OpenWrt 25+)

Веб-интерфейс (LuCI JS) для удобного управления списком устройств, трафик которых должен идти в обход **Zapret 2** (`nfqws2`) на OpenWrt 25+ (включая сборки RouteRich).


<img width="4029" height="2045" alt="Opera Снимок_2027-01-01_170353_192 168 1 1" src="https://github.com/user-attachments/assets/70c31d89-b3f4-433b-9899-fc3f4adf895a" />


## Возможности
- Выбор подключённых устройств из списка DHCP-аренд (`dnsmasq`) с отображением имени и MAC-адреса, а также ручной ввод IP.
- Автоматическая генерация скрипта в `/opt/zapret2/init.d/openwrt/custom.d/50-exclusions.sh` (установка метки `0x40000000` в цепочке `postrouting_hook`).
- Защита от дублирования правил `nftables` при сохранении настроек и перезапуске служб.
- Сохранение правил при перезагрузке роутера и обновлении фаервола (`fw4`).

## Установка
Выполните в SSH-терминале роутера:

```sh
uclient-fetch -O - "[https://githubusercontent.com](https://raw.githubusercontent.com/playrusboy/luci-app-zapret2-exclusions/refs/heads/main/install.sh)" | sh
```
После установки обновите страницу веб-интерфейса роутера (`Ctrl + F5`). Настройки появятся в разделе **Службы → Исключения Zapret 2**.

> **Совет:** Чтобы IP-адреса выбранных устройств не менялись после перезагрузки, закрепите за ними статические адреса в разделе **Сеть → DHCP и DNS → Статические аренды**.

## Удаление
```sh
uclient-fetch -O - "[https://githubusercontent.com](https://raw.githubusercontent.com/playrusboy/luci-app-zapret2-exclusions/refs/heads/main/uninstall.sh)" | sh
```
