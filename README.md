# AI Knowledge Management System для OpenCode

Git-репозиторий, в котором агенты OpenCode **накапливают знания о работе** и превращают их в проверенные стандарты, шаблоны и навыки — без автоматического изменения утверждённых правил.

## Идея

```
наблюдение → паттерн (discovered) → кандидат (candidate, ≥3 наблюдений)
           → предложение стандарта (standards/candidates/) → ревью (quality-reviewer)
           → решение человека (approve / reject / merge) → утверждённый стандарт (standards/<ID>/vN.md)
           → шаблон / skill (skill-creator) → применяется в следующих задачах
```

Ключевые принципы:

- **Человек утверждает.** Автоматически возможен только переход `discovered → candidate`. `approved` — только команда `approve` с указанием, кто утвердил.
- **Защита от дублирования.** Перед созданием паттерна — поиск похожих (`similar`); при совпадении создание блокируется.
- **Минимализм.** Не плодим пустые skills: сначала журнал наблюдений, потом — при необходимости — шаблон или skill.
- **Версионирование.** Утверждённые стандарты живут в `standards/<ID>/v<major.minor>.md`; версии не перезаписываются, история — в Git и `standards/CHANGELOG.md`.

## Структура

```
.
├── opencode.jsonc              # подключение skills, постоянных правил и MCP-сервера onec
├── AGENTS.md                   # правила для агентов + маршрутизатор задач 1С
├── .opencode/agents/           # субагенты 1С (explorer, analyst, developer, code-reviewer, performance-optimizer)
├── skills/                     # Skills OpenCode (ID = имя папки)
│   ├── pattern-miner/SKILL.md
│   ├── skill-creator/SKILL.md
│   ├── output-standardizer/SKILL.md
│   ├── quality-reviewer/SKILL.md
│   ├── grill-me/SKILL.md       # допрос по плану/дизайну до общего понимания
│   └── 1c-*/, composing-1c-queries/   # навыки 1С (см. «Разработка 1С»)
├── rules/                      # правила 1С по темам: bsl, bsp, extensions, forms, metadata,
│                               #   performance, queries, skd, workflow
├── vendor/                     # источники навыков 1С, лицензии, как обновлять
├── standards/
│   ├── README.md
│   ├── CHANGELOG.md            # журнал решений по стандартам
│   ├── candidates/             # предложения (не нормативны)
│   └── <STD-ID>/v<версия>.md   # утверждённые версии
├── patterns/
│   ├── README.md
│   ├── journal.jsonl           # append-only журнал наблюдений
│   ├── discovered/  candidate/  approved/  rejected/
├── templates/                  # шаблоны документов и ответов
├── schemas/                    # JSON Schema: pattern, standard, review-report
├── scripts/
│   ├── kms.py                  # CLI управления знаниями
│   └── test_kms.py             # smoke-тест полного цикла
└── docs/
    ├── demo-cycle.md           # разбор демонстрационного цикла
    └── *-spec.md               # спецификации форматов 1С (DSL форм, СКД, MXL, метаданных)
```

## Разработка 1С

Набор для анализа и разработки на 1С:Предприятие 8.3: метаданные, формы, код, запросы, СКД,
макеты и печатные формы. Работает **по XML-выгрузке конфигурации** — без EDT, 1С:Напарника,
платформы и базы. Проверку BSL, справку платформы и поиск по коду добавляет MCP-сервер
[onec-mcp](https://github.com/mihagraneniy/mcp_for_opencode_bsl). Деплой (базы, сборка EPF/ERF, хранилище, веб-публикация) в набор не входит.

Требования: Windows PowerShell 5.1+ (скрипты навыков). Python 3 — для Python-портов и `1c-bsp-api`.

| Группа | Навыки |
|---|---|
| Анализ | `1c-config-index`, `1c-cf-info`, `1c-meta-info`, `1c-subsystem-info`, `1c-cfe-diff`, `1c-form-info`, `1c-skd-info`, `1c-mxl-info` |
| Знания | `composing-1c-queries`, `1c-query-optimization`, `1c-bsp-api`, `1c-ssl-patterns`, `1c-form-patterns`, `1c-form-design` |
| Документация | `1c-doc-structure` — структура описания объекта, заполненная фактами из выгрузки; `1c-doc-terms` — замена английских названий русскими терминами 1С |
| Запись | `1c-meta-compile`, `1c-meta-edit`, `1c-form-compile`, `1c-form-decompile`, `1c-form-edit`, `1c-form-add`, `1c-skd-compile`, `1c-skd-decompile`, `1c-skd-edit`, `1c-mxl-compile`, `1c-mxl-decompile`, `1c-template-add`, `1c-cfe-borrow`, `1c-cfe-patch-method` |
| Проверка | `1c-bsl-check` (BSL LS), `1c-meta-validate`, `1c-cf-validate`, `1c-form-validate`, `1c-skd-validate`, `1c-mxl-validate`, `1c-query-validate`, `1c-bsl-validate`, `1c-code-review` |

Какой навык и какие правила брать под задачу — таблица «Маршрутизатор» в `AGENTS.md`.
Источники, лицензии и что изменено — `vendor/NOTICE.md`.

### Сервер onec-mcp

Подключен в `opencode.jsonc` по адресу `http://127.0.0.1:8000/mcp`. Установка — по `INSTALL.md` его
репозитория. Чтобы диагностики совпадали с каталогом ревью, положите содержимое
`skills/1c-code-review/assets/bsl-ls-gate.json` в `config/bsl-language-server.json` сервера.
Подключаете навыки к другому проекту — перенесите туда и раздел `mcp` из `opencode.jsonc`.

Сервер необязателен: без него навыки работают, а синтаксис BSL и вызовы платформы агент указывает в
«Не проверено».

**Чего набор не проверяет:** выполнение запросов и кода на реальных данных. Агент обязан писать это в
разделе «Не проверено».

## Быстрый старт

Требования: Python 3.11+ и пакет `jsonschema` (`pip install jsonschema`).

```powershell
python -X utf8 scripts/kms.py validate                 # проверка схем и целостности
python -X utf8 scripts/kms.py list                     # список паттернов
python -X utf8 scripts/kms.py similar "текст практики" # поиск дубликатов
python -X utf8 scripts/kms.py demo                     # полный цикл на тестовом примере
python -X utf8 scripts/test_kms.py                     # автотест (во временной копии)
```

## Команды CLI

| Команда | Назначение |
|---|---|
| `validate` | Проверить JSON Schema, соответствие статуса папке, число независимых сессий, версии стандартов, «осиротевшие» отчёты ревью |
| `similar <текст> [--file f] [--threshold 0.35]` | Найти похожие паттерны, включая отклонённые с причиной (защита от дублирования) |
| `observe [PAT-ID] --session S --note N [--title --description --signature --example --scope --proposed --force]` | Добавить наблюдение или создать новый паттерн. В `candidate` переводят ≥3 **разных** `--session`; к `rejected` — только с `--force` |
| `list [--status ...]` | Список паттернов |
| `show PAT-ID` | Показать карточку |
| `propose PAT-ID [--force]` | Создать кандидат стандарта `standards/candidates/STD-XXX.md` (ID — сквозная нумерация) |
| `approve PAT-ID --by <имя> [--version 1.0] [--rule ...]` | **Решение человека**: утвердить стандарт |
| `reject PAT-ID --reason ...` | Отклонить паттерн/кандидат |
| `merge PAT-ID --into PAT-ID [--note ...]` | Объединить дубликат с существующим паттерном |
| `demo [--id PAT-2026-001] [--by ...] [--stop-before-approval]` | Демонстрация полного цикла |

Коды выхода `observe`: `0` — успех, `2` — не хватает аргументов, `3` — найден похожий паттерн (создание заблокировано).

## Подключение к OpenCode

1. **В этом репозитории** — `opencode.jsonc` уже содержит:
   ```jsonc
   { "$schema": "https://opencode.ai/config.json", "skills": ["./skills"] }
   ```
   Относительный путь резолвится от рабочей директории, из которой запущен OpenCode, поэтому запускайте OpenCode из корня репозитория (или укажите абсолютный путь).

2. **Глобально для всех проектов** — добавьте в `~/.config/opencode/opencode.json` абсолютный путь к папке `skills` вашей копии репозитория:
   ```json
   { "skills": ["<путь-к-репозиторию>/skills"] }
   ```
   Ограничение: KMS-скиллы (`pattern-miner`, `quality-reviewer`, `skill-creator`, `output-standardizer`) работают с файлами этого репозитория (`scripts/kms.py`, `standards/`, `patterns/`, `templates/`). В другом проекте агент должен вызывать `python -X utf8 <путь-к-репозиторию>/scripts/kms.py ...` — скрипт сам находит корень KMS по своему расположению. `grill-me` от репозитория не зависит и работает где угодно.

3. **Проверка**: в новой сессии OpenCode список навыков должен содержать `pattern-miner`, `skill-creator`, `output-standardizer`, `quality-reviewer`, `grill-me` и навыки `1c-*` (например, `1c-config-index`, `1c-skd-info`). Если сессия была открыта до создания файлов — перезапустите OpenCode или откройте новую сессию из папки репозитория.

4. **Правила для агентов** — `AGENTS.md` в корне подхватывается автоматически (инструкции проекта).

### Для другого проекта

Skill'ы по умолчанию **не видны** в других проектах — подключение ограничено рабочей директорией, указанной в `skills`. Варианты:

- **Вариант А (глобально, все проекты).** В `~/.config/opencode/opencode.json`:
  ```json
  { "skills": ["C:/Users/zhirnovaiu/Documents/Проект по умолчанию/skills"] }
  ```
  Просканированы будут только 4 базовых навыка (`pattern-miner`, `skill-creator`, `output-standardizer`, `quality-reviewer`). `AGENTS.md`, `standards/` и `scripts/kms.py` при этом в другой проект не попадают.
- **Вариант Б (только один проект).** В `opencode.json` нужного проекта — тот же абсолютный путь, например:
  ```json
  { "skills": ["C:/Users/zhirnovaiu/Documents/Проект по умолчанию/skills"] }
  ```
- **Полный набор (стандарты, шаблоны, CLI).** Склонируйте репозиторий внутрь проекта (подпапка, например `kms/`) и укажите `skills` на `<проект>/kms/skills`; `AGENTS.md` репозитория добавьте в инструкции проекта или скопируйте нужное. Тогда команды `python -X utf8 kms/scripts/kms.py …` работают с данными проекта.

Пример проверки на другом проекте (с отдельным сервером): `GET /api/skill?location.directory=<другой_проект>` в логах показывает только глобальные и проектные источники — наши навыки отсутствуют, пока путь не прописан. После добавления пути они появляются без перезапуска OpenCode.

## Демонстрация полного цикла

См. `docs/demo-cycle.md` — пошаговый разбор `kms.py demo`: 3 наблюдения → кандидат → предложение стандарта → отчёт ревью → решение человека → утверждённый `STD-001 v1.0`.

## Лицензия

Внутренний репозиторий команды; используйте по согласованию с владельцем.
