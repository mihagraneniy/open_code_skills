---
name: 1c-mxl-validate
description: "Валидация макета табличного документа (MXL). Используй после создания или модификации макета для проверки корректности"
---

# /mxl-validate - валидация макета табличного документа (MXL)

> `<SKILL_DIR>` - папка этого навыка: OpenCode печатает ее в строке `Base directory for this skill`.
> Подставь полный путь, кавычки сохрани. Рабочую папку не меняй: остальные пути считаются от нее.

Проверяет Template.xml на структурные ошибки: индексы, ссылки на палитры, диапазоны именованных областей и объединений.

## Параметры

| Параметр | Обяз. | Умолч. | Описание |
|---------------|:-----:|---------|--------------------------------------------|
| TemplatePath | да | - | Путь к макету (директория или Template.xml) |
| Detailed | нет | - | Подробный вывод (все проверки, включая успешные) |
| MaxErrors | нет | 20 | Остановиться после N ошибок |

## Команда

```powershell
powershell.exe -NoProfile -File "<SKILL_DIR>/scripts/mxl-validate.ps1" -TemplatePath "Catalogs/Номенклатура/Templates/Макет"
powershell.exe -NoProfile -File "<SKILL_DIR>/scripts/mxl-validate.ps1" -TemplatePath "src/МояОбработка/Templates/ПечатнаяФорма"
```

