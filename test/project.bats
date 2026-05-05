#!/usr/bin/env bats

load _helpers

setup() {
  _vk_require_token
}

@test "vk project list devuelve array JSON" {
  run "$VK_BIN" project list
  [ "$status" -eq 0 ]
  echo "$output" | jq -e 'type == "array"' >/dev/null
}

@test "vk project get agents-hub devuelve project con id 2" {
  run "$VK_BIN" project get agents-hub
  [ "$status" -eq 0 ]
  local pid
  pid="$(echo "$output" | jq -r '.id')"
  [ "$pid" = "2" ]
}

@test "vk project get por id numérico funciona" {
  run "$VK_BIN" project get 2
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.id == 2' >/dev/null
}

@test "vk project get con name desconocido falla limpio" {
  run "$VK_BIN" project get noexiste
  [ "$status" -ne 0 ]
  [[ "$output" == *"unknown project"* ]]
}
