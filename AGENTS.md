# Nova VPN

Единственный способ поставки приложения — GitHub Actions, macOS и Xcode, Release, generic/platform=iOS, arm64, CODE_SIGNING_ALLOWED=NO и CODE_SIGNING_REQUIRED=NO. Никаких сертификатов, профилей, автоматической подписи, Ad Hoc, TestFlight, App Store Connect и публикации в App Store.

Собирай ровно один неподписанный NovaVPN-v1.0.0-b001.ipa с фактической версией и автоматически растущим номером сборки в формате bNNN. Не удаляй Network Extension, PacketTunnel.appex, ядро, App Groups, Keychain Sharing и исходные entitlements обоих targets. В Payload/NovaVPN.app должны быть Info.plist, NovaVPN, Frameworks/ и PlugIns/PacketTunnel.appex/.

После запуска дождись завершения CI, проверь журналы, исправь ошибки и повтори при необходимости. Скачай артефакт в Builds/ на диске D, извлеки IPA, проверь CRC, ARM64, версию, отсутствие подписи, вложенное расширение и права. Пользователю передавай только один IPA с прямой ссылкой, фактическими именем, версией, номером, конфигурацией, статусом подписи, проверки расширения и размером. Не прикладывай ZIP, отчёты, сертификаты и другие файлы. Сохраняй функциональность VPN, подписок, сервера и диагностики. Не публикуй секреты, подписки и адреса инфраструктуры.
