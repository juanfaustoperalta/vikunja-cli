#!/usr/bin/env bats

load _helpers

@test "vk --help imprime usage sin token" {
  run "$VK_BIN" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Vikunja CLI"* ]]
  [[ "$output" == *"auth"* ]]
}

@test "vk --version imprime version" {
  run "$VK_BIN" --version
  [ "$status" -eq 0 ]
  [[ "$output" == *"0.3.0"* ]]
}

@test "vk auth status reporta estado del token" {
  _vk_require_token
  run "$VK_BIN" auth status
  [ "$status" -eq 0 ]
  [[ "$output" == *"token"* ]]
}

@test "vk command sin token falla con mensaje útil" {
  # Run en un HOME aislado sin token, sin VK_TOKEN env.
  local tmp
  tmp="$(mktemp -d)"
  run env HOME="$tmp" VK_TOKEN= "$VK_BIN" project list
  [ "$status" -ne 0 ]
  [[ "$output" == *"no token"* || "$output" == *"vk auth login"* ]]
  rm -rf "$tmp"
}
