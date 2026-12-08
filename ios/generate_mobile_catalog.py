#!/usr/bin/env python3
"""Package the Android launcher's strings and controller actions for the iOS launcher."""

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
    return {entry.attrib["name"]: "".join(entry.itertext()).replace(r"\n", "\n")
            .replace(r"\'", "'").replace(r'\"', '"') for entry in catalog.findall("string")}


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


def main(output: str) -> None:
    payload = {"strings": {language: strings(language) for language in LANGUAGES},
               "bindings": bindings(), "choices": choices()}
    Path(output).write_text(json.dumps(payload, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")


if __name__ == "__main__":
    main(sys.argv[1])
