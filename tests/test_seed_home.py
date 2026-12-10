"""Exercise the Chezmoi-source seed converter used for container homes."""

from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]
SCRIPT = REPO / "scripts/seed_home.py"


class SeedHomeTests(unittest.TestCase):
    def run_seed(self, *args):
        return subprocess.run(
            [sys.executable, "-B", str(SCRIPT), *args],
            capture_output=True, text=True, timeout=15,
        )

    def test_tool_neovim_maps_chezmoi_source_to_home(self):
        target = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="bedrock-seed-")))
        result = self.run_seed("--tool", "neovim", "--target", str(target))
        self.assertEqual(result.returncode, 0, result.stderr)
        init = target / ".config/nvim/init.lua"
        self.assertTrue(init.is_file())
        self.assertIn("vim.opt.number", init.read_text())

    def test_existing_file_is_skipped_unless_forced(self):
        target = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="bedrock-seed-")))
        destination = target / ".config/nvim/init.lua"
        destination.parent.mkdir(parents=True)
        destination.write_text("local")
        self.assertEqual(self.run_seed("--tool", "neovim", "--target", str(target)).returncode, 0)
        self.assertEqual(destination.read_text(), "local")
        self.assertEqual(
            self.run_seed("--tool", "neovim", "--target", str(target), "--force").returncode, 0,
        )
        self.assertIn("vim.opt.number", destination.read_text())

    def test_templates_are_rejected_and_dry_run_writes_nothing(self):
        source = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="bedrock-source-")))
        target = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="bedrock-seed-")))
        (source / "dot_config/app").mkdir(parents=True)
        (source / "dot_config/app/init.tmpl").write_text("{{ .chezmoi.os }}\n")

        dry = self.run_seed("--source", str(source), "--target", str(target),
                            "--path", "dot_config/app", "--dry-run")
        self.assertNotEqual(dry.returncode, 0)
        self.assertFalse((target / ".config").exists())

        result = self.run_seed("--source", str(source), "--target", str(target),
                               "--path", "dot_config/app")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("template", result.stderr)


if __name__ == "__main__":
    unittest.main()
