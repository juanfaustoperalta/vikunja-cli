#!/usr/bin/env bats
# Unit tests for lib/vk-metrics.sh — pure helpers only. The composing
# function `_vk_metrics_emit_for_task` is exercised via smoke during
# `vk task done` and not unit-tested here (would require stubbing _vk_curl).

bats_require_minimum_version 1.5.0

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  # shellcheck source=../lib/vk-metrics.sh
  source "$REPO_ROOT/lib/vk-metrics.sh"
}

# ---------------- _vk_metrics_lead_time_h ----------------

@test "lead_time_h returns a one-decimal float" {
  run _vk_metrics_lead_time_h "2026-05-06T22:00:00Z" "2026-05-07T10:30:00Z"
  [ "$status" -eq 0 ]
  [ "$output" = "12.5" ]
}

@test "lead_time_h zero hours when same instant" {
  run _vk_metrics_lead_time_h "2026-05-07T08:00:00Z" "2026-05-07T08:00:00Z"
  [ "$status" -eq 0 ]
  [ "$output" = "0.0" ]
}

@test "lead_time_h returns empty when done_at is the zero sentinel" {
  run _vk_metrics_lead_time_h "2026-05-07T08:00:00Z" "0001-01-01T00:00:00Z"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# ---------------- _vk_metrics_bucket_changes ----------------

@test "bucket_changes counts in-progress and review markers" {
  run _vk_metrics_bucket_changes '[{"comment":"🚧 **Iniciando**"},{"comment":"random"},{"comment":"✅ **Implementación completa**"}]'
  [ "$status" -eq 0 ]
  [ "$output" = "2" ]
}

@test "bucket_changes returns 0 when no markers present" {
  run _vk_metrics_bucket_changes '[{"comment":"hello"},{"comment":"world"}]'
  [ "$status" -eq 0 ]
  [ "$output" = "0" ]
}

# ---------------- _vk_metrics_dispatched_by ----------------

@test "dispatched_by reads task.created_by.username" {
  run _vk_metrics_dispatched_by '{"created_by":{"username":"juanperalta"}}'
  [ "$status" -eq 0 ]
  [ "$output" = "juanperalta" ]
}

@test "dispatched_by returns empty when created_by missing" {
  run _vk_metrics_dispatched_by '{}'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# ---------------- _vk_metrics_completed_by ----------------

@test "completed_by reads first assignee username" {
  run _vk_metrics_completed_by '{"assignees":[{"username":"claudio"},{"username":"laura"}]}'
  [ "$status" -eq 0 ]
  [ "$output" = "claudio" ]
}

@test "completed_by returns empty when assignees is null" {
  run _vk_metrics_completed_by '{"assignees":null}'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "completed_by returns empty when assignees is empty" {
  run _vk_metrics_completed_by '{"assignees":[]}'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# ---------------- _vk_metrics_model_for_username ----------------

@test "model_for_username walks installed/agents and matches manifest.name" {
  local hub="$BATS_TEST_TMPDIR/hub"
  mkdir -p "$hub/installed/agents/claudio"
  cat > "$hub/installed/agents/claudio/manifest.yaml" <<'EOF'
name: claudio
version: 1.0.0
model: opus
EOF
  run _vk_metrics_model_for_username "claudio" "$hub"
  [ "$status" -eq 0 ]
  [ "$output" = "opus" ]
}

@test "model_for_username defaults to sonnet when manifest omits model" {
  local hub="$BATS_TEST_TMPDIR/hub"
  mkdir -p "$hub/installed/agents/marina"
  cat > "$hub/installed/agents/marina/manifest.yaml" <<'EOF'
name: marina
version: 1.0.0
EOF
  run _vk_metrics_model_for_username "marina" "$hub"
  [ "$status" -eq 0 ]
  [ "$output" = "sonnet" ]
}

@test "model_for_username returns empty when no manifest matches" {
  local hub="$BATS_TEST_TMPDIR/hub"
  mkdir -p "$hub/installed/agents/laura"
  cat > "$hub/installed/agents/laura/manifest.yaml" <<'EOF'
name: laura
version: 1.0.0
model: sonnet
EOF
  run _vk_metrics_model_for_username "juanperalta" "$hub"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# ---------------- _vk_metrics_pr_url ----------------

@test "pr_url extracts the last PR URL across comments" {
  local body
  body='[{"comment":"see https://github.com/foo/bar/pull/1"},{"comment":"updated to https://github.com/foo/bar/pull/2 final"}]'
  run _vk_metrics_pr_url "$body"
  [ "$status" -eq 0 ]
  [ "$output" = "https://github.com/foo/bar/pull/2" ]
}

@test "pr_url returns empty when no PR URL found" {
  run _vk_metrics_pr_url '[{"comment":"no link here"}]'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# ---------------- _vk_metrics_already_emitted ----------------

@test "already_emitted detects a prior metrics comment" {
  local body
  body='[{"comment":"# vk-metrics auto comment — HUD-516\nmetrics:\n  lead_time_h: 1.0"}]'
  run _vk_metrics_already_emitted "$body"
  [ "$status" -eq 0 ]
}

@test "already_emitted returns false when no prior metrics comment" {
  run _vk_metrics_already_emitted '[{"comment":"plain text"}]'
  [ "$status" -eq 1 ]
}

# ---------------- _vk_metrics_build_yaml ----------------

@test "build_yaml renders a yq-parseable document with all fields" {
  local body
  body="$(_vk_metrics_build_yaml "12.5" "3" "juanperalta" "claudio" "opus" "150")"
  [[ "$body" == *"lead_time_h: 12.5"* ]]
  [[ "$body" == *"bucket_changes: 3"* ]]
  [[ "$body" == *'dispatched_by: "juanperalta"'* ]]
  [[ "$body" == *'completed_by: "claudio"'* ]]
  [[ "$body" == *'model_used: "opus"'* ]]
  [[ "$body" == *"loc_changed: 150"* ]]
  # Strip the leading comment line so yq sees a pure mapping.
  echo "$body" | tail -n +2 | yq '.metrics.lead_time_h' | grep -q '^12.5$'
}

@test "build_yaml renders null for empty fields" {
  local body
  body="$(_vk_metrics_build_yaml "" "0" "juanperalta" "" "" "")"
  [[ "$body" == *"lead_time_h: null"* ]]
  [[ "$body" == *"bucket_changes: 0"* ]]
  [[ "$body" == *'dispatched_by: "juanperalta"'* ]]
  [[ "$body" == *"completed_by: null"* ]]
  [[ "$body" == *"model_used: null"* ]]
  [[ "$body" == *"loc_changed: null"* ]]
}
