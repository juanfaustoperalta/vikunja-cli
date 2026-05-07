# Changelog

All notable changes to `vikunja-cli` are documented in this file. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versioning: [SemVer](https://semver.org/).

## [0.3.0] — 2026-05-07

### Added

- **Auto-emitted YAML metrics comment on `vk task done` (HUD-516).** The first time a task flips to `done=true`, `vk task done` appends a structured `metrics:` comment with `lead_time_h` (created → done_at, one decimal), `bucket_changes` (count of in-progress / review markers across comments), `dispatched_by` (`task.created_by.username`), `completed_by` (first assignee, `null` if none), `model_used` (read from `installed/agents/<completed_by>/manifest.yaml::model`, `null` if no manifest matches), and `loc_changed` (additions+deletions of the last GitHub PR URL referenced in the comments via `gh api`, `null` if no PR or `gh` unavailable). Idempotent: a second `vk task done` no-ops because the helper detects the prior comment by its lead line. Each sub-helper fails open — partial data still produces a valid YAML with `null` for unresolved fields.
- `lib/vk-metrics.sh` exposes the helpers (`_vk_metrics_lead_time_h`, `_vk_metrics_bucket_changes`, `_vk_metrics_dispatched_by`, `_vk_metrics_completed_by`, `_vk_metrics_model_for_username`, `_vk_metrics_pr_url`, `_vk_metrics_pr_loc`, `_vk_metrics_already_emitted`, `_vk_metrics_build_yaml`) so they can be unit-tested independently of the live HTTP path.
- 19 tests in `test/metrics.bats` cover every pure helper.

### Notes

- Bump **0.3.0** (minor): additive feature, no schema or behavior change to the existing commands. Tag base `v0.2.0`.

## [0.2.0] — 2026-05-05 (HOTFIX)

### Changed

- **`vk auth` switched from API token to JWT.** Vikunja v2.3 API tokens (`PUT /api/v1/tokens`) son scope-restricted upstream — `tasks/comments`, `tasks/labels/bulk`, `tasks/assignees/bulk` y bucket move bouncean con 401. JWT (POST `/login`) da full perms y resuelve el bug operativo.
- **JWT auto-relogin transparente.** Cuando un call recibe 401, `_vk_curl` lee las credenciales almacenadas, hace POST /login, persiste el JWT nuevo y reintenta. La TTL de 3 días queda invisible para el user.

### Added

- **`vk auth logout`** — borra JWT y credenciales.
- **Storage de credenciales por backend**:
  - macOS → Apple Keychain (`security` CLI). Service `vk-cli`, account = username. Cifrado.
  - Linux/otro → `~/.config/vk/credentials` (chmod 600, plain text con warn por stderr).
- **`docs/adr/001-vk-auth-jwt.md`** — decisión documentada.

### Tests

- E2E bats actualizado para usar prefix `[HUD-VKTEST<pid>]` (`?s=substring` en task list es pagination-safe vs el `task list` plano que solo trae 250 tasks de 400+ del project agents-hub).
- 14/14 ✅ con `VK_TOKEN` (juanperalta user, perms full sobre agents-hub).

### Notes

- Bump **0.2.0** (minor): el flow externo de `vk auth login` no cambia (mismos prompts) pero el storage interno y el behavior en 401 sí. Considerado minor, no breaking.
- Removal del path API token: el código viejo (`PUT /tokens`) queda fuera del codepath. Si en el futuro Vikunja v2.4+ relaja el scope de API tokens, agregamos opt-in via flag.

## [0.1.0] — 2026-05-04

### Added

- Cut inicial — bash CLI wrapper sobre Vikunja v2.3 API REST. Reemplaza `mcp__plugin_linear_linear__*` post-migración Linear → Vikunja (HUD-520, ADR-009).
- Subcomandos: `auth login/status`, `task get/list/create/move/comment/done/undone`, `label list/create`, `project list/get`.
- Patrón `_vk_safe_update_task` (GET full → jq merge → POST full) centralizado.
- User-Agent header obligatorio en todas las requests.
- Backoff exponencial en 429.
- Bats tests con skip-on-missing-`VK_TOKEN`.
