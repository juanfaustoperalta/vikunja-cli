# ADR-001 — vk auth: JWT con relogin automático sobre API tokens

- **Estado:** aceptado
- **Fecha:** 2026-05-05
- **Decididores:** Carlos (EM), Claudio (backend dev)
- **Origen:** HOTFIX double 2026-05-05 — bloqueo del flow PM post-rollout HUD-520

## Contexto

`vk` v0.1.0 (HUD-520) implementó autenticación con **API token persistente** via `PUT /api/v1/tokens` de Vikunja v2.3. La intuición era buena (token de larga vida, sin password en disk), pero el scope upstream del API token está restringido en Vikunja v2.3:

| Endpoint | API token (`PUT /tokens`) | JWT (`POST /login`) |
|---|---|---|
| `GET /tasks/{id}` | ✅ | ✅ |
| `PUT /projects/{p}/tasks` | ✅ | ✅ |
| `DELETE /tasks/{id}` | ✅ | ✅ |
| `PUT /tasks/{id}/comments` | ⚠️ acepta el call pero **NO persiste** (`{id:null,comment:null}`) | ✅ |
| `POST /tasks/{id}/labels/bulk` | ❌ 401 "missing/malformed/expired token" | ✅ |
| `POST /tasks/{id}/assignees/bulk` | ❌ 401 | ✅ |
| `POST /projects/{p}/views/{v}/buckets/{b}/tasks` | ❌ 401 | ✅ |

Es decisión upstream de Vikunja, no bug nuestro. Eso bloqueaba `end-issue`, `start-issue`, `dispatch-atomics`, `end-of-day` y cualquier flow PM con write — en la práctica todo el ecosistema agent-hub.

## Decisión

**Mover `vk auth login` a JWT.** El flow:

1. `POST /api/v1/login {username, password}` → `{token: <JWT>}`. JWT dura ~3 días.
2. JWT se guarda en `~/.config/vk/token` (chmod 600).
3. Las credenciales (`username` + `password`) se persisten para sobrevivir a la expiración:
   - **macOS**: Apple Keychain via `security` CLI. Service `vk-cli`, account = username. Storage cifrado por el OS.
   - **Linux / otro**: `~/.config/vk/credentials` (chmod 600, plain text). El comando avisa por stderr.
4. Cuando `_vk_curl` recibe 401, llama `_vk_relogin_from_stored_creds`: lee creds → POST /login → persiste el JWT nuevo → reintenta el call original UNA vez.

El user no nota la TTL del JWT. Si las creds no están almacenadas (o el relogin falla), error claro: "corré `vk auth login`".

## Alternativas evaluadas

- **Dejar API token + parchar el ecosistema para no usar comments / bulk / bucket move.** Inviable — esos endpoints son centrales al flow PM.
- **Prompt de password en cada 401.** Rompe automatización (skills + dispatcher dispatchean sin TTY).
- **Refresh tokens nativos de Vikunja.** No expuestos en v2.3 (verificado).
- **Storage solo en file plano cross-platform.** Worse-than-keychain en mac. Decisión: layered — keychain donde se puede, file con warn donde no.

## Consecuencias

### Positivas

- Flow PM destrabado. Comments, labels, bucket move, assignees todos funcionan.
- TTL invisible para el user en el happy path.
- macOS users obtienen storage cifrado por OS sin plumbing extra.

### Negativas / trade-offs

- **Linux / otros sistemas guardan password en plain text** (chmod 600). Sigue siendo material de robo si alguien tiene acceso al home. Documentado con warn en stderr al guardar; mitigable con una variante futura que llame a `secret-tool` (libsecret) o `pass`.
- **`vk auth logout` ahora borra dos cosas** (JWT + creds). Documentado.
- **Diverge del consejo "no password en disk"** que motivó v0.1.0. Vikunja v2.3 no nos deja la otra opción.

## Verificación

E2E manual contra `https://tracker.agents-hub.app` con user `juanperalta`:

```
✅ vk auth login           → JWT + keychain
✅ vk task create --labels  → labels persistidos
✅ vk task get <HUD>        → fetch OK
✅ vk task comment <HUD>    → comment.id no nulo
✅ vk task move --bucket    → bucket reasignado
✅ vk task done             → done=true persistido
```

Bats: 14/14 ✅ con `VK_TOKEN` cargado.

## Roadmap

- Si Vikunja v2.4+ relaja el scope de API tokens (recall: ya hay un PR upstream — no aprobado al cierre de este ADR), volvemos a evaluar API token con `vk auth login --use-api-token` opt-in.
- Linux storage cifrado — backend `secret-tool` opcional cuando esté disponible. Tracking: TBD HUD nuevo.

## Ver también

- `agent-hub/04-adr/009-migracion-tracker-linear-vikunja.md` — ADR madre.
- HUD-520 — cut inicial de `vk` (con la versión rota del API token).
- HOTFIX double 2026-05-05 — diagnóstico empírico del scope upstream.
