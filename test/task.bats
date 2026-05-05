#!/usr/bin/env bats

load _helpers

setup() {
  _vk_require_token
}

# Picks any non-done task in the test project. We use it for read-only ops
# (get, list filters). No mutating tests against real shared data here — the
# create/move/comment/done flow is exercised end-to-end below on a dedicated
# scratch task that we delete via done=true → archived bucket.

_first_hud_in_test_project() {
  "$VK_BIN" task list --project "$VK_TEST_PROJECT" \
    | jq -r '[.[] | select(.title | test("\\[HUD-[0-9]+\\]"))][0].title // empty' \
    | sed -E 's/\[(HUD-[0-9]+)\].*/\1/'
}

@test "vk task list --project agents-hub devuelve array" {
  run "$VK_BIN" task list --project "$VK_TEST_PROJECT"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e 'type == "array"' >/dev/null
}

@test "vk task list --bucket Todo filtra por bucket" {
  run "$VK_BIN" task list --project "$VK_TEST_PROJECT" --bucket Todo
  [ "$status" -eq 0 ]
  echo "$output" | jq -e 'type == "array"' >/dev/null
}

@test "vk task get <existing HUD> devuelve task con title prefix" {
  local hud
  hud="$(_first_hud_in_test_project || true)"
  if [ -z "$hud" ]; then
    skip "no hay tasks con prefix [HUD-NN] en project $VK_TEST_PROJECT"
  fi
  run "$VK_BIN" task get "$hud" --project "$VK_TEST_PROJECT"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e --arg p "[$hud]" '.title | startswith($p)' >/dev/null
}

@test "vk task create + comment + done end-to-end (scratch task with HUD prefix)" {
  # Use HUD-VKTEST<pid> prefix so _vk_resolve_hud (uses ?s=substring) finds
  # the task regardless of pagination — agents-hub has 400+ tasks.
  local hud="HUD-VKTEST$$"
  local title="[$hud] vk e2e bats"
  run "$VK_BIN" task create --project "$VK_TEST_PROJECT" --title "$title" --description "bats e2e"
  [ "$status" -eq 0 ]
  local task_id
  task_id="$(echo "$output" | jq -r '.id')"
  [ -n "$task_id" ]
  [ "$task_id" != "null" ]

  # vk task get <hud> resolves via ?s=[HUD-...] — pagination-safe.
  run "$VK_BIN" task get "$hud" --project "$VK_TEST_PROJECT"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e --argjson id "$task_id" '.id == $id' >/dev/null

  # Comment via wrapper — JWT auth path (the API token regression we just fixed).
  run "$VK_BIN" task comment "$hud" "bats e2e comment" --project "$VK_TEST_PROJECT"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.id != null and .id != 0' >/dev/null

  # Done toggle via wrapper.
  run "$VK_BIN" task done "$hud" --project "$VK_TEST_PROJECT"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.done == true' >/dev/null

  # Cleanup: DELETE /tasks/{id} via direct curl (we don't expose a delete
  # subcommand on purpose — too easy to misuse).
  source "${BATS_TEST_DIRNAME}/../lib/vk-config.sh"
  local token
  if [ -n "${VK_TOKEN:-}" ]; then
    token="$VK_TOKEN"
  else
    token="$(cat "${VK_TOKEN_FILE:-$HOME/.config/vk/token}")"
  fi
  curl -s -o /dev/null \
    -H "Authorization: Bearer $token" \
    -H "User-Agent: $VK_USER_AGENT" \
    -X DELETE \
    "${VK_BASE_URL}/tasks/${task_id}"
}
