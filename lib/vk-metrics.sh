#!/usr/bin/env bash
# vk metrics — emit a structured YAML comment with HUD lifecycle metrics
# the first time `vk task done` flips a task to done=true (HUD-516).
#
# Helpers below are pure / deterministic and unit-testable. The composing
# function `_vk_metrics_emit_for_task` orchestrates them and posts the
# comment via _vk_curl.
#
# Sourced from bin/vk after lib/vk-task.sh.

_VK_METRICS_PREFIX="metrics:"
_VK_METRICS_LEAD_LINE="# vk-metrics auto comment — HUD-516"

# _vk_metrics_lead_time_h <created-iso> <done-iso>
# → "12.5" (one decimal). Empty/zero done_at => empty output (caller should
# treat as null). Uses python for ISO parsing to avoid `date -d` portability.
_vk_metrics_lead_time_h() {
  local created="$1" done="$2"
  if [ -z "$created" ] || [ -z "$done" ] || [ "$done" = "0001-01-01T00:00:00Z" ]; then
    return 0
  fi
  python3 - "$created" "$done" <<'PY'
import sys
from datetime import datetime
def parse(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00"))
created, done = parse(sys.argv[1]), parse(sys.argv[2])
hours = (done - created).total_seconds() / 3600.0
print(f"{hours:.1f}")
PY
}

# _vk_metrics_bucket_changes <comments-json>
# Heuristic: count comments containing the In-Progress (🚧) or In-Review (✅)
# transition markers. `vk task move` emits these in the comment when the
# operator runs `vk task move <hud> --bucket "<x>"` followed by a status
# comment (current convention). Not perfect — refactor to explicit logging
# is HUD-aparte if metrics drift from reality.
_vk_metrics_bucket_changes() {
  local comments_json="$1"
  echo "$comments_json" | python3 -c '
import json, sys, re
data = json.load(sys.stdin)
markers = re.compile(r"🚧|✅\s*\*\*Implementación")
count = sum(1 for c in data if markers.search(c.get("comment", "")))
print(count)
'
}

# _vk_metrics_dispatched_by <task-json>
# task.created_by.username, or empty if missing.
_vk_metrics_dispatched_by() {
  echo "$1" | python3 -c 'import json,sys; d=json.load(sys.stdin); print((d.get("created_by") or {}).get("username") or "")'
}

# _vk_metrics_completed_by <task-json>
# First assignee.username, or empty if no assignees.
_vk_metrics_completed_by() {
  echo "$1" | python3 -c '
import json, sys
d = json.load(sys.stdin)
a = d.get("assignees") or []
print(a[0]["username"] if a else "")
'
}

# _vk_metrics_model_for_username <username> [hub-home]
# Walk $HUB_HOME/installed/agents/*/manifest.yaml looking for one whose `name:`
# matches <username>. Return its `model:` (or "sonnet" default if absent).
# Empty output if no manifest matches — caller serializes as null.
_vk_metrics_model_for_username() {
  local username="$1"
  local hub_home="${2:-${HUB_HOME:-$HOME/.agent-hub}}"
  [ -z "$username" ] && return 0
  local agents_dir="$hub_home/installed/agents"
  [ -d "$agents_dir" ] || return 0
  local manifest model agent_name
  for manifest in "$agents_dir"/*/manifest.yaml; do
    [ -f "$manifest" ] || continue
    agent_name="$(yq -r '.name // ""' "$manifest" 2>/dev/null)"
    if [ "$agent_name" = "$username" ]; then
      model="$(yq -r '.model // "sonnet"' "$manifest" 2>/dev/null)"
      echo "$model"
      return 0
    fi
  done
}

# _vk_metrics_pr_url <comments-json>
# Last GitHub PR URL mentioned across the comments, or empty.
_vk_metrics_pr_url() {
  echo "$1" | python3 -c '
import json, sys, re
data = json.load(sys.stdin)
url = ""
for c in data:
    body = c.get("comment", "") or ""
    for m in re.finditer(r"https://github\.com/[^/\s)]+/[^/\s)]+/pull/\d+", body):
        url = m.group(0)
print(url)
'
}

# _vk_metrics_pr_loc <pr-url>
# Echo additions+deletions from `gh api .../pulls/N`. Empty on any failure.
_vk_metrics_pr_loc() {
  local url="$1"
  [ -z "$url" ] && return 0
  command -v gh >/dev/null 2>&1 || return 0
  local repo num
  repo="$(echo "$url" | sed -E 's|https://github\.com/([^/]+/[^/]+)/pull/.*|\1|')"
  num="$(echo "$url" | sed -E 's|.*/pull/([0-9]+).*|\1|')"
  [ -n "$repo" ] && [ -n "$num" ] || return 0
  gh api "repos/${repo}/pulls/${num}" --jq '.additions + .deletions' 2>/dev/null
}

# _vk_metrics_already_emitted <comments-json>
# Returns 0 (true) if any prior comment starts with the metrics: marker.
_vk_metrics_already_emitted() {
  echo "$1" | python3 -c "
import json, sys
data = json.load(sys.stdin)
prefix = '$_VK_METRICS_LEAD_LINE'
sys.exit(0 if any((c.get('comment') or '').lstrip().startswith(prefix) for c in data) else 1)
"
}

# _vk_metrics_build_yaml lead_time bucket_changes dispatched completed model loc
# Compose the YAML body. Empty fields render as `null` (YAML scalar), not
# the literal string "".
_vk_metrics_build_yaml() {
  local lead="$1" bucket="$2" disp="$3" comp="$4" model="$5" loc="$6"
  _vk_metrics_yaml_value() { [ -z "$1" ] && echo "null" || echo "$1"; }
  _vk_metrics_yaml_str() {
    if [ -z "$1" ]; then echo "null"
    else printf '"%s"' "$1"
    fi
  }
  cat <<EOF
$_VK_METRICS_LEAD_LINE
$_VK_METRICS_PREFIX
  lead_time_h: $(_vk_metrics_yaml_value "$lead")
  bucket_changes: $(_vk_metrics_yaml_value "$bucket")
  dispatched_by: $(_vk_metrics_yaml_str "$disp")
  completed_by: $(_vk_metrics_yaml_str "$comp")
  model_used: $(_vk_metrics_yaml_str "$model")
  loc_changed: $(_vk_metrics_yaml_value "$loc")
EOF
}

# _vk_metrics_emit_for_task <task_id>
# Idempotent: bails early if the metrics comment already exists.
# All sub-helpers fail open — partial data still produces a valid YAML
# with `null` for the unresolved fields.
_vk_metrics_emit_for_task() {
  local task_id="$1"
  local task_json comments_json
  task_json="$(_vk_curl GET "/tasks/${task_id}")" || return 0
  comments_json="$(_vk_curl GET "/tasks/${task_id}/comments")" || return 0

  if _vk_metrics_already_emitted "$comments_json"; then
    return 0
  fi

  local created done lead bucket disp comp model pr_url loc
  created="$(echo "$task_json" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("created") or "")')"
  done="$(echo "$task_json" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("done_at") or "")')"
  lead="$(_vk_metrics_lead_time_h "$created" "$done")"
  bucket="$(_vk_metrics_bucket_changes "$comments_json")"
  disp="$(_vk_metrics_dispatched_by "$task_json")"
  comp="$(_vk_metrics_completed_by "$task_json")"
  model="$(_vk_metrics_model_for_username "$comp")"
  pr_url="$(_vk_metrics_pr_url "$comments_json")"
  loc="$(_vk_metrics_pr_loc "$pr_url")"

  local body
  body="$(_vk_metrics_build_yaml "$lead" "$bucket" "$disp" "$comp" "$model" "$loc")"

  # Defensive: if yq cannot parse what we just composed, do not post.
  if ! printf '%s\n' "$body" | yq '.' >/dev/null 2>&1; then
    return 0
  fi

  _vk_curl PUT "/tasks/${task_id}/comments" \
    "$(jq -n --arg c "$body" '{comment:$c}')" >/dev/null || return 0
}
