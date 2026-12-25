---
name: 1c-cf-validate
description: "Валидация конфигурации 1С. Используй после создания или модификации конфигурации для проверки корректности"
---

# /cf-validate - валидация конфигурации 1С

> `<SKILL_DIR>` - папка этого навыка: OpenCode печатает ее в строке `Base directory for this skill`.
> Подставь полный путь, кавычки сохрани. Рабочую папку не меняй: остальные пути считаются от нее.

Проверяет Configuration.xml на структурные ошибки: XML well-formedness, InternalInfo, свойства, enum-значения, ChildObjects, DefaultLanguage, файлы языков, каталоги объектов. `version` файлов в `Ext/` сверяется с `Configuration.xml`.

## Параметры

| Параметр | Обяз. | Умолч. | Описание |
|------------|:-----:|---------|-------------------------------------------------|
| ConfigPath | да | - | Путь к Configuration.xml или каталогу выгрузки |
| Detailed | нет | - | Подробный вывод (все проверки, включая успешные) |
| MaxErrors | нет | 30 | Остановиться после N ошибок |
| OutFile | нет | - | Записать результат в файл (UTF-8 BOM) |

## Команда

```powershell
powershell.exe -NoProfile -File "<SKILL_DIR>/scripts/cf-validate.ps1" -ConfigPath "upload/cfempty"
powershell.exe -NoProfile -File "<SKILL_DIR>/scripts/cf-validate.ps1" -ConfigPath "upload/cfempty/Configuration.xml"
```
