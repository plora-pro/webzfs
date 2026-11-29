from auth.token import create_token
from config.settings import settings

TOKEN_COOKIE = b"token"


# (UUQY): With LOGIN_DISABLED on, gives every HTTP and WebSocket request a session for LOGIN_DISABLED_USER.
class LoginDisabledMiddleware:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] in ("http", "websocket"):
            scope = dict(scope, headers=_with_session_cookie(scope["headers"]))
        await self.app(scope, receive, send)


# (NYEQ): Returns the request headers with any token cookie replaced by a fresh session token.
def _with_session_cookie(headers):
    kept = []
    cookies = []
    for name, value in headers:
        if name != b"cookie":
            kept.append((name, value))
            continue
        for cookie in value.split(b";"):
            cookie = cookie.strip()
            if cookie and not cookie.startswith(TOKEN_COOKIE + b"="):
                cookies.append(cookie)
    token = create_token(settings.LOGIN_DISABLED_USER).encode("latin-1")
    cookies.append(TOKEN_COOKIE + b"=" + token)
    kept.append((b"cookie", b"; ".join(cookies)))
    return kept
