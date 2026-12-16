# Этап 3: Нативное iOS-приложение (Swift + ObjC + C) и сборка в облаке

## 1. Цель этапа
Собрать нативный каркас iOS-приложения **A13 Freedom** на Windows без Mac (SwiftUI + Objective-C + C-мост к Mach/BSD/`dyld`) и получить неподписанный `.ipa` через GitHub Actions (`macos-latest`) для последующей подписи и установки на iPhone 11 (iOS 26.3.1).

## 2. Созданные компоненты
- **C-слой (`Core/`)**: [A13CoreBridge.h](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Core/A13CoreBridge.h), [A13CoreBridge.c](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Core/A13CoreBridge.c) (`sysctlbyname`, `task_info(TASK_VM_INFO)`, `_dyld_image_count`, `_dyld_get_image_header`, `access()`).
- **Objective-C мост (`Core/`)**: [A13ObjCBridge.h](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Core/A13ObjCBridge.h), [A13ObjCBridge.m](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Core/A13ObjCBridge.m) (`objc_getClassList`, `NSBundle.allFrameworks`).
- **Swift-модули**: [FreedomModels.swift](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Shared/FreedomModels.swift), [FreedomLogger.swift](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Diagnostics/FreedomLogger.swift), [FreedomModule.swift](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Modules/FreedomModule.swift), [DeviceInfoModule.swift](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/DeviceInfo/DeviceInfoModule.swift), [ProcessAnalysisModule.swift](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/SystemAnalysis/ProcessAnalysisModule.swift), [SandboxAndSigningProbeModule.swift](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/SecurityResearch/SandboxAndSigningProbeModule.swift).
- **Интерфейс и сборка**: [A13FreedomApp.swift](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Interface/A13FreedomApp.swift), [ContentView.swift](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Interface/ContentView.swift), [Info.plist](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/Interface/Info.plist), [project.yml](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/project.yml), [build-ios.yml](file:///C:/Users/qwexz/OneDrive/Desktop/A13Freedom/.github/workflows/build-ios.yml).

## 3. Как собрать и установить на iPhone 11 с Windows
1. Создайте репозиторий на GitHub (например, `A13Freedom`) и отправьте туда код:
   ```powershell
   git remote add origin https://github.com/<ваш-логин>/A13Freedom.git
   git push -u origin main
   ```
2. Откройте вкладку **Actions** в репозитории GitHub — запустится workflow **Build A13Freedom iOS App**.
3. После успешной сборки скачайте артефакт **`A13Freedom-Unsigned-IPA`** и распакуйте `A13Freedom-Unsigned.ipa`.
4. Откройте **Sideloadly** на Windows (при запущенном iTunes / Apple Mobile Device):
   - подключите iPhone 11 по USB;
   - перетащите `A13Freedom-Unsigned.ipa`;
   - введите ваш Apple ID и нажмите **Start** (при бесплатном Apple ID подпись действует 7 дней).
5. На iPhone 11 откройте **Настройки → Основные → VPN и управление устройством** и подтвердите доверие профилю разработчика, затем запустите **A13 Freedom**.

## 4. Возможные ошибки
- **«Ненадёжный разработчик» при запуске на iPhone:** подтвердите сертификат в `Настройки → Основные → VPN и управление устройством`.
- **Ошибка XcodeGen о пустых источниках или конфликтах:** проверьте, что в `project.yml` исключены `**/*.py`.
- **Почему `ARCHS: arm64`, а не `arm64e`:** Apple ограничивает запуск сторонних (не системных) `arm64e`-приложений на обычной (не джейлбрейкнутой) iOS. Срез `arm64` нативно исполняется на Apple A13 Bionic и при этом позволяет исследовать системные библиотеки `arm64e` в памяти процесса.
