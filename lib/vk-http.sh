#!/usr/bin/env bash
# Centralized curl wrapper. Always sends User-Agent (Cloudflare WAF rejects
# requests without one — ADR-009 §URLs y autenticación). Exponential backoff
# on 429 (max 3 retries, base 1s). Surfaces 4xx/5xx with a clean error.

_vk_token() {
  if [ -n "${VK_TOKEN:-}" ]; then
    echo "$VK_TOKEN"
    return 0
  fi
  if [ -f "$VK_TOKEN_FILE" ]; then
    cat "$VK_TOKEN_FILE"
    return 0
  fi
  echo "vk: no token (run 'vk auth login' or export VK_TOKEN)" >&2
  return 1
}

# _vk_curl <method> <path> [body-json]
# path is relative to VK_BASE_URL. Returns body on stdout, status to stderr on
# non-2xx. Auth header added when a token exists; bypassed for /login.
_vk_curl() {
  local method="$1"
  local path="$2"
  local body="${3:-}"
  local url="${VK_BASE_URL}${path}"

  local auth_header=()
  if [[ "$path" != "/login" ]]; then
    local token
    token="$(_vk_token)" || return 1
    auth_header=(-H "Authorization: Bearer ${token}")
  fi

  local body_args=()
  if [ -n "$body" ]; then
    body_args=(-H "Content-Type: application/json" --data-binary "$body")
  fi

  local attempt=0
  local max_retries=3
  local base_delay=1
  local response status
  local relogin_attempted=0

  while :; do
    response="$(mktemp)"
    status="$(
      curl -sS \
        -o "$response" \
        -w '%{http_code}' \
        -X "$method" \
        -H "User-Agent: ${VK_USER_AGENT}" \
        -H "Accept: application/json" \
        "${auth_header[@]}" \
        "${body_args[@]}" \
        "$url"
    )"

    case "$status" in
      2*)
        cat "$response"
        rm -f "$response"
        return 0
        ;;
      401)
        rm -f "$response"
        # JWT expired / revoked. Try re-login via stored credentials once.
        # If we have no stored credentials, or the relogin itself fails, give
        # up and ask the user to re-login manually.
        if [ "$relogin_attempted" -eq 0 ] && [[ "$path" != "/login" ]] && \
           declare -F _vk_relogin_from_stored_creds >/dev/null; then
          if _vk_relogin_from_stored_creds 2>/dev/null; then
            echo "vk: JWT expirado, re-login automático OK — reintentando..." >&2
            relogin_attempted=1
            # Refresh in-memory token used by this call.
            local new_token
            new_token="$(_vk_token)" || return 1
            auth_header=(-H "Authorization: Bearer ${new_token}")
            continue
          fi
        fi
        echo "vk: 401 unauthorized — sesión expirada o credenciales no almacenadas. Corré 'vk auth login'." >&2
        return 2
        ;;
      429)
        if [ "$attempt" -ge "$max_retries" ]; then
          cat "$response" >&2
          rm -f "$response"
          echo "vk: 429 rate-limited tras $max_retries retries — abortando." >&2
          return 3
        fi
        local delay=$(( base_delay * (2 ** attempt) ))
        echo "vk: 429 rate-limited, esperando ${delay}s (intento $((attempt+1))/$max_retries)..." >&2
        sleep "$delay"
        attempt=$((attempt + 1))
        rm -f "$response"
        ;;
      *)
        cat "$response" >&2
        rm -f "$response"
        echo "" >&2
        echo "vk: HTTP $status from $method $path" >&2
        return 4
        ;;
    esac
  done
}
