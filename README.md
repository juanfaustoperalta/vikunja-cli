# vk — Vikunja CLI wrapper

Bash CLI sobre la API REST de Vikunja v2.3 (self-hosted en `https://tracker.agents-hub.app`). Reemplazo de las llamadas `mcp__plugin_linear_linear__*` que el ecosistema agent-hub usaba contra Linear, ahora migrado a Vikunja (ver ADR-009 del vault).

> Tracker actual: https://tracker.agents-hub.app (Vikunja v2.3.0). Projects principales: `agents-hub` (id=2), `huddle` (id=3).

## Install

Requisitos: `bash` ≥ 4, `curl`, `jq`. Tests usan `bats-core`.

```bash
# macOS
brew install jq bats-core

# Linux
sudo apt install jq bats
```

Clone + symlink el binario en tu PATH:

```bash
git clone git@github.com:juanfaustoperalta/vikunja-cli.git ~/Documents/Projects/vikunja-cli
ln -s ~/Documents/Projects/vikunja-cli/bin/vk /usr/local/bin/vk
vk --help
```

En el ecosistema agent-hub, `bin/upgrade-hub` mantiene `installed/vikunja-cli/` pinneado a la versión declarada en `versions.yml` (mismo flow que hub-api / hub-front / agent-hub-skills).

## Auth

`vk auth login` hace login interactivo (username + password Vikunja) contra `POST /api/v1/login`, guarda el JWT (3-day TTL) en `~/.config/vk/token` (chmod 600), y persiste las credenciales para auto-relogin cuando el JWT expira:

- **macOS** — Apple Keychain via `security` CLI (item `vk-cli`, account = username). Storage cifrado.
- **Linux/otro** — `~/.config/vk/credentials` (chmod 600, plain text). El comando avisa por stderr al guardar.

> Vikunja v2.3 soporta API tokens persistentes (`PUT /api/v1/tokens`), pero su scope upstream es limitado: comments, label/assignee bulk y bucket-move bouncean 401. JWT da full perms y el auto-relogin oculta la TTL al user. Ver `docs/adr/001-vk-auth-jwt.md` (HOTFIX 2026-05-05).

```bash
vk auth login
# Vikunja username: claudio
# Password: ••••••••
# ✓ JWT guardado en ~/.config/vk/token (chmod 600)
# ✓ Credentials → keychain (re-login auto en 401)
```

`vk auth status` muestra si hay JWT cargado y si las credenciales están almacenadas. `vk auth logout` borra ambos.

Cuando una llamada a la API responde 401 (JWT expirado), `_vk_curl` carga las credenciales almacenadas, pega POST /login automáticamente, persiste el JWT nuevo y reintenta el call original UNA vez. Si no hay credenciales o el relogin falla, error claro: "corré 'vk auth login'".

## Subcomandos

### `vk task get <HUD-XX>`

Busca task por prefix `[HUD-XX]` en title. Devuelve JSON completo.

```bash
vk task get HUD-42
```

Por default busca en project `agents-hub` (id=2). Cambiá con `--project huddle` o `--project 3`.

### `vk task list [filtros]`

```bash
vk task list                                    # todas las tasks no-done del default project
vk task list --project huddle
vk task list --bucket "In Progress"
vk task list --assignee claudio
vk task list --label tier:standard
vk task list --done                             # incluir done=true
```

### `vk task create --title <T> [...]`

```bash
vk task create \
  --project agents-hub \
  --title "[HUD-99] Mejora del logger" \
  --description "Migrar a winston" \
  --priority 3 \
  --labels Improvement,Claudio \
  --assignees claudio
```

### `vk task move <HUD-XX> --bucket <name>`

Mueve la task al bucket por nombre (resuelve `bucket_id` por project + view kanban).

```bash
vk task move HUD-42 --bucket "In Progress"
vk task move HUD-42 --bucket Done             # equivalente a vk task done HUD-42
```

### `vk task comment <HUD-XX> "<body>"`

```bash
vk task comment HUD-42 "PR abierto: https://github.com/foo/bar/pull/123"
```

### `vk task done <HUD-XX>` / `vk task undone <HUD-XX>`

Toggle del flag `done` (Vikunja auto-mueve al bucket Done cuando `done=true`).

### `vk label list` / `vk label create <name> [--color hex]`

```bash
vk label list
vk label create urgente --color ff0000
```

### `vk project list` / `vk project get <name|id>`

```bash
vk project list
vk project get agents-hub
vk project get 2
```

## Patrón obligatorio: GET-full → modify → POST-full

Vikunja v2.3 wipea fields no enviados con un `POST /api/v1/tasks/{id}` parcial. `vk` resuelve esto con un helper interno (`_safe_update_task` en `lib/vk-json.sh`): trae el body completo, aplica el patch en memoria con `jq`, y postea el body íntegro. Todos los `vk task *` que mutan pasan por ahí.

## Tests

```bash
# Setup creds una vez
vk auth login

# Correr tests (real API, NO mocks)
bats test/

# Sin VK_TOKEN, los tests se skipean (CI sin secret = no fail).
```

## Mappings (legacy convention)

`vk` hardcodea los IDs migrados de Linear (ver ADR-009 §Mapeos):

- **Projects**: `agents-hub` → 2, `huddle` → 3.
- **Buckets**: nombres canonical (Backlog, Todo, In Progress, Blocked, In Review, Done) resueltos por project/view via API en runtime.
- **Users**: `juanperalta=1, marina=2, claudio=3, laura=4, sofia=5, bruno=6, diana=7, lucas=8, carlos=9`.
- **Priority**: Linear → Vikunja (1 Urgent → 4, 2 High → 3, 3 Medium → 2, 4 Low → 1, 0 None → 0).

Si Vikunja recrea IDs (re-import, restore de backup), regenerar la tabla en `lib/vk-config.sh` y tagear minor bump.

## Status

Versión inicial 0.1.0 (HUD-520). El plan de migración del ecosistema (skills, hub-api, manifests) son HUD hermanos que arrancan post-merge de éste — ver ADR-009 §Plan de migración.
