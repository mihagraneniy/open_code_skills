---
description: "Порядок работы с набором 1С и маршрутизатор: задача - навыки - правила"
load: always
compatibility: opencode
---

# Разработка 1С: как пользоваться набором

Набор навыков и правил для анализа и разработки на 1С:Предприятие 8.3. Работает **по XML-выгрузке
конфигурации**: без EDT, без Напарника, без запущенной платформы и без базы. Синтаксис BSL, справку
платформы, поиск по коду и стандарты дает MCP-сервер `onec` (подключен в `opencode.jsonc`, правила -
`rules/workflow/onec-mcp.md`). Навыки работают и без него, но с пробелами в проверке.
Сборка EPF/ERF, загрузка в базу, хранилище, веб-публикация и прочий деплой в набор не входят.

## Пути

**Корень набора** - папка, где лежат `skills/` и `rules/`: на два уровня выше папки любого навыка
(`Base directory for this skill`). Она может не совпадать с рабочей папкой. Пути `rules/...`,
`templates/...`, `standards/...` здесь, в правилах и у агентов считай от корня набора, а пути к выгрузке и
документам - от рабочей папки. Скрипты запускай по полному пути:

```powershell
powershell.exe -NoProfile -File "<корень набора>/skills/<навык>/scripts/<скрипт>.ps1" <параметры>
```

У большинства навыков есть Python-порт (`python "<корень набора>/skills/<навык>/scripts/<скрипт>.py"`);
`1c-bsp-api` есть только на Python. Пути с кириллицей - `rules/workflow/1c-cyrillic-windows.md`.

**PowerShell не запускает скрипт** («выполнение сценариев отключено в этой системе») - остановись до начала
анализа и скажи об этом пользователю. Есть Python-порт - работай через него. Нет - политику выполнения
меняет сам пользователь, команда в `README.md` набора. Не обходи ее ключами запуска и не заменяй
скрипт ручным поиском молча: права и термины так теряются.

**Нужного файла набора нет** (правила, каталога дефектов, шаблона) - скажи об этом до начала работы и
назови путь, который искал. Не продолжай молча и не откладывай это до конца отчета.

## Порядок работы

1. **Анализ** — не угадывай имена: сначала `1c-config-index` (индекс всей выгрузки), затем `*-info` нужного объекта.
2. **Знания** — перед написанием кода прочитай правила темы из таблицы ниже.
3. **Запись** — код и XML; XML-артефакты (формы, СКД, макеты, объекты) — через `*-compile` / `*-edit`, а не руками.
4. **Проверка** — `1c-bsl-check` после каждой правки BSL, `*-validate` для каждого изменённого XML, `1c-query-validate` для запросов, `1c-bsl-validate` для вызовов общих модулей, `1c-code-review` перед сдачей.
5. **Отчёт** — по `templates/execution-report.md` (стандарт `STD-001`). В «Не проверено» всегда: выполнение на реальных данных; если сервер `onec` недоступен — еще синтаксис BSL и вызовы платформы.

## Маршрутизатор: задача → навыки → правила

| Задача | Навыки | Правила (читать перед работой) |
|---|---|---|
| Обзор конфигурации, поиск объекта | `1c-config-index`, `1c-cf-info`, `1c-subsystem-info` | — |
| Разобрать объект метаданных | `1c-meta-info` | — |
| Создать/изменить объект метаданных | `1c-meta-compile`, `1c-meta-edit` → `1c-meta-validate`, `1c-cf-validate` | `rules/metadata/metadata-xml-workarounds.md` |
| Разобрать форму | `1c-form-info`, `1c-form-patterns` | — |
| Создать/изменить форму | `1c-form-compile`, `1c-form-edit`, `1c-form-add`, `1c-form-decompile` → `1c-form-validate` | `rules/forms/*.md` |
| Раскладка формы, варианта отчёта, печатной формы | `1c-form-design` | `rules/forms/1c-managed-forms-specifics.md` |
| Разобрать СКД / отчёт | `1c-skd-info` | `rules/skd/*.md` |
| Создать/изменить СКД | `1c-skd-compile`, `1c-skd-edit`, `1c-skd-decompile` → `1c-skd-validate` | `rules/skd/*.md`, `rules/queries/*.md` |
| Макет, печатная форма (MXL) | `1c-mxl-info`, `1c-mxl-compile`, `1c-mxl-decompile`, `1c-template-add` → `1c-mxl-validate` | — |
| Написать/исправить запрос | `composing-1c-queries`, `1c-query-optimization` → `1c-query-validate` | `rules/queries/*.md`, `rules/performance/query-optimization-tips.md` |
| Написать/исправить код BSL | — → `1c-bsl-check`, `1c-bsl-validate` | `rules/bsl/*.md` (в т.ч. `module-structure.md`), `rules/performance/anti_patterns.md` |
| Код модуля формы | — → `1c-bsl-check`, `1c-bsl-validate` | `rules/forms/form_module_rules.md`, `rules/forms/form-module.md`, `rules/forms/forms_events.md` |
| Использовать БСП | `1c-bsp-api` (сигнатуры), `1c-ssl-patterns` (сценарии) | `rules/bsp/bsl-ssl.md` |
| Расширение (CFE): анализ, перехват метода | `1c-cfe-diff`, `1c-cfe-borrow`, `1c-cfe-patch-method` | `rules/extensions/*.md` |
| Проверить синтаксис, детальный отчет по BSL LS | `1c-bsl-check` | `rules/workflow/onec-mcp.md` |
| Кто вызывает метод, что затронет правка | `find_callers` сервера `onec`, поиск `rg` | `rules/workflow/onec-mcp.md` |
| Метод или тип платформы | `help_search`, `help_get` сервера `onec` | `rules/workflow/onec-mcp.md` |
| Ревью кода | `1c-code-review`, `1c-bsl-check`, `1c-bsl-validate` | `rules/workflow/code-review-checklist.md`, `rules/workflow/review-bsl-dcs.md` |
| Записать дефект куда угодно: ревью, отчет, документация | — | `rules/workflow/defect-evidence.md`, `rules/bsl/platform-false-defects.md` |
| Разобраться в незнакомом коде | `1c-config-index`, `*-info`, `code_search` сервера `onec`, поиск `rg` по выгрузке | `rules/workflow/code-exploration-guide.md` |
| Ошибка во время выполнения, странное поведение | `1c-config-index`, `*-info`, поиск `rg` | `rules/bsl/1c-bsl-runtime-specifics.md`, `rules/bsl/1c-transactions-and-locks.md` |
| Полный анализ объекта: файлы `Анализ_`, `Задачи_`, `Описание_` | `1c-doc-structure` → `1c-defect-tasks` → `1c-user-guide` | `rules/workflow/defect-evidence.md`, `rules/bsl/platform-false-defects.md` |
| Только структура документации | `1c-doc-structure` (сам вызывает нужные `*-info`) | `rules/workflow/code-exploration-guide.md` |
| Кому доступен объект, какие роли дают право | `1c-role-access` | — |
| Английские названия в документации | `1c-doc-terms` (перед выдачей любого документа) | — |
| План или дизайн до реализации | `grill-me` | — |
| Оценить, как использовались навыки и сервер, разобрать прошлую сессию | `session-trace` | — |

Постоянно в контексте (через `opencode.jsonc`) этот файл, `rules/performance/anti_patterns.md` и
`rules/workflow/1c-cyrillic-windows.md`; остальное читай по таблице, когда задача этого касается.

Обязательные шаги сценариев в машинном виде - `rules/workflow/1c-scenarios.json`: по нему `session-trace`
проверяет сессии. Меняешь таблицу - поправь и его.

## Агенты

Субагенты лежат в `.opencode/agents/` и работают с этим набором и сервером `onec`:

| Агент | Для чего | Права |
|---|---|---|
| `1c-explorer` | Исследовать конфигурацию и код | только чтение |
| `1c-analyst` | Требования, ТЗ, структура документации, ответы на вопросы в терминах 1С | чтение, запись документов |
| `1c-developer` | Писать код, запросы, формы, СКД, макеты | чтение и запись |
| `1c-code-reviewer` | Ревью по каталогу дефектов | только чтение |
| `1c-performance-optimizer` | Запросы и циклы, узкие места | чтение и запись |

Повторяющиеся находки ревью и решения из `grill-me` фиксируй через `pattern-miner` (цикл KMS).

## Запреты

- ❌ Выдумывать имена объектов, реквизитов, таблиц и методов 1С — только из выгрузки (`1c-config-index`, `*-info`, `1c-bsp-api check`).
- ❌ Писать дефект без сценария и последствия или утверждать «в платформе это не работает» без справки — это гипотеза (`rules/workflow/defect-evidence.md`).
- ❌ Писать «проверено», если проверял только по метаданным. Синтаксис проверен, только если `check_code` ответил без ошибок; выполнение не проверяется никогда.
