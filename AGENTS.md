# AGENTS.md — правила для агентов в этом репозитории

Этот репозиторий — **AI Knowledge Management System**: здесь хранятся стандарты работы агентов, шаблоны, схемы и журнал наблюдений.

## Что читать в начале работы

1. `standards/*/v*.md` со статусом **`approved`** — обязательные правила (проверяй front matter `status`).
2. `templates/` — шаблоны документов и ответов.
3. `patterns/README.md` — как устроен журнал и карточки паттернов.
4. `README.md` — обзор системы и команды CLI.

> Файлы в `standards/candidates/` и `patterns/{discovered,candidate}/` — **не нормативны**. Их нельзя применять как обязательные правила.

## Как применять стандарты

- Перед ответом, для которого есть утверждённый стандарт, следуй ему.
- Нарушение стандарта возможно только по явному указанию пользователя; в ответе отметь отклонение.
- Если стандарты конфликтуют — приоритет у более нового `approved_at`, сообщи о конфликте.

## Как фиксировать новые правила (цикл KMS)

Увидел повторяющуюся практику → **не меняй утверждённые стандарты сам**, а запусти цикл:

```
python -X utf8 scripts/kms.py similar "текст практики"          # 1. защита от дубликата
python -X utf8 scripts/kms.py observe <PAT-ID> --session <id> --note "что произошло"
python -X utf8 scripts/kms.py observe --title ... --description ... --session <id> --note ...   # новый паттерн
python -X utf8 scripts/kms.py propose <PAT-ID>                  # discovered/candidate -> стандарт-кандидат
python -X utf8 scripts/kms.py approve <PAT-ID> --by <человек>   # ТОЛЬКО решение человека
```

- Наблюдения из 3 разных сессий (`--session`) → паттерн автоматически становится `candidate`.
- `propose` создаёт `standards/candidates/STD-XXX.md` — это предложение, а не стандарт.
- `approve` / `reject` / `merge` выполняет **человек** (или агент по прямому указанию пользователя — записать, кто утвердил, в `--by`).
- Новые правила сообщай пользователю в формате: *«Предлагаю принять / отклонить / объединить с …»*.

## Навыки (Skills)

Подключены через `opencode.jsonc` → `"skills": ["./skills"]`:

| Skill | Когда использовать |
|---|---|
| `pattern-miner` | Заметил повторяющуюся практику, просьба «запомни/сохрани как правило» |
| `skill-creator` | Из утверждённого стандарта создать skill/шаблон |
| `output-standardizer` | Оформить ответ по утверждённым шаблонам и стандартам |
| `quality-reviewer` | Оценить кандидат в стандарт перед решением человека |
| `grill-me` | Пользователь просит «погоняй меня / допроси / grill me» по плану или дизайну, до начала реализации |

## Разработка 1С

Набор навыков и правил для анализа и разработки на 1С:Предприятие 8.3. Работает **по XML-выгрузке
конфигурации**: без EDT, без Напарника, без запущенной платформы и без базы. Синтаксис BSL, справку
платформы, поиск по коду и стандарты дает MCP-сервер `onec` (подключен в `opencode.jsonc`, правила -
`rules/workflow/onec-mcp.md`). Навыки работают и без него, но с пробелами в проверке.
Сборка EPF/ERF, загрузка в базу, хранилище, веб-публикация и прочий деплой в набор не входят.

**Запуск скриптов навыков** — из корня этого репозитория:

```powershell
powershell.exe -NoProfile -File skills/<навык>/scripts/<скрипт>.ps1 <параметры>
```

У большинства навыков есть Python-порт (`python skills/<навык>/scripts/<скрипт>.py`);
`1c-bsp-api` есть только на Python. Пути к выгрузке и файлы с кириллицей — см. `rules/workflow/1c-cyrillic-windows.md`.

### Порядок работы

1. **Анализ** — не угадывай имена: сначала `1c-config-index` (индекс всей выгрузки), затем `*-info` нужного объекта.
2. **Знания** — перед написанием кода прочитай правила темы из таблицы ниже.
3. **Запись** — код и XML; XML-артефакты (формы, СКД, макеты, объекты) — через `*-compile` / `*-edit`, а не руками.
4. **Проверка** — `1c-bsl-check` после каждой правки BSL, `*-validate` для каждого изменённого XML, `1c-query-validate` для запросов, `1c-bsl-validate` для вызовов общих модулей, `1c-code-review` перед сдачей.
5. **Отчёт** — по `templates/execution-report.md` (стандарт `STD-001`). В «Не проверено» всегда: выполнение на реальных данных; если сервер `onec` недоступен — еще синтаксис BSL и вызовы платформы.

### Маршрутизатор: задача → навыки → правила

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
| Метод или тип платформы | `help_search`, `help_get` сервера `onec` | `rules/workflow/onec-mcp.md` |
| Ревью кода | `1c-code-review`, `1c-bsl-check`, `1c-bsl-validate` | `rules/workflow/code-review-checklist.md`, `rules/workflow/review-bsl-dcs.md` |
| Разобраться в незнакомом коде | `1c-config-index`, `*-info`, `code_search` сервера `onec`, поиск `rg` по выгрузке | `rules/workflow/code-exploration-guide.md` |
| Ошибка во время выполнения, странное поведение | `1c-config-index`, `*-info`, поиск `rg` | `rules/bsl/1c-bsl-runtime-specifics.md`, `rules/bsl/1c-transactions-and-locks.md` |
| Описать объект, составить структуру документации | `1c-doc-structure` (сам вызывает нужные `*-info`) | `rules/workflow/code-exploration-guide.md` |
| Английские названия в документации | `1c-doc-terms` (перед выдачей любого документа) | — |
| План или дизайн до реализации | `grill-me` | — |

Постоянно в контексте (через `opencode.jsonc`) только `rules/performance/anti_patterns.md` и
`rules/workflow/1c-cyrillic-windows.md`; остальное читай по таблице, когда задача этого касается.

### Агенты

Субагенты лежат в `.opencode/agents/` и работают с этим набором и сервером `onec`:

| Агент | Для чего | Права |
|---|---|---|
| `1c-explorer` | Исследовать конфигурацию и код | только чтение |
| `1c-analyst` | Требования, ТЗ, структура документации, ответы на вопросы в терминах 1С | чтение, запись документов |
| `1c-developer` | Писать код, запросы, формы, СКД, макеты | чтение и запись |
| `1c-code-reviewer` | Ревью по каталогу дефектов | только чтение |
| `1c-performance-optimizer` | Запросы и циклы, узкие места | чтение и запись |

Повторяющиеся находки ревью и решения из `grill-me` фиксируй через `pattern-miner` (цикл KMS выше).

## Запреты

- ❌ Перезаписывать или удалять файлы `standards/<ID>/v*.md` (прежние версии — история).
- ❌ Изменять `patterns/journal.jsonl` вручную.
- ❌ Утверждать стандарты без решения человека.
- ❌ Хранить секреты/токены в репозитории.
- ❌ Выдумывать имена объектов, реквизитов, таблиц и методов 1С — только из выгрузки (`1c-config-index`, `*-info`, `1c-bsp-api check`).
- ❌ Писать «проверено», если проверял только по метаданным. Синтаксис проверен, только если `check_code` ответил без ошибок; выполнение не проверяется никогда.
- ❌ Править файлы `skills/1c-*`, `rules/` вручную без пометки в `vendor/NOTICE.md` — это код сторонних наборов, кроме собственных `1c-bsl-check`, `1c-doc-structure`, `1c-doc-terms` (см. там же, как обновлять).
