# Этап 1: Базовая инфраструктура A13 Freedom на Windows

## 1. Цель этапа
Развернуть модульный каркас проекта **A13 Freedom** на Windows 10/11, настроить Git, виртуальное окружение Python и получить первую реальную read-only телеметрию с вашего iPhone 11 (iOS 26.3.1) через официальный протокол `usbmuxd` / `lockdownd`.

## 2. Необходимые инструменты
- **Git for Windows** (установлен: `git version 2.56.1.windows.2`)
- **Python 3.11 / 3.12** (при установке с python.org обязательно отметить галочку **"Add python.exe to PATH"**)
- **iTunes** или **Apple Devices** (служба `Apple Mobile Device Service` должна быть запущена)
- **pymobiledevice3** (устанавливается в локальный `.venv` внутри проекта)

## 3. Установка Python и зависимостей (после скачивания Python)
Откройте PowerShell в папке `C:\Users\qwexz\OneDrive\Desktop\A13Freedom` и выполните:

```powershell
python --version
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements.txt
```

## 4. Проверка результата
1. Запуск юнит-тестов (работают даже без подключённого iPhone):
   ```powershell
   python -m unittest discover -s Tests -v
   ```
2. Список модулей:
   ```powershell
   python a13freedom.py list
   ```
3. Проверка среды хоста:
   ```powershell
   python a13freedom.py run --module host_env
   ```
4. Подключите iPhone 11 по USB, разблокируйте экран, при запросе нажмите **«Доверять»** и выполните:
   ```powershell
   python a13freedom.py run --all --export reports\stage1_report.json
   ```

## 5. Частые ошибки и решения
- **`python` открывает Microsoft Store или не найден:** при установке Python вы забыли галочку `Add python.exe to PATH`, либо в `Параметры → Приложения → Псевдонимы выполнения приложений` включён alias для `python.exe`. Отключите alias и переустановите/добавьте путь в `PATH`.
- **`Activate.ps1 cannot be loaded because running scripts is disabled`:** выполните один раз `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.
- **`No iOS devices detected over USB`:** проверьте кабель (должен передавать данные, не только зарядку) и убедитесь, что служба `Apple Mobile Device Service` запущена (`Get-Service *Apple*`).
- **`Lockdown handshake failed`:** разблокируйте iPhone 11 и подтвердите запрос «Доверять этому компьютеру».
- **`usbmuxd rejected the SavePairRecord request (Number: 22)`:** особенность службы Apple Mobile Device на Windows — локальная пара уже сохраняется в `%USERPROFILE%\.pymobiledevice3\<UDID>.plist`, но сам Windows `usbmuxd` отклоняет `SavePairRecord`. Модуль `DeviceProbeModule` автоматически переподключается с `autopair=False`, используя сохранённый локальный pairing record.
