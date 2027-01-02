#!/usr/bin/env python3
"""Tier 1 static & GitHub-safety checks: tracked secret/PII scan, TOML schemas, permissions."""

import os
import re
import subprocess
import tomllib
import unittest

from harness import REPO


class TestStaticAndSecurityHygiene(unittest.TestCase):
    def _tracked_files(self) -> list[str]:
        res = subprocess.run(
            ["git", "-C", REPO, "ls-files", "-z"],
            capture_output=True,
            check=True,
        )
        return [p.decode("utf-8", errors="replace") for p in res.stdout.split(b"\0") if p]

    def test_no_leaked_secrets_or_personal_paths_in_tracked_files(self):
        patterns = [
            r"ghp_[A-Za-z0-9]{20,}",
            r"github_pat_[A-Za-z0-9_]{20,}",
            r"sk-[A-Za-z0-9]{20,}",
            r"AIza[0-9A-Za-z_-]{35}",
            r"BEGIN [A-Z ]*PRIVATE KEY",
            r"/home/(?!testuser\b|user\b)[A-Za-z0-9._-]+(?=/|\b)",
        ]
        real_home = os.path.realpath(os.path.expanduser("~"))
        if real_home.startswith("/home/"):
            patterns.append(re.escape(real_home) + r"\b")
        local_user = os.environ.get("USER", "").strip()
        if local_user and local_user not in {"root", "testuser", "user", "runner"}:
            patterns.append(r"\b" + re.escape(local_user) + r"\b")
        secret_re = re.compile("|".join(f"(?:{p})" for p in patterns))
        binary_ext = (".png", ".jpg", ".jpeg", ".webp", ".svg", ".qsb", ".ttf", ".otf", ".woff2")
        skip_paths = {
            "tests/test_static_and_security.py",
        }
        hits = []
        for rel in self._tracked_files():
            if rel in skip_paths or rel.lower().endswith(binary_ext):
                continue
            full = os.path.join(REPO, rel)
            if not os.path.isfile(full) or os.path.islink(full):
                continue
            with open(full, "r", encoding="utf-8", errors="ignore") as f:
                for lineno, line in enumerate(f, 1):
                    if secret_re.search(line):
                        hits.append(f"{rel}:{lineno}: {line.strip()[:120]}")
        self.assertEqual(hits, [], "Tracked files contain secrets or hardcoded personal paths:\n" + "\n".join(hits))

    def test_no_tracked_build_artifacts_or_caches(self):
        bad = [
            rel
            for rel in self._tracked_files()
            if rel.endswith((".so", ".pyc", ".o", ".a")) or "/__pycache__/" in rel
        ]
        self.assertEqual(bad, [], f"Build artifacts/caches must not be tracked in git: {bad}")

    def test_all_theme_toml_files_parse_cleanly(self):
        themes_dir = os.path.join(REPO, "themes")
        themes = sorted(d for d in os.listdir(themes_dir) if os.path.isdir(os.path.join(themes_dir, d)))
        self.assertGreaterEqual(len(themes), 5)
        key_re = re.compile(r"^[A-Za-z0-9_.-]+$")
        for t in themes:
            tdir = os.path.join(themes_dir, t)
            for fname in ("colors.toml", "fonts.toml", "defaults.toml"):
                path = os.path.join(tdir, fname)
                if fname == "defaults.toml" and not os.path.isfile(path):
                    continue
                self.assertTrue(os.path.isfile(path), f"Missing {fname} in theme {t}")
                with open(path, "rb") as f:
                    data = tomllib.load(f)
                self.assertIsInstance(data, dict, f"{t}/{fname} must parse as a TOML table")
                if fname == "colors.toml":
                    for req in ("background", "foreground", "accent"):
                        self.assertIn(req, data, f"Missing required color '{req}' in {t}/colors.toml")
                    for k in data:
                        self.assertRegex(k, key_re, f"Unsafe key '{k}' in {t}/colors.toml")


if __name__ == "__main__":
    unittest.main(verbosity=2)
