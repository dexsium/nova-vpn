# Nova VPN

В разработке. Клиент подписок для iPhone и независимый агент диагностики на Go. Готовой сборки VPN пока нет.

- Проверка сервера — `cd server && go test -race ./...`
- Swift — `swift test --package-path packages/NovaCore` на macOS.
- Сборка агента — `bash scripts/linux.sh` из корня проекта.
- Локальная проверка ядра — `python3 scripts/loopback.py /path/to/xray`. Использует только loopback и случайные учётные данные.

Не публикуйте ссылки подписок, конфигурации, QR-коды, адреса инфраструктуры и ключи в Issues или журналах CI.
