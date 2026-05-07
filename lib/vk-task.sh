#!/usr/bin/env bash
# vk task <subcommand>

_vk_task_get() {
  local hud="" pid_arg=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --project) pid_arg="$2"; shift 2 ;;
      -h|--help) echo "Usage: vk task get <HUD-XX> [--project <name|id>]"; return 0 ;;
      -*) echo "vk task get: unknown flag '$1'" >&2; return 2 ;;
      *)
        if [ -z "$hud" ]; then hud="$1"; shift
        else echo "vk task get: unexpected arg '$1'" >&2; return 2
        fi
        ;;
    esac
  done
  if [ -z "$hud" ]; then
    echo "Usage: vk task get <HUD-XX> [--project <name|id>]" >&2
    return 2
  fi

  local pid
  if [ -n "$pid_arg" ]; then
    pid="$(_vk_resolve_project_id "$pid_arg")" || return 1
  else
    pid="$(_vk_resolve_project_id "$VK_DEFAULT_PROJECT")" || return 1
  fi

  local task_id
  task_id="$(_vk_resolve_hud "$hud" "$pid")" || return 1
  _vk_curl GET "/tasks/${task_id}"
}

_vk_task_list() {
  local pid_arg="" bucket="" assignee="" label="" include_done=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --project)  pid_arg="$2"; shift 2 ;;
      --bucket)   bucket="$2"; shift 2 ;;
      --assignee) assignee="$2"; shift 2 ;;
      --label)    label="$2"; shift 2 ;;
      --done)     include_done=1; shift ;;
      -h|--help)
        cat <<'EOF'
Usage: vk task list [--project <name|id>] [--bucket <name>] [--assignee <name|id>] [--label <name>] [--done]
EOF
        return 0
        ;;
      -*) echo "vk task list: unknown flag '$1'" >&2; return 2 ;;
      *)  echo "vk task list: unexpected arg '$1'" >&2; return 2 ;;
    esac
  done

  local pid
  if [ -n "$pid_arg" ]; then
    pid="$(_vk_resolve_project_id "$pid_arg")" || return 1
  else
    pid="$(_vk_resolve_project_id "$VK_DEFAULT_PROJECT")" || return 1
  fi

  local resp
  resp="$(_vk_curl GET "/projects/${pid}/tasks?per_page=250")" || return 1

  # Build filter pipeline.
  local jq_filter='.'
  if [ "$include_done" -eq 0 ]; then
    jq_filter+=' | map(select(.done != true))'
  fi
  if [ -n "$bucket" ]; then
    local bucket_id
    bucket_id="$(_vk_resolve_bucket "$pid" "$bucket")" || return 1
    jq_filter+=" | map(select(.bucket_id == $bucket_id))"
  fi
  if [ -n "$assignee" ]; then
    local uid
    uid="$(_vk_resolve_user_id "$assignee")" || return 1
    jq_filter+=" | map(select((.assignees // []) | any(.id == $uid)))"
  fi
  if [ -n "$label" ]; then
    local lid
    lid="$(_vk_resolve_label "$label")" || return 1
    jq_filter+=" | map(select((.labels // []) | any(.id == $lid)))"
  fi

  echo "$resp" | jq "$jq_filter"
}

_vk_task_create() {
  local pid_arg="" title="" desc="" priority="" labels_csv="" assignees_csv=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --project)     pid_arg="$2"; shift 2 ;;
      --title)       title="$2"; shift 2 ;;
      --description) desc="$2"; shift 2 ;;
      --priority)    priority="$2"; shift 2 ;;
      --labels)      labels_csv="$2"; shift 2 ;;
      --assignees)   assignees_csv="$2"; shift 2 ;;
      -h|--help)
        cat <<'EOF'
Usage: vk task create --title <T> [--project <name|id>] [--description <D>]
                     [--priority <0..4>] [--labels <L1,L2>] [--assignees <U1,U2>]
EOF
        return 0
        ;;
      -*) echo "vk task create: unknown flag '$1'" >&2; return 2 ;;
      *)  echo "vk task create: unexpected arg '$1'" >&2; return 2 ;;
    esac
  done
  if [ -z "$title" ]; then
    echo "vk task create: --title es requerido" >&2
    return 2
  fi

  local pid
  if [ -n "$pid_arg" ]; then
    pid="$(_vk_resolve_project_id "$pid_arg")" || return 1
  else
    pid="$(_vk_resolve_project_id "$VK_DEFAULT_PROJECT")" || return 1
  fi

  local body
  body="$(jq -n --arg t "$title" --arg d "$desc" --argjson p "${priority:-0}" '{
    title: $t,
    description: $d,
    priority: $p
  }')"

  local created task_id
  created="$(_vk_curl PUT "/projects/${pid}/tasks" "$body")" || return 1
  task_id="$(echo "$created" | jq -r '.id')"

  if [ -n "$labels_csv" ]; then
    local label_ids='[]'
    local IFS=','; for ln in $labels_csv; do
      local lid
      lid="$(_vk_resolve_label "$ln")" || return 1
      label_ids="$(echo "$label_ids" | jq --argjson id "$lid" '. + [{id:$id}]')"
    done
    unset IFS
    _vk_curl POST "/tasks/${task_id}/labels/bulk" "$(jq -n --argjson l "$label_ids" '{labels:$l}')" >/dev/null
  fi

  if [ -n "$assignees_csv" ]; then
    local assignee_ids='[]'
    local IFS=','; for un in $assignees_csv; do
      local uid
      uid="$(_vk_resolve_user_id "$un")" || return 1
      assignee_ids="$(echo "$assignee_ids" | jq --argjson id "$uid" '. + [{id:$id}]')"
    done
    unset IFS
    _vk_curl POST "/tasks/${task_id}/assignees/bulk" "$(jq -n --argjson a "$assignee_ids" '{assignees:$a}')" >/dev/null
  fi

  echo "$created"
}

_vk_task_move() {
  local hud="" bucket="" pid_arg=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --bucket)  bucket="$2"; shift 2 ;;
      --project) pid_arg="$2"; shift 2 ;;
      -h|--help) echo "Usage: vk task move <HUD-XX> --bucket <name> [--project <name|id>]"; return 0 ;;
      -*) echo "vk task move: unknown flag '$1'" >&2; return 2 ;;
      *)
        if [ -z "$hud" ]; then hud="$1"; shift
        else echo "vk task move: unexpected arg '$1'" >&2; return 2
        fi
        ;;
    esac
  done
  if [ -z "$hud" ] || [ -z "$bucket" ]; then
    echo "Usage: vk task move <HUD-XX> --bucket <name>" >&2
    return 2
  fi

  local pid
  if [ -n "$pid_arg" ]; then
    pid="$(_vk_resolve_project_id "$pid_arg")" || return 1
  else
    pid="$(_vk_resolve_project_id "$VK_DEFAULT_PROJECT")" || return 1
  fi

  local task_id bucket_id vid
  task_id="$(_vk_resolve_hud "$hud" "$pid")" || return 1
  bucket_id="$(_vk_resolve_bucket "$pid" "$bucket")" || return 1
  vid="$(_vk_kanban_view_id "$pid")" || return 1

  # Bucket assignment goes via the explicit endpoint — task.bucket_id field
  # is not persisted by POST /tasks/{id} (ADR-009 §Negativas).
  _vk_curl POST "/projects/${pid}/views/${vid}/buckets/${bucket_id}/tasks" \
    "$(jq -n --argjson tid "$task_id" '{task_id:$tid}')"
}

_vk_task_comment() {
  local hud="" body="" pid_arg=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --project) pid_arg="$2"; shift 2 ;;
      -h|--help) echo "Usage: vk task comment <HUD-XX> \"<body>\" [--project <name|id>]"; return 0 ;;
      -*) echo "vk task comment: unknown flag '$1'" >&2; return 2 ;;
      *)
        if [ -z "$hud" ]; then hud="$1"; shift
        elif [ -z "$body" ]; then body="$1"; shift
        else echo "vk task comment: unexpected arg '$1'" >&2; return 2
        fi
        ;;
    esac
  done
  if [ -z "$hud" ] || [ -z "$body" ]; then
    echo "Usage: vk task comment <HUD-XX> \"<body>\"" >&2
    return 2
  fi

  local pid task_id
  if [ -n "$pid_arg" ]; then
    pid="$(_vk_resolve_project_id "$pid_arg")" || return 1
  else
    pid="$(_vk_resolve_project_id "$VK_DEFAULT_PROJECT")" || return 1
  fi
  task_id="$(_vk_resolve_hud "$hud" "$pid")" || return 1

  _vk_curl PUT "/tasks/${task_id}/comments" \
    "$(jq -n --arg c "$body" '{comment:$c}')"
}

_vk_task_done_toggle() {
  local hud="$1"
  local desired="$2"  # true | false
  local pid_arg="${3:-}"

  local pid task_id
  if [ -n "$pid_arg" ]; then
    pid="$(_vk_resolve_project_id "$pid_arg")" || return 1
  else
    pid="$(_vk_resolve_project_id "$VK_DEFAULT_PROJECT")" || return 1
  fi
  task_id="$(_vk_resolve_hud "$hud" "$pid")" || return 1

  _vk_safe_update_task "$task_id" ". + {done: $desired}"

  # HUD-516: emit a structured metrics comment the first time a task flips
  # to done=true. The helper is idempotent and fails open — never blocks
  # the done toggle.
  if [ "$desired" = "true" ] && command -v _vk_metrics_emit_for_task >/dev/null 2>&1; then
    _vk_metrics_emit_for_task "$task_id" || true
  fi
}

_vk_task() {
  local sub="${1:-}"
  case "$sub" in
    get)     shift; _vk_task_get "$@" ;;
    list)    shift; _vk_task_list "$@" ;;
    create)  shift; _vk_task_create "$@" ;;
    move)    shift; _vk_task_move "$@" ;;
    comment) shift; _vk_task_comment "$@" ;;
    done)    shift; _vk_task_done_toggle "${1:-}" true ;;
    undone)  shift; _vk_task_done_toggle "${1:-}" false ;;
    -h|--help|"")
      cat <<'EOF'
Usage: vk task <subcommand>
  get     <HUD-XX>                                  — fetch task as JSON
  list    [--project ...] [filtros]                 — list tasks
  create  --title <T> [...]                         — create task
  move    <HUD-XX> --bucket <name>                  — move to bucket
  comment <HUD-XX> "<body>"                         — add comment
  done    <HUD-XX>                                  — set done=true
  undone  <HUD-XX>                                  — set done=false
EOF
      return 0
      ;;
    *) echo "vk task: unknown subcommand '$sub'" >&2; return 2 ;;
  esac
}
