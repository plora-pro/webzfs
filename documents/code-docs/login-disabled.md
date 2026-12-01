# Login disabled mode

A fork-only setting that turns WebZFS's login off completely. Added 2026-11-29 for the WebZFS service in Dokploy,
which is reachable only on the LAN.

| Setting (environment or `.env`) | Default | Meaning |
| ------------------------------- | ------- | ------- |
| `LOGIN_DISABLED` | `false` | `true`: nobody logs in; every request runs as `LOGIN_DISABLED_USER` |
| `LOGIN_DISABLED_USER` | `root` | the account every request runs as |

**Warning:** with `LOGIN_DISABLED=true`, anyone who can reach the port has full control of WebZFS, including
destroying pools' snapshots and, when `SHELL_ALLOWED_USERS` lists the user, the web shell as that account. In the
Dokploy service the container is privileged with the host's PID namespace, so that is root on the server. Use it
only where the port is not reachable from outside the trusted network.

Where it is wired in:

- `config/settings/base.py`: the two settings.
- `config/app.py`: `create_app` ([QZDE](#qzde-create_app)).
- The web shell still checks `SHELL_ALLOWED_USERS`, and the login policy (`RESTRICT_LOGIN`) still applies to the
  user, so `LOGIN_DISABLED_USER` must be allowed by both for those pages to work.

## (QZDE) create_app

Upstream's app factory in `config/app.py`; the fork adds one block. Only when `LOGIN_DISABLED` is on, it adds
`LoginDisabledMiddleware` (imported there, so nothing loads it otherwise) and logs a warning at startup naming
`LOGIN_DISABLED_USER`. With it off, nothing changes.

## (UUQY) LoginDisabledMiddleware

A plain ASGI middleware in `auth/login_disabled.py`. For every HTTP and WebSocket request it replaces the request's
`token` cookie with a freshly signed session token for `LOGIN_DISABLED_USER`, before any route runs.

Every protected route already authenticates by that cookie, either through `get_current_user`
(`auth/dependencies.py`) or by reading it directly, as the web shell's WebSocket (`views/utils_shell.py`) does. So
login is skipped everywhere without changing any route: they all see a valid session.

The token is only placed in the request the app sees; no `Set-Cookie` is sent, and nothing is stored in the
browser. The login and logout pages still exist and are harmless: after logout the next request gets a new session
again.

### (NYEQ) _with_session_cookie

Rebuilds the request headers: every header except `Cookie` is kept as is; the cookies from all `Cookie` headers are
kept except any named `token`; a new `token=<session token>` is added, made with `create_token` (the same signed
JWT the login page issues, with the configured session timeout); and they are joined into one `Cookie` header.
