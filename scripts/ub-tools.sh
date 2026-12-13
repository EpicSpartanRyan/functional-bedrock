#!/bin/sh
# ub-mode quality gates (unclebob): crapper (CRAP), dryer (duplication),
# mutator (mutation testing). Tools are cloned at pinned commits into
# .ub-tools/ (gitignored) on first use; mutator expects crapper as a
# sibling directory, which this layout provides.
#
# Usage: scripts/ub-tools.sh install | gates | mutator [paths...]
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TOOLS="$ROOT/.ub-tools"

CRAPPER_SHA=fdd0c01387e4211c74b23c2cdd11c06d90883838
DRYER_SHA=ad371d460854b937039410d2c3889a4da94a753a
MUTATOR_SHA=264dc965fa79b60942018143e7e323b517635a69

clone_pinned() {
  name=$1
  sha=$2
  if [ ! -d "$TOOLS/$name/.git" ]; then
    git clone --quiet "https://github.com/unclebob/$name" "$TOOLS/$name"
  fi
  git -C "$TOOLS/$name" checkout --quiet "$sha"
  # First run creates the tool's .venv and installs it editable.
  "$TOOLS/$name/$name" --help >/dev/null 2>&1 || true
  # tree-sitter-language-pack 2.x removed the `download` API these tools
  # import; pin below 2 until upstream catches up.
  "$TOOLS/$name/.venv/bin/pip" install --quiet 'tree-sitter-language-pack<2'
}

install_tools() {
  mkdir -p "$TOOLS"
  clone_pinned crapper "$CRAPPER_SHA"
  clone_pinned dryer "$DRYER_SHA"
  clone_pinned mutator "$MUTATOR_SHA"
  echo "ub tools installed in .ub-tools/ (crapper, dryer, mutator)."
}

ensure_tools() {
  if [ ! -x "$TOOLS/crapper/crapper" ]; then
    install_tools
  fi
}

gates() {
  ensure_tools
  cd "$ROOT"
  # CRAP < 10 over the testable layers. src/shell runs only inside the
  # Minecraft runtime, so it has no Node coverage by design; the shell
  # is verified in game (see AGENTS.md, Testing).
  "$TOOLS/crapper/crapper" --threshold 10 src/core src/services
  # dryer always exits 0; the gate is an empty report at 0.8 similarity.
  report=$("$TOOLS/dryer/dryer" --threshold 0.8 src)
  echo "$report"
  case "$report" in
    "No duplicate candidates found."*) ;;
    *)
      echo "dryer gate failed: duplicate candidates at >= 0.8 similarity." >&2
      exit 1
      ;;
  esac
  echo "ub gates passed: CRAP < 10 (core+services), no duplication >= 0.8."
}

mutator() {
  ensure_tools
  cd "$ROOT"
  if [ "$#" -eq 0 ]; then
    set -- src/core src/services
  fi
  "$TOOLS/mutator/mutator" "$@"
}

case "${1:-}" in
  install) install_tools ;;
  gates) gates ;;
  mutator)
    shift
    mutator "$@"
    ;;
  *)
    echo "Usage: $0 install | gates | mutator [paths...]" >&2
    exit 1
    ;;
esac
