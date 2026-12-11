#!/usr/bin/env python3
"""Merge the repo's MCP servers into Cline's settings.

Adds servers from the repo's ``.vscode/cline_mcp_settings.json`` that are
missing in the destination — never overwrites an existing server entry
and never removes one. If the destination does not exist, copies the
repo file whole. No manual merge needed.

Usage:
    python3 merge-mcp-settings.py <repo-cline_mcp_settings.json>
"""

import json
import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} <repo-cline_mcp_settings.json>", file=sys.stderr)
        return 2
    src = Path(sys.argv[1])
    dest = Path.home() / ".cline" / "data" / "settings" / "cline_mcp_settings.json"
    repo_servers = json.loads(src.read_text(encoding="utf-8")).get("mcpServers", {})
    if not dest.exists():
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(src.read_text(encoding="utf-8"), encoding="utf-8")
        print(f"Installed cline_mcp_settings.json to {dest}")
        return 0
    current = json.loads(dest.read_text(encoding="utf-8"))
    current_servers = current.setdefault("mcpServers", {})
    added = [name for name in repo_servers if name not in current_servers]
    for name in added:
        current_servers[name] = repo_servers[name]
    if added:
        dest.write_text(json.dumps(current, indent=2) + "\n", encoding="utf-8")
        print(f"Added MCP servers to {dest}: {', '.join(added)}")
    else:
        print(f"All repo MCP servers already present in {dest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
