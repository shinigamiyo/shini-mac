# Design system Shini — готовые компоненты без копирования OpenBot

База: текущий Shini SolidJS 1.9.21 / @kobalte/core 0.13.15 / Vite 7.3.8, `ChatUI/package.json`. Реальная библиотека уже в `ChatUI/controls.jsx` (Button, DropdownMenu, SegmentedControl, Switch, TextField), `workspace.jsx` (Popover), `chat.jsx` (Accordion, Collapsible), а иконки и токены в локальном bundle. Никакой миграции на React; это снизит сроки и риск мостов с WKWebView.

## OpenBot как визуальный ориентир
[README / демо](https://github.com/openbot-hub/openbot), [package.json](https://github.com/openbot-hub/openbot/blob/main/package.json), [license](https://github.com/openbot-hub/openbot/blob/main/LICENSE). Подтверждено по манифесту: Electron 45.8.0, Solid 2, Kobalte 2.0.0-alpha.0 (патч собственный), Tailwind 4.3.5, Inter variable, CVA, TanStack Solid Hotkeys и virtual-core, Solid Sonner, Storybook и axe-core, собственные @openbot/ui/charts. Структуру отдельных файлов UI и интерактивное демо проверить не удалось: каталог не открылся, коннектор публичного репозитория обрывал транспорт. Не утверждаем, какие виджеты действительно используют каждый пакет. Demo доступно по ссылке из README. Лицензия **PolyForm Noncommercial 1.0.0**: для будущего коммерческого Shini не копировать код, дизайн-токены, компоненты, графику, логотипы или proprietary assets OpenBot; использовать общие принципы плотных desktop-интерфейсов и самостоятельно реализовать стиль с разрешённым upstream.

## Выбор библиотек
| Библиотека | Решение | Лицензия и цена интеграции |
|---|---|---|
| [Kobalte](https://kobalte.dev/) | **База.** Оставить уже зафиксированную 0.13.15, не переносить alpha/2 из OpenBot. Button, Popover, DropdownMenu, Dialog, Tabs, Tooltip, Switch, TextField, Combobox, Slider. | MIT, headless: внешний вид наш, качественная клавиатурная/ARIA база, добавления tree-shake. Сохраняет Solid1 и bridge. |
| [shadcn-solid](https://shadcn-solid.com/) | Референс реализации паттернов и готовые исходные компоненты; перед переносом проверить лицензию конкретной версии, зависимость от Kobalte/Tailwind. Не тащить весь kit. | Копируемые компоненты увеличивают сопровождение, а не только размер npm. |
| [Ark UI Solid](https://ark-ui.com/solid) | Не смешивать второй набор headless-примитивов с Kobalte. Рассмотреть отдельный splitter, если он совместим с Solid1 и не требует смены core; иначе собственный узкий компонент. | MIT; дополнительный state machine runtime и версии. |
| [Tailwind CSS](https://tailwindcss.com/) / UnoCSS | Не вводить на первом PR. В проекте уже workspace.css/settings.css/chat.css и CSS variables. При дальнейшем расширении отдельная миграция, только compile-time. | MIT; требования build/config, не нужны в runtime. |
| [TanStack Virtual Solid](https://tanstack.com/virtual/latest/docs/framework/solid/solid-virtual) | Добавлять при длинных встречах; API createVirtualizer с реактивными get count(), getScrollElement, measureElement. Сначала профилировать. | MIT; мало DOM, но риск размонтирования активной строки/фокуса. Не виртуализировать активный редактор. |
| [TanStack Table](https://tanstack.com/table/latest/docs/framework/solid/guide/virtualization) | Только табличный архив/аналитика; не превращать расшифровку в таблицу. | MIT; сортировка и фильтры без готового вида. |
| [FullCalendar](https://fullcalendar.io/docs/timegrid-view) | **Календарь.** Vanilla core + timeGrid + dayGrid + list (только standard). Инициализировать в Solid onMount, destroy onCleanup, setOption/refetchEvents при смене данных; eventClick открывает свой инспектор. Не React wrapper. | Standard MIT (premium resource/scheduler исключить), средний отдельный chunk; календарь работает локально после bundling. API v6 закрепить и читать соответствующую версию docs, новые версии отдельно. |
| [Tiptap](https://tiptap.dev/docs/editor/getting-started/install/vanilla-javascript) / [ProseMirror](https://prosemirror.net/) | **Резюме и план действий:** OSS Tiptap Core + StarterKit, vanilla Editor через onMount; сохранять JSON, запрет raw HTML/url fetch, sanitize при импорте. **Транскрипт** сначала блочный редактор с ограниченными полями и стабильными UUID, не один огромный rich-text DOM. | OSS MIT, Pro/Cloud расширения отдельно лицензируются, средне-тяжёлый модуль. Lexical vanilla возможен, React package не использовать; не выбирать малоизвестный wrapper. |
| [WaveSurfer](https://github.com/katspaugh/wavesurfer.js) | Не нужен для первой версии: Swift уже владеет playback. На длинных AAC показать нативно рассчитанные min/max peaks и позицию через bridge; при необходимости WaveSurfer с готовыми peaks/duration, отдельный тест локального доступа, не перекладывать приватное аудио в webview. | BSD-3-Clause, retain notices; decode полного аудио может расходовать много RAM. |
| Lucide, system fonts | Родные существующие Glyph, один stroke 1.7–2px, SF Pro/macOS system. Inter variable можно офлайн при добавлении OFL notices; только локальные fonts. | Lucide ISC, Inter OFL; никакого CDN. |
| Storybook + axe / Playwright | Изолированный dev-only каталог и клавиатурный/ARIA regressions. Не включать dev runtime в Shini. | Лицензии конкретных закреплённых пакетов подтвердить в lockfile, axe-core MPL-2.0. |

Размеры качественно: Kobalte уже оплачивает базовую стоимость, календарь и редактор средние/крупные lazy features, wave decoding дорого на долгих записях. Не выдавать оценки за измеренные gzip. Измерить production build, отчёт bundle before/after, WKWebView memory на 3-часовой встрече и локальный cold start. Бюджет: core +≤60KB gzip (без добавочной lazy функциональности), календарь/редактор по отдельности, build без сети после lock + cache.

## Карта компонентов
| Компонент | Реализация |
|---|---|
| Workspace shell | CSS grid, ресайз через pointer/keyboard separator с aria-valuenow, 228–320px rail и 260–360px inspector, сохранение ширины locally. Controls.IconButton, DropdownMenu, Tooltip. |
| Sidebar | Убрать карточки-матрёшки. Строки 34–40px, nav/selected states, поиск через TextField, группы «Сегодня», «Неделя», «Ранее». Command menu Ctrl/Cmd+K (Dialog Kobalte + search list), Escape / restore focus. |
| Top bar | Breadcrumb уровня команды/проекта/встречи, запись/статус; действия в DropdownMenu, один primary action. |
| Document | Tabs на Kobalte; typography hierarchy: 32px title, 13px metadata, 15px editor text/1.65. Summary editor отдельный. Решения и задачи с evidence link, checkbox только при нативном сохранении. |
| Transcript | Одна колонка, время tabular + participant chip + inline TextField/TextArea, активная полоска 2px, сохранение as transaction. Искать по имени и тексту, неизвестные — amber badge. Kobalte Popover/Combobox для выбора участника, в инспекторе preview scope, отдельная кнопка подтверждения, undo. |
| Transport | Нижняя sticky панель, время, ±5сек, play/pause, скорость (DropdownMenu), Slider; сейчас Swift play/seek, никакого mock-плеера в прод. |
| Calendar | FullCalendar timeGridWeek/dayGridMonth/listWeek. Day/time, до 3 цветов источников, timezone explicit, eventClick + details drawer. Без draggable редактирования при read-only доступе. |
| Integrations | Native review sheet обязателен для авторизации/отправки. Web read-only status + кнопка открытия sheet. Switch только для подтверждённых действий, offline/error/disconnect состояния. |
| Feedback | Не toast на каждую правку. Status aria-live + один completion toast / Undo, progress & error inline. |

## Визуальный контракт
Light: page #FFFFFF, sidebar #F6F7FA, border #E4E6ED, ink #21242D, muted #666C7D, accent #2454E8, selected #EDF1FF. Dark: page #1D1E22, sidebar #24252B, border #353740, accent #9DAEFF, ink #F0F1F5. Токены в CSS, semantic variants вместо случайных цветов: success, warning, destructive. Шаг 4/8/12/16/24/32, радиус 6/9, никакого gradient hero, excess shadows, rounded giant cards; desktop приложение, не лендинг. Контраст проверять WCAG; motion 120–180ms только opacity/transform, prefers-reduced-motion. Empty, loading, read-only, error, focused/hover состояния. VoiceOver и keyboard splitters, focus trap и restore, no fake interactions.

## Внедрение
1. Новый `ChatUI/ui` с оригинальными wrappers (опираясь на уже существующий controls.jsx), CSS tokens, внутренние story. Не ломать текущие shared CSS.
2. Shell/sidebar/command dialog/tab controls, без смены storage/API. Тест 1280×800, 1440×900, narrow window и light/dark. Keyboard-only + VoiceOver; реальные навигация, focus and context-menu в WKWebView.
3. Transcript editor: выполнить предыдущее исследование, добавить bridge actions с UUID и base revision; preview, commit в Swift, undo, immutable evidence. Локальный HTML прототип уже в prototypes/meeting-workspace/index.html, синтетические данные.
4. FullCalendar standard в отдельном чанке с нативным read-only Agenda. Абсолютное позиционирование проверять на DST и timezone, отмена и повторяющиеся события. Тест WebKit 18+ и без разрешений.
5. Rich-editor только summary, server/team later. Проверить локальный офлайн запуск, отсутствие запросов, CSP/no raw HTML.
6. Отдельная визуальная QA на Mac; текущий браузерный HTML не доказывает нативный UX.

Проектный прототип/источники не меняют нативное приложение, не подключают Google/Telegram и не запускают отдельные Codex/Work. Размеры и нативная сборка пока не проверены.
