# Паттерны

Паттерн — кандидат в стандарт/шаблон/навык: повторяющаяся практика, зафиксированная на наблюдениях.

## Жизненный цикл

```
discovered ──(3 наблюдения)──▶ candidate ──(propose)──▶ standards/candidates/STD-XXX.md
                                                              │
                              ┌───────────────────────────────┼─────────────────────────┐
                              ▼ решение человека              ▼                         ▼
                         approve → patterns/approved/   reject → patterns/rejected/   merge → patterns/rejected/ (decision=merge)
                         standards/<STD>/vN.md
```

- `discovered/` — 1–2 наблюдения; идея зафиксирована, но не является ни кандидатом, ни правилом.
- `candidate/` — ≥ 3 наблюдений; можно вызвать `propose` и передать `quality-reviewer`.
- `approved/` — утверждено человеком, есть `standard_id` и файл `standards/<STD>/v<версия>.md`.
- `rejected/` — отклонено (`decision.action = reject`) или объединено с другим паттерном (`decision.action = merge`).

Авто-перевод возможен только `discovered → candidate`. `approved` ставится **только** командой `approve`.

## Карточка паттерна

Файл `patterns/<status>/PAT-YYYY-NNN.md` = YAML front matter + человекочитаемое тело.

| Поле | Назначение |
|---|---|
| `id` | `PAT-YYYY-NNN`, уникален |
| `title`, `description` | название и суть |
| `status` | `discovered` / `candidate` / `approved` / `rejected` (совпадает с папкой) |
| `signature[]` | ключевые слова для поиска дубликатов |
| `observations[]` | `{session, date, note}` — наблюдения |
| `examples[]` | примеры проявления |
| `scope` | область применения |
| `proposed_standard` | предлагаемая формулировка правила |
| `standard_id` | `STD-XXX` (после `propose`) |
| `created_at`, `last_observed` | даты |
| `decision` | `{action, date, note}` — итог решения человека |

Схема: `schemas/pattern.schema.json`.

## Журнал наблюдений

`patterns/journal.jsonl` — **append-only**: одна JSON-запись на строку, записи не редактируются и не удаляются. События: `observation`, `propose`, `approve`, `reject`, `merge`.

## Защита от дублирования

- `kms.py similar "<текст>"` — косинусная близость по мешку слов (порог 0.35).
- `kms.py observe ...` при создании нового паттерна сам проверяет похожие и **отказывается создавать** (код выхода 3), если найдены; повтор с `--force` — осознанное решение.
- При добавлении наблюдения к существующему паттерну похожие выводятся предупреждением («возможно, стоит объединить»).
