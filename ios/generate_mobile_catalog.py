#!/usr/bin/env python3
"""Package the Android launcher's labels, choices, and artwork metadata for iOS."""

import json
from pathlib import Path
import re
import sys
from xml.etree import ElementTree


ANDROID = Path(__file__).resolve().parents[1] / "android" / "app"
JAVA = ANDROID / "src" / "dev" / "sacredgold" / "android"
LANGUAGES = ("en", "es", "fr", "de", "it")


def strings(language: str) -> dict[str, str]:
    resource = "values" if language == "en" else f"values-{language}"
    catalog = ElementTree.parse(ANDROID / "res" / resource / "strings.xml")
    return {entry.attrib["name"]: re.sub(r"(%\d+\$)s", r"\1@", "".join(entry.itertext())
            .replace(r"\n", "\n").replace(r"\'", "'").replace(r'\"', '"'))
            for entry in catalog.findall("string")}


def bindings() -> list[dict[str, str | int]]:
    java = (JAVA / "PadBindings.java").read_text(encoding="utf-8")
    actions = re.findall(r'^[ \t]+[A-Z0-9_]+\("([\w-]+)", R\.string\.(\w+)(?:, (\d+))?\)[,;]$',
                         java, re.MULTILINE)
    if not actions or actions[0][0] != "default" or len({action[0] for action in actions}) != len(actions):
        raise ValueError("The Android controller action catalog could not be read")
    return [{"value": value, "label": label, "slot": int(slot or "0")} for value, label, slot in actions]


def choices() -> dict[str, list[int]]:
    java = (JAVA / "AppSettings.java").read_text(encoding="utf-8")
    keys = ("HEIGHTS", "ASPECTS", "UI_SCALES", "FRAME_LIMITS", "TEXTURE_SCALES")
    return {key: [int(value) for value in re.search(rf"\b{key}\s*=\s*\{{([^}}]+)\}}", java)[1].split(",")]
            for key in keys}


def touch_layout() -> list[dict[str, int | float]]:
    source = (JAVA / "TouchControls.java").read_text(encoding="utf-8")
    rows = re.findall(r'new Preset\("PRESET_\d+", (\d+), (\d+), ([\d.]+)f, ([\d.]+)f, (\d+), (\d+)\)', source)
    if not rows:
        raise ValueError("The Android default touch layout could not be read")
    return [dict(action=int(action), second=int(second), x=float(x), y=float(y),
                 size=int(size), opacity=int(opacity))
            for action, second, x, y, size, opacity in rows]


def appearance() -> dict:
    menu = (JAVA / "SacredMenu.java").read_text(encoding="utf-8")
    art = (JAVA / "SacredArt.java").read_text(encoding="utf-8")
    settings = (JAVA / "LauncherSettings.java").read_text(encoding="utf-8").split("final int label;", 1)[0]
    palette = {key: int(color, 16) for key, color in re.findall(
        r"static final int (\w+) = 0xff([0-9a-f]{6});", menu)}
    icon_entries = re.findall(r'^[ \t]+(\w+)\((\d+), "([^"]+)", (\d+), (\d+), (\d+), (\d+)\)[,;]',
                              art, re.MULTILINE)
    badge_method = art.split("boolean isBadge()", 1)[1].split("}", 1)[0]
    badges = set(re.findall(r"this == (\w+)", badge_method))
    icons = {key: {"index": int(index), "name": name, "crop": list(map(int, (x, y, width, height))),
                   "border": key in badges}
             for key, index, name, x, y, width, height in icon_entries}
    sections = [{"label": label, "icon": icon} for label, icon in re.findall(
        r"\w+\(R\.string\.(\w+), (?:SacredArt\.Icon\.(\w+)|null)\)[,;]", settings)]
    if not {"INK", "PANEL", "LINE", "GOLD", "TEXT", "MUTED", "ERROR"}.issubset(palette):
        raise ValueError("The Android launcher palette could not be read")
    if not {"PLAY", "JOIN", "CONTROLS", "IMPORT", "DISPLAY", "ONLINE", "EMBLEM", "RUNE"}.issubset(icons):
        raise ValueError("The Android launcher icon atlas could not be read")
    if [section["label"] for section in sections] != [
            "section_display", "section_sound", "section_online", "section_controls", "section_gameplay", "language"]:
        raise ValueError("Update the iOS settings to match the Android launcher sections")
    return {"palette": palette, "icons": icons, "sections": sections}


def main(output: str) -> None:
    platform = json.loads(Path(__file__).with_name("launcher_strings.json").read_text(encoding="utf-8"))
    payload = {"strings": {language: strings(language) | platform[language] for language in LANGUAGES},
               "bindings": bindings(), "choices": choices(), "touch_layout": touch_layout(), **appearance()}
    Path(output).write_text(json.dumps(payload, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")


if __name__ == "__main__":
    main(sys.argv[1])
