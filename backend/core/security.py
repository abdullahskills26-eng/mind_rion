"""
Authentication for Mindrion.

The previous implementation tried to decode Supabase's access token with a
locally-invented secret, which can never succeed -- so every protected route
returned 401. We verify the token the way Supabase actually signs it:

  fast path  : local HS256 verification using SUPABASE_JWT_SECRET (no network)
  fallback   : GET /auth/v1/user with the bearer token (always correct)

Verified identities are cached briefly so a dashboard that fans out to six
endpoints doesn't hit Supabase six times.
"""

from __future__ import annotations

import time
from dataclasses import dataclass
from typing import Any, Optional

import httpx
from jose import JWTError, jwt

from core.config import settings

_CACHE_TTL_SECONDS = 60
_token_cache: dict[str, tuple[float, "AuthUser"]] = {}


class AuthError(Exception):
    """Raised when a token is missing, malformed, expired or rejected."""


@dataclass(frozen=True)
class AuthUser:
    """The authenticated principal, as proven by the Supabase access token."""

    id: str
    email: str
    role: str  # student | teacher | parent
    name: str = ""

    @property
    def is_student(self) -> bool:
        return self.role == "student"

    @property
    def is_teacher(self) -> bool:
        return self.role == "teacher"

    @property
    def is_parent(self) -> bool:
        return self.role == "parent"


VALID_ROLES = frozenset({"student", "teacher", "parent"})


def normalise_role(raw: Any) -> str:
    role = str(raw or "").strip().lower()
    return role if role in VALID_ROLES else "student"


async def verify_token(token: str) -> AuthUser:
    """Verify a Supabase access token and return the principal it names."""
    if not token:
        raise AuthError("Missing access token")

    cached = _token_cache.get(token)
    if cached and cached[0] > time.monotonic():
        return cached[1]

    user = _verify_locally(token) if settings.supabase_jwt_secret else None
    if user is None:
        user = await _verify_with_supabase(token)

    _token_cache[token] = (time.monotonic() + _CACHE_TTL_SECONDS, user)
    _evict_expired()
    return user


def _verify_locally(token: str) -> Optional[AuthUser]:
    """HS256 verification against the project's JWT secret. None => try network."""
    try:
        claims = jwt.decode(
            token,
            settings.supabase_jwt_secret,
            algorithms=["HS256"],
            audience="authenticated",
            options={"verify_aud": False},
        )
    except JWTError:
        # Could be an expired/forged token, or the project may sign with an
        # asymmetric key. Let the network path make the final call.
        return None

    return _user_from_claims(claims)


def _user_from_claims(claims: dict[str, Any]) -> Optional[AuthUser]:
    user_id = claims.get("sub")
    if not user_id:
        return None
    meta = claims.get("user_metadata") or {}
    return AuthUser(
        id=str(user_id),
        email=str(claims.get("email") or meta.get("email") or ""),
        role=normalise_role(meta.get("role")),
        name=str(meta.get("name") or ""),
    )


async def _verify_with_supabase(token: str) -> AuthUser:
    if not settings.supabase_url:
        raise AuthError("Supabase is not configured on this server")

    try:
        async with httpx.AsyncClient(timeout=10.0) as client:
            response = await client.get(
                f"{settings.auth_url}/user",
                headers={
                    "apikey": settings.supabase_anon_key,
                    "Authorization": f"Bearer {token}",
                },
            )
    except httpx.HTTPError as exc:
        raise AuthError(f"Could not reach the auth server: {exc}") from exc

    if response.status_code != 200:
        raise AuthError("Invalid or expired session")

    payload = response.json()
    meta = payload.get("user_metadata") or {}
    user_id = payload.get("id")
    if not user_id:
        raise AuthError("Auth server returned no user id")

    return AuthUser(
        id=str(user_id),
        email=str(payload.get("email") or ""),
        role=normalise_role(meta.get("role")),
        name=str(meta.get("name") or ""),
    )


def invalidate_token(token: str) -> None:
    _token_cache.pop(token, None)


def _evict_expired() -> None:
    if len(_token_cache) < 256:
        return
    now = time.monotonic()
    for key in [k for k, (expiry, _) in _token_cache.items() if expiry <= now]:
        _token_cache.pop(key, None)
