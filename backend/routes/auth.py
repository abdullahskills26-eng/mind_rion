"""
Signup, signin, session.

The role is chosen by the user at signup and is what decides which of the three
products they get. It is written into auth.users metadata (so the database
trigger can mirror it) AND into user_profiles, which is the row the API trusts.
"""

from __future__ import annotations

import logging

import httpx
from fastapi import APIRouter, Depends, HTTPException, status

from core.config import settings
from core.deps import get_current_user
from core.security import VALID_ROLES, AuthUser, invalidate_token
from db.repositories.learning_repo import dna_repo
from db.repositories.user_repo import user_repo
from models.schemas import AuthResponse, SignInRequest, SignUpRequest, UserOut
from services import dna_service

logger = logging.getLogger(__name__)
router = APIRouter()


def _anon_headers() -> dict:
    return {"apikey": settings.supabase_anon_key, "Content-Type": "application/json"}


@router.post("/signup", response_model=AuthResponse, status_code=status.HTTP_201_CREATED)
async def signup(req: SignUpRequest) -> AuthResponse:
    if not settings.supabase_url:
        raise HTTPException(status_code=503, detail="Supabase is not configured")

    if req.role not in VALID_ROLES:
        raise HTTPException(
            status_code=422,
            detail=f"Role must be one of: {', '.join(sorted(VALID_ROLES))}",
        )

    async with httpx.AsyncClient(timeout=20.0) as client:
        try:
            response = await client.post(
                f"{settings.auth_url}/signup",
                headers=_anon_headers(),
                json={
                    "email": req.email,
                    "password": req.password,
                    "data": {
                        "name": req.name,
                        "role": req.role,
                        "grade_level": req.grade_level,
                        "school": req.school,
                    },
                },
            )
        except httpx.HTTPError as exc:
            raise HTTPException(
                status_code=503, detail=f"Auth server unreachable: {exc}"
            ) from exc

    if response.status_code not in (200, 201):
        detail = _error(response)
        if "already" in detail.lower() or "registered" in detail.lower():
            raise HTTPException(status_code=409, detail="That email is already registered.")
        raise HTTPException(status_code=400, detail=detail)

    data = response.json()

    # Supabase nests the user differently depending on whether email confirmation
    # is switched on for the project.
    user = data.get("user") or data
    user_id = user.get("id")
    token = data.get("access_token") or ""

    if not user_id:
        raise HTTPException(status_code=500, detail="Signup succeeded but returned no user id")

    # The database trigger should have created this row already. Doing it here
    # too means the app still works if the migrations have not been applied.
    profile = await user_repo.ensure(
        user_id=user_id,
        email=req.email,
        name=req.name,
        role=req.role,
        grade_level=req.grade_level,
        school=req.school,
    )

    # A new student starts with a blank, honest twin: neutral everywhere, and
    # explicit that it has no evidence yet.
    if req.role == "student":
        await dna_repo.upsert(user_id, dna_service.default_profile())

    if not token:
        # Email confirmation is on: there is no session to hand back yet.
        raise HTTPException(
            status_code=202,
            detail="Account created. Confirm your email, then sign in.",
        )

    return AuthResponse(
        access_token=token,
        refresh_token=data.get("refresh_token") or "",
        user=_user_out(profile, user_id, req),
    )


@router.post("/signin", response_model=AuthResponse)
async def signin(req: SignInRequest) -> AuthResponse:
    if not settings.supabase_url:
        raise HTTPException(status_code=503, detail="Supabase is not configured")

    async with httpx.AsyncClient(timeout=20.0) as client:
        try:
            response = await client.post(
                f"{settings.auth_url}/token",
                params={"grant_type": "password"},
                headers=_anon_headers(),
                json={"email": req.email, "password": req.password},
            )
        except httpx.HTTPError as exc:
            raise HTTPException(
                status_code=503, detail=f"Auth server unreachable: {exc}"
            ) from exc

    if response.status_code != 200:
        raise HTTPException(status_code=401, detail="Incorrect email or password.")

    data = response.json()
    user = data.get("user") or {}
    user_id = user.get("id")
    if not user_id:
        raise HTTPException(status_code=500, detail="Auth server returned no user")

    profile = await user_repo.get(user_id)
    if profile is None:
        # Auth account exists but the profile row does not (created before the
        # trigger was installed). Recover from the token's own metadata.
        meta = user.get("user_metadata") or {}
        profile = await user_repo.ensure(
            user_id=user_id,
            email=user.get("email") or req.email,
            name=meta.get("name") or req.email.split("@")[0],
            role=meta.get("role") or "student",
        )

    if profile is None:
        raise HTTPException(status_code=500, detail="Could not load your profile")

    return AuthResponse(
        access_token=data.get("access_token") or "",
        refresh_token=data.get("refresh_token") or "",
        user=UserOut(**_fields(profile)),
    )


@router.get("/me", response_model=UserOut)
async def me(user: AuthUser = Depends(get_current_user)) -> UserOut:
    profile = await user_repo.get(user.id)
    if not profile:
        raise HTTPException(status_code=404, detail="Profile not found")
    return UserOut(**_fields(profile))


@router.post("/signout", status_code=status.HTTP_204_NO_CONTENT)
async def signout(user: AuthUser = Depends(get_current_user)) -> None:
    # The client drops the token; we clear our verification cache so a replayed
    # token is re-checked against Supabase rather than served from memory.
    invalidate_token(user.id)


def _fields(profile: dict) -> dict:
    return {
        "id": profile["id"],
        "email": profile["email"],
        "name": profile["name"],
        "role": profile["role"],
        "avatar_url": profile.get("avatar_url"),
        "grade_level": profile.get("grade_level"),
        "school": profile.get("school"),
        "onboarded": bool(profile.get("onboarded")),
        "created_at": str(profile.get("created_at") or ""),
    }


def _user_out(profile, user_id: str, req: SignUpRequest) -> UserOut:
    if profile:
        return UserOut(**_fields(profile))
    return UserOut(
        id=user_id,
        email=req.email,
        name=req.name,
        role=req.role,
        grade_level=req.grade_level,
        school=req.school,
        onboarded=False,
        created_at="",
    )


def _error(response: httpx.Response) -> str:
    try:
        payload = response.json()
    except ValueError:
        return response.text[:200] or "Signup failed"
    if isinstance(payload, dict):
        return str(
            payload.get("msg")
            or payload.get("message")
            or payload.get("error_description")
            or payload.get("error")
            or "Signup failed"
        )
    return "Signup failed"
