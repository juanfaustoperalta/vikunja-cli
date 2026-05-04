#!/usr/bin/env bats

load _helpers

setup() {
  _vk_require_token
}

@test "vk label list devuelve array JSON" {
  run "$VK_BIN" label list
  [ "$status" -eq 0 ]
  echo "$output" | jq -e 'type == "array"' >/dev/null
}

@test "vk label create requiere name" {
  run "$VK_BIN" label create
  [ "$status" -ne 0 ]
  [[ "$output" == *"<name>"* ]]
}
