#!/usr/bin/env bash
# ~/.claude/statusline.sh — riptide-aware, gruvbox-themed Claude Code statusline
#
# Composition (2 rows, each row omitted if its zones are all absent):
#   Row 1:  ✳ <agent>  ·   <branch> <state>  <line-metrics>
#   Row 2:  █░ <ctx>% ctx  ·  5h <n>%  · resets <countdown>
#
# Zones drop gracefully when their data is absent:
#   - agent zone: needs $RIPTIDE_SIGNAL_FILE (in-riptide only; agent id derived from path)
#   - git zone: needs to be inside a git repo
#   - context bar: needs .context_window.used_percentage (post first-API-call)
#   - 5h zone: needs .rate_limits.five_hour.* (Claude.ai Pro/Max only)
#
# Git operations are cached per session (keyed on .session_id from JSON input) with
# a 5-second TTL per the Claude Code docs' "cache expensive operations" guidance.
#
# Deps: bash, jq, git. Uses truecolor ANSI; requires a terminal that supports it.
# Palette: Gruvbox Dark (matches ~/.dotfiles/.config/starship.toml).

set -eu

input=$(cat)

# --- Gruvbox Dark truecolor escapes ---
readonly C_ORANGE='\033[38;2;254;128;25m'      # claude brand — warmest gruvbox accent
readonly C_AQUA='\033[38;2;142;192;124m'       # git branch, neutral info
readonly C_GREEN='\033[38;2;184;187;38m'
readonly C_GREEN_DIM='\033[38;2;152;151;26m'
readonly C_YELLOW='\033[38;2;250;189;47m'
readonly C_RED='\033[38;2;251;73;52m'
readonly C_RED_DIM='\033[38;2;204;36;29m'
readonly C_GRAY='\033[38;2;146;131;116m'
readonly C_RESET='\033[0m'

# --- Parse JSON input ---
cwd=$(printf '%s' "$input"          | jq -r '.workspace.current_dir // .workspace.project_dir // "."')
ctx_pct=$(printf '%s' "$input"      | jq -r '.context_window.used_percentage // empty')
five_h_pct=$(printf '%s' "$input"   | jq -r '.rate_limits.five_hour.used_percentage // empty')
five_h_reset=$(printf '%s' "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
session_id=$(printf '%s' "$input"   | jq -r '.session_id // "unknown"')
model_name=$(printf '%s' "$input"   | jq -r '.model.display_name // empty')

cd "$cwd" 2>/dev/null || true

# --- Git cache (per-session, 5s TTL) ---
# Key on session_id because it's stable per session and unique across sessions —
# avoids concurrent sessions in different repos reading each other's cached git state.
readonly CACHE_FILE="/tmp/claude-statusline-${session_id}.cache"
readonly CACHE_TTL_SECONDS=5

git_cache_fresh() {
  [ -f "$CACHE_FILE" ] || return 1
  local age
  age=$(( $(date +%s) - $(stat -c %Y "$CACHE_FILE" 2>/dev/null || echo 0) ))
  [ "$age" -lt "$CACHE_TTL_SECONDS" ]
}

git_refresh_cache() {
  local branch staged modified untracked ahead behind added deleted
  branch=$(git symbolic-ref --short HEAD 2>/dev/null || echo '')
  if [ -z "$branch" ]; then
    : >"$CACHE_FILE"  # empty cache = not a git repo
    return
  fi
  staged=$(git diff --cached --name-only 2>/dev/null     | wc -l | tr -d ' ')
  modified=$(git diff --name-only 2>/dev/null            | wc -l | tr -d ' ')
  untracked=$(git ls-files --others --exclude-standard 2>/dev/null | wc -l | tr -d ' ')
  ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || echo 0)
  behind=$(git rev-list --count 'HEAD..@{u}' 2>/dev/null || echo 0)
  added=$(git diff --numstat 2>/dev/null   | awk '{sum+=$1} END {print sum+0}')
  deleted=$(git diff --numstat 2>/dev/null | awk '{sum+=$2} END {print sum+0}')
  cat >"$CACHE_FILE" <<EOF
BRANCH=$branch
STAGED=$staged
MODIFIED=$modified
UNTRACKED=$untracked
AHEAD=$ahead
BEHIND=$behind
ADDED=$added
DELETED=$deleted
EOF
}

if ! git_cache_fresh; then
  git_refresh_cache
fi

# Load cached values (empty file → all vars blank, gracefully means no-git)
# shellcheck disable=SC1090
. "$CACHE_FILE" 2>/dev/null || true

# === Row 1 retired 2026-05-10 — riptide's supervisor cards canonically own agent identity + branch + git context. ===
# Construction kept commented for easy restore. To restore, remove the `: <<'ROW1_RETIRED'` and `ROW1_RETIRED` lines.
: <<'ROW1_RETIRED'
# --- Row 1: agent identity + git ---
row1_parts=()

# ✳ (U+2733) — Claude-branded symbol, matches the starship-claude community convention.
# Identity label is contextual:
#   - Inside riptide: agent id (derived from signal file path, e.g. "claude", "codex_2")
#   - Outside riptide: model display name from JSON (e.g. "Opus 4.7")
#   - Neither available: zone omitted
identity_label=""
if [ -n "${RIPTIDE_SIGNAL_FILE:-}" ]; then
  identity_label="$(basename "$RIPTIDE_SIGNAL_FILE" .signal)"
elif [ -n "$model_name" ]; then
  identity_label="$model_name"
fi

if [ -n "$identity_label" ]; then
  row1_parts+=("$(printf '%b✳ %s%b' "$C_ORANGE" "$identity_label" "$C_RESET")")
fi

if [ -n "${BRANCH:-}" ]; then
  # U+F418 nf-oct-git_branch — same codepoint as ~/.dotfiles/.config/starship.toml
  git_zone="$(printf '%b\xef\x90\x98 %s%b' "$C_AQUA" "$BRANCH" "$C_RESET")"

  [ "${STAGED:-0}"    -gt 0 ] 2>/dev/null && git_zone+="$(printf ' %b●%b' "$C_GREEN"  "$C_RESET")"
  [ "${MODIFIED:-0}"  -gt 0 ] 2>/dev/null && git_zone+="$(printf ' %b!%b' "$C_YELLOW" "$C_RESET")"
  [ "${UNTRACKED:-0}" -gt 0 ] 2>/dev/null && git_zone+="$(printf ' %b?%b' "$C_GRAY"   "$C_RESET")"

  [ "${AHEAD:-0}"  -gt 0 ] 2>/dev/null && git_zone+="$(printf ' %b↑%s%b' "$C_AQUA" "$AHEAD"  "$C_RESET")"
  [ "${BEHIND:-0}" -gt 0 ] 2>/dev/null && git_zone+="$(printf ' %b↓%s%b' "$C_AQUA" "$BEHIND" "$C_RESET")"

  [ "${ADDED:-0}"   -gt 0 ] 2>/dev/null && git_zone+="$(printf ' %b+%s%b' "$C_GREEN_DIM" "$ADDED"   "$C_RESET")"
  [ "${DELETED:-0}" -gt 0 ] 2>/dev/null && git_zone+="$(printf ' %b-%s%b' "$C_RED_DIM"   "$DELETED" "$C_RESET")"

  row1_parts+=("$git_zone")
fi
ROW1_RETIRED

# --- Row 2: context bar + 5h rate limit ---
row2_parts=()

if [ -n "$ctx_pct" ]; then
  ctx_used=${ctx_pct%.*}
  ctx_left=$((100 - ctx_used))
  # bar + number show REMAINING (matches codex's "left" framing, battery-gauge semantics)
  # threshold on remaining: green >40 left, yellow 16-40 left, red <16 left
  if   [ "$ctx_left" -lt 16 ]; then ctx_color=$C_RED
  elif [ "$ctx_left" -le 40 ]; then ctx_color=$C_YELLOW
  else                              ctx_color=$C_GREEN
  fi

  bar_filled=$((ctx_left / 10))
  [ "$bar_filled" -gt 10 ] && bar_filled=10
  [ "$bar_filled" -lt 0  ] && bar_filled=0
  bar_empty=$((10 - bar_filled))
  bar=""
  [ "$bar_filled" -gt 0 ] && bar+=$(printf '█%.0s' $(seq 1 "$bar_filled"))
  [ "$bar_empty"  -gt 0 ] && bar+=$(printf '░%.0s' $(seq 1 "$bar_empty"))

  row2_parts+=("$(printf '%b%s%b %s%% ctx left' "$ctx_color" "$bar" "$C_RESET" "$ctx_left")")
fi

if [ -n "$five_h_pct" ]; then
  five_h_used=${five_h_pct%.*}
  five_h_left=$((100 - five_h_used))
  # 5h widget shows remaining (codex exposes only-remaining for 5h; we match)
  if   [ "$five_h_left" -lt 16 ]; then rl_color=$C_RED
  elif [ "$five_h_left" -le 40 ]; then rl_color=$C_YELLOW
  else                                 rl_color=$C_GREEN
  fi

  rl_zone="$(printf '%b5h %s%% left%b' "$rl_color" "$five_h_left" "$C_RESET")"

  if [ -n "$five_h_reset" ]; then
    now=$(date +%s)
    remaining=$((five_h_reset - now))
    if [ "$remaining" -gt 0 ]; then
      hours=$((remaining / 3600))
      mins=$(( (remaining % 3600) / 60 ))
      if [ "$hours" -gt 0 ]; then
        reset_str="${hours}h${mins}m"
      else
        reset_str="${mins}m"
      fi
      rl_zone+="$(printf ' %b· resets %s%b' "$C_GRAY" "$reset_str" "$C_RESET")"
    fi
  fi

  row2_parts+=("$rl_zone")
fi

# --- Assemble and emit ---
SEP="$(printf ' %b·%b ' "$C_GRAY" "$C_RESET")"

join_parts() {
  local out="" first=1 p
  for p in "$@"; do
    if [ "$first" -eq 1 ]; then out="$p"; first=0; else out+="$SEP$p"; fi
  done
  printf '%s' "$out"
}

# Row 1 retired (see above) — what was Row 2 (context% / 5h / countdown) now emits alone as the only/first row.
row2=""
[ "${#row2_parts[@]}" -gt 0 ] && row2=$(join_parts "${row2_parts[@]}")

if [ -n "$row2" ]; then
  printf '%b' "$row2"
fi
