"""Exercise catalog validation and the cache's line-preserving editor."""

from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib
import unittest

REPO = Path(__file__).resolve().parents[1]


class CatalogTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="bedrock-catalog-")))
        for relative in ("catalog", "home"):
            shutil.copytree(REPO / relative, self.root / relative)
        (self.root / "scripts").mkdir()
        shutil.copy2(REPO / "scripts/catalog.py", self.root / "scripts/catalog.py")
        shutil.copy2(REPO / "scripts/render_aliases.py", self.root / "scripts/render_aliases.py")

    def run_catalog(self, *args):
        return subprocess.run(
            [sys.executable, "-B", str(self.root / "scripts/catalog.py"), *args],
            capture_output=True, text=True, timeout=15,
        )

    def packages_text(self):
        return (self.root / "catalog/_packages.toml").read_text()

    def assert_ok(self, result):
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)

    def test_check_accepts_the_repository_catalogs(self):
        result = subprocess.run(
            [sys.executable, "-B", str(REPO / "scripts/catalog.py"), "check"],
            capture_output=True, text=True, timeout=15,
        )
        self.assert_ok(result)
        self.assertIn("L1=10", result.stdout)
        self.assertIn("L2=7", result.stdout)

    def test_set_updates_one_key_and_preserves_everything_else(self):
        before = self.packages_text()
        self.assert_ok(self.run_catalog("set", "fd", "apt", "fd-find-test"))
        after = self.packages_text()
        self.assertEqual(
            after, before.replace('apt = "fd-find"', 'apt = "fd-find-test"'),
        )
        self.assertIn("# 비 NixOS 호스트/컨테이너에 설치할 패키지 이름의 캐시.",
                      after)
        with self.root.joinpath("catalog/_packages.toml").open("rb") as stream:
            self.assertEqual(tomllib.load(stream)["fd"]["apt"], "fd-find-test")
        self.assert_ok(self.run_catalog("check"))

    def test_set_adds_a_tool_without_rewriting_the_file(self):
        before = self.packages_text()
        self.assert_ok(self.run_catalog("set", "nim", "apt", "nim", "--layer", "base"))
        after = self.packages_text()
        self.assertEqual(
            after, before.rstrip("\n") + '\n\n[nim]\nlayer = "base"\napt = "nim"\n',
        )
        with self.root.joinpath("catalog/_packages.toml").open("rb") as stream:
            self.assertEqual(tomllib.load(stream)["nim"]["apt"], "nim")

    def test_set_is_idempotent(self):
        self.assert_ok(self.run_catalog("set", "ripgrep", "apt", "ripgrep"))
        once = self.packages_text()
        self.assert_ok(self.run_catalog("set", "ripgrep", "apt", "ripgrep"))
        self.assertEqual(self.packages_text(), once)

    def test_set_rejects_bad_input_without_writing(self):
        before = self.packages_text()
        for args in (
            ("set", "fd", "apt", "bad name"),
            ("set", "Bad/Tool", "apt", "fd"),
            ("set", "fd", "yum", "fd"),
        ):
            with self.subTest(args=args):
                result = self.run_catalog(*args)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(self.packages_text(), before)

    def test_check_detects_layer_and_mise_drift(self):
        tools = self.root / "catalog/tools.toml"
        tools.write_text(re.sub(r"^eza = .*\n", "", tools.read_text(), count=1, flags=re.M))
        render = subprocess.run(
            [sys.executable, "-B", str(self.root / "scripts/render_aliases.py")],
            capture_output=True, text=True, timeout=15,
        )
        self.assert_ok(render)
        result = self.run_catalog("check")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("L2 and mise [tools] differ", result.stderr)

    def test_check_detects_bad_package_schema(self):
        packages = self.root / "catalog/_packages.toml"
        packages.write_text(packages.read_text().replace('layer = "base"', 'layer = "os"', 1))
        result = self.run_catalog("check")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("layer must be base or dev", result.stderr)


if __name__ == "__main__":
    unittest.main()
