# Демонстрация полного цикла KMS

Тестовый пример: **«Структурированный отчёт о выполнении задачи»** — агент завершает работу отчётом с разделами
*Итог / Изменения / Проверка / Риски и дальнейшие шаги*.

Воспроизведение с нуля (в чистой копии репозитория):

```powershell
python -X utf8 scripts/kms.py demo --id PAT-2026-001 --by <ваше-имя>
```

## Шаг 1. pattern-miner: наблюдения

```powershell
python -X utf8 scripts/kms.py similar "Структурированный отчёт о выполнении задачи"
# -> Похожих паттернов не найдено — можно создавать новый паттерн.

python -X utf8 scripts/kms.py observe --title "Структурированный отчёт о выполнении задачи" `
  --description "Агент завершает работу отчётом с разделами Итог/Изменения/Проверка/Риски." `
  --signature отчет --signature итог --signature проверка `
  --session ses-demo-1 --note "Пользователь спросил «что сделано?» — итог восстанавливали из истории чата."
# -> Создан PAT-2026-001 [discovered]

python -X utf8 scripts/kms.py observe PAT-2026-001 --session ses-demo-2 --note "Не было перечня файлов и результата тестов."
python -X utf8 scripts/kms.py observe PAT-2026-001 --session ses-demo-3 --note "Структурированный отчёт принят без доработок."
# -> наблюдение #3: статус discovered -> candidate (нужно ≥3 разных --session; авто-переход только до candidate)
```

## Шаг 2. Предложение стандарта (без авто-утверждения)

```powershell
python -X utf8 scripts/kms.py propose PAT-2026-001
# -> standards/candidates/STD-001.md (status: candidate) — это предложение, а не стандарт
```

## Шаг 3. quality-reviewer: отчёт о проверке

`standards/candidates/STD-001.review.json` (после `approve` переносится в `standards/STD-001/v1.0.review.json`; схема `schemas/review-report.schema.json`):

| Проверка | Результат |
|---|---|
| проверяемость | ✅ правило проверяемо по наличию 4 разделов |
| наблюдения ≥ 3 | ✅ 3 независимых наблюдения |
| нет дубликата | ✅ `similar` не нашёл совпадений |
| минимально достаточно | ✅ хватает одного шаблона `templates/execution-report.md` |

Решение ревьюера: `accept` — рекомендация человеку принять как `STD-001 v1.0`.

## Шаг 4. Решение человека

```powershell
python -X utf8 scripts/kms.py approve PAT-2026-001 --by <ваше-имя> --version 1.0
# -> УТВЕРЖДЕНО: STD-001 v1.0 -> standards/STD-001/v1.0.md
# -> PAT-2026-001 перемещён в patterns/approved/
# -> запись в standards/CHANGELOG.md и patterns/journal.jsonl
```

Альтернативы: `reject PAT-2026-001 --reason "..."` или `merge PAT-2026-001 --into PAT-2026-XXX`.

## Шаг 5. Применение

- Агент читает `docs/brain/STD-001.md` (краткая карточка) и `standards/STD-001/v1.0.md` (полная версия).
- Формат ответа берётся из `templates/execution-report.md`.
- `output-standardizer` проверяет, что ответ соответствует утверждённому стандарту.

## Шаг 6. Защита от дублирования

Повторная попытка создать похожий паттерн:

```powershell
python -X utf8 scripts/kms.py observe --title "Отчёт о выполнении задачи" `
  --description "Нужен структурированный отчёт с итогом, изменениями и проверкой." --note "..."
# -> НАЙДЕНЫ ПОХОЖИЕ ПАТТЕРНЫ — новый паттерн не создан (код выхода 3)
#    0.90  PAT-2026-001 [approved] Структурированный отчёт о выполнении задачи
```

## Итоговое состояние

```
patterns/approved/PAT-2026-001.md      # карточка с 3 наблюдениями и решением approve
patterns/journal.jsonl                 # 5 записей: 3 observation, propose, approve
standards/STD-001/v1.0.md              # утверждённый стандарт
standards/STD-001/v1.0.review.json     # отчёт ревью (переносится сюда при approve)
standards/CHANGELOG.md                 # строка о решении
docs/brain/STD-001.md                  # краткая карточка для агентов
```
