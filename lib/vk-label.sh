#!/usr/bin/env bash
# vk label list / create

_vk_label_list() {
  _vk_curl GET "/labels?per_page=200"
}

_vk_label_create() {
  local name="" color=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --color) color="$2"; shift 2 ;;
      -h|--help) echo "Usage: vk label create <name> [--color <hex>]"; return 0 ;;
      -*) echo "vk label create: unknown flag '$1'" >&2; return 2 ;;
      *)
        if [ -z "$name" ]; then name="$1"; shift
        else echo "vk label create: unexpected arg '$1'" >&2; return 2
        fi
        ;;
    esac
  done
  if [ -z "$name" ]; then
    echo "Usage: vk label create <name> [--color <hex>]" >&2
    return 2
  fi

  local body
  body="$(jq -n --arg t "$name" --arg c "$color" '{title:$t} + (if $c == "" then {} else {hex_color:$c} end)')"
  _vk_curl PUT /labels "$body"
}

_vk_label() {
  local sub="${1:-}"
  case "$sub" in
    list)   shift; _vk_label_list "$@" ;;
    create) shift; _vk_label_create "$@" ;;
    -h|--help|"") echo "Usage: vk label <list|create>"; return 0 ;;
    *) echo "vk label: unknown subcommand '$sub'" >&2; return 2 ;;
  esac
}
