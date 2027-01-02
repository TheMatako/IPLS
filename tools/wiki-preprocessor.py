#!/usr/bin/env python3
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : tools/wiki-preprocessor.py
# Purpose : mdBook preprocessor: build the Tools menu from wiki/tools/, strip
#           page headers, and group a tool's sub-pages from its sub-directory
# ==============================================================================
"""Called by mdBook (see book.toml). Python standard library only.

Layout under <src>/tools/:
  tools/nmap.md                     -> one page, one menu entry.
  tools/impacket/overview.md        -> a GROUP: this landing page is the menu
  tools/impacket/ad-kerberos.md        entry, every other *.md in the folder
  tools/impacket/credential-dumping.md becomes a sub-page beneath it.

The landing page of a folder is 'overview.md', else '<foldername>.md', else the
first file in alphabetical order. Contributors never edit SUMMARY.md: adding a
file (or a folder) is enough. Every tool page needs a header between '---' lines
(title, package, summary, tags); a missing or invalid header stops the build.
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
            fields.setdefault(key, [])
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
    return str(text).replace("|", "\\|")


def chapter(fields, body, rel, number, parents, sub_items):
    return {"Chapter": {
        "name": fields["title"],
        "content": body,
        "number": number,
        "sub_items": sub_items,
        "path": rel,
        "source_path": rel,
        "parent_names": parents,
    }}


def landing_file(folder):
    """Pick the page that represents a tool folder."""
    files = sorted(folder.glob("*.md"))
    if not files:
        die(f"{folder}: a tool folder must contain at least one .md file")
    by_name = {f.name: f for f in files}
    return (by_name.get("overview.md")
            or by_name.get(folder.name + ".md")
            or files[0])


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "supports":
        return
    context, book = json.load(sys.stdin)
    src = Path(context["root"]) / context["config"]["book"]["src"]
    tools = src / "tools"

    parent = next(
        (item["Chapter"] for item in book["items"]
         if isinstance(item, dict) and "Chapter" in item
         and item["Chapter"]["path"] == "tools.md"),
        None,
    )
    if parent is None:
        die("tools.md is missing from SUMMARY.md")
    base = parent["number"] or []

    # Collect one "entry" per tool: a single page, or a folder group.
    entries = []  # (sort_key, kind, payload)
    for path in sorted(tools.glob("*.md")):
        fields, body = split_header(path)
        entries.append((fields["title"].lower(), "page",
                        (f"tools/{path.name}", fields, body)))
    for folder in sorted(p for p in tools.iterdir() if p.is_dir()):
        land = landing_file(folder)
        lf, lbody = split_header(land)
        subs = [(f, *split_header(f)) for f in sorted(folder.glob("*.md"))
                if f != land]
        entries.append((lf["title"].lower(), "group",
                        (folder.name, f"tools/{folder.name}/{land.name}",
                         lf, lbody, subs)))

    entries.sort(key=lambda e: e[0])
    parent["sub_items"] = []
    rows = ["| Tool | Arch package | Purpose | Tags |",
            "| --- | --- | --- | --- |"]

    for index, (_, kind, payload) in enumerate(entries, start=1):
        if kind == "page":
            rel, fields, body = payload
            parent["sub_items"].append(
                chapter(fields, body, rel, base + [index], [parent["name"]], []))
        else:
            folder, rel, fields, body, subs = payload
            sub_items = []
            for sub_index, (f, sf, sbody) in enumerate(subs, start=1):
                srel = f"tools/{folder}/{f.name}"
                sub_items.append(chapter(
                    sf, sbody, srel, base + [index, sub_index],
                    [parent["name"], fields["title"]], []))
            parent["sub_items"].append(
                chapter(fields, body, rel, base + [index],
                        [parent["name"]], sub_items))

        tags = ", ".join(f"`{t}`" for t in fields["tags"])
        rows.append(f"| [{cell(fields['title'])}]({rel.split('/',1)[1]}) "
                    f"| `{fields['package']}` | {cell(fields['summary'])} | {tags} |")

    parent["content"] += "\n\n" + "\n".join(rows) + "\n"
    json.dump(book, sys.stdout)


if __name__ == "__main__":
    main()