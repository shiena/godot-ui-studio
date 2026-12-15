"""Regenerate the UI Studio gettext template from literal I18n.text calls."""

import json
import re
import sys
from pathlib import Path

ADDON = Path(__file__).resolve().parents[1] / "addons/godot_ui_studio"
TEMPLATE = ADDON / "translations/godot_ui_studio.pot"
MESSAGE = re.compile(r'I18n\.text\(("(?:[^"\\]|\\.)*")\)')


def extract():
    messages = {}
    for path in sorted(ADDON.rglob("*.gd")):
        for line in path.read_text(encoding="utf-8").splitlines():
            if "I18n.text(" in MESSAGE.sub("", line):
                raise ValueError(f"Expected a literal translation key in {path}: {line}")
            for key in MESSAGE.findall(line):
                messages.setdefault(json.loads(key), set()).add(path.relative_to(ADDON).as_posix())

    return messages


def template():
    messages = extract()
    lines = [
        'msgid ""', 'msgstr ""',
        '"Project-Id-Version: Godot UI Studio\\n"',
        '"Content-Type: text/plain; charset=UTF-8\\n"',
        '"Content-Transfer-Encoding: 8bit\\n"',
    ]
    for key, paths in sorted(messages.items()):
        lines.extend(["", "#: " + " ".join(sorted(paths)),
                      "msgid " + json.dumps(key, ensure_ascii=False), 'msgstr ""'])
    return "\n".join(lines) + "\n"


def check():
    if TEMPLATE.read_text(encoding="utf-8") != template():
        raise SystemExit("Run python tests/translations.py to update the gettext template.")


if __name__ == "__main__":
    if "--check" in sys.argv:
        check()
    else:
        TEMPLATE.write_text(template(), encoding="utf-8", newline="\n")
