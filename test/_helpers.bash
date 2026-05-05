#!/usr/bin/env bash
# Shared bats helpers. Sourced by every test file.

VK_BIN="${BATS_TEST_DIRNAME}/../bin/vk"

# Skip the test suite when no token is available — CI without secret should
# pass cleanly. Local dev runs only after `vk auth login`.
_vk_require_token() {
  if [ -z "${VK_TOKEN:-}" ] && [ ! -f "${HOME}/.config/vk/token" ]; then
    skip "VK_TOKEN no presente y ~/.config/vk/token no existe — corré 'vk auth login' o exportá VK_TOKEN"
  fi
}

# Project con tasks reales para que `task list` no devuelva vacío.
# Default: agents-hub (id 2) — el principal de migración.
VK_TEST_PROJECT="${VK_TEST_PROJECT:-agents-hub}"
