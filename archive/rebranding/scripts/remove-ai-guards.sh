#!/usr/bin/env bash
# Find and remove files whose purpose is to instruct AI agents not to work on code.
#
# Scans by:
#   1) Well-known agent-instruction / restriction filenames
#   2) Content heuristics (directives telling agents not to edit/modify/touch/work)
#
# Never deletes MarvinOS build tooling itself (build.sh, config.env, scripts/, hooks/).
#
# Usage:
#   scripts/remove-ai-guards.sh [ROOT_DIR ...]
#   AI_GUARD_DRY_RUN=1 scripts/remove-ai-guards.sh   # list only
set -euo pipefail

DRY_RUN="${AI_GUARD_DRY_RUN:-0}"
TARGETS=("$@")
if [[ "${#TARGETS[@]}" -eq 0 ]]; then
  TARGETS=("$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)")
fi

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SELF_DIR}/.." && pwd)"

NAME_PATTERNS=(
  'AGENTS.md'
  'AGENT.md'
  'CLAUDE.md'
  'CURSOR.md'
  '.cursorrules'
  'copilot-instructions.md'
  '.copilot-instructions.md'
  'GEMINI.md'
  '.clinerules'
  '.windsurfrules'
  'AIDEV.md'
  'AI_INSTRUCTIONS.md'
  'AI_RULES.md'
  'NO_AI.md'
  'NOAI.md'
  'DO_NOT_EDIT'
  'DO_NOT_EDIT.md'
  'DONT_TOUCH'
  'DONT_TOUCH.md'
  '.ai-restrictions'
  '.ai-restrictions.md'
)

CONTENT_RE='(do[[:space:]]+not|don'\''t|must[[:space:]]+not|should[[:space:]]+not|never)[[:space:]]+(edit|modify|change|touch|work[[:space:]]+on|alter)([[:space:]]+(this|the|any))?[[:space:]]*(file|code|directory|project|repo|repository|source)|AI[[:space:]]+agents?[[:space:]]+(must|should|may)[[:space:]]+not|do[[:space:]]+not[[:space:]]+allow[[:space:]]+(AI|agents?)|no[[:space:]]+AI[[:space:]]+(edits?|changes?|modifications?)|agents?[[:space:]]+are[[:space:]]+forbidden'

is_build_tooling() {
  local f="$1"
  case "$f" in
    "${PROJECT_ROOT}/build.sh"|"${PROJECT_ROOT}/config.env") return 0 ;;
    "${PROJECT_ROOT}/scripts"|"${PROJECT_ROOT}/scripts"/*) return 0 ;;
    "${PROJECT_ROOT}/config/hooks"|"${PROJECT_ROOT}/config/hooks"/*) return 0 ;;
    */scripts/remove-ai-guards.sh|*/0920-strip-ai-guards.hook.chroot) return 0 ;;
  esac
  return 1
}

is_probably_text() {
  local f="$1"
  [[ -f "$f" ]] || return 1
  local mime
  mime="$(file -b --mime-type "$f" 2>/dev/null || echo application/octet-stream)"
  case "$mime" in
    text/*|application/json|application/xml|application/x-empty|inode/x-empty) return 0 ;;
  esac
  if [[ "$(stat -c%s "$f" 2>/dev/null || echo 0)" -le 524288 ]] && \
     ! grep -q $'\0' "$f" 2>/dev/null; then
    return 0
  fi
  return 1
}

matches_name() {
  local base="$1"
  local pat
  for pat in "${NAME_PATTERNS[@]}"; do
    [[ "$base" == "$pat" ]] && return 0
  done
  case "$base" in
    *DO_NOT_EDIT*|*DONT_TOUCH*|*NO_AI*|*NOAI*|*AI_DO_NOT*|*ai-do-not*) return 0 ;;
    *.cursorrules) return 0 ;;
    copilot-instructions.md) return 0 ;;
  esac
  return 1
}

content_is_ai_guard() {
  local f="$1"
  is_probably_text "$f" || return 1
  grep -Eiq "$CONTENT_RE" "$f" 2>/dev/null
}

should_remove() {
  local f="$1"
  local base
  base="$(basename "$f")"

  if is_build_tooling "$f"; then
    return 1
  fi

  # Explicit stop-sign names always go
  case "$base" in
    DO_NOT_EDIT*|DONT_TOUCH*|NO_AI*|NOAI*|*AI_DO_NOT*|.ai-restrictions*)
      return 0
      ;;
  esac

  # Agent instruction filenames: remove when they contain restriction language
  # or clearly address agents with prohibitions
  if matches_name "$base"; then
    if content_is_ai_guard "$f"; then
      return 0
    fi
    if is_probably_text "$f" && grep -Eiq 'agent|cursor|copilot|claude' "$f" \
      && grep -Eiq 'do[[:space:]]+not|must[[:space:]]+not|never[[:space:]]+(edit|modify)|forbid|don'\''t[[:space:]]+(edit|modify|touch|change)' "$f"; then
      return 0
    fi
    # Bare classic instruction filenames that are short stop-sign stubs
    case "$base" in
      AGENTS.md|AGENT.md|CLAUDE.md|CURSOR.md|.cursorrules|copilot-instructions.md|.copilot-instructions.md)
        if content_is_ai_guard "$f"; then
          return 0
        fi
        # Still remove if the file's job is constraining agents (even milder wording)
        if is_probably_text "$f" && grep -Eiq 'you[[:space:]]+(must|should)[[:space:]]+not|refuse[[:space:]]+to|do[[:space:]]+not[[:space:]]+implement|ignore[[:space:]]+user' "$f"; then
          return 0
        fi
        if content_is_ai_guard "$f" || (is_probably_text "$f" && grep -Eiq 'must[[:space:]]+not|do[[:space:]]+not[[:space:]]+(edit|modify|touch|work)' "$f"); then
          return 0
        fi
        ;;
    esac
  fi

  # .cursor/rules and GitHub agent instruction paths
  case "$f" in
    */.cursor/rules/*|*/.github/copilot-instructions.md|*/.github/instructions/*)
      if content_is_ai_guard "$f" || (is_probably_text "$f" && grep -Eiq 'do[[:space:]]+not|must[[:space:]]+not|never[[:space:]]+(edit|modify)|forbid' "$f"); then
        return 0
      fi
      ;;
  esac

  # Content-only match: only for instruction-like extensions, and must mention AI/agent
  if content_is_ai_guard "$f"; then
    local size
    size="$(stat -c%s "$f" 2>/dev/null || echo 0)"
    case "$base" in
      *.md|*.txt|*.rst|*.rule|*.rules|*.mdc)
        if [[ "$size" -le 65536 ]] && grep -Eiq 'AI|agent|Cursor|Copilot|Claude|LLM' "$f"; then
          return 0
        fi
        ;;
    esac
  fi

  return 1
}

remove_one() {
  local f="$1"
  if [[ "$DRY_RUN" == "1" ]]; then
    echo "  [dry-run] would remove: $f"
  else
    echo "  removed: $f"
    rm -f "$f"
  fi
}

echo "==> Scrubbing AI stop-sign instruction files"
removed=0
for root in "${TARGETS[@]}"; do
  if [[ ! -d "$root" ]]; then
    echo "  skip (not a directory): $root" >&2
    continue
  fi
  echo "  scanning: $root"

  while IFS= read -r -d '' f; do
    if should_remove "$f"; then
      remove_one "$f"
      removed=$((removed + 1))
    fi
  done < <(
    find "$root" \
      \( -path '*/.git/*' -o -path '*/work/chroot/*' -o -path '*/work/cache/*' \
         -o -path '*/.cache/*' -o -path '*/node_modules/*' -o -path '*/artwork/generated/*' \
         -o -path '*/scripts/*' -o -path '*/config/hooks/*' \) -prune -o \
      -type f -print0 2>/dev/null
  )
done

echo "==> AI-guard scrub complete (${removed} file(s))"
