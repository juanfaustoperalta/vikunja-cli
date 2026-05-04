#!/usr/bin/env bash
# Auth flow:
#   1. vk auth login: prompt user/pass → POST /login → JWT (3-day TTL).
#   2. PUT /tokens with the JWT → API token persistente con scope completo.
#   3. Guardar SOLO el API token en ~/.config/vk/token (chmod 600).
# Sin password en disk. Si el token se revoca, re-correr vk auth login.

_vk_auth_login() {
  local username password
  printf 'Vikunja username: '
  read -r username
  printf 'Password: '
  stty -echo
  read -r password
  stty echo
  printf '\n'

  if [ -z "$username" ] || [ -z "$password" ]; then
    echo "vk: username y password son requeridos" >&2
    return 1
  fi

  echo "  → POST /login..."
  local login_body
  login_body="$(jq -n --arg u "$username" --arg p "$password" '{username:$u, password:$p}')"

  # Login bypasses the auth header (path == /login in _vk_curl).
  local jwt_response jwt
  jwt_response="$(_vk_curl POST /login "$login_body")" || return 1
  jwt="$(echo "$jwt_response" | jq -r '.token // empty')"
  if [ -z "$jwt" ]; then
    echo "vk: login falló — respuesta sin .token:" >&2
    echo "$jwt_response" >&2
    return 1
  fi

  echo "  → PUT /tokens (API token persistente)..."
  # 10 años de TTL. Permissions full CRUD sobre tasks/projects/labels.
  local expires_at
  expires_at="$(date -u -v+10y '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date -u -d '+10 years' '+%Y-%m-%dT%H:%M:%SZ')"

  local token_body
  token_body="$(jq -n --arg t "vk-cli-$(hostname)" --arg e "$expires_at" '{
    title: $t,
    expires_at: $e,
    permissions: {
      tasks: ["create","read_one","read_all","update","delete"],
      projects: ["create","read_one","read_all","update","delete"],
      labels: ["create","read_one","read_all","update","delete"]
    }
  }')"

  # Use the JWT we just got to authorize the token-mint call.
  local token_response api_token
  token_response="$(VK_TOKEN="$jwt" _vk_curl PUT /tokens "$token_body")" || return 1
  api_token="$(echo "$token_response" | jq -r '.token // empty')"
  if [ -z "$api_token" ]; then
    echo "vk: token-mint falló — respuesta sin .token:" >&2
    echo "$token_response" >&2
    return 1
  fi

  mkdir -p "$VK_CONFIG_DIR"
  chmod 700 "$VK_CONFIG_DIR"
  printf '%s' "$api_token" > "$VK_TOKEN_FILE"
  chmod 600 "$VK_TOKEN_FILE"

  echo "✓ Token guardado en $VK_TOKEN_FILE (chmod 600)"
}

_vk_auth_status() {
  if [ -n "${VK_TOKEN:-}" ]; then
    echo "vk: VK_TOKEN env var presente (override)"
    return 0
  fi
  if [ -f "$VK_TOKEN_FILE" ]; then
    local size
    size="$(wc -c < "$VK_TOKEN_FILE" | tr -d ' ')"
    echo "vk: token file presente en $VK_TOKEN_FILE ($size bytes)"
    return 0
  fi
  echo "vk: no token (corré 'vk auth login')"
  return 1
}

_vk_auth() {
  local sub="${1:-}"
  case "$sub" in
    login)  shift; _vk_auth_login "$@" ;;
    status) shift; _vk_auth_status "$@" ;;
    -h|--help|"") echo "Usage: vk auth <login|status>"; return 0 ;;
    *) echo "vk auth: unknown subcommand '$sub'" >&2; return 2 ;;
  esac
}
