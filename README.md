# Nova VPN

Клиент подписок для iPhone и независимый агент диагностики на Go. В разработке. Сборка Unsigned iPhone формирует один неподписанный IPA для физических устройств. Для установки потребуются права Network Extension, App Groups и Keychain Sharing у обоих компонентов. Ограничения описаны в STATUS.md.

- Проверка сервера — `cd server && go test -race ./...`
- Swift — `swift test --package-path packages/NovaCore` на macOS.
- Сборка агента — `bash scripts/linux.sh` из корня проекта.
- Локальная проверка ядра — `python3 scripts/loopback.py /path/to/xray`. Использует только loopback и случайные учётные данные.

Не публикуйте ссылки подписок, конфигурации, QR-коды, адреса инфраструктуры и ключи в Issues или журналах CI.
