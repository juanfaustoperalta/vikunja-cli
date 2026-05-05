#!/usr/bin/env bash
# vk project list / get

_vk_project_list() {
  _vk_curl GET "/projects?per_page=100"
}

_vk_project_get() {
  local arg="${1:-}"
  if [ -z "$arg" ]; then
    echo "Usage: vk project get <name|id>" >&2
    return 2
  fi
  local pid
  pid="$(_vk_resolve_project_id "$arg")" || return 1
  _vk_curl GET "/projects/${pid}"
}

_vk_project() {
  local sub="${1:-}"
  case "$sub" in
    list) shift; _vk_project_list "$@" ;;
    get)  shift; _vk_project_get "$@" ;;
    -h|--help|"") echo "Usage: vk project <list|get <name|id>>"; return 0 ;;
    *) echo "vk project: unknown subcommand '$sub'" >&2; return 2 ;;
  esac
}
