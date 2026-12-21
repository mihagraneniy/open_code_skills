---
description: Hand-edited metadata XML pitfalls — UUID uniqueness, validation, EDT-format traps. Load only when a skill cannot make the change or when reviewing broken metadata XML.
---

# Common XML Generation Pitfalls (Metadata and Forms)

Concrete recurring mistakes when generating or editing 1C metadata XML / MDO and managed-form XML by hand or with scripts. Apply when authoring metadata XML directly rather than via the skills.

> **Hand-editing is the exception, not a parallel path.** Metadata XML is changed through the skills: `1c-meta-compile` / `1c-meta-edit` for objects, `1c-form-compile` / `1c-form-edit` / `1c-form-add` for forms, `1c-skd-compile` / `1c-skd-edit` for СКД, `1c-mxl-compile` / `1c-template-add` for layouts. This file applies only to a one-line fix the skills cannot make and to reviewing existing files.

> **Never use hand-editing to get around a support refusal.** If the skill refused the edit because the object belongs to a typical configuration on vendor support and is locked ("на замке"), that refusal holds here too: a direct XML edit silently breaks future vendor updates. The answer is an extension (`1c-cfe-borrow` / `1c-cfe-patch-method`). A configuration on support is recognizable by `Ext/ParentConfigurations.bin` next to `Configuration.xml`; the support states are described in `docs/1c-support-state-spec.md`.

---

> **Sections 1–3 show EDT-format syntax (`*.mdo`, `*.form`).** This framework works with the Designer XML dump; EDT files are not edited here. Use the three traps to recognise a broken EDT file in review. A Designer `Form.xml` spells these elements differently (`<Pages>`, `<Page>`), so do not look for them there. Sections 4–5 apply to both formats.

## 1. TabularSections — no `LineNumber` standard attribute

Tabular sections (`табличные части`) **must not** contain a `<standardAttributes>` block with `LineNumber`. The platform adds it automatically; an explicit copy will cause a load error or duplication.

```xml
<!-- WRONG — remove this block from <tabularSections> -->
<standardAttributes>
  <dataHistory>Use</dataHistory>
  <name>LineNumber</name>
  <fillValue xsi:type="core:UndefinedValue"/>
  <fullTextSearch>Use</fullTextSearch>
  <minValue xsi:type="core:UndefinedValue"/>
  <maxValue xsi:type="core:UndefinedValue"/>
</standardAttributes>
```

The same rule applies to MDO (EDT format) `*.mdo` files — do not add a `LineNumber` standardAttribute to tabular sections; the EDT toolchain provides it implicitly.

---

## 2. `Pages` group — correct extInfo type name

The extInfo type is `PagesGroupExtInfo` (with letter "**s**"), not `PageGroupExtInfo`:

```xml
<!-- CORRECT -->
<type>Pages</type>
<extInfo xsi:type="form:PagesGroupExtInfo">
  <pagesRepresentation>Auto</pagesRepresentation>
  <currentRowUse>Auto</currentRowUse>
</extInfo>
```

A misspelled `PageGroupExtInfo` will silently break the form — the page group will not load in Designer / EDT.

---

## 3. `Page` element — must include `<enabled>true</enabled>`

For each `Page` element inside a `Pages` group, the `<enabled>` flag is required. Without it, Designer treats the page as disabled (or the form fails validation).

```xml
<type>Page</type>
<enabled>true</enabled>
```

---

## 4. UID / UUID — must be globally unique

All UIDs and UUIDs of new metadata objects, attributes, tabular sections must be **globally unique** across the configuration.

- Generate each UUID separately via `[guid]::NewGuid()` (PowerShell) or `uuid.uuid4()` (Python).
- Never reuse a UUID by copy-paste.
- Never use placeholder / sequential UUIDs (`a1b2c3d4...`, `b2c3d4e5...`).
- After bulk metadata generation, search the source tree for duplicate `uuid="..."` values.
- Keep the BOM and the line endings of an edited file as they were.

When adding metadata objects — also update `Configuration.xml` (`<ChildObjects>` ordering matters).

---

## 5. Validation

Whenever editing metadata XML by hand, run the matching validator right after the change:

- objects — `1c-meta-validate`; configuration root — `1c-cf-validate`;
- forms — `1c-form-validate`; СКД — `1c-skd-validate`; layouts — `1c-mxl-validate`.

This catches structural issues (missing required elements, wrong type names, broken references) before they reach the platform. Loading into a real infobase is not part of this framework, so a load error that only the platform reports stays unchecked — say so in the report.
