# Сторонние материалы

Навыки и правила 1С в этом репозитории взяты из открытых наборов и адаптированы:
убраны сторонние MCP, EDT, 1С:Напарник и всё, что связано с деплоем. Ниже — откуда что взято и что изменено.

## Источники

| Набор | Коммит | Лицензия | Что взято |
|---|---|---|---|
| [IliasNizamutdinov/opencode_1c_rules_skills](https://github.com/IliasNizamutdinov/opencode_1c_rules_skills) | `4eb31b4` (2026-11-26) | MIT, [`LICENSE-opencode_1c_rules_skills`](LICENSE-opencode_1c_rules_skills) | 35 навыков `skills/1c-*` и `skills/composing-1c-queries`, правила в `rules/bsl`, `rules/bsp`, `rules/extensions`, `rules/forms`, `rules/performance`, `rules/queries`, `rules/skd`, `rules/workflow`, спецификации `docs/*-spec.md` |
| [Nikolay-Shirokov/cc-1c-skills](https://github.com/Nikolay-Shirokov/cc-1c-skills) | `69a6715` (2026-12-20) | MIT, [`LICENSE-cc-1c-skills`](LICENSE-cc-1c-skills) | Первоисточник скриптов навыков (через набор Ilias); напрямую не копировался |
| [comol/ai_rules_1c](https://github.com/comol/ai_rules_1c) | `2383000` (2026-12-21) | без лицензии, по словам автора в README: «Никакой лицензии, берите и используйте как хотите» | Навык `skills/1c-form-design`, агенты `.opencode/agents/1c-*.md`, правила `rules/bsl/module-structure.md`, `rules/forms/form-module.md`, `rules/metadata/metadata-xml-workarounds.md`, `rules/workflow/review-bsl-dcs.md` |

Авторы набора Ilias: IliasNizamutdinov, Desko77, Nick Shirokov и участники cc-1c-skills.

## Что изменено

- **Навыки Ilias:** скрипты (`scripts/*.ps1`, `*.py`) не менялись. В `SKILL.md` убраны шаги с MCP,
  AI-EDT, Напарником и `execute_query`; ссылки на навыки вне набора помечены «в этот набор не входит».
  У `composing-1c-queries` исправлено пустое описание (`description: ">"`).
- **Пути:** `skills/<навык>/...` в командах и ссылках заменены на `<SKILL_DIR>/...`, чтобы навыки работали
  из любой рабочей папки; в `SKILL.md` добавлено пояснение.
- **`1c-code-review`:** детекторы `code_review:*` дает BSL LS через onec-mcp, соответствие — в
  `references/bsl-ls-map.md`. Карточки каталога не менялись и упоминают EDT и Напарника: такие дефекты
  агент ищет чтением.
- **Доказательность:** в `1c-code-review` (порядок работы, формат отчета) и `review-bsl-dcs.md` добавлены
  сценарий, последствие и раздел «Гипотезы».
- **onec-mcp:** ссылки на собственный MCP-сервер добавлены в `1c-bsl-validate`, `1c-query-validate`,
  `1c-query-optimization`, `composing-1c-queries`, `1c-cfe-patch-method`, `1c-ssl-patterns`, `1c-bsp-api`,
  в правила `1c-coding-standards`, `query-optimization-tips`, `code-review-checklist`,
  `code-exploration-guide` и в агентов.
- **Правила Ilias:** шаги с MCP заменены офлайн-проверками навыков набора.
- **Материалы comol:** ссылки на сервер стандартов `standards(name=…)` и MCP-инструменты заменены
  путями к файлам и навыкам набора. `form-module.md` переписан под фактическое поведение скриптов
  Ilias (`1c-form-validate` не читает `Module.bsl`, `1c-form-compile` не дописывает в существующий модуль).
  Агенты переведены в формат OpenCode V2 (`mode: subagent`, массив `permissions`).
- **Правила Ilias:** баннер «подключен в `instructions`» заменён на «читается по требованию»
  у всех правил, кроме двух постоянно загружаемых.

## Собственное

`skills/1c-bsl-check`, `skills/1c-doc-structure`, `skills/1c-doc-terms`, `skills/1c-role-access`, `skills/1c-defect-tasks`, `skills/1c-user-guide`, `skills/session-trace`, `rules/workflow/onec-mcp.md`,
`rules/workflow/1c-framework.md`, `rules/workflow/1c-scenarios.json`, `rules/workflow/defect-evidence.md`, `rules/bsl/platform-false-defects.md` и
`skills/1c-code-review/references/bsl-ls-map.md` написаны для этого репозитория. Словарь `1c-doc-terms`
частично собран из соответствий в скриптах набора Ilias.

## Не взято

Навыки баз, сборки, хранилища и веб-публикации (`db-*`, `epf/erf-build`, `web-*`, `storage-ops`),
роли, XDTO, командный интерфейс, отраслевые наборы (КД, ЗУП, Клеверенс, 1С 7.7), все навыки
и правила, требующие MCP/EDT/Напарника, утилитарные навыки не про 1С.
Из comol не взяты `1c-layout-from-excel` (нужны OfficeCLI и `1c-data-mcp`) и правила `dcs-design`,
`dcs-advanced-composition`, `registers-design`, `systematic-debugging`, `platform-solutions`:
без MCP-сервера стандартов от них остаются только заголовки.

## Как обновлять

1. Склонировать свежую версию источника рядом.
2. Сравнить скрипты навыков (`skills/<навык>/scripts`) — их можно заменять целиком.
3. `SKILL.md` и правила переносить вручную: в них наши правки (см. «Что изменено»).
4. Обновить коммит в таблице «Источники».
5. Проверить, что не вернулись пути от рабочей папки (вместо них — `<SKILL_DIR>/...`):
   ```powershell
   rg "(-File|python) .?skills/" skills rules
   ```
6. Проверить, что не вернулись ссылки на сторонние MCP (свой сервер `onec` допустим):
   ```powershell
   rg -i "mcp|naparnik|напарник|ai-edt|execute_query|validate_query" skills rules
   ```
