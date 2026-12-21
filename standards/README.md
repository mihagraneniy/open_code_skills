# Стандарты

- `standards/<STD-ID>/v<major.minor>.md` — **утверждённые** версии (`status: approved`). Файлы версий не перезаписываются и не удаляются: история в Git + соседние версии.
- Изменение правила = новая версия (`approve --version 1.1` или новый паттерн → кандидат → approve), старая остаётся на месте.
- `standards/candidates/STD-XXX.md` — **предложения** (`status: candidate`), не нормативны до решения человека.
- `standards/candidates/STD-XXX.review.json` — отчёт `quality-reviewer` по кандидату (`schemas/review-report.schema.json`); после `approve` хранится как `standards/<STD-ID>/v<версия>.review.json`.
- `standards/CHANGELOG.md` — журнал всех решений (approve / reject / merge).

## Схема front matter стандарта

| Поле | Описание |
|---|---|
| `id` | `STD-XXX` |
| `version` | `major.minor` (утверждённые версии; кандидат — `0.1`) |
| `title`, `rule`, `rationale`, `scope` | название, правило, обоснование, область применения |
| `status` | `candidate` / `approved` / `deprecated` |
| `source_patterns[]` | откуда пришло правило |
| `created_at`, `approved_at`, `approved_by` | атрибуты решения |

Схема: `schemas/standard.schema.json`.

## Применение

В начале работы агент читает `standards/*/v*.md` со статусом `approved` (см. `AGENTS.md`). Каждая версия заканчивается разделом «Как применять агенту».
