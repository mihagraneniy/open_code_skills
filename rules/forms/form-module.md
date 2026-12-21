---
description: Form-module BSL (`Form.Module.bsl`) — client-server directives, wired event handlers, reserved names, async, form data. Load when writing or changing form-module logic.
---

# Form Module Guidelines

This file owns form-module-specific topics: event-handler wiring, reserved names, form data. Other topics live in their own rules.

## Client-Server Interaction and Compilation Directives

Client-server split in form modules — `rules/forms/form_module_rules.md`; server calls in loops and other performance traps — `rules/performance/anti_patterns.md`.

## Async Programming

Patterns, pitfalls, and platform-version mapping (8.3.18+ `Асинх` / `Ждать` vs older `ОписаниеОповещения`) live in `rules/bsl/async-methods-1c.md`. Load it before writing client-side async code.

## Adding Form Event Handlers

> **IMPORTANT.** A handler procedure in `Form.Module.bsl` does nothing until the event hook is added to the form XML file (usually `Form.xml` in the parent directory of the module code).

The reverse holds too: every handler and command `Action` named in `Form.xml` must exist in the module exactly once, with the directive of its event — `&НаКлиенте` for client events and commands, `&НаСервере` for `*AtServer` events — and no more mandatory parameters than the platform passes. `1c-form-validate` only checks that each event in `Form.xml` names a handler; it does not open `Module.bsl`. Check the module yourself: Grep each handler name from `Form.xml` in `Module.bsl` and confirm one declaration with the right directive.

What the skills do with `Module.bsl`:

- `1c-form-add` creates the module with the empty canonical regions.
- `1c-form-compile` writes handler stubs (directive and parameters from its signature registry) **only when `Module.bsl` is missing or empty**. An existing non-empty module is kept byte-for-byte and new handlers are **not** appended — add them by hand. An event without a known signature gets no stub.
- `1c-form-edit` changes `Form.xml` only; procedures for the handlers it binds are added by hand.

After any of these calls, review the module together with `Form.xml`.

Event hooks in XML look like:

```xml
<Events>
	<Event name="OnOpen">ПриОткрытии</Event>
	<Event name="BeforeWrite">ПередЗаписью</Event>
	<Event name="OnCreateAtServer">ПриСозданииНаСервере</Event>
</Events>
```

The value inside the `<Event>` tag is the name of the handler procedure in the form module.

Common form events with their conventional handler names (a **non-exhaustive subset** — the platform exposes dozens of form, item, and table events; more in `rules/forms/forms_events.md`):

| XML Event Name | Russian Handler Name | Description |
|----------------|----------------------|-------------|
| `OnOpen` | `ПриОткрытии` | Client, when form opens |
| `OnClose` | `ПриЗакрытии` | Client, when form closes |
| `BeforeWrite` | `ПередЗаписью` | Client, before write |
| `AfterWrite` | `ПослеЗаписи` | Client, after write |
| `OnCreateAtServer` | `ПриСозданииНаСервере` | Server, form creation |
| `BeforeWriteAtServer` | `ПередЗаписьюНаСервере` | Server, before writing the object |
| `OnWriteAtServer` | `ПриЗаписиНаСервере` | Server, inside the write transaction |
| `AfterWriteAtServer` | `ПослеЗаписиНаСервере` | Server, after write |
| `OnReadAtServer` | `ПриЧтенииНаСервере` | Server, when reading object |

Do not confuse the client form event `AfterWrite` / `ПослеЗаписи` with the object-module event `ПриЗаписи` (`OnWrite`) — they are different events in different modules.

### Finding the right event

The table above is not authoritative. To see which events are actually used and how they are wired:

- Run `1c-form-info` on a similar existing form — every wired-up event is listed under each element with its handler name.
- Search the XML dump for `<Event name="...">` in other `Form.xml` files to find canonical examples of the event you need.
- The full list of events of a form-item type is in the platform syntax assistant; this framework does not check event names against the platform.

## Reserved Names

In 1C form modules, local variables **must not** be named after standard form-element properties. The full list and rationale — `rules/forms/1c-form-reserved-names.md`. The most common ones:

- `ПараметрыВыбора` (ChoiceParameters)
- `СвязиПараметровВыбора` (ChoiceParameterLinks)
- `СписокВыбора` (ChoiceList)
- `ПараметрыОтбора` (Filter)
- `ОтборСтрок` (RowFilter)

**Why.** In `&НаСервере` context of a form module the platform may interpret `ПараметрыВыбора = ...` as an attempt to set a form-element property, not to assign a local variable. If the value type does not match the expected one (`ФиксированныйМассив(ПараметрВыбора)`) — runtime error "Несоответствие типов" ("type mismatch").

**How to name.** Use concrete, contextual names:

```bsl
// Bad:
ПараметрыВыбора = Новый Массив;

// Good:
ПараметрыВыбораСтатьи = Новый Массив;
ПараметрыВыбораНоменклатуры = Новый Массив;
```

## Form Data

- Use `ДанныеФормыВЗначение()` / `ЗначениеВДанныеФормы()` to convert between form data and actual objects.
- The form methods `РеквизитФормыВЗначение()` / `ЗначениеВРеквизитФормы()` need the form context on the server: call them only from `&НаСервере` procedures — never from `&НаКлиенте`, `&НаСервереБезКонтекста` or `&НаКлиентеНаСервереБезКонтекста`. No script in this set catches such a call: check it in review. Reading `Объект.<Имя>` / `Запись.<Имя>` as form data is fine in client and server procedures alike.
- **Never pass an object to `ЗначениеЗаполнено()`** — the result of `РеквизитФормыВЗначение("Объект")`, a `СправочникОбъект` / `ДокументОбъект`, a record set. The platform raises «Проверка мутабельных значений на заполненность не поддерживается» at run time (the call compiles). Check what you actually mean: the reference (`ЗначениеЗаполнено(Объект.Ссылка)`), a specific attribute, or `ЭтоНовый()`.
- Bind object fields through the main attribute — `Объект.<Имя>` (`Запись.<Имя>` in a register record form) — and never add a form attribute with the same name as an object field: the value stays in the form and never reaches the object, and in a record form a flat copy costs the standard write commands.
- Remember that form attributes are not the same as object attributes — they are form-specific representations.
- Always check methods, functions, procedures, attributes, and elements for availability in the context of the directive (`&НаКлиенте`, `&НаСервере`, `&НаСервереБезКонтекста`, `&НаКлиентеНаСервереБезКонтекста`).

## Module Structure

The region template for form modules — `rules/bsl/module-structure.md → Form Module`; its regions are mandatory even when empty.
