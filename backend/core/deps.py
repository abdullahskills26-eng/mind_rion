"""
FastAPI dependencies: who is calling, and are they allowed to.

`get_current_user` proves identity from the Supabase token, then upgrades it
with the profile row -- the database is the authority on a user's role, not the
JWT metadata (metadata is only set at signup and can drift).
"""

from __future__ import annotations

from typing import Callable, Iterable

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from core.security import AuthError, AuthUser, normalise_role, verify_token
from db.repositories.user_repo import user_repo

bearer_scheme = HTTPBearer(auto_error=False)


async def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
) -> AuthUser:
    if credentials is None or not credentials.credentials:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Not authenticated",
            headers={"WWW-Authenticate": "Bearer"},
        )

    try:
        principal = await verify_token(credentials.credentials)
    except AuthError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=str(exc),
            headers={"WWW-Authenticate": "Bearer"},
        ) from exc

    profile = await user_repo.get(principal.id)
    if profile is None:
        # The auth user exists but has no profile row yet (e.g. the signup
        # trigger has not fired). Create it from the token's own claims rather
        # than failing the request.
        profile = await user_repo.ensure(
            user_id=principal.id,
            email=principal.email,
            name=principal.name or principal.email.split("@")[0],
            role=principal.role,
        )

    if profile is None:
        return principal

    return AuthUser(
        id=principal.id,
        email=profile.get("email") or principal.email,
        role=normalise_role(profile.get("role")),
        name=profile.get("name") or principal.name,
    )


def require_roles(*roles: str) -> Callable[[AuthUser], AuthUser]:
    """Dependency factory: reject anyone whose role is not in `roles`."""
    allowed: frozenset[str] = frozenset(roles)

    async def guard(user: AuthUser = Depends(get_current_user)) -> AuthUser:
        if user.role not in allowed:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=(
                    f"This area is for {_join(allowed)}. "
                    f"You are signed in as a {user.role}."
                ),
            )
        return user

    return guard


def _join(roles: Iterable[str]) -> str:
    names = sorted(f"{r}s" for r in roles)
    if len(names) == 1:
        return names[0]
    return f"{', '.join(names[:-1])} and {names[-1]}"


require_student = require_roles("student")
require_teacher = require_roles("teacher")
require_parent = require_roles("parent")
require_educator = require_roles("teacher", "parent")
