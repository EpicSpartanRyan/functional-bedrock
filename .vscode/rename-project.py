#!/usr/bin/env python3
"""Rename this template project and regenerate its pack UUIDs.

Usage: python3 .vscode/rename-project.py <NewName> [--dry-run]

<NewName> is the display name (e.g. ChroniclesRPG); the slug used for
folders, PROJECT_NAME, volumes and the RAG collection is derived from it
(chronicles-rpg). The old slug is read from .env, so the script stays
generic and can be re-run after a rename.

What it does:
  1. Replaces the old slug with the new one in every text file
     (skipping node_modules/, dist/, lib/ and .rag/docs/ build output).
  2. Renames behavior_packs/<old> and resource_packs/<old>.
  3. Regenerates every manifest UUID (header + modules in both packs)
     and repoints the resource pack dependency at the new behavior
     pack header UUID, so the renamed addon never collides with the
     template in the same world.
"""

import json
import re
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKIP_DIRS = {"node_modules", "dist", "lib", ".git", ".agents", ".claude",
             "__pycache__"}
SKIP_PATHS = {Path(".rag/docs")}


def slugify(name: str) -> str:
    slug = re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "-", name.strip())
    slug = re.sub(r"[^A-Za-z0-9]+", "-", slug).strip("-").lower()
    if not re.fullmatch(r"[a-z][a-z0-9-]*", slug):
        sys.exit(f"error: cannot derive a valid slug from {name!r}")
    return slug


def old_slug() -> str:
    env = (ROOT / ".env").read_text(encoding="utf-8")
    match = re.search(r'^PROJECT_NAME="?([^"\n]+)"?', env, re.M)
    if not match:
        sys.exit("error: PROJECT_NAME not found in .env")
    return match.group(1).strip()


def text_files():
    for path in sorted(ROOT.rglob("*")):
        rel = path.relative_to(ROOT)
        if any(part in SKIP_DIRS for part in rel.parts):
            continue
        if any(rel == skip or skip in rel.parents for skip in SKIP_PATHS):
            continue
        if path.is_file():
            yield path


def regenerate_uuids(bp_manifest: Path, rp_manifest: Path, dry_run: bool):
    bp = json.loads(bp_manifest.read_text(encoding="utf-8"))
    rp = json.loads(rp_manifest.read_text(encoding="utf-8"))
    bp["header"]["uuid"] = str(uuid.uuid4())
    for module in bp["modules"]:
        module["uuid"] = str(uuid.uuid4())
    rp["header"]["uuid"] = str(uuid.uuid4())
    for module in rp["modules"]:
        module["uuid"] = str(uuid.uuid4())
    for dep in rp.get("dependencies", []):
        if "uuid" in dep:  # dependency on the behavior pack header
            dep["uuid"] = bp["header"]["uuid"]
    if not dry_run:
        for path, data in ((bp_manifest, bp), (rp_manifest, rp)):
            path.write_text(
                json.dumps(data, indent=2, sort_keys=True) + "\n",
                encoding="utf-8",
            )
    count = 2 + len(bp["modules"]) + len(rp["modules"])
    return count, bp["header"]["uuid"]


def main() -> None:
    args = [a for a in sys.argv[1:] if a != "--dry-run"]
    dry_run = "--dry-run" in sys.argv[1:]
    if len(args) != 1:
        sys.exit(__doc__)
    new = slugify(args[0])
    old = old_slug()
    if new == old:
        sys.exit(f"error: project is already named {old!r}")

    bp_old, rp_old = ROOT / "behavior_packs" / old, ROOT / "resource_packs" / old
    bp_new, rp_new = ROOT / "behavior_packs" / new, ROOT / "resource_packs" / new
    for src, dst in ((bp_old, bp_new), (rp_old, rp_new)):
        if not src.is_dir():
            sys.exit(f"error: {src.relative_to(ROOT)} not found")
        if dst.exists():
            sys.exit(f"error: {dst.relative_to(ROOT)} already exists")

    changed = []
    for path in text_files():
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue  # binary or unreadable: leave it alone
        if old in text:
            changed.append(path.relative_to(ROOT))
            if not dry_run:
                # The devcontainer workspace folder keeps the repo's
                # display-case name (/workspaces/ChroniclesRPG), while
                # everything else takes the slug.
                text = text.replace(f"/workspaces/{old}/",
                                    f"/workspaces/{args[0].strip()}/")
                path.write_text(text.replace(old, new), encoding="utf-8")

    if not dry_run:
        bp_old.rename(bp_new)
        rp_old.rename(rp_new)
    bp_manifest = (bp_old if dry_run else bp_new) / "manifest.json"
    rp_manifest = (rp_old if dry_run else rp_new) / "manifest.json"
    uuid_count, bp_header = regenerate_uuids(bp_manifest, rp_manifest, dry_run)

    verb = "would rename" if dry_run else "renamed"
    print(f"{verb}: {old} -> {new}")
    print(f"files updated: {len(changed)}")
    for rel in changed:
        print(f"  {rel}")
    print(f"pack folders: behavior_packs/{new}, resource_packs/{new}")
    print(f"manifest UUIDs regenerated: {uuid_count} "
          f"(resource pack now depends on behavior header {bp_header})")
    print("next: rebuild the devcontainer (new named volumes), re-enter "
          "Cline settings once, and run the RAG build task.")


if __name__ == "__main__":
    main()
