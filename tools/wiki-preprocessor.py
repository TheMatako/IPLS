#!/usr/bin/env python3
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : tools/wiki-preprocessor.py
# Purpose : mdBook preprocessor: list wiki/tools/ in the menu and strip page headers
# ==============================================================================
"""Called by mdBook (see book.toml). Python standard library only.

For every wiki/tools/*.md file: read the header between the "---" lines, remove
it from the page, and add the page under "Tools". Contributors therefore never
edit wiki/SUMMARY.md. A missing or invalid header stops the build.
"""

import json
import sys
from pathlib import Path

REQUIRED = ("title", "package", "summary", "tags")


def die(message):
    sys.exit(f"wiki-preprocessor: ERROR: {message}")


def split_header(path):
    """Return (header fields, page body) of a tool page."""
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0].strip() != "---" or "---" not in lines[1:]:
        die(f"{path}: header between '---' lines is missing")
    end = lines.index("---", 1)
    fields, key = {}, None
    for line in lines[1:end]:
        text = line.strip()
        if not text:
            continue
        if text.startswith("- ") and key:
            if not isinstance(fields[key], list):
                fields[key] = []
            fields[key].append(text[2:].strip().strip("\"'"))
        elif ":" in text:
            key, _, value = text.partition(":")
            key = key.strip()
            fields[key] = value.strip().strip("\"'")
        else:
            die(f"{path}: cannot read header line '{text}'")
    for name in REQUIRED:
        if not fields.get(name):
            die(f"{path}: '{name}' is missing from the header")
    if not isinstance(fields["tags"], list):
        die(f"{path}: 'tags' must be a list, one '- tag' per line")
    return fields, "\n".join(lines[end + 1:]).strip() + "\n"


def cell(text):
    return text.replace("|", "\\|")


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "supports":
        return
    context, book = json.load(sys.stdin)
    src = Path(context["root"]) / context["config"]["book"]["src"]

    parent = next(
        (item["Chapter"] for item in book["items"]
         if isinstance(item, dict) and "Chapter" in item
         and item["Chapter"]["path"] == "tools.md"),
        None,
    )
    if parent is None:
        die("tools.md is missing from SUMMARY.md")

    pages = [(path, *split_header(path)) for path in (src / "tools").glob("*.md")]
    pages.sort(key=lambda page: page[1]["title"].lower())

    rows = ["| Tool | Arch package | Purpose | Tags |", "| --- | --- | --- | --- |"]
    parent["sub_items"] = []
    for index, (path, fields, body) in enumerate(pages, start=1):
        relative = f"tools/{path.name}"
        tags = ", ".join(f"`{tag}`" for tag in fields["tags"])
        rows.append(
            f"| [{cell(fields['title'])}]({relative}) | `{fields['package']}` "
            f"| {cell(fields['summary'])} | {tags} |"
        )
        parent["sub_items"].append({"Chapter": {
            "name": fields["title"],
            "content": body,
            "number": (parent["number"] or []) + [index],
            "sub_items": [],
            "path": relative,
            "source_path": relative,
            "parent_names": [parent["name"]],
        }})
    parent["content"] += "\n\n" + "\n".join(rows) + "\n"
    json.dump(book, sys.stdout)


if __name__ == "__main__":
    main()
