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
├── opencode.jsonc              # подключение skills к OpenCode
├── AGENTS.md                   # правила для агентов (что читать, как фиксировать паттерны)
├── skills/                     # Skills OpenCode (ID = имя папки)
│   ├── pattern-miner/SKILL.md
│   ├── skill-creator/SKILL.md
│   ├── output-standardizer/SKILL.md
│   ├── quality-reviewer/SKILL.md
│   └── grill-me/SKILL.md       # допрос по плану/дизайну до общего понимания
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
    └── demo-cycle.md           # разбор демонстрационного цикла
```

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

3. **Проверка**: в новой сессии OpenCode список навыков должен содержать `pattern-miner`, `skill-creator`, `output-standardizer`, `quality-reviewer`, `grill-me`. Если сессия была открыта до создания файлов — перезапустите OpenCode или откройте новую сессию из папки репозитория.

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
