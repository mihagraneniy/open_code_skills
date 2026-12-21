#!/usr/bin/env python3
"""Автономный smoke-тест KMS: работает во временной копии репозитория.

Запуск: python -X utf8 scripts/test_kms.py
"""
from __future__ import annotations

import datetime as dt
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SRC = Path(__file__).resolve().parent.parent


def run(root: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, "-X", "utf8", str(root / "scripts" / "kms.py"), *args],
        cwd=root, capture_output=True, text=True, encoding="utf-8",
    )


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="kms-test-") as tmp:
        root = Path(tmp) / "repo"
        shutil.copytree(SRC, root, ignore=shutil.ignore_patterns(".git", "__pycache__"))
        # чистим результаты демо, чтобы тест был воспроизводим
        for status in ("discovered", "candidate", "approved", "rejected"):
            (root / "patterns" / status).mkdir(parents=True, exist_ok=True)
            for f in (root / "patterns" / status).glob("PAT-*.md"):
                f.unlink()
        if (root / "patterns" / "journal.jsonl").exists():
            (root / "patterns" / "journal.jsonl").unlink()
        for std_id in ("STD-001", "STD-002"):
            shutil.rmtree(root / "standards" / std_id, ignore_errors=True)
        cand = root / "standards" / "candidates"
        shutil.rmtree(cand, ignore_errors=True)
        (root / "standards").mkdir(parents=True, exist_ok=True)
        (root / "standards" / "CHANGELOG.md").write_text(
            "# Журнал изменений стандартов\n\n| Дата | Стандарт | Версия | Действие | Паттерн | Описание |\n"
            "|------|----------|--------|----------|---------|----------|\n", encoding="utf-8")

        assert run(root, "validate").returncode == 0

        # ID новых паттернов берутся из текущего года — тест не должен зависеть от даты запуска
        year = dt.date.today().year
        pat = lambda n: f"PAT-{year}-{n:03d}"  # noqa: E731
        std = root / "standards"

        # 1. полный демо-цикл
        r = run(root, "demo", "--id", pat(1), "--by", "tester")
        assert r.returncode == 0, r.stdout + r.stderr
        assert (root / "patterns" / "approved" / f"{pat(1)}.md").exists()
        v10 = std / "STD-001" / "v1.0.md"
        assert v10.exists()
        assert 'version: "1.0"' in v10.read_text(encoding="utf-8"), "версия должна быть строкой в кавычках"
        assert "v1.0" in (std / "CHANGELOG.md").read_text(encoding="utf-8")
        # отчёт ревью переехал к утверждённой версии, в candidates/ ничего не осталось
        assert (std / "STD-001" / "v1.0.review.json").exists()
        assert not (std / "candidates" / "STD-001.review.json").exists()
        assert run(root, "demo", "--id", pat(1)).returncode == 0  # идемпотентность

        # 2. защита от дублирования: похожий паттерн не создаётся без --force
        r = run(root, "observe", "--title", "Отчёт о выполнении задачи", "--description",
                "Нужен структурированный отчёт с итогом, изменениями и проверкой после задачи.", "--note",
                "Пользователь снова просил итог, изменения и проверку.", "--session", "s2")
        assert r.returncode == 3, r.stdout + r.stderr
        assert pat(1) in r.stdout

        # 3. новый уникальный паттерн; повторы в одной сессии не делают его кандидатом
        r = run(root, "observe", "--title", "Логирование решений в ADR", "--description",
                "Архитектурные решения фиксируются отдельным ADR-файлом в docs/adr.", "--note",
                "Решение по выбору БД записано в ADR.", "--session", "s3")
        assert r.returncode == 0, r.stdout + r.stderr
        assert pat(2) in r.stdout
        for i in range(2):
            r = run(root, "observe", pat(2), "--note", f"то же в той же сессии {i}", "--session", "s3")
            assert r.returncode == 0, r.stdout + r.stderr
        assert (root / "patterns" / "discovered" / f"{pat(2)}.md").exists(), "3 наблюдения в одной сессии — не candidate"
        for i in range(2):
            r = run(root, "observe", pat(2), "--note", f"повторное наблюдение {i}", "--session", f"s4-{i}")
            assert r.returncode == 0, r.stdout + r.stderr
        assert (root / "patterns" / "candidate" / f"{pat(2)}.md").exists()

        # 4. propose -> reject; кандидат не утверждается без человека
        assert run(root, "propose", pat(2)).returncode == 0
        cand = std / "candidates" / "STD-002.md"
        assert cand.exists()
        assert "- [ ]" in cand.read_text(encoding="utf-8"), "чек-лист ревью не должен быть отмечен заранее"
        assert not (std / "STD-002").exists()
        (std / "candidates" / "STD-002.review.json").write_text("{}", encoding="utf-8")
        assert run(root, "reject", pat(2), "--reason", "дублирует раздел про документацию").returncode == 0
        assert (root / "patterns" / "rejected" / f"{pat(2)}.md").exists()
        assert not cand.exists()
        assert not (std / "candidates" / "STD-002.review.json").exists(), "reject удаляет и отчёт ревью"

        # 5. отклонённые паттерны видны в similar с причиной; observe к ним — только с --force
        r = run(root, "similar", "Логирование решений в ADR архитектурные решения")
        assert pat(2) in r.stdout and "дублирует раздел" in r.stdout, r.stdout
        r = run(root, "observe", pat(2), "--note", "снова ADR", "--session", "s9")
        assert r.returncode == 1, r.stdout + r.stderr

        # 6. merge: дубликат переносится в existing; в rejected сливать нельзя
        r = run(root, "observe", "--title", "Мелкие задачи делить на шаги", "--description",
                "Большую задачу разбивать на подзадачи и отмечать прогресс.", "--note", "задача разбита", "--session", "s5")
        assert r.returncode == 0, r.stdout + r.stderr
        assert run(root, "merge", pat(3), "--into", pat(2)).returncode == 1
        r = run(root, "merge", pat(3), "--into", pat(1), "--note", "слияние")
        assert r.returncode == 0, r.stdout + r.stderr
        assert (root / "patterns" / "rejected" / f"{pat(3)}.md").exists()

        # 7. ID стандартов сквозные: отклонённый STD-002 не переиспользуется
        r = run(root, "observe", "--title", "Коммиты на русском языке", "--description",
                "Сообщения коммитов пишутся на русском в формате conventional commits.", "--note",
                "Пользователь попросил перевести сообщение коммита.", "--session", "c1")
        assert r.returncode == 0, r.stdout + r.stderr
        for s in ("c2", "c3"):
            assert run(root, "observe", pat(4), "--note", "снова про язык коммита", "--session", s).returncode == 0
        assert run(root, "propose", pat(4)).returncode == 0
        assert (std / "candidates" / "STD-003.md").exists()
        # уже существующая версия не перезаписывается, и docs/brain при этом не трогается
        brain = root / "docs" / "brain" / "STD-001.md"
        brain_before = brain.read_text(encoding="utf-8")
        (std / "STD-003").mkdir()
        (std / "STD-003" / "v1.0.md").write_text("занято", encoding="utf-8")
        r = run(root, "approve", pat(4), "--by", "tester", "--version", "1.0")
        assert r.returncode == 1, r.stdout + r.stderr
        assert not (root / "docs" / "brain" / "STD-003.md").exists(), "brain пишется только после успешного approve"
        assert brain.read_text(encoding="utf-8") == brain_before
        shutil.rmtree(std / "STD-003")
        r = run(root, "approve", pat(4), "--by", "tester", "--version", "1.0")
        assert r.returncode == 0, r.stdout + r.stderr
        assert (root / "docs" / "brain" / "STD-003.md").exists()

        r = run(root, "validate")
        assert r.returncode == 0, r.stdout + r.stderr
        print("Все тесты пройдены")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
