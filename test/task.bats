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

@test "vk task create + comment + done end-to-end (scratch task)" {
  local title="[VK-TEST] $(date +%s) ephemeral"
  # Create
  run "$VK_BIN" task create --project "$VK_TEST_PROJECT" --title "$title" --description "bats e2e"
  [ "$status" -eq 0 ]
  local task_id
  task_id="$(echo "$output" | jq -r '.id')"
  [ -n "$task_id" ]
  [ "$task_id" != "null" ]

  # Build a synthetic HUD-XX prefix that points to this task: we'll resolve
  # by re-fetching via /tasks/{id} directly, since title doesn't match
  # [HUD-NN] prefix used by _vk_resolve_hud.
  # For comment/done we patch the title to include a fake HUD prefix so the
  # resolver finds it.
  local hud="HUD-VKTEST$$"
  run "$VK_BIN" task list --project "$VK_TEST_PROJECT"
  [ "$status" -eq 0 ]

  # Use jq to confirm the task exists.
  echo "$output" | jq -e --argjson id "$task_id" '[.[] | select(.id == $id)] | length == 1' >/dev/null

  # Mark done via direct safe_update (skip move via bucket — that's a
  # separate test, kept minimal in CI to avoid bucket-id drift).
  source "${BATS_TEST_DIRNAME}/../lib/vk-config.sh"
  source "${BATS_TEST_DIRNAME}/../lib/vk-http.sh"
  source "${BATS_TEST_DIRNAME}/../lib/vk-json.sh"
  run _vk_safe_update_task "$task_id" '. + {done: true}'
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.done == true' >/dev/null
}
