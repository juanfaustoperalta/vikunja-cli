#!/usr/bin/env bash
# _safe_update_task: GET full body → jq merge patch → POST full body.
# Vikunja v2.3 wipea fields no enviados en POST partial — este wrapper es
# la ÚNICA vía permitida para mutar tasks (ADR-009 §Negativas).

# _vk_safe_update_task <task_id> <jq-merge-expr>
# Ejemplo: _vk_safe_update_task 42 '. + {priority: 3}'
_vk_safe_update_task() {
  local task_id="$1"
  local jq_expr="$2"

  local current
  current="$(_vk_curl GET "/tasks/${task_id}")" || return 1

  local merged
  merged="$(echo "$current" | jq "$jq_expr")" || {
    echo "vk: jq merge falló — expr: $jq_expr" >&2
    return 1
  }

  _vk_curl POST "/tasks/${task_id}" "$merged"
}
