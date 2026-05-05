#!/usr/bin/env bash
# Auth flow (post-hotfix HOTFIX-2026-05-05):
#
# Vikunja v2.3 API tokens (PUT /tokens) son scope-restricted upstream — NO
# permiten comments, label/assignee bulk, ni bucket move. Eso rompe end-issue,
# start-issue, dispatch-atomics, end-of-day y cualquier flow PM con write.
#
# Workaround: usar JWT (POST /login) que tiene full perms. JWT dura ~3 días.
# Para sobrevivir a la expiración sin pedirle re-login al user en cada call,
# guardamos las credenciales:
#
# - macOS:  Apple Keychain via `security` CLI (storage cifrado, password
#           queda fuera de cualquier file plano). Service: vk-cli.
# - Linux/otro: ~/.config/vk/credentials (chmod 600, plain text — degradado).
#
# Cuando _vk_curl recibe 401, lee las creds, hace POST /login, persiste el
# JWT nuevo y reintenta el call original UNA vez.

# ---- Credential storage layer ------------------------------------------------

VK_KEYCHAIN_SERVICE="vk-cli"
VK_CREDENTIALS_FILE="${VK_CREDENTIALS_FILE:-$VK_CONFIG_DIR/credentials}"

_vk_creds_backend() {
  if [[ "$OSTYPE" == darwin* ]] && command -v security >/dev/null 2>&1; then
    echo "keychain"
  else
    echo "file"
  fi
}

# _vk_creds_save <username> <password>
_vk_creds_save() {
  local user="$1" pass="$2"
  case "$(_vk_creds_backend)" in
    keychain)
      security add-generic-password -U \
        -a "$user" -s "$VK_KEYCHAIN_SERVICE" -w "$pass" \
        2>/dev/null
      mkdir -p "$VK_CONFIG_DIR"
      chmod 700 "$VK_CONFIG_DIR"
      printf '%s' "$user" > "$VK_CONFIG_DIR/username"
      chmod 600 "$VK_CONFIG_DIR/username"
      ;;
    file)
      mkdir -p "$VK_CONFIG_DIR"
      chmod 700 "$VK_CONFIG_DIR"
      printf 'username=%s\npassword=%s\n' "$user" "$pass" > "$VK_CREDENTIALS_FILE"
      chmod 600 "$VK_CREDENTIALS_FILE"
      echo "vk: credenciales guardadas en $VK_CREDENTIALS_FILE (chmod 600 — plain text, sin keychain disponible)" >&2
      ;;
  esac
}

# _vk_creds_load → echoes "username\npassword" or returns 1.
_vk_creds_load() {
  case "$(_vk_creds_backend)" in
    keychain)
      local user pass
      if [ ! -f "$VK_CONFIG_DIR/username" ]; then
        return 1
      fi
      user="$(cat "$VK_CONFIG_DIR/username")"
      pass="$(security find-generic-password -a "$user" -s "$VK_KEYCHAIN_SERVICE" -w 2>/dev/null)" || return 1
      [ -z "$user" ] || [ -z "$pass" ] && return 1
      printf '%s\n%s\n' "$user" "$pass"
      ;;
    file)
      [ -f "$VK_CREDENTIALS_FILE" ] || return 1
      local user pass
      user="$(grep '^username=' "$VK_CREDENTIALS_FILE" | head -1 | cut -d'=' -f2-)"
      pass="$(grep '^password=' "$VK_CREDENTIALS_FILE" | head -1 | cut -d'=' -f2-)"
      [ -z "$user" ] || [ -z "$pass" ] && return 1
      printf '%s\n%s\n' "$user" "$pass"
      ;;
  esac
}

# _vk_creds_delete — drop both creds and token.
_vk_creds_delete() {
  case "$(_vk_creds_backend)" in
    keychain)
      if [ -f "$VK_CONFIG_DIR/username" ]; then
        local user
        user="$(cat "$VK_CONFIG_DIR/username")"
        security delete-generic-password -a "$user" -s "$VK_KEYCHAIN_SERVICE" 2>/dev/null || true
        rm -f "$VK_CONFIG_DIR/username"
      fi
      ;;
    file)
      rm -f "$VK_CREDENTIALS_FILE"
      ;;
  esac
  rm -f "$VK_TOKEN_FILE"
}

# ---- JWT acquisition ---------------------------------------------------------

# _vk_login_with <username> <password> → echoes JWT or returns 1.
# Bypasses the auth header (path == /login in _vk_curl).
_vk_login_with() {
  local user="$1" pass="$2"
  local body
  body="$(jq -n --arg u "$user" --arg p "$pass" '{username:$u, password:$p}')"
  local resp jwt
  resp="$(_vk_curl POST /login "$body")" || return 1
  jwt="$(echo "$resp" | jq -r '.token // empty')"
  if [ -z "$jwt" ]; then
    echo "vk: login falló — respuesta sin .token:" >&2
    echo "$resp" >&2
    return 1
  fi
  printf '%s' "$jwt"
}

# Persist JWT to disk (chmod 600).
_vk_token_save() {
  local jwt="$1"
  mkdir -p "$VK_CONFIG_DIR"
  chmod 700 "$VK_CONFIG_DIR"
  printf '%s' "$jwt" > "$VK_TOKEN_FILE"
  chmod 600 "$VK_TOKEN_FILE"
}

# Re-login using stored credentials. Used by _vk_curl on 401.
# Returns 0 on success (token rotated on disk), 1 on failure.
_vk_relogin_from_stored_creds() {
  local creds user pass
  creds="$(_vk_creds_load)" || return 1
  user="$(echo "$creds" | sed -n 1p)"
  pass="$(echo "$creds" | sed -n 2p)"
  local jwt
  jwt="$(_vk_login_with "$user" "$pass")" || return 1
  _vk_token_save "$jwt"
}

# ---- User-facing subcommands -------------------------------------------------

_vk_auth_login() {
  local username password
  printf 'Vikunja username: '
  read -r username
  if [ -t 0 ]; then
    printf 'Password: '
    read -rs password
    printf '\n'
  else
    # Non-interactive (piped stdin): just read normally.
    read -r password
  fi

  if [ -z "$username" ] || [ -z "$password" ]; then
    echo "vk: username y password son requeridos" >&2
    return 1
  fi

  echo "  → POST /login (JWT)..."
  local jwt
  jwt="$(_vk_login_with "$username" "$password")" || return 1

  _vk_token_save "$jwt"
  _vk_creds_save "$username" "$password"

  local backend
  backend="$(_vk_creds_backend)"
  echo "✓ JWT guardado en $VK_TOKEN_FILE (chmod 600)"
  echo "✓ Credentials → ${backend} (re-login auto en 401)"
}

_vk_auth_status() {
  if [ -n "${VK_TOKEN:-}" ]; then
    echo "vk: VK_TOKEN env var presente (override)"
  elif [ -f "$VK_TOKEN_FILE" ]; then
    local size
    size="$(wc -c < "$VK_TOKEN_FILE" | tr -d ' ')"
    echo "vk: JWT presente en $VK_TOKEN_FILE ($size bytes)"
  else
    echo "vk: no token (corré 'vk auth login')"
    return 1
  fi

  local backend
  backend="$(_vk_creds_backend)"
  if _vk_creds_load >/dev/null 2>&1; then
    echo "vk: credenciales en $backend — re-login auto en 401 disponible"
  else
    echo "vk: credenciales NO almacenadas — re-login automático en 401 NO disponible (corré 'vk auth login' para habilitarlo)"
  fi
}

_vk_auth_logout() {
  _vk_creds_delete
  echo "✓ Token y credenciales removidos"
}

_vk_auth() {
  local sub="${1:-}"
  case "$sub" in
    login)  shift; _vk_auth_login "$@" ;;
    status) shift; _vk_auth_status "$@" ;;
    logout) shift; _vk_auth_logout "$@" ;;
    -h|--help|"") echo "Usage: vk auth <login|status|logout>"; return 0 ;;
    *) echo "vk auth: unknown subcommand '$sub'" >&2; return 2 ;;
  esac
}
