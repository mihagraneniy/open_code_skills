# Диагностики BSL LS и карточки каталога

Детектор `code_review:<Код>` в карточках - это диагностика BSL LS с тем же кодом. В наборе ее дает
`check_code` сервера onec. Важность бери из карточки, а не из уровня в ответе.

| Диагностика | Карточка | Важность |
|---|---|---|
| BeginTransactionBeforeTryCatch | TXN-01 | Major |
| BeginTransactionBeforeTryCatch | TXN-02 | Major |
| CommitTransactionOutsideTryCatch | TXN-03 | Major |
| CreateQueryInCycle | PERF-01 | Critical |
| DeprecatedMessage | CLIENT-04 | Major |
| FieldsFromJoinsWithoutIsNull | QUERY-12 | Minor |
| IfElseIfEndsWithElse | MODEL-14 | Major |
| JoinWithSubQuery | QUERY-06 | Major |
| JoinWithVirtualTable | QUERY-07 | Major |
| LogicalOrInTheWhereSectionOfQuery | QUERY-08 | Major |
| NestedStatements | MODEL-01 | Minor |
| PrivilegedModuleMethodCall | SEC-02 | Critical |
| QueryNestedFieldsByDot | QUERY-04 | Major |
| SelectTopWithoutOrderBy | QUERY-18 | Minor |
| SetPrivilegedMode | SEC-02 | Critical |
| UnionAll | QUERY-09 | Minor |
| UsingFindElementByString | PERF-06 | Minor |
| VirtualTableCallWithoutParameters | QUERY-02 | Major |
| WrongUseOfRollbackTransactionMethod | TXN-04 | Major |

- `BeginTransactionBeforeTryCatch` подходит к двум карточкам: TXN-01, если `НачатьТранзакцию` стоит внутри
  `Попытка`, TXN-02, если между `НачатьТранзакцию` и `Попытка` стоят операторы. Решает чтение кода.
- `FieldsFromJoinsWithoutIsNull` в BSL LS по умолчанию выключена: без гейтового конфига
  (`assets/README.md`) ее молчание ничего не значит.
- `PrivilegedModuleMethodCall` зависит от метаданных общих модулей. При проверке одного файла ее
  молчание SEC-02 не закрывает - проверь чтением.
- Диагностика без карточки - находка вне каталога: пиши `BSLLS:<Код>` вместо идентификатора и определяй
  важность по `severity.md`. `ParseError` - всегда Critical: модуль не скомпилируется.
- Нет диагностики - не доказательство отсутствия дефекта: у остальных карточек детектора в BSL LS нет.
