# Component lab — проверенная сборка
Отдельный исходник, не связан с нативным приложением. Настоящие Kobalte Button, Popover, SegmentedControl, TextField и FullCalendar vanilla core/timegrid/daygrid/list + локаль ru; вымышленные встречи. Никаких внешних интеграций.
 
```sh
cd prototypes/solid-components
npm ci --ignore-scripts
npm run dev
npm run build
```
 
## Проверка
- Cloud Node 24.24.0 / npm 11.21.3; npm install успешно, lockfile содержит версии пакетов и целостности. Временный headless Chromium из публичного npm пакета @sparticuz/chromium и Playwright применены только в тестовом каталоге, не в зависимостях этого репозитория.
- Vite 7.3.8 production build: 88 модулей, 1,64 сек; JS 324,43 KB (gzip 101,67 KB), CSS 5,23 KB (gzip 1,70 KB), index 0,36 KB.
- Реальный Chromium, 1440×900 и 390×844: mass assignment, текстовая правка, undo с сохранением текста, поиск, Popover open/close (локализованный aria-label), FullCalendar event selection → детали, тема, отсутствие горизонтального overflow на мобильном, mobile list calendar. Ноль pageerror. Скриншоты просмотрены; после первого прогона исправлены два дефекта (theme state updater, aria-label) и улучшена плотность редактора и календаря.
- Автономный файл Shini-Components-Offline.html (398541 bytes) доставлен отдельно: один JS и CSS inline, 31 license/notice встроены. Полный повтор UI smoke на виртуальном origin (только один request самого HTML, никакой сети и asset requests). Дополнительно прямой file:// запуск при offline mode: рендерится редактор и FullCalendar, без сетевых обращений и pageerror.
- Не проверено: WKWebView/VoiceOver macOS, performance длинной встречи, реальные интеграции, native build. FullCalendar визуально проверен с фиктивной неделей, нативная безопасность и календарная синхронизация не изменялись. Сборка стенда не является выпуском приложения.
 
Автономный первоначальный plain HTML находится в соседнем meeting-workspace/index.html. Этот стенд показывает, как подключать реальные сторонние компоненты, а не произвольную имитацию API.
