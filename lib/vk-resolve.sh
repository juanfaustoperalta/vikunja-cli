#!/usr/bin/env bash
# Resolvers HUD-XX → task_id, bucket-name → bucket_id, label-name → label_id.
# Cached por sesión via shell-level associative arrays.

declare -gA _VK_BUCKET_CACHE  # key: "${pid}:${name_lc}" → bucket_id
declare -gA _VK_LABEL_CACHE   # key: "${name_lc}" → label_id

# _vk_resolve_hud <HUD-XX> [project_id]
# Busca tasks por title prefix [HUD-XX]. Devuelve task_id (o falla).
_vk_resolve_hud() {
  local hud="$1"
  local pid="${2:-}"
  if [ -z "$pid" ]; then
    pid="$(_vk_resolve_project_id "$VK_DEFAULT_PROJECT")" || return 1
  fi

  local prefix="[$hud]"
  # Vikunja /projects/{p}/tasks soporta ?s=substring — usamos eso para reducir.
  local query
  query="$(printf '?s=%s&per_page=50' "$(jq -rn --arg s "$prefix" '$s|@uri')")"

  local resp
  resp="$(_vk_curl GET "/projects/${pid}/tasks${query}")" || return 1

  local id
  id="$(echo "$resp" | jq -r --arg p "$prefix" '
    [.[] | select(.title | startswith($p))] | first | .id // empty
  ')"
  if [ -z "$id" ] || [ "$id" = "null" ]; then
    echo "vk: no task con prefix '$prefix' en project_id=$pid" >&2
    return 1
  fi
  echo "$id"
}

# _vk_resolve_bucket <project_id> <bucket-name>
_vk_resolve_bucket() {
  local pid="$1"
  local name="$2"
  local name_lc
  name_lc="$(echo "$name" | tr '[:upper:]' '[:lower:]')"
  local key="${pid}:${name_lc}"
  if [ -n "${_VK_BUCKET_CACHE[$key]:-}" ]; then
    echo "${_VK_BUCKET_CACHE[$key]}"
    return 0
  fi

  local vid
  vid="$(_vk_kanban_view_id "$pid")" || return 1

  local resp
  resp="$(_vk_curl GET "/projects/${pid}/views/${vid}/buckets")" || return 1

  local id
  id="$(echo "$resp" | jq -r --arg n "$name_lc" '
    [.[] | select((.title // "") | ascii_downcase == $n)] | first | .id // empty
  ')"
  if [ -z "$id" ] || [ "$id" = "null" ]; then
    echo "vk: no bucket llamado '$name' en project_id=$pid view_id=$vid" >&2
    echo "buckets disponibles:" >&2
    echo "$resp" | jq -r '.[].title' >&2
    return 1
  fi
  _VK_BUCKET_CACHE[$key]="$id"
  echo "$id"
}

# _vk_resolve_label <label-name>
_vk_resolve_label() {
  local name="$1"
  local name_lc
  name_lc="$(echo "$name" | tr '[:upper:]' '[:lower:]')"
  if [ -n "${_VK_LABEL_CACHE[$name_lc]:-}" ]; then
    echo "${_VK_LABEL_CACHE[$name_lc]}"
    return 0
  fi

  local resp
  resp="$(_vk_curl GET "/labels?per_page=200")" || return 1

  local id
  id="$(echo "$resp" | jq -r --arg n "$name_lc" '
    [.[] | select((.title // "") | ascii_downcase == $n)] | first | .id // empty
  ')"
  if [ -z "$id" ] || [ "$id" = "null" ]; then
    echo "vk: no label llamado '$name'" >&2
    return 1
  fi
  _VK_LABEL_CACHE[$name_lc]="$id"
  echo "$id"
}
