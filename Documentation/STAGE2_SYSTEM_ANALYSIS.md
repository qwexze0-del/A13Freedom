# Этап 2: Хост-анализатор SystemAnalysis (Mach-O ARM64e и .ips отчёты)

## 1. Цель этапа
Создать автономные анализаторы структур исполняемых файлов Apple (**Mach-O 64-bit / Fat**) и системных отчётов диагностики iOS (**.ips**) на Windows-хосте без использования сторонних macOS-утилит (`otool`, `codesign`).

## 2. Реализованные компоненты
- [Core/usb_lockdown.py](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Core/usb_lockdown.py) — общий слой подключения к `usbmuxd`/`lockdownd` с поддержкой Windows-особенности `SavePairRecord`.
- [SystemAnalysis/macho_parser.py](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/SystemAnalysis/macho_parser.py) — разбор:
  - Universal/Fat заголовков и тонких срезов `MH_MAGIC_64`;
  - CPU-типа (`arm64` vs `arm64e` с `PTRAUTH_ABI`);
  - сегментов `LC_SEGMENT_64` (адреса, права `rwx`), зависимостей `LC_LOAD_DYLIB`, `LC_BUILD_VERSION`, `LC_ENCRYPTION_INFO_64`;
  - `LC_CODE_SIGNATURE` (`CS_SuperBlob`, `CodeDirectory`, флаги подписи кода, `execSegFlags`, встроенные XML `Entitlements`).
- [SystemAnalysis/ips_parser.py](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/SystemAnalysis/ips_parser.py) — парсер 2-секционного JSON-формата `.ips` и USB-сборщик отчётов с iPhone через `CrashReportsManager`.
- [SystemAnalysis/modules.py](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/SystemAnalysis/modules.py) — модули `macho_inspect` и `ips_analyze`.
- [DeviceInfo/host_probe.py](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/DeviceInfo/host_probe.py) — добавлено чтение `DeveloperModeStatus` из домена `com.apple.security.mac.amfi`.

## 3. Команды запуска и проверки
1. Юнит-тесты Этапов 1 и 2:
   ```powershell
   .\.venv\Scripts\python.exe -m unittest discover -s Tests -v
   ```
2. Список доступных `.ips` отчётов на подключённом iPhone 11:
   ```powershell
   .\.venv\Scripts\python.exe a13freedom.py run --module ips_analyze
   ```
3. Скачать и разобрать последний `.ips` отчёт с устройства:
   ```powershell
   .\.venv\Scripts\python.exe a13freedom.py run --module ips_analyze --pull-latest
   ```
4. Проанализировать локальный Mach-O файл (например, из `.ipa`):
   ```powershell
   .\.venv\Scripts\python.exe a13freedom.py run --module macho_inspect --file path\to\binary
   ```
