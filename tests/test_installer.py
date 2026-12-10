"""Exercise the baked stdin installer: python3 -B -m unittest discover -s tests."""

import json
import os
from pathlib import Path
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[1]
CONTEXT = ("--profile", "container", "--provider", "apt")
TOOLS = ("--tools", "ripgrep,fd,bat")
PACKAGES = ("ripgrep", "fd-find", "bat")
DEBIAN = 'ID=debian\nVERSION_ID="12"\nPRETTY_NAME="Debian GNU/Linux 12"\n'
UBUNTU = 'ID=ubuntu\nVERSION_ID="22.04"\nPRETTY_NAME="Ubuntu 22.04.5 LTS"\n'
ORIGINAL = b"# Original local config\nexport USER_SETTING='keep me'\n# No final newline"

# Nothing inherits the caller's PATH. Notably absent: real apt, sudo, curl, etc.
UTILITIES = "awk cat chmod cmp cp cut date grep head ln mkdir mktemp mv rm sed sha256sum tail tr"
ABSOLUTE_PACKAGE_TOOL = re.compile(
    rb"/s?bin/(?:apt(?:-get|-cache)?|dpkg(?:-query)?|sudo|doas)(?![\w.-])"
)
HOST_PROBES = {
    b"/etc/os-release": b"./os-release",
    b"/usr/lib/os-release": b"./os-release.fallback",
    b"/.dockerenv": b"./docker-marker",
    b"/run/.containerenv": b"./container-marker",
}

# One stateful fake for all commands. Log argv (without shell quoting loss)
# before interpreting it so failures and probes count as calls, too.
FAKE_TOOL = r'''
import json
import os
from pathlib import Path
import sys

command, *args = sys.argv[1:]
root = Path(os.environ["INSTALLER_FIXTURE"])
state_path = root / "state.json"
state = json.loads(state_path.read_text())
with (root / "calls.jsonl").open("a") as log:
    log.write(json.dumps([command, *args]) + "\n")
packages = {"ripgrep", "fd-find", "bat"}


def fail(message):
    sys.exit(f"fake {command}: {message}: {args!r}")


def save():
    state_path.write_text(json.dumps(state))


if command == "id" and args == ["-u"]:
    print(state["uid"])
elif command == "uname" and args == ["-s"]:
    print(state["kernel"])
elif command == "uname" and args == ["-m"]:
    print(state["arch"])
elif command == "stat" and len(args) == 4 and args[:3] == ["-c", "%u", "--"]:
    print(state.get("home_owner", state["uid"]))
elif command == "apt-cache" and "policy" in args:
    requested = [arg for arg in args if arg in packages]
    if not requested:
        fail("expected a known package in policy query")
    unavailable = state["unavailable_after" if state["updated"] else "unavailable_before"]
    for package in requested:
        installed = "1.0-1" if package in state["installed"] else "(none)"
        candidate = "(none)" if package in unavailable else "1.0-1"
        print(f"{package}:\n  Installed: {installed}\n  Candidate: {candidate}\n  Version table:")
elif command == "dpkg-query":
    requested = [arg for arg in args if arg in packages]
    if not requested:
        fail("expected a known package in status query")
    template = r"${Package}\t${Version}\n"
    for i, arg in enumerate(args):
        if arg in ("-f", "--showformat"):
            template = args[i + 1]
        elif arg.startswith("--showformat="):
            template = arg.split("=", 1)[1]
        elif arg.startswith("-f"):
            template = arg[2:].removeprefix("=")
    if "-s" in args or "--status" in args:
        template = r"Package: ${Package}\nStatus: ${Status}\nVersion: ${Version}\n"
    missing = False
    for package in requested:
        if package not in state["installed"]:
            missing = True
            continue
        values = {
            "Package": package,
            "binary:Package": package,
            "Version": "1.0-1",
            "Status": "install ok installed",
            "db:Status-Abbrev": "ii ",
            "db:Status-Status": "installed",
        }
        line = template
        for key, value in values.items():
            line = line.replace("${" + key + "}", value)
        print(line.replace(r"\n", "\n").replace(r"\t", "\t"), end="")
    sys.exit(int(missing))
elif command == "apt-get" and "update" in args:
    if state["fail_update"]:
        fail("index refresh failed")
    state["updated"] = True
    save()
elif command == "apt-get" and "install" in args:
    requested = args[args.index("--") + 1:] if "--" in args else [a for a in args if a in packages]
    if not requested or not packages.issuperset(requested):
        fail("expected known package names")
    if state["fail_install"]:
        fail("install failed")
    state["installed"] = sorted(set(state["installed"]) | set(requested))
    save()
elif command == "gum" and args == ["--version"]:
    print("gum version 0.16.0")
elif command == "gum" and args in (["choose", "--help"], ["confirm", "--help"]):
    print("fake Gum help")
elif command == "gum" and args[:1] == ["choose"]:
    options = args[args.index("--") + 1:] if "--" in args else args[1:]
    print("fake Gum chooser", file=sys.stderr)
    if options == ["ripgrep", "fd", "bat", "fzf", "eza", "dust", "zoxide"]:
        print("bat\nfd\nripgrep")  # Order of selections need not be canonical.
    elif options == ["keep", "create", "block", "replace"]:
        print("create")
    else:
        fail("unexpected options")
elif command == "gum" and args[:1] == ["confirm"]:
    print("fake Gum confirmation")
    sys.exit(0 if sys.stdin.read(1) == "y" else 1)
elif command == "pacman" and args[:2] == ["-Q", "--"]:
    sys.exit(1)
elif command == "pacman":
    sys.exit(0)
else:
    fail("unexpected invocation")
'''


def diagnostics(result):
    return (f"exit={result.returncode}\n"
            f"stdout:\n{os.fsdecode(result.stdout)}\n"
            f"stderr:\n{os.fsdecode(result.stderr)}")


class InstallerFixture:
    def __init__(self, root, artifact):
        self.root = root
        self.home = root / "fixture home"
        self.bashrc = self.home / ".bashrc"
        self.bin = root / "bin"
        self.answers = root / "answers"
        self.transcript = root / "transcript"
        self.log = root / "calls.jsonl"
        self.state = root / "state.json"
        for directory in (self.home, self.bin, root / "tmp"):
            directory.mkdir()
        self.set_probe(b"/etc/os-release", DEBIAN)
        self.set_probe(b"/.dockerenv")
        self.log.touch()
        self.state.write_text(json.dumps({
            "uid": 0, "kernel": "Linux", "arch": "x86_64", "installed": [],
            "updated": False, "unavailable_before": [], "unavailable_after": [],
            "fail_update": False, "fail_install": False,
        }))
        for utility in UTILITIES.split():
            target = shutil.which(utility)
            if target is not None:
                (self.bin / utility).symlink_to(Path(target).resolve())

        (root / "fake_tool.py").write_text(FAKE_TOOL)
        wrapper = root / "fake-tool"
        wrapper.write_text(
            "#!/bin/sh\n"
            f'exec {shlex.quote(sys.executable)} -I -B '
            '"$INSTALLER_FIXTURE/fake_tool.py" "${0##*/}" "$@"\n'
        )
        wrapper.chmod(0o755)
        self.wrapper = wrapper
        for command in ("apt-get", "apt-cache", "dpkg-query", "id", "uname", "stat"):
            (self.bin / command).symlink_to(wrapper)

        # Rewrite *only* the OS/terminal probe paths in this fixture's copy.
        # Relative, whitespace-free names work in both quoted and bare words.
        # This preserves the original guards and the 3</... 4>/... wizard FDs.
        for real, fake in (*HOST_PROBES.items(),
                           (b"</dev/tty", b"<./answers"),
                           (b">/dev/tty", b">./transcript")):
            if real not in artifact:
                raise AssertionError(f"installer fixture probe not found: {real!r}")
            artifact = artifact.replace(real, fake)
        self.artifact = artifact

    def set_probe(self, path, value=""):
        (self.root / os.fsdecode(HOST_PROBES[path])).write_text(value)

    def clear_probe(self, path):
        (self.root / os.fsdecode(HOST_PROBES[path])).unlink()

    def configure(self, **changes):
        self.state.write_text(json.dumps(json.loads(self.state.read_text()) | changes))

    def enable_gum(self):
        (self.bin / "gum").symlink_to(self.wrapper)

    def enable_command(self, *names):
        for name in names:
            (self.bin / name).symlink_to(self.wrapper)

    def calls(self, *names):
        calls = [tuple(json.loads(line)) for line in self.log.read_text().splitlines()]
        return [call for call in calls if not names or call[0] in names]

    def home_snapshot(self):
        files = {}
        for path in self.home.rglob("*"):
            metadata = path.lstat()
            content = None
            if stat.S_ISLNK(metadata.st_mode):
                content = path.readlink()
            elif stat.S_ISREG(metadata.st_mode):
                content = path.read_bytes()
            files[path.relative_to(self.home)] = (
                metadata.st_mode, metadata.st_ino, metadata.st_mtime_ns, content,
            )
        return files

    def run(self, *args, ci=False, artifact=None):
        script = self.artifact if artifact is None else artifact
        absolute_path = ABSOLUTE_PACKAGE_TOOL.search(script)
        if absolute_path:
            raise AssertionError(f"package tool could escape fake PATH: {absolute_path[0]!r}")
        env = {
            "PATH": str(self.bin), "HOME": str(self.home), "TMPDIR": str(self.root / "tmp"),
            "LC_ALL": "C", "TERM": "xterm", "INSTALLER_FIXTURE": str(self.root),
        }
        if ci:
            env["CI"] = "1"
        return subprocess.run(
            ["/bin/sh", "-s", "--", *args], input=script, cwd=self.root, env=env,
            capture_output=True, timeout=15, start_new_session=True,
        )


class InstallerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        directory = Path(cls.enterClassContext(tempfile.TemporaryDirectory(prefix="bedrock-bake-")))
        cls.artifact = cls.bake(directory / "bedrock.sh")

    @staticmethod
    def bake(output, *, default_root=None):
        if default_root is None:
            root = REPO
            args = ["--output", str(output)]
            cwd = output.parent
        else:
            root = cwd = default_root
            args = []
        result = subprocess.run(
            [sys.executable, "-B", str(root / "scripts/bake.py"), *args],
            cwd=cwd, capture_output=True, timeout=15,
        )
        if result.returncode != 0:
            raise AssertionError(diagnostics(result))
        if set(output.parent.iterdir()) != {output}:
            raise AssertionError(f"expected one baked artifact, got {list(output.parent.iterdir())}")
        return output.read_bytes()

    def fixture(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="bedrock-installer-")))
        return InstallerFixture(root, self.artifact)

    def assert_success(self, result):
        self.assertEqual(result.returncode, 0, diagnostics(result))

    def assert_rejected(self, result):
        self.assertNotEqual(result.returncode, 0, diagnostics(result))

    def assert_plan(self, result, *, tools="ripgrep,fd,bat", install="ripgrep fd-find bat",
                    present="", action="keep"):
        self.assert_success(result)
        lines = result.stdout.decode().splitlines()
        for key, value in {"tools": tools, "packages.install": install, "packages.present": present,
                           "bashrc.action": action}.items():
            self.assertEqual([line for line in lines if line.startswith(key + "=")],
                             [f"{key}={value}"], diagnostics(result))

    def assert_no_mutations(self, fixture, before):
        self.assertEqual(fixture.calls("apt-get"), [])
        self.assertEqual(fixture.home_snapshot(), before)

    def test_bake_default_is_identical_to_explicit_output(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="bedrock-rebake-")))
        # The default path is rooted at bake.py, so copy its build inputs to
        # avoid writing any generated files to the real checkout.
        for relative in ("catalog", "home", "scripts/installer"):
            shutil.copytree(REPO / relative, root / relative)
        shutil.copyfile(REPO / "scripts/bake.py", root / "scripts/bake.py")
        shutil.copyfile(REPO / "scripts/render_aliases.py", root / "scripts/render_aliases.py")
        output = root / "_generated/release/bedrock.sh"
        self.assertTrue(self.artifact)
        self.assertEqual(self.bake(output, default_root=root), self.artifact)
        self.assertEqual(set((root / "_generated").rglob("*")), {output.parent, output})

    def test_help_and_version_do_not_probe_apt_or_gum(self):
        fixture = self.fixture()
        fixture.enable_gum()
        fixture.answers.touch()
        before = fixture.home_snapshot()
        for option in ("--help", "--version"):
            with self.subTest(option=option):
                result = fixture.run(option)
                self.assert_success(result)
                self.assertTrue((result.stdout + result.stderr).strip(), diagnostics(result))
        self.assertEqual(fixture.calls("apt-get", "apt-cache", "dpkg-query", "gum"), [])
        self.assert_no_mutations(fixture, before)

    def test_no_args_headless_only_reports(self):
        for ci, terminal in ((False, False), (True, False), (True, True)):
            with self.subTest(ci=ci, terminal=terminal):
                fixture = self.fixture()
                if terminal:
                    fixture.answers.write_bytes(b"1,2,3\n2\ny\n")
                before = fixture.home_snapshot()
                result = fixture.run(ci=ci)
                self.assert_success(result)
                self.assertTrue((result.stdout + result.stderr).strip(), diagnostics(result))
                self.assertFalse(fixture.transcript.exists())
                self.assert_no_mutations(fixture, before)

    def test_explicit_interactive_plan_needs_a_terminal(self):
        fixture = self.fixture()
        before = fixture.home_snapshot()
        self.assert_rejected(fixture.run(*CONTEXT, "--interactive", "--plan"))
        self.assertFalse(fixture.transcript.exists())
        self.assert_no_mutations(fixture, before)

    def test_complete_interactive_preview_does_not_require_tty_or_gum(self):
        fixture = self.fixture()
        fixture.enable_gum()
        before = fixture.home_snapshot()
        args = (*CONTEXT, *TOOLS, "--bashrc", "keep", "--plan")
        interactive = fixture.run(*args, "--interactive")
        flags = fixture.run(*args)
        self.assert_plan(interactive)
        self.assertEqual(interactive.stdout, flags.stdout)
        self.assertFalse(fixture.transcript.exists())
        self.assertFalse(fixture.calls("gum"))
        self.assert_no_mutations(fixture, before)

    def test_non_interactive_never_prompts_or_implies_apply(self):
        fixture = self.fixture()
        fixture.answers.write_bytes(b"1,2,3\n3\ny\n")
        fixture.bashrc.write_bytes(ORIGINAL)
        before = fixture.home_snapshot()
        fixture.run(*CONTEXT, "--non-interactive")  # Missing answers must not open the wizard.
        result = fixture.run(*CONTEXT, *TOOLS, "--bashrc", "replace", "--non-interactive")
        self.assert_success(result)
        self.assertFalse(fixture.transcript.exists())
        self.assert_no_mutations(fixture, before)

    def test_plan_orders_tools_and_maps_debian_package_names(self):
        fixture = self.fixture()
        fixture.configure(installed=["fd-find"])
        before = fixture.home_snapshot()
        result = fixture.run(*CONTEXT, "--tools", "bat,fd,ripgrep", "--plan")
        self.assert_plan(result, install="ripgrep bat", present="fd-find")
        self.assertTrue(any("policy" in call for call in fixture.calls("apt-cache")))
        self.assertTrue(fixture.calls("dpkg-query"))
        self.assert_no_mutations(fixture, before)

    def test_invalid_arguments_and_implicit_apply_are_rejected(self):
        cases = (
            (*CONTEXT, *TOOLS, "--apply", "--unknown-test-flag"),
            (*CONTEXT, *TOOLS, "--apply", "--plan"),
            (*CONTEXT, *TOOLS, "--apply", "--bashrc", "overwrite"),
            (*CONTEXT, "--tools", "ripgrep,unknown-test-tool", "--apply"),
            ("--profile", "unknown-test-profile", "--provider", "apt", *TOOLS, "--apply"),
            ("--profile", "container", "--provider", "unknown-test-provider", *TOOLS, "--apply"),
            ("--provider", "apt", *TOOLS, "--apply"),
            (*CONTEXT, "--apply"),
        )
        for args in cases:
            with self.subTest(args=args):
                fixture = self.fixture()
                before = fixture.home_snapshot()
                self.assert_rejected(fixture.run(*args, ci=True))
                self.assert_no_mutations(fixture, before)

    def test_apply_refreshes_candidates_installs_only_missing_and_is_idempotent(self):
        fixture = self.fixture()
        # A package absent from the old indexes must be checked again after update.
        fixture.configure(installed=["ripgrep"], unavailable_before=["fd-find"])
        fixture.bashrc.write_bytes(ORIGINAL)
        fixture.bashrc.chmod(0o640)
        args = (*CONTEXT, *TOOLS, "--bashrc", "replace", "--apply")
        self.assert_success(fixture.run(*args))
        calls = fixture.calls()
        updates = [i for i, call in enumerate(calls) if call[0] == "apt-get" and "update" in call]
        installs = [i for i, call in enumerate(calls) if call[0] == "apt-get" and "install" in call]
        self.assertEqual(len(updates), 1, calls)
        self.assertEqual(len(installs), 2, calls)
        self.assertLess(updates[0], installs[0], calls)
        self.assertEqual(
            [calls[i][calls[i].index("--") + 1:] for i in installs],
            [("fd-find",), ("bat",)],
        )
        policies = [call for call in calls[updates[0] + 1:]
                    if call[0] == "apt-cache" and "policy" in call]
        for package in ("fd-find", "bat"):
            self.assertTrue(any(package in call for call in policies), calls)
        backups = list(fixture.home.glob(".bashrc.bedrock-bak.*"))
        self.assertEqual(len(backups), 1)
        self.assertTrue(backups[0].is_file() and not backups[0].is_symlink())
        self.assertEqual(backups[0].read_bytes(), ORIGINAL)
        self.assertEqual(stat.S_IMODE(backups[0].stat().st_mode), 0o640)
        replacement = fixture.bashrc.read_bytes()
        self.assertTrue(replacement.strip())
        self.assertNotEqual(replacement, ORIGINAL)
        self.assertIn(b"# >>> BEDROCK >>>", replacement)
        self.assertIn(b"# <<< BEDROCK <<<", replacement)

        before = fixture.home_snapshot()
        self.assert_plan(fixture.run(*args), install="", present=" ".join(PACKAGES),
                         action="unchanged")
        self.assertEqual(
            fixture.calls("apt-get"),
            [calls[i] for i in (updates[0], *installs)],
        )
        self.assertEqual(fixture.home_snapshot(), before)

    def test_apt_failures_are_isolated_and_bashrc_still_applies(self):
        cases = (
            ("update fails, installs continue", {"fail_update": True}, 0, 3),
            ("candidate disappears after update", {"unavailable_after": ["fd-find"]}, 1, 2),
            ("every install fails", {"fail_install": True}, 1, 3),
        )
        for scenario, changes, expected_status, install_count in cases:
            with self.subTest(scenario=scenario):
                fixture = self.fixture()
                fixture.configure(**changes)
                fixture.bashrc.write_bytes(ORIGINAL)
                result = fixture.run(*CONTEXT, *TOOLS, "--bashrc", "replace", "--apply")
                self.assertEqual(result.returncode, expected_status, diagnostics(result))
                calls = fixture.calls("apt-get")
                self.assertEqual(len(calls), 1 + install_count, calls)
                self.assertIn("update", calls[0])
                installs = [call for call in calls[1:] if "install" in call]
                self.assertEqual(len(installs), install_count, calls)
                if scenario == "candidate disappears after update":
                    self.assertFalse(any("fd-find" in call for call in installs), calls)
                self.assertIn(b"# >>> BEDROCK >>>", fixture.bashrc.read_bytes())
                self.assertEqual(len(list(fixture.home.glob(".bashrc.bedrock-bak.*"))), 1)

    def test_keep_and_create_do_not_touch_an_existing_bashrc(self):
        for option, action in (((), "keep"), (("--bashrc", "keep"), "keep"),
                               (("--bashrc", "create"), "keep-existing")):
            with self.subTest(option=option):
                fixture = self.fixture()
                fixture.configure(installed=PACKAGES)
                fixture.bashrc.write_bytes(ORIGINAL)
                before = fixture.home_snapshot()
                result = fixture.run(*CONTEXT, *TOOLS, *option, "--apply")
                self.assert_plan(result, install="", present=" ".join(PACKAGES), action=action)
                self.assert_no_mutations(fixture, before)

    def test_create_writes_bashrc_without_a_backup(self):
        fixture = self.fixture()
        fixture.configure(installed=PACKAGES)
        result = fixture.run(*CONTEXT, *TOOLS, "--bashrc", "create", "--apply")
        self.assert_success(result)
        self.assertTrue(fixture.bashrc.is_file() and not fixture.bashrc.is_symlink())
        contents = fixture.bashrc.read_bytes()
        aliases = (REPO / "home/chezmoi/dot_config/shell/aliases.sh").read_bytes()
        self.assertIn(aliases, contents)
        self.assertNotIn(b"@BEDROCK_ALIASES@", contents)
        self.assertIn(b"DO NOT EDIT", contents)
        self.assertEqual(list(fixture.home.iterdir()), [fixture.bashrc])
        self.assertEqual(fixture.calls("apt-get"), [])

    def test_block_appends_with_markers_and_is_idempotent(self):
        fixture = self.fixture()
        fixture.configure(installed=PACKAGES)
        fixture.bashrc.write_bytes(ORIGINAL)
        args = (*CONTEXT, *TOOLS, "--bashrc", "block", "--apply")
        self.assert_success(fixture.run(*args))
        data = fixture.bashrc.read_bytes()
        self.assertTrue(data.startswith(ORIGINAL))
        self.assertIn(b"# >>> BEDROCK >>>", data)
        self.assertIn(b"# <<< BEDROCK <<<", data)
        self.assertEqual(len(list(fixture.home.glob(".bashrc.bedrock-bak.*"))), 1)

        before = fixture.home_snapshot()
        plan = fixture.run(*CONTEXT, *TOOLS, "--bashrc", "block", "--plan")
        self.assert_plan(plan, install="", present=" ".join(PACKAGES), action="unchanged")
        self.assertEqual(fixture.home_snapshot(), before)
        self.assertEqual(fixture.calls("apt-get"), [])

    def test_block_updates_only_the_managed_section(self):
        fixture = self.fixture()
        fixture.configure(installed=PACKAGES)
        fixture.bashrc.write_bytes(ORIGINAL)
        self.assert_success(fixture.run(*CONTEXT, *TOOLS, "--bashrc", "block", "--apply"))
        tampered = fixture.bashrc.read_bytes().replace(b"HISTCONTROL=", b"# old block\nHISTCONTROL=")
        fixture.bashrc.write_bytes(tampered + b"\nexport AFTER_BLOCK=1\n")

        self.assert_success(fixture.run(*CONTEXT, *TOOLS, "--bashrc", "block", "--apply"))
        data = fixture.bashrc.read_bytes()
        self.assertNotIn(b"# old block", data)
        self.assertTrue(data.startswith(ORIGINAL))
        self.assertTrue(data.endswith(b"export AFTER_BLOCK=1\n"))
        self.assertIn(b"# >>> BEDROCK >>>", data)
        self.assertIn(b"# <<< BEDROCK <<<", data)
        self.assertGreaterEqual(len(list(fixture.home.glob(".bashrc.bedrock-bak.*"))), 2)

    def test_block_rejects_malformed_markers(self):
        fixture = self.fixture()
        fixture.configure(installed=PACKAGES)
        fixture.bashrc.write_bytes(b"# >>> BEDROCK >>>\nuser content\n")
        before = fixture.home_snapshot()
        plan = fixture.run(*CONTEXT, *TOOLS, "--bashrc", "block", "--plan")
        self.assert_plan(plan, install="", present=" ".join(PACKAGES), action="blocked")
        self.assertIn(b"\nblocked=", plan.stdout)
        self.assert_rejected(fixture.run(*CONTEXT, *TOOLS, "--bashrc", "block", "--apply"))
        self.assert_no_mutations(fixture, before)

    def test_create_and_replace_reject_bashrc_symlinks(self):
        for action in ("create", "replace"):
            for dangling in (False, True):
                with self.subTest(action=action, dangling=dangling):
                    fixture = self.fixture()
                    target = fixture.root / "other bashrc"
                    if not dangling:
                        target.write_bytes(ORIGINAL)
                    fixture.bashrc.symlink_to(target)
                    before = fixture.home_snapshot()
                    result = fixture.run(*CONTEXT, *TOOLS, "--bashrc", action, "--apply")
                    self.assert_rejected(result)
                    self.assert_no_mutations(fixture, before)
                    if dangling:
                        self.assertFalse(target.exists())
                    else:
                        self.assertEqual(target.read_bytes(), ORIGINAL)

    def test_home_owned_by_another_user_blocks_bashrc_and_apt_apply(self):
        fixture = self.fixture()
        fixture.configure(home_owner=1000)
        before = fixture.home_snapshot()
        args = (*CONTEXT, *TOOLS, "--bashrc", "create")
        plan = fixture.run(*args, "--plan")
        self.assert_plan(plan, action="blocked")
        self.assertIn(b"\nblocked=", plan.stdout)
        self.assert_rejected(fixture.run(*args, "--apply"))
        self.assert_no_mutations(fixture, before)

    def test_non_root_can_preview_but_not_apply(self):
        fixture = self.fixture()
        fixture.configure(uid=1000)
        before = fixture.home_snapshot()
        args = (*CONTEXT, *TOOLS, "--bashrc", "create")
        plan = fixture.run(*args, "--plan")
        self.assert_plan(plan, action="create")
        self.assertTrue(any(line.startswith(b"blocked=") for line in plan.stdout.splitlines()),
                        diagnostics(plan))
        self.assert_rejected(fixture.run(*args, "--apply"))
        self.assert_no_mutations(fixture, before)

    def test_aptless_and_non_linux_environments_are_blocked(self):
        for scenario in ("aptless", "non-linux"):
            with self.subTest(scenario=scenario):
                fixture = self.fixture()
                if scenario == "aptless":
                    for command in ("apt-get", "apt-cache", "dpkg-query"):
                        (fixture.bin / command).unlink()
                else:
                    fixture.configure(kernel="Darwin")
                before = fixture.home_snapshot()
                args = (*CONTEXT, *TOOLS, "--bashrc", "create")
                plan = fixture.run(*args, "--plan")
                self.assert_plan(plan, install="", present="", action="blocked")
                self.assertTrue(any(line.startswith(b"blocked=") for line in plan.stdout.splitlines()),
                                diagnostics(plan))
                self.assert_rejected(fixture.run(*args, "--apply"))
                self.assertNoMutations = self.assert_no_mutations(fixture, before)

    def test_ubuntu_2204_and_non_container_are_supported(self):
        for os_release, container in ((UBUNTU, True), (DEBIAN, False), (UBUNTU, False)):
            with self.subTest(os=os_release.splitlines()[0], container=container):
                fixture = self.fixture()
                fixture.set_probe(b"/etc/os-release", os_release)
                if not container:
                    fixture.clear_probe(b"/.dockerenv")
                plan = fixture.run(*CONTEXT, *TOOLS, "--bashrc", "create", "--plan")
                self.assert_success(plan)
                if "ubuntu" in os_release:
                    self.assertIn(b"os=Linux/ubuntu/22.04", plan.stdout)
                result = fixture.run(*CONTEXT, *TOOLS, "--bashrc", "create", "--apply")
                self.assert_success(result)
                self.assertTrue(fixture.bashrc.is_file())
                installs = [call for call in fixture.calls("apt-get") if "install" in call]
                self.assertEqual(len(installs), 3)

    def test_untested_provider_prints_warning(self):
        fixture = self.fixture()
        fixture.enable_command("pacman")
        result = fixture.run("--profile", "container", "--provider", "pacman",
                             "--tools", "ripgrep,fd,bat", "--plan")
        self.assert_success(result)
        lines = result.stdout.decode().splitlines()
        self.assertIn("manager=pacman", lines)
        self.assertIn("packages.install=ripgrep fd bat", lines)
        self.assertTrue(any(line.startswith("warning=") and "pacman" in line for line in lines))

    def test_plan_marks_packages_missing_from_the_apt_index(self):
        fixture = self.fixture()
        fixture.configure(unavailable_before=["bat"])
        result = fixture.run(*CONTEXT, *TOOLS, "--plan")
        self.assert_plan(result, install="ripgrep fd-find bat")
        self.assertIn(b"packages.unavailable=bat", result.stdout)

    def test_alternate_os_release_and_container_markers(self):
        fixture = self.fixture()
        fixture.clear_probe(b"/etc/os-release")
        fixture.clear_probe(b"/.dockerenv")
        fixture.set_probe(b"/usr/lib/os-release", DEBIAN)
        fixture.set_probe(b"/run/.containerenv")
        fixture.configure(installed=PACKAGES)
        result = fixture.run(*CONTEXT, *TOOLS, "--bashrc", "create", "--apply")
        self.assert_success(result)
        self.assertTrue(fixture.bashrc.is_file())
        self.assertEqual(fixture.calls("apt-get"), [])

    def test_text_wizard_and_flags_print_identical_plan_bytes(self):
        cases = (
            (1, "keep", "keep", False),
            (2, "create", "create", False),
            (3, "block", "block-append", True),
            (4, "replace", "replace", True),
        )
        for number, mode, action, existing in cases:
            with self.subTest(mode=mode):
                fixture = self.fixture()
                if existing:
                    fixture.bashrc.write_bytes(ORIGINAL)
                before = fixture.home_snapshot()
                fixture.answers.write_bytes(f"1,2,3\n{number}\n".encode())
                wizard = fixture.run(*CONTEXT, "--interactive", "--plan")
                flags = fixture.run(*CONTEXT, *TOOLS, "--bashrc", mode, "--plan")
                self.assert_plan(wizard, action=action)
                self.assert_plan(flags, action=action)
                self.assertEqual(wizard.stdout, flags.stdout)
                self.assertTrue(fixture.transcript.read_bytes().strip())
                self.assert_no_mutations(fixture, before)

    def test_numeric_menu_supports_ranges_all_and_blacklist(self):
        cases = (
            (b"1-3\n1\n", "ripgrep,fd,bat", "ripgrep fd-find bat"),
            (b"all\n1\n", "ripgrep,fd,bat,fzf,eza,dust,zoxide",
             "ripgrep fd-find bat fzf eza du-dust zoxide"),
            (b"all,-2\n1\n", "ripgrep,bat,fzf,eza,dust,zoxide",
             "ripgrep bat fzf eza du-dust zoxide"),
            (b"-2\n1\n", "ripgrep,bat,fzf,eza,dust,zoxide",
             "ripgrep bat fzf eza du-dust zoxide"),
        )
        for answers, tools, install in cases:
            with self.subTest(answers=answers):
                fixture = self.fixture()
                fixture.answers.write_bytes(answers)
                result = fixture.run(*CONTEXT, "--interactive", "--plan")
                self.assert_plan(result, tools=tools, install=install)

    def test_numeric_menu_rejects_out_of_range_before_retrying(self):
        fixture = self.fixture()
        fixture.answers.write_bytes(b"9-2\n1-3\n1\n")
        result = fixture.run(*CONTEXT, "--interactive", "--plan")
        self.assert_plan(result)
        self.assertIn("메뉴 번호와 범위를 확인하세요".encode(), fixture.transcript.read_bytes())

    def test_text_wizard_q_or_eof_never_applies(self):
        # EOF at the final confirmation is equivalent to pressing Ctrl-D.
        for answers in (b"q\n", b"1,2,3\n3\nq\n", b"1,2,3\n3\n"):
            with self.subTest(answers=answers):
                fixture = self.fixture()
                fixture.bashrc.write_bytes(ORIGINAL)
                before = fixture.home_snapshot()
                fixture.answers.write_bytes(answers)
                result = fixture.run(*CONTEXT, "--interactive")
                self.assert_success(result)
                self.assertTrue(fixture.transcript.read_bytes().strip())
                self.assert_no_mutations(fixture, before)

    def test_no_args_text_wizard_can_apply_after_confirmation(self):
        fixture = self.fixture()
        fixture.answers.write_bytes(b"1,2,3\n2\ny\n")
        result = fixture.run()
        self.assert_plan(result, action="create")
        self.assertTrue(fixture.bashrc.is_file())
        calls = fixture.calls("apt-get")
        self.assertIn("update", calls[0])
        installs = [call for call in calls if "install" in call]
        self.assertEqual(
            [call[call.index("--") + 1:] for call in installs],
            [(package,) for package in PACKAGES],
        )

    def test_gum_wizard_plan_matches_flags_without_confirming(self):
        fixture = self.fixture()
        fixture.enable_gum()
        fixture.answers.touch()
        before = fixture.home_snapshot()
        wizard = fixture.run(*CONTEXT, "--interactive", "--plan")
        flags = fixture.run(*CONTEXT, *TOOLS, "--bashrc", "create", "--plan")
        self.assert_plan(wizard, action="create")
        self.assert_plan(flags, action="create")
        self.assertEqual(wizard.stdout, flags.stdout)
        actions = [call[1] for call in fixture.calls("gum") if "--help" not in call]
        self.assertEqual(actions, ["choose", "choose"])
        self.assertIn(b"fake Gum chooser", fixture.transcript.read_bytes())
        self.assert_no_mutations(fixture, before)

    def test_gum_confirmation_gates_apply(self):
        for answer in (b"n", b"y"):
            with self.subTest(answer=answer):
                fixture = self.fixture()
                fixture.enable_gum()
                fixture.answers.write_bytes(answer)
                before = fixture.home_snapshot()
                self.assert_plan(fixture.run(*CONTEXT, "--interactive"), action="create")
                calls = fixture.calls()
                confirmations = [i for i, call in enumerate(calls)
                                 if call[:2] == ("gum", "confirm") and "--help" not in call]
                self.assertEqual(len(confirmations), 1, calls)
                confirm = confirmations[0]
                self.assertIn("--default=false", calls[confirm])
                self.assertIn(b"fake Gum confirmation", fixture.transcript.read_bytes())
                if answer == b"y":
                    self.assertTrue(fixture.bashrc.is_file())
                    self.assertFalse(any(call[0] == "apt-get" for call in calls[:confirm]))
                    self.assertTrue(any(call[0] == "apt-get" for call in calls[confirm + 1:]))
                else:
                    self.assert_no_mutations(fixture, before)

    def test_truncated_artifact_does_not_apply(self):
        fixture = self.fixture()
        before = fixture.home_snapshot()
        cutoff = fixture.artifact.rstrip().rfind(b"\n")
        self.assertGreater(cutoff, 0)
        fixture.run(*CONTEXT, *TOOLS, "--bashrc", "create", "--apply",
                    artifact=fixture.artifact[:cutoff + 1])
        self.assert_no_mutations(fixture, before)


if __name__ == "__main__":
    unittest.main()
