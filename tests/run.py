"""Run the importer and editor integration tests in an isolated Godot project."""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import translations

ROOT = Path(__file__).resolve().parents[1]


def run(engine, project, args, *expected):
    # Keep editor settings and user data local to each test language.
    profile = str(project.parent / "profile")
    env = dict(os.environ, APPDATA=profile, XDG_CONFIG_HOME=profile, XDG_DATA_HOME=profile, XDG_CACHE_HOME=profile)
    result = subprocess.run(
        [engine, "--headless", "--path", str(project), *args],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        encoding="utf-8", errors="replace", timeout=90, env=env,
    )
    print(result.stdout, end="")
    if result.returncode or any(marker not in result.stdout for marker in expected) or "ERROR:" in result.stdout:
        raise SystemExit(1)


def test_language(engine, locale):
    with tempfile.TemporaryDirectory(prefix="godot-ui-studio-") as directory:
        project = Path(directory) / "project"
        for name in ("addons", "examples", "tests"):
            shutil.copytree(ROOT / name, project / name, ignore=shutil.ignore_patterns("__pycache__"))
        settings = (ROOT / "project.godot").read_text(encoding="utf-8")
        suite = project / "addons" / "studio_tests"
        suite.mkdir()
        shutil.copyfile(ROOT / "tests/test_editor.gd", suite / "test_editor.gd")
        (suite / "plugin.cfg").write_text(
            '[plugin]\nname="Studio tests"\nscript="test_editor.gd"\n', encoding="utf-8",
        )
        settings = settings.replace(
            '"res://addons/godot_ui_studio/plugin.cfg"',
            '"res://addons/godot_ui_studio/plugin.cfg", "res://addons/studio_tests/plugin.cfg"',
        )
        (project / "project.godot").write_text(settings, encoding="utf-8")
        def snippets(name):
            content = (ROOT / name).read_text(encoding="utf-8")
            return re.findall(r"```text\n(.*?)```", content, re.DOTALL)

        examples = snippets("README.md")
        if not examples or examples != snippets("README.ja.md"):
            raise SystemExit("README examples must match in English and Japanese")
        for index, source in enumerate(examples):
            (project / f"examples/readme_{index}.gdui").write_text(source, encoding="utf-8")
        (project / "examples/a_screen.gdui").write_text(
            'VStack:\n    Scene("res://examples/inventory.gdui")\n    StudioTestMeter(amount: 33)\n',
            encoding="utf-8",
        )
        for key, kind in [("texture", "GradientTexture2D"), ("theme", "Theme"), ("font", "SystemFont")]:
            (project / f"test_drop_{key}.tres").write_text(
                f'[gd_resource type="{kind}" format=3]\n\n[resource]\n', encoding="utf-8",
            )
        (project / "tests/messages.json").write_text(json.dumps(list(translations.extract())), encoding="utf-8")
        run(engine, project, ["--editor", "--language", locale, "--import"],
            "PASS: editor locale " + locale, "PASS: inspector", "PASS: project path completion", "PASS: script navigation")
        run(engine, project, ["--script", "tests/test_scene.gd"], "PASS: DSL")
        run(engine, project, ["--quit-after", "5"])
        run(engine, project, ["--quit-after", "5", "res://examples/a_screen.gdui"])


if __name__ == "__main__":
    translations.check()
    for locale in ("en", "ja"):
        test_language(sys.argv[1] if len(sys.argv) > 1 else "godot", locale)
