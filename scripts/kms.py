#!/usr/bin/env python3
"""AI Knowledge Management System (KMS) CLI.

Минимальный инструмент для управления знаниями OpenCode-агентов:
  * журнал наблюдений (patterns/journal.jsonl, append-only);
  * карточки паттернов patterns/<status>/PAT-YYYY-NNN.md (YAML front matter + тело);
  * стандарты standards/<ID>/v<major.minor>.md + standards/CHANGELOG.md;
  * защита от дублирования (поиск похожих паттернов по signature/тексту);
  * утверждение стандартов ТОЛЬКО вручную (approve), авто-перевод только discovered -> candidate.

Зависимости: Python 3.11+ (stdlib) и пакет `jsonschema` для проверки `validate`.
Запуск на Windows: `python -X utf8 scripts/kms.py <command> ...`
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PATTERNS = ROOT / "patterns"
JOURNAL = PATTERNS / "journal.jsonl"
STANDARDS = ROOT / "standards"
SCHEMAS = ROOT / "schemas"

STATUSES = ("discovered", "candidate", "approved", "rejected")
CANDIDATE_THRESHOLD = 3  # наблюдений, после которых паттерн становится кандидатом
SIMILAR_THRESHOLD = 0.35  # порог косинусной близости для предупреждения о дубликате

# --------------------------------------------------------------------------
# YAML front matter (простой плоский формат: скаляры, списки строк, списки
# объектов, вложенные объекты из скаляров). Полноценный YAML не нужен.
# --------------------------------------------------------------------------

_PLAIN_SAFE = re.compile(r'^[A-Za-z0-9_./@+\- ]+$')
# Строки, которые настоящий YAML-парсер прочитает как число ("1.0" -> 1.0, "1.10" -> 1.1): всегда в кавычках.
_NUMBER_LIKE = re.compile(r'^[-+]?(\d+(\.\d*)?|\.\d+)([eE][-+]?\d+)?$')


def _yaml_scalar(value) -> str:
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, dt.date):
        return value.isoformat()
    text = str(value)
    if text == "":
        return '""'
    if (_PLAIN_SAFE.match(text) and text.strip() == text and not _NUMBER_LIKE.match(text)
            and text.lower() not in ("null", "true", "false", "yes", "no", "~")):
        return text
    return json.dumps(text, ensure_ascii=False)


def dump_front_matter(data: dict) -> str:
    lines = ["---"]
    for key, value in data.items():
        if isinstance(value, dict):
            lines.append(f"{key}:")
            for sub_key, sub_val in value.items():
                lines.append(f"  {sub_key}: {_yaml_scalar(sub_val)}")
        elif isinstance(value, list):
            if not value:
                lines.append(f"{key}: []")
            else:
                lines.append(f"{key}:")
                for item in value:
                    if isinstance(item, dict):
                        first = True
                        for sub_key, sub_val in item.items():
                            prefix = "  - " if first else "    "
                            lines.append(f"{prefix}{sub_key}: {_yaml_scalar(sub_val)}")
                            first = False
                    else:
                        lines.append(f"  - {_yaml_scalar(item)}")
        else:
            lines.append(f"{key}: {_yaml_scalar(value)}")
    lines.append("---")
    return "\n".join(lines) + "\n"


def _parse_scalar(text: str):
    text = text.strip()
    if text in ("", "null", "~"):
        return None
    if text in ("true", "false"):
        return text == "true"
    if text.startswith('"'):
        return json.loads(text)
    if text.startswith("'") and text.endswith("'"):
        return text[1:-1].replace("''", "'")
    if re.fullmatch(r"-?\d+", text):
        return int(text)
    return text


def parse_front_matter(text: str) -> tuple[dict, str]:
    """Возвращает (front_matter_dict, body)."""
    norm = text.replace("\r\n", "\n")
    if not norm.startswith("---\n"):
        raise ValueError("Файл не содержит YAML front matter (--- в первой строке)")
    end = norm.find("\n---\n", 4)
    if end == -1:
        raise ValueError("Не закрыт YAML front matter (---)")
    block = norm[4:end]
    body = norm[end + 5:].lstrip("\n")
    data: dict = {}
    current_key = None
    current_list = None
    current_item = None
    for raw_line in block.split("\n"):
        if not raw_line.strip():
            continue
        indent = len(raw_line) - len(raw_line.lstrip(" "))
        line = raw_line.strip()
        if indent == 0:
            key, _, rest = line.partition(":")
            key = key.strip()
            rest = rest.strip()
            current_item = None
            if rest == "":
                current_key, current_list = key, None
                data[key] = None
            elif rest == "[]":
                data[key] = []
                current_key, current_list = None, None
            else:
                data[key] = _parse_scalar(rest)
                current_key, current_list = None, None
        elif line.startswith("- ") and indent >= 2 and current_key:
            item_text = line[2:].strip()
            if current_list is None:
                current_list = []
                data[current_key] = current_list
            if ":" in item_text and not item_text.startswith(('"', "'")) and re.match(r"^[A-Za-z_][A-Za-z0-9_]*:", item_text):
                sub_key, _, sub_rest = item_text.partition(":")
                current_item = {sub_key.strip(): _parse_scalar(sub_rest)}
                current_list.append(current_item)
            else:
                current_list.append(_parse_scalar(item_text))
                current_item = None
        elif indent >= 2 and current_key:
            # вложенный объект "  key: value" или продолжение - item "    key: value"
            sub_key, _, sub_rest = line.partition(":")
            if current_item is not None and indent >= 4:
                current_item[sub_key.strip()] = _parse_scalar(sub_rest)
            else:
                if data[current_key] is None or not isinstance(data[current_key], dict):
                    data[current_key] = {}
                data[current_key][sub_key.strip()] = _parse_scalar(sub_rest)
                current_item = None
    return data, body


# --------------------------------------------------------------------------
# Общие утилиты
# --------------------------------------------------------------------------

def today() -> str:
    return dt.date.today().isoformat()


def now_iso() -> str:
    return dt.datetime.now().astimezone().isoformat(timespec="seconds")


def write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def read_text(path: Path) -> str:
    with open(path, "r", encoding="utf-8") as fh:
        return fh.read()


def load_schema(name: str) -> dict:
    return json.loads(read_text(SCHEMAS / name))


def validate_against_schema(data: dict, schema_name: str) -> list[str]:
    try:
        import jsonschema
    except ImportError:  # pragma: no cover
        return ["Пакет jsonschema не установлен: pip install jsonschema"]
    schema = load_schema(schema_name)
    validator = jsonschema.Draft202012Validator(schema)
    errors = []
    for err in sorted(validator.iter_errors(data), key=lambda e: list(e.absolute_path)):
        loc = "/".join(str(p) for p in err.absolute_path) or "<root>"
        errors.append(f"{loc}: {err.message}")
    return errors


def _tokenize(text: str) -> list[str]:
    text = text.lower().replace("ё", "е")
    words = re.findall(r"[a-zа-я0-9]+", text)
    return [w for w in words if len(w) >= 3]


def similarity(text_a: str, text_b: str) -> float:
    """Косинусная близость по мешку слов (без внешних зависимостей)."""
    from collections import Counter
    a, b = Counter(_tokenize(text_a)), Counter(_tokenize(text_b))
    if not a or not b:
        return 0.0
    common = set(a) & set(b)
    dot = sum(a[w] * b[w] for w in common)
    norm_a = sum(v * v for v in a.values()) ** 0.5
    norm_b = sum(v * v for v in b.values()) ** 0.5
    return dot / (norm_a * norm_b) if norm_a and norm_b else 0.0


def pattern_payload(card: dict) -> str:
    """Текст карточки для сравнения по схожести."""
    return " ".join([card.get("title", ""), card.get("description", ""), " ".join(card.get("signature", []))])


def find_card_path(pattern_id: str) -> Path | None:
    for status in STATUSES:
        path = PATTERNS / status / f"{pattern_id}.md"
        if path.exists():
            return path
    return None


def load_card(path: Path) -> tuple[dict, str]:
    return parse_front_matter(read_text(path))


def save_card(card: dict, body: str, path: Path | None = None) -> Path:
    if path is None:
        path = PATTERNS / card["status"] / f"{card['id']}.md"
    write_text(path, dump_front_matter(card) + "\n" + body.rstrip() + "\n")
    return path


def all_patterns() -> list[tuple[Path, dict, str]]:
    result = []
    for status in STATUSES:
        folder = PATTERNS / status
        if not folder.exists():
            continue
        for path in sorted(folder.glob("PAT-*.md")):
            card, body = load_card(path)
            result.append((path, card, body))
    return result


def load_standard(standard_id: str, version: str) -> dict:
    path = STANDARDS / standard_id / f"v{version}.md"
    data, _ = parse_front_matter(read_text(path))
    return data


def next_pattern_id() -> str:
    year = dt.date.today().year
    existing = [int(c["id"].rsplit("-", 1)[1]) for _, c, _ in all_patterns() if c.get("id", "").startswith(f"PAT-{year}-")]
    return f"PAT-{year}-{max(existing, default=0) + 1:03d}"


_STD_NUM = re.compile(r"^STD-(\d+)$")


def next_standard_id() -> str:
    """Следующий свободный STD-NNN (сквозная нумерация, не зависит от года паттерна).

    Учитывает утверждённые стандарты, кандидатов и standard_id во всех карточках
    (в том числе отклонённых), чтобы ID никогда не переиспользовался.
    """
    used: set[int] = set()
    names = [p.name for p in STANDARDS.glob("STD-*") if p.is_dir()]
    names += [p.stem for p in (STANDARDS / "candidates").glob("STD-*.md")]
    names += [c.get("standard_id") or "" for _, c, _ in all_patterns()]
    for name in names:
        m = _STD_NUM.match(name)
        if m:
            used.add(int(m.group(1)))
    return f"STD-{max(used, default=0) + 1:03d}"


def distinct_sessions(card: dict) -> int:
    """Число независимых наблюдений = число разных сессий."""
    return len({o.get("session") for o in card.get("observations", [])})


def review_path(standard_id: str) -> Path:
    return STANDARDS / "candidates" / f"{standard_id}.review.json"


def default_body(card: dict) -> str:
    lines = [
        f"# {card['id']} — {card['title']}",
        "",
        card["description"],
        "",
        "## Предлагаемое правило",
        "",
        card["proposed_standard"],
        "",
        "## Область применения",
        "",
        card["scope"],
        "",
        "## Примеры",
        "",
    ]
    lines += [f"- {ex}" for ex in card["examples"]]
    lines += ["", "## Наблюдения", ""]
    for obs in card["observations"]:
        lines.append(f"- {obs['date']} · `{obs['session']}` — {obs['note']}")
    lines += ["", "## Решение", ""]
    decision = card.get("decision")
    if decision:
        lines.append(f"{decision['action']} · {decision['date']} — {decision['note']}")
    else:
        lines.append("Ожидает решения человека: принять / отклонить / объединить (см. `quality-reviewer`).")
    return "\n".join(lines)


def append_journal(record: dict) -> None:
    JOURNAL.parent.mkdir(parents=True, exist_ok=True)
    with open(JOURNAL, "a", encoding="utf-8", newline="\n") as fh:
        fh.write(json.dumps(record, ensure_ascii=False) + "\n")


def similar_patterns(text: str, exclude_id: str | None = None, threshold: float = SIMILAR_THRESHOLD,
                     include_rejected: bool = False) -> list[tuple[float, dict, Path]]:
    scored = []
    for path, card, _ in all_patterns():
        if card["id"] == exclude_id or (card.get("status") == "rejected" and not include_rejected):
            continue
        score = similarity(text, pattern_payload(card))
        if score >= threshold:
            scored.append((round(score, 3), card, path))
    scored.sort(key=lambda x: x[0], reverse=True)
    return scored


# --------------------------------------------------------------------------
# Команды
# --------------------------------------------------------------------------

def cmd_validate(_args) -> int:
    problems: list[str] = []
    journal_ids = set()
    if JOURNAL.exists():
        for lineno, line in enumerate(read_text(JOURNAL).splitlines(), 1):
            if not line.strip():
                continue
            try:
                record = json.loads(line)
            except json.JSONDecodeError as exc:
                problems.append(f"patterns/journal.jsonl:{lineno}: невалидный JSON ({exc})")
                continue
            if record.get("event") == "observation":
                journal_ids.add(record.get("pattern_id"))
    cards = all_patterns()
    for path, card, _ in cards:
        rel = path.relative_to(ROOT).as_posix()
        for err in validate_against_schema(card, "pattern.schema.json"):
            problems.append(f"{rel}: {err}")
        if path.parent.name != card.get("status"):
            problems.append(f"{rel}: status={card.get('status')} не совпадает с папкой {path.parent.name}")
        if card.get("status") in ("candidate", "approved") and distinct_sessions(card) < CANDIDATE_THRESHOLD:
            problems.append(f"{rel}: статус {card.get('status')} при {distinct_sessions(card)} независимых сессиях (< {CANDIDATE_THRESHOLD})")
        if card.get("status") == "approved" and not card.get("standard_id"):
            problems.append(f"{rel}: approved без standard_id")
        if card.get("id") not in journal_ids and journal_ids:
            problems.append(f"{rel}: нет ни одной записи в journal.jsonl")
    # стандарты
    for path in sorted(STANDARDS.rglob("*.md")):
        if path.name == "CHANGELOG.md" or path.name == "README.md":
            continue
        data, _ = parse_front_matter(read_text(path))
        rel = path.relative_to(ROOT).as_posix()
        for err in validate_against_schema(data, "standard.schema.json"):
            problems.append(f"{rel}: {err}")
        if data.get("status") == "candidate" and "candidates" not in path.parts:
            problems.append(f"{rel}: candidate вне standards/candidates/")
        if data.get("status") == "approved" and "candidates" in path.parts:
            problems.append(f"{rel}: approved внутри standards/candidates/")
        if "candidates" not in path.parts and isinstance(data.get("version"), str):
            if path.name != f"v{data['version']}.md":
                problems.append(f"{rel}: имя файла не совпадает с версией v{data['version']}.md")
    # отчёты ревью в candidates/ должны лежать рядом со своим кандидатом
    for path in sorted((STANDARDS / "candidates").glob("*.review.json")):
        std_id = path.name[: -len(".review.json")]
        if not (STANDARDS / "candidates" / f"{std_id}.md").exists():
            problems.append(f"{path.relative_to(ROOT).as_posix()}: отчёт ревью без кандидата {std_id}.md")
    if problems:
        print("Ошибки валидации:")
        for p in problems:
            print("  -", p)
        return 1
    print(f"OK: {len(cards)} паттерн(ов), журнал: {len(journal_ids)} id")
    return 0


def cmd_similar(args) -> int:
    text = args.text or (Path(args.file).read_text(encoding="utf-8") if args.file else "")
    if not text:
        print("Укажите текст или --file", file=sys.stderr)
        return 2
    matches = similar_patterns(text, threshold=args.threshold, include_rejected=True)
    if not matches:
        print("Похожих паттернов не найдено — можно создавать новый паттерн.")
        return 0
    print("Похожие паттерны (проверьте, возможно, это дубликат):")
    for score, card, path in matches:
        print(f"  {score:.2f}  {card['id']}  [{card['status']}]  {card['title']}  ({path.relative_to(ROOT).as_posix()})")
        decision = card.get("decision")
        if card.get("status") == "rejected" and decision:
            print(f"        отклонён ({decision['action']}, {decision['date']}): {decision['note']}")
    return 0


def _resolve_pattern(pattern_id: str) -> Path:
    path = find_card_path(pattern_id)
    if not path:
        raise SystemExit(f"Паттерн {pattern_id} не найден")
    return path


def cmd_observe(args) -> int:
    session = args.session
    note = args.note
    date = args.date or today()
    if args.pattern:
        path = _resolve_pattern(args.pattern)
        card, body = load_card(path)
        if card["status"] == "rejected" and not args.force:
            decision = card.get("decision") or {}
            print(f"{card['id']} отклонён ({decision.get('note', 'без причины')}). Наблюдение не добавлено.", file=sys.stderr)
            print("Если появились новые основания — повторите с --force.", file=sys.stderr)
            return 1
        headline = args.title or card["title"]
        compare_text = " ".join([headline, card.get("description", ""), " ".join(card.get("signature", [])), note])
        matches = similar_patterns(compare_text, exclude_id=card["id"])
        card.setdefault("observations", []).append({"session": session, "date": date, "note": note})
        for example in (args.example or []):
            if example not in card.setdefault("examples", []):
                card["examples"].append(example)
        card["last_observed"] = max(card["last_observed"], date)
        old_status = card["status"]
        if old_status == "discovered" and distinct_sessions(card) >= CANDIDATE_THRESHOLD:
            card["status"] = "candidate"
        body = _rewrite_observations(body, card)
        old_path = path
        new_path = PATTERNS / card["status"] / f"{card['id']}.md"
        save_card(card, body, new_path)
        if new_path != old_path:
            old_path.unlink()
        append_journal({"ts": now_iso(), "event": "observation", "pattern_id": card["id"], "session": session, "date": date, "note": note,
                        "count": len(card["observations"]), "status": card["status"]})
        print(f"{card['id']}: наблюдение #{len(card['observations'])} добавлено "
              f"(независимых сессий: {distinct_sessions(card)}), статус {old_status} -> {card['status']}")
        if card["status"] == "discovered" and len(card["observations"]) >= CANDIDATE_THRESHOLD:
            print(f"  i Для перехода в candidate нужно ≥{CANDIDATE_THRESHOLD} разных --session.")
        _print_matches(matches)
        return 0

    # новый паттерн: сначала проверка на дубликат
    if not args.title or not args.description:
        print("Для нового паттерна нужны --title и --description", file=sys.stderr)
        return 2
    signature = args.signature or []
    compare_text = " ".join([args.title, args.description, " ".join(signature), note])
    matches = similar_patterns(compare_text)
    if matches and not args.force:
        print("НАЙДЕНЫ ПОХОЖИЕ ПАТТЕРНЫ — новый паттерн не создан (защита от дублирования):")
        for score, card, path in matches:
            print(f"  {score:.2f}  {card['id']}  [{card['status']}]  {card['title']}  ({path.relative_to(ROOT).as_posix()})")
        print("Добавьте наблюдение к существующему: kms.py observe <PAT-ID> --session ... --note ...")
        print("Или создайте новый принудительно: ... --force")
        return 3

    pattern_id = next_pattern_id()
    proposed = args.proposed or (
        f'Повторяющаяся практика «{args.title}»: {args.description} '
        "Зафиксировать как правило в стандартах после проверки на ≥3 наблюдениях."
    )
    card = {
        "id": pattern_id,
        "title": args.title,
        "description": args.description,
        "status": "discovered",
        "signature": signature or [w for w in re.findall(r"[a-zа-яё0-9]+", args.title.lower()) if len(w) >= 3],
        "observations": [{"session": session, "date": date, "note": note}],
        "examples": list(args.example) if args.example else [note],
        "scope": args.scope or "Проекты, в которых используется OpenCode",
        "proposed_standard": proposed,
        "standard_id": None,
        "created_at": date,
        "last_observed": date,
        "decision": None,
    }
    errors = validate_against_schema(card, "pattern.schema.json")
    if errors:
        print("Карточка невалидна:", *errors, sep="\n  ")
        return 1
    save_card(card, default_body(card))
    append_journal({"ts": now_iso(), "event": "observation", "pattern_id": pattern_id, "session": session, "date": date, "note": note,
                    "count": 1, "status": "discovered", "title": args.title})
    print(f"Создан {pattern_id} [{card['status']}]: {args.title}")
    _print_matches(matches)
    return 0


def _print_matches(matches) -> None:
    if matches:
        print("  ⚠ Похожие паттерны (возможно, стоит объединить):")
        for score, card, _ in matches:
            print(f"    {score:.2f}  {card['id']} [{card['status']}] {card['title']}")


def _rewrite_observations(body: str, card: dict) -> str:
    """Обновляет блок «## Наблюдения» в теле карточки."""
    lines = [f"- {o['date']} · `{o['session']}` — {o['note']}" for o in card["observations"]]
    block = "## Наблюдения\n\n" + "\n".join(lines)
    pattern = re.compile(r"## Наблюдения\n.*?(?=\n## |\Z)", re.S)
    if pattern.search(body):
        return pattern.sub(block + "\n", body, count=1)
    return body.rstrip() + "\n\n" + block + "\n"


def _rewrite_decision(body: str, card: dict) -> str:
    """Обновляет блок «## Решение» в теле карточки."""
    decision = card.get("decision")
    if not decision:
        return body
    block = f"## Решение\n\n{decision['action']} · {decision['date']} — {decision['note']}"
    pattern = re.compile(r"## Решение\n.*?(?=\n## |\Z)", re.S)
    if pattern.search(body):
        return pattern.sub(block + "\n", body, count=1)
    return body.rstrip() + "\n\n" + block + "\n"


def cmd_list(args) -> int:
    rows = all_patterns()
    if args.status:
        rows = [r for r in rows if r[1].get("status") == args.status]
    if not rows:
        print("Паттернов нет.")
        return 0
    for path, card, _ in rows:
        print(f"{card['id']}  [{card['status']:<10}]  obs={len(card['observations'])}  {card['title']}")
    return 0


def cmd_propose(args) -> int:
    path = _resolve_pattern(args.pattern)
    card, body = load_card(path)
    if card["status"] not in ("discovered", "candidate"):
        print(f"{card['id']} в статусе {card['status']} — предложение не создаётся", file=sys.stderr)
        return 1
    if card["status"] == "discovered":
        print(f"ВНИМАНИЕ: {card['id']} пока в статусе discovered "
              f"({distinct_sessions(card)} < {CANDIDATE_THRESHOLD} независимых сессий).")
        if not args.force:
            print("Сначала соберите наблюдения (observe) или используйте --force.")
            return 1
        card["status"] = "candidate"
    std_id = card.get("standard_id") or next_standard_id()
    card["standard_id"] = std_id
    _move_card(card, body, path)
    decision = {
        "id": std_id,
        "version": "0.1",
        "title": card["title"],
        "rule": card["proposed_standard"],
        "rationale": (f"Основано на {len(card['observations'])} наблюдениях: "
                      + "; ".join(f"{o['date']} {o['session']}" for o in card["observations"])),
        "scope": card["scope"],
        "status": "candidate",
        "source_patterns": [card["id"]],
        "created_at": today(),
        "approved_at": None,
        "approved_by": None,
    }
    cand_path = STANDARDS / "candidates" / f"{std_id}.md"
    write_text(cand_path, dump_front_matter(decision) + "\n" + _candidate_body(decision, card))
    append_journal({"ts": now_iso(), "event": "propose", "pattern_id": card["id"], "standard_id": std_id, "session": args.session})
    print(f"{card['id']} -> статус candidate. Кандидат в стандарт создан: {cand_path.relative_to(ROOT).as_posix()}")
    print(f"Для утверждения человеком: python -X utf8 scripts/kms.py approve {card['id']} --by <имя>")
    print(f"Отклонить: reject {card['id']} --reason ... | Объединить: merge {card['id']} --into <PAT-ID> --note ...")
    return 0


def _candidate_body(decision: dict, card: dict) -> str:
    obs = "\n".join(f"- {o['date']} · `{o['session']}` — {o['note']}" for o in card["observations"])
    examples = "\n".join(f"- {e}" for e in card["examples"])
    return f"""# {decision['id']} (v{decision['version']}, candidate) — {decision['title']}

> Статус: **candidate**. Это предложение, а не утверждённый стандарт.
> Утверждается только человеком: `python -X utf8 scripts/kms.py approve {card['id']} --by <имя>`.

## Правило

{decision['rule']}

## Обоснование

{decision['rationale']}

## Область применения

{decision['scope']}

## Наблюдения ({len(card['observations'])})

{obs}

## Примеры

{examples}

## Проверка quality-reviewer

> Заполняется ревьюером; итог — в `standards/candidates/{decision['id']}.review.json`.

- [ ] Правило сформулировано как проверяемое действие
- [ ] Есть ≥ {CANDIDATE_THRESHOLD} независимых наблюдений (сейчас разных сессий: {distinct_sessions(card)})
- [ ] Не дублирует утверждённые стандарты (см. `similar`)
"""


def _move_card(card: dict, body: str, old_path: Path) -> Path:
    new_path = PATTERNS / card["status"] / f"{card['id']}.md"
    save_card(card, body, new_path)
    if new_path != old_path:
        old_path.unlink()
    return new_path


def cmd_approve(args) -> int:
    path = _resolve_pattern(args.pattern)
    card, body = load_card(path)
    if card["status"] != "candidate":
        print(f"{card['id']} в статусе {card['status']}: утверждать можно только candidate", file=sys.stderr)
        return 1
    cand_path = STANDARDS / "candidates" / f"{card['standard_id']}.md"
    if not cand_path.exists():
        print(f"Нет файла кандидата {cand_path} — сначала выполните propose", file=sys.stderr)
        return 1
    decision, _ = parse_front_matter(read_text(cand_path))
    date = today()
    decision["version"] = args.version or decision["version"]
    decision["status"] = "approved"
    decision["approved_at"] = date
    decision["approved_by"] = args.by
    if args.rule:
        decision["rule"] = args.rule
    errors = validate_against_schema(decision, "standard.schema.json")
    if errors:
        print("Стандарт невалиден:", *errors, sep="\n  ")
        return 1
    final_path = STANDARDS / decision["id"] / f"v{decision['version']}.md"
    if final_path.exists():
        print(f"Версия v{decision['version']} уже существует и не перезаписывается. Укажите новую --version.", file=sys.stderr)
        return 1
    # Все проверки пройдены — только теперь пишем файлы (прежние версии остаются на месте).
    write_text(final_path, dump_front_matter(decision) + "\n" + _approved_body(decision, card))
    brain = ROOT / "docs" / "brain"
    write_text(brain / f"{decision['id']}.md",
               f"# {decision['id']} — {decision['title']}\n\n"
               f"Утверждённый стандарт v{decision['version']}, действует с {date}.\n"
               f"Полная версия и обоснование: `standards/{decision['id']}/v{decision['version']}.md`.\n\n"
               f"**Правило:** {decision['rule']}\n\n"
               f"**Область:** {decision['scope']}\n")
    review = review_path(decision["id"])
    if review.exists():
        # отчёт ревью сохраняется рядом с утверждённой версией как часть истории решения
        review.replace(final_path.with_name(f"v{decision['version']}.review.json"))
    cand_path.unlink()
    card["status"] = "approved"
    card["decision"] = {"action": "approve", "date": date, "note": f"STD {decision['version']} ({args.by})"}
    body = _rewrite_decision(body, card)
    _move_card(card, body, path)
    _write_changelog(f"| {date} | {decision['id']} | v{decision['version']} | approved | {card['id']} | {decision['title']} (by {args.by}) |")
    append_journal({"ts": now_iso(), "event": "approve", "pattern_id": card["id"], "standard_id": decision["id"], "version": decision["version"], "by": args.by, "session": args.session})
    print(f"УТВЕРЖДЕНО: {decision['id']} v{decision['version']} -> {final_path.relative_to(ROOT).as_posix()}")
    print(f"{card['id']} перемещён в patterns/approved/")
    return 0


def _approved_body(decision: dict, card: dict) -> str:
    obs = "\n".join(f"- {o['date']} · `{o['session']}` — {o['note']}" for o in card["observations"])
    examples = "\n".join(f"- {e}" for e in card["examples"])
    return f"""# {decision['id']} v{decision['version']} — {decision['title']}

> Статус: **approved** · утверждено {decision['approved_at']} ({decision['approved_by']}).
> Это утверждённый стандарт. Изменения — только новой версией через `approve --version`, прежние версии не перезаписываются.

## Правило

{decision['rule']}

## Обоснование

{decision['rationale']}

## Область применения

{decision['scope']}

## Наблюдения ({len(card['observations'])})

{obs}

## Примеры

{examples}

## Как применять агенту

1. Прочитать это правило перед выполнением задачи и следовать ему.
2. Отклонения от правила допускаются только с явного согласия пользователя.
3. Если правило нужно изменить — не править файл версии, а предложить новый паттерн/версию (pattern-miner).
"""


def _write_changelog(row: str | None = None) -> None:
    changelog = STANDARDS / "CHANGELOG.md"
    header = ("# Журнал изменений стандартов\n\n"
              "Все решения по стандартам фиксируются здесь. Прежние версии в `standards/<ID>/v*.md` не удаляются и не перезаписываются.\n\n"
              "| Дата | Стандарт | Версия | Действие | Паттерн | Описание |\n"
              "|------|----------|--------|----------|---------|----------|\n")
    if not changelog.exists():
        write_text(changelog, header + (row + "\n" if row else ""))
        return
    text = read_text(changelog)
    if row:
        write_text(changelog, text.rstrip("\n") + "\n" + row + "\n")


def _drop_candidate(standard_id: str | None) -> None:
    """Удаляет предложение стандарта и его отчёт ревью (решение остаётся в карточке, CHANGELOG и журнале)."""
    if not standard_id:
        return
    for path in (STANDARDS / "candidates" / f"{standard_id}.md", review_path(standard_id)):
        if path.exists():
            path.unlink()


def cmd_reject(args) -> int:
    path = _resolve_pattern(args.pattern)
    card, body = load_card(path)
    if card["status"] not in ("discovered", "candidate"):
        print(f"{card['id']} в статусе {card['status']}: отклонять можно discovered/candidate", file=sys.stderr)
        return 1
    _drop_candidate(card.get("standard_id"))
    card["status"] = "rejected"
    card["decision"] = {"action": "reject", "date": today(), "note": args.reason}
    body = _rewrite_decision(body, card)
    _move_card(card, body, path)
    if card.get("standard_id"):
        _write_changelog(f"| {today()} | {card['standard_id']} | - | rejected | {card['id']} | {args.reason} |")
    append_journal({"ts": now_iso(), "event": "reject", "pattern_id": card["id"], "reason": args.reason, "session": args.session})
    print(f"{card['id']} отклонён -> patterns/rejected/")
    return 0


def cmd_merge(args) -> int:
    source_path = _resolve_pattern(args.pattern)
    target_path = _resolve_pattern(args.into)
    if source_path == target_path:
        print("Нельзя объединить паттерн с самим собой", file=sys.stderr)
        return 1
    src, src_body = load_card(source_path)
    tgt, tgt_body = load_card(target_path)
    if src["status"] not in ("discovered", "candidate"):
        print(f"Исходный {src['id']} в статусе {src['status']}: объединять можно только discovered/candidate", file=sys.stderr)
        return 1
    if tgt["status"] == "rejected":
        print(f"Целевой {tgt['id']} отклонён: объединять в rejected-паттерн нельзя", file=sys.stderr)
        return 1
    # переносим наблюдения, примеры, сигнатуру
    tgt.setdefault("observations", []).extend(src.get("observations", []))
    tgt["observations"].sort(key=lambda o: (o["date"], o["session"]))
    for ex in src.get("examples", []):
        if ex not in tgt.setdefault("examples", []):
            tgt["examples"].append(ex)
    for sig in src.get("signature", []):
        if sig not in tgt.setdefault("signature", []):
            tgt["signature"].append(sig)
    tgt["last_observed"] = max(tgt["last_observed"], src["last_observed"])
    if tgt["status"] == "discovered" and distinct_sessions(tgt) >= CANDIDATE_THRESHOLD:
        tgt["status"] = "candidate"
    tgt_body = _rewrite_observations(tgt_body, tgt)
    _drop_candidate(src.get("standard_id"))
    src["status"] = "rejected"
    src["decision"] = {"action": "merge", "date": today(), "note": f"объединён с {tgt['id']}"}
    src_body = _rewrite_decision(src_body, src)
    _move_card(src, src_body, source_path)
    _move_card(tgt, tgt_body, target_path)
    _write_changelog(f"| {today()} | {tgt.get('standard_id') or '-'} | - | merge | {src['id']} -> {tgt['id']} | {args.note or 'объединение дубликата'} |")
    append_journal({"ts": now_iso(), "event": "merge", "pattern_id": src["id"], "into": tgt["id"], "session": args.session})
    print(f"{src['id']} объединён с {tgt['id']} -> {src['id']} перемещён в patterns/rejected/ (decision=merge)")
    return 0


def cmd_show(args) -> int:
    path = _resolve_pattern(args.pattern)
    print(read_text(path))
    return 0


# --------------------------------------------------------------------------
# Демо полного цикла
# --------------------------------------------------------------------------

def cmd_demo(args) -> int:
    demo_id = args.id
    if find_card_path(demo_id):
        print(f"{demo_id} уже существует — демо не запускается повторно (онбординг идемпотентен).")
        return 0
    date = today()
    session = args.session
    title = "Структурированный отчёт о выполнении задачи"
    description = ("Агент завершает работу над задачей отчётом с фиксированными разделами: Итог, Изменения, Проверка, "
                   "Риски/Дальнейшие шаги. Пользователю проще принять результат и заметить пропущенную проверку.")
    signature = ["отчет", "выполнение", "итог", "изменения", "проверка", "report", "summary"]
    proposed = ("При завершении задачи агент пишет отчёт по шаблону templates/execution-report.md с разделами: "
                "«Итог», «Изменения», «Проверка», «Риски и дальнейшие шаги». В «Проверке» перечисляет фактически выполненные "
                "команды/тесты, а не обещанные.")
    scope = "Все проекты OpenCode с включёнными skills KMS"
    observations = [
        {"session": f"{session}/demo-step-1", "date": date,
         "note": "Пользователь спросил «что сделано?» после рефакторинга — итог пришлось восстанавливать из истории чата."},
        {"session": f"{session}/demo-step-2", "date": date,
         "note": "В ответе не было перечня изменённых файлов и результата тестов; ревьюер переспрашивал."},
        {"session": f"{session}/demo-step-3", "date": date,
         "note": "В другом проекте агент дал структурированный отчёт с разделами Итог/Изменения/Проверка — принят без доработок."},
    ]

    print("=== ШАГ 1. pattern-miner: проверка на дубликат и фиксация наблюдений ===")
    card = {
        "id": demo_id, "title": title, "description": description, "status": "discovered", "signature": signature,
        "observations": [], "examples": [], "scope": scope, "proposed_standard": proposed,
        "standard_id": None, "created_at": date, "last_observed": date, "decision": None,
    }
    for i, obs in enumerate(observations, 1):
        matches = similar_patterns(" ".join([title, description, " ".join(signature), obs["note"]]), exclude_id=demo_id)
        if i == 1 and matches:
            print("  ⚠ найдены похожие:", [(m[1]["id"], m[0]) for m in matches])
        card["observations"].append(obs)
        if i == 1:
            card["examples"].append("Отчёт: «Итог: … / Изменения: 3 файла / Проверка: 12 тестов прошли / Риски: нет»")
        old_status = card["status"]
        if card["status"] == "discovered" and distinct_sessions(card) >= CANDIDATE_THRESHOLD:
            card["status"] = "candidate"
        save_card(card, default_body(card))
        if old_status == "discovered" and card["status"] == "candidate":
            old = PATTERNS / "discovered" / f"{demo_id}.md"
            if old.exists():
                old.unlink()
        append_journal({"ts": now_iso(), "event": "observation", "pattern_id": demo_id, "session": obs["session"],
                        "date": date, "note": obs["note"], "count": i, "status": card["status"]})
        print(f"  observation #{i}: {obs['session']} -> статус {card['status']}")
    print(f"  карточка: patterns/{card['status']}/{demo_id}.md ({len(card['observations'])} наблюдения, порог {CANDIDATE_THRESHOLD})")

    print("=== ШАГ 2. skill-creator / output-standardizer: предложение стандарта (без авто-утверждения) ===")
    std_id = next_standard_id()
    card["standard_id"] = std_id
    save_card(card, _rewrite_observations(default_body(card), card))
    decision = {
        "id": std_id, "version": "0.1", "title": title, "rule": proposed,
        "rationale": f"Основано на {len(observations)} наблюдениях: " + "; ".join(f"{o['session']}" for o in observations),
        "scope": scope, "status": "candidate", "source_patterns": [demo_id], "created_at": date,
        "approved_at": None, "approved_by": None,
    }
    cand_path = STANDARDS / "candidates" / f"{std_id}.md"
    write_text(cand_path, dump_front_matter(decision) + "\n" + _candidate_body(decision, card))
    append_journal({"ts": now_iso(), "event": "propose", "pattern_id": demo_id, "standard_id": std_id, "session": session})
    print(f"  кандидат создан: standards/candidates/{std_id}.md — ждёт решения человека, утверждённые стандарты не тронуты.")

    print("=== ШАГ 3. quality-reviewer: отчёт о проверке кандидата ===")
    checks = [
        {"name": "проверяемость", "passed": True, "comment": "Правило можно проверить по наличию 4 разделов в ответе."},
        {"name": "наблюдения>=3", "passed": True, "comment": f"{len(observations)} независимых наблюдения."},
        {"name": "нет дубликата", "passed": True, "comment": "Похожих утверждённых стандартов/паттернов не найдено."},
        {"name": "минимально достаточно", "passed": True, "comment": "Один шаблон templates/execution-report.md, без новых skills."},
    ]
    report = {"target": std_id, "decision": "accept", "checks": checks,
              "summary": "Кандидат соответствует требованиям KMS. Рекомендация человеку: принять как STD v1.0.",
              "created_at": date}
    for err in validate_against_schema(report, "review-report.schema.json"):
        raise SystemExit(f"demo: invalid review report: {err}")
    report_path = review_path(std_id)
    write_text(report_path, json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    for c in checks:
        print(f"  [{'x' if c['passed'] else ' '}] {c['name']}: {c['comment']}")
    print(f"  отчёт: {report_path.relative_to(ROOT).as_posix()} — решение: {report['decision']}")

    if args.stop_before_approval:
        print("=== Остановлено перед утверждением (--stop-before-approval). Ваш ход: approve / reject / merge ===")
        return 0

    print("=== ШАГ 4. Человек утверждает кандидат ===")
    approve_args = argparse.Namespace(pattern=demo_id, by=args.by, version="1.0", rule=None, session=session)
    rc = cmd_approve(approve_args)
    if rc != 0:
        return rc
    print("=== ШАГ 5. Подключение утверждённого стандарта ===")
    link = STANDARDS / std_id / "v1.0.md"
    print(f"  Агент читает {link.relative_to(ROOT).as_posix()} и следует правилу; шаблон отчёта: templates/execution-report.md")
    print("=== ДЕМО ЗАВЕРШЕНО ===")
    print(f"  patterns/approved/{demo_id}.md")
    print(f"  standards/{std_id}/v1.0.md")
    print("  standards/CHANGELOG.md")
    print("  patterns/journal.jsonl")
    return 0


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------

def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="kms.py", description="AI Knowledge Management System CLI")
    sub = p.add_subparsers(dest="command", required=True)

    sp = sub.add_parser("validate", help="проверить схемы и целостность хранилища")
    sp.set_defaults(func=cmd_validate)

    sp = sub.add_parser("similar", help="найти похожие паттерны (защита от дублирования)")
    sp.add_argument("text", nargs="?")
    sp.add_argument("--file")
    sp.add_argument("--threshold", type=float, default=SIMILAR_THRESHOLD)
    sp.set_defaults(func=cmd_similar)

    sp = sub.add_parser("observe", help="добавить наблюдение (или создать новый паттерн)")
    sp.add_argument("pattern", nargs="?", help="PAT-YYYY-NNN; если не указан — создаётся новый паттерн")
    sp.add_argument("--title")
    sp.add_argument("--description")
    sp.add_argument("--signature", action="append", help="ключевое слово (можно несколько раз)")
    sp.add_argument("--session", default="manual")
    sp.add_argument("--note", required=True)
    sp.add_argument("--example", action="append")
    sp.add_argument("--scope")
    sp.add_argument("--proposed")
    sp.add_argument("--date")
    sp.add_argument("--force", action="store_true")
    sp.set_defaults(func=cmd_observe)

    sp = sub.add_parser("list", help="список паттернов")
    sp.add_argument("--status", choices=STATUSES)
    sp.set_defaults(func=cmd_list)

    sp = sub.add_parser("show", help="показать карточку")
    sp.add_argument("pattern")
    sp.set_defaults(func=cmd_show)

    sp = sub.add_parser("propose", help="перевести candidate в предложение стандарта")
    sp.add_argument("pattern")
    sp.add_argument("--force", action="store_true")
    sp.add_argument("--session", default="manual")
    sp.set_defaults(func=cmd_propose)

    sp = sub.add_parser("approve", help="утвердить кандидат в стандарт (решение человека)")
    sp.add_argument("pattern")
    sp.add_argument("--by", required=True, help="кто утвердил")
    sp.add_argument("--version")
    sp.add_argument("--rule", help="уточнить формулировку правила перед утверждением")
    sp.add_argument("--session", default="manual")
    sp.set_defaults(func=cmd_approve)

    sp = sub.add_parser("reject", help="отклонить discovered/candidate")
    sp.add_argument("pattern")
    sp.add_argument("--reason", required=True)
    sp.add_argument("--session", default="manual")
    sp.set_defaults(func=cmd_reject)

    sp = sub.add_parser("merge", help="объединить discovered/candidate в другой паттерн")
    sp.add_argument("pattern")
    sp.add_argument("--into", required=True)
    sp.add_argument("--note", default="")
    sp.add_argument("--session", default="manual")
    sp.set_defaults(func=cmd_merge)

    sp = sub.add_parser("demo", help="пройти полный цикл на тестовом примере")
    sp.add_argument("--id", default="PAT-2026-001")
    sp.add_argument("--by", default="demo-approver")
    sp.add_argument("--session", default="demo-session")
    sp.add_argument("--stop-before-approval", action="store_true")
    sp.set_defaults(func=cmd_demo)
    return p


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except Exception:  # pragma: no cover
            pass
    args = build_parser().parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
