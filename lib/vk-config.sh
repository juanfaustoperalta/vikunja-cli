#!/usr/bin/env bash
# Constants + mappings hardcoded from ADR-009. If Vikunja recreates IDs
# (re-import / backup restore), regenerate this table and bump minor.

VK_VERSION="0.3.0"
VK_BASE_URL="${VK_BASE_URL:-https://tracker.agents-hub.app/api/v1}"
VK_USER_AGENT="vk/${VK_VERSION}"

VK_CONFIG_DIR="${VK_CONFIG_DIR:-$HOME/.config/vk}"
VK_TOKEN_FILE="${VK_TOKEN_FILE:-$VK_CONFIG_DIR/token}"

# Default project when --project is omitted (ADR-009 §Linear projects → Vikunja).
VK_DEFAULT_PROJECT="${VK_DEFAULT_PROJECT:-agents-hub}"

# Project name → numeric id (ADR-009 §Linear projects).
declare -gA VK_PROJECTS=(
  [agents-hub]=2
  [huddle]=3
)

# Project numeric id → kanban view id (ADR-009 §Linear status → Vikunja kanban).
declare -gA VK_KANBAN_VIEWS=(
  [2]=8
  [3]=12
)

# User name → numeric id (ADR-009 §Users Linear → Vikunja).
declare -gA VK_USERS=(
  [juanperalta]=1
  [marina]=2
  [claudio]=3
  [laura]=4
  [sofia]=5
  [bruno]=6
  [diana]=7
  [lucas]=8
  [carlos]=9
)

# Priority: Linear semantics → Vikunja int (ADR-009 §Linear priority).
declare -gA VK_PRIORITY=(
  [none]=0
  [low]=1
  [medium]=2
  [high]=3
  [urgent]=4
)

_vk_resolve_project_id() {
  local arg="$1"
  if [[ "$arg" =~ ^[0-9]+$ ]]; then
    echo "$arg"
    return 0
  fi
  local id="${VK_PROJECTS[$arg]:-}"
  if [ -z "$id" ]; then
    echo "vk: unknown project '$arg' (known: ${!VK_PROJECTS[*]})" >&2
    return 1
  fi
  echo "$id"
}

_vk_resolve_user_id() {
  local arg="$1"
  if [[ "$arg" =~ ^[0-9]+$ ]]; then
    echo "$arg"
    return 0
  fi
  local id="${VK_USERS[$arg]:-}"
  if [ -z "$id" ]; then
    echo "vk: unknown user '$arg' (known: ${!VK_USERS[*]})" >&2
    return 1
  fi
  echo "$id"
}

_vk_kanban_view_id() {
  local pid="$1"
  local vid="${VK_KANBAN_VIEWS[$pid]:-}"
  if [ -z "$vid" ]; then
    echo "vk: no kanban view declared for project_id=$pid (declare in lib/vk-config.sh)" >&2
    return 1
  fi
  echo "$vid"
}
