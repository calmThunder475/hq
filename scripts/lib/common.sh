# Shared helpers for HQ's scripts. Source it; don't run it.
# Script contract (docs/plan.md, M1): exit 0 ok, 1 failure, 2 usage error. Errors go to stderr as
#   HQ-<AREA>-<NNN>: what happened
#   Fix: what to do
#   Docs: docs/errors.md#hq-<area>-<nnn>
# Nothing prompts without a terminal.

HQ_REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
HQ_DATA_ROOT="${HQ_DATA_ROOT:-$HOME/Library/Application Support/HQ}"
HQ_WORK_ROOT="${HQ_WORK_ROOT:-$HOME/HQ}"

hq_err() { # code, message, fix
  local code="$1" msg="$2" fix="$3"
  local anchor; anchor="$(printf '%s' "$code" | tr '[:upper:]' '[:lower:]')"
  printf '%s: %s\nFix: %s\nDocs: docs/errors.md#%s\n' "$code" "$msg" "$fix" "$anchor" >&2
}

hq_die() { hq_err "$@"; exit 1; }

hq_usage_error() { # message, usage text
  printf 'HQ-USAGE-001: %s\nFix: see --help.\nDocs: docs/errors.md#hq-usage-001\n' "$1" >&2
  exit 2
}

# hq_make_project FOLDER: writes HQ.xcodeproj there anew from project.yml. It isn't in git, so after a pull or a merge the old
# one lacks new files. 1: it failed (xcodegen's words are on stderr), 2: there is no xcodegen.
hq_make_project() {
  local tool; tool="$(command -v xcodegen || ls /opt/homebrew/bin/xcodegen /usr/local/bin/xcodegen 2>/dev/null | head -1)"
  [ -n "$tool" ] || return 2
  (cd "$1" && "$tool" generate --quiet) >&2 || return 1
}

hq_has_tty() { [ -t 0 ] && [ -t 1 ]; }

# version_ge A B: true when version A >= B (dotted numbers).
version_ge() {
  [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]
}
