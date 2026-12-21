#!/usr/bin/env python3
"""Автономный smoke-тест KMS: работает во временной копии репозитория.

Запуск: python -X utf8 scripts/test_kms.py
"""
from __future__ import annotations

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

        # 1. полный демо-цикл
        r = run(root, "demo", "--id", "PAT-2026-001", "--by", "tester")
        assert r.returncode == 0, r.stdout + r.stderr
        assert (root / "patterns" / "approved" / "PAT-2026-001.md").exists()
        assert (root / "standards" / "STD-001" / "v1.0.md").exists()
        assert "v1.0" in (root / "standards" / "CHANGELOG.md").read_text(encoding="utf-8")
        assert run(root, "demo", "--id", "PAT-2026-001").returncode == 0  # идемпотентность

        # 2. защита от дублирования: похожий паттерн не создаётся без --force
        r = run(root, "observe", "--title", "Отчёт о выполнении задачи", "--description",
                "Нужен структурированный отчёт с итогом, изменениями и проверкой после задачи.", "--note",
                "Пользователь снова просил итог, изменения и проверку.", "--session", "s2")
        assert r.returncode == 3, r.stdout + r.stderr
        assert "PAT-2026-001" in r.stdout

        # 3. новый уникальный паттерн и цикл candidate -> reject
        r = run(root, "observe", "--title", "Логирование решений в ADR", "--description",
                "Архитектурные решения фиксируются отдельным ADR-файлом в docs/adr.", "--note",
                "Решение по выбору БД записано в ADR.", "--session", "s3")
        assert r.returncode == 0, r.stdout + r.stderr
        assert "PAT-2026-002" in r.stdout
        for i in range(2):
            r = run(root, "observe", "PAT-2026-002", "--note", f"повторное наблюдение {i}", "--session", f"s4-{i}")
            assert r.returncode == 0, r.stdout + r.stderr
        assert (root / "patterns" / "candidate" / "PAT-2026-002.md").exists()
        assert run(root, "propose", "PAT-2026-002").returncode == 0
        assert (root / "standards" / "candidates" / "STD-002.md").exists()
        # без решения человека не утверждено
        assert not (root / "standards" / "STD-002").exists()
        assert run(root, "reject", "PAT-2026-002", "--reason", "дублирует раздел про документацию").returncode == 0
        assert (root / "patterns" / "rejected" / "PAT-2026-002.md").exists()
        assert not (root / "standards" / "candidates" / "STD-002.md").exists()

        # 4. merge: дубликат переносится в existing
        r = run(root, "observe", "--title", "Мелкие задачи делить на шаги", "--description",
                "Большую задачу разбивать на подзадачи и отмечать прогресс.", "--note", "задача разбита", "--session", "s5")
        assert r.returncode == 0, r.stdout + r.stderr
        r = run(root, "merge", "PAT-2026-003", "--into", "PAT-2026-001", "--note", "слияние")
        assert r.returncode == 0, r.stdout + r.stderr
        assert (root / "patterns" / "rejected" / "PAT-2026-003.md").exists()

        r = run(root, "validate")
        assert r.returncode == 0, r.stdout + r.stderr
        print("Все тесты пройдены")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
