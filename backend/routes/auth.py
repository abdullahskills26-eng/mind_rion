"""
Auth routes using Supabase Auth REST API.
Uses httpx for direct API calls to Supabase Auth endpoints.
"""

import os
import httpx
from fastapi import APIRouter, HTTPException

from models.schemas import SignUpRequest, SignInRequest, AuthResponse

router = APIRouter()

SUPABASE_URL = os.getenv("SUPABASE_URL", "")
SUPABASE_ANON_KEY = os.getenv("SUPABASE_ANON_KEY", "")
SUPABASE_SERVICE_KEY = os.getenv("SUPABASE_SERVICE_KEY", "")

AUTH_URL = f"{SUPABASE_URL}/auth/v1"
HEADERS = {
    "apikey": SUPABASE_ANON_KEY,
    "Content-Type": "application/json",
}
SERVICE_HEADERS = {
    "apikey": SUPABASE_SERVICE_KEY,
    "Content-Type": "application/json",
    "Authorization": f"Bearer {SUPABASE_SERVICE_KEY}",
}


@router.post("/signup", response_model=AuthResponse)
async def signup(req: SignUpRequest):
    if not SUPABASE_URL:
        raise HTTPException(status_code=500, detail="Supabase not configured")

    async with httpx.AsyncClient() as client:
        r = await client.post(
            f"{AUTH_URL}/signup",
            headers=HEADERS,
            json={
                "email": req.email,
                "password": req.password,
                "data": {
                    "name": req.name,
                    "role": "student",
                },
            },
        )

        if r.status_code != 200:
            error_detail = r.json().get("msg", "Signup failed") if r.text else "Signup failed"
            if "already" in error_detail.lower() or "registered" in error_detail.lower():
                raise HTTPException(status_code=400, detail="Email already registered")
            raise HTTPException(status_code=400, detail=error_detail)

        data = r.json()
        user_id = data.get("id", "")
        token = data.get("access_token", "")

        # Auto-create user profile via service role
        if SUPABASE_SERVICE_KEY:
            try:
                await client.post(
                    f"{SUPABASE_URL}/rest/v1/user_profiles",
                    headers=SERVICE_HEADERS,
                    json={
                        "id": user_id,
                        "name": req.name,
                        "email": req.email,
                        "role": "student",
                    },
                )
            except Exception:
                pass

        return AuthResponse(
            token=token,
            user={
                "id": user_id,
                "name": req.name,
                "email": req.email,
                "role": "student",
                "created_at": data.get("created_at", ""),
            },
        )


@router.post("/signin", response_model=AuthResponse)
async def signin(req: SignInRequest):
    if not SUPABASE_URL:
        raise HTTPException(status_code=500, detail="Supabase not configured")

    async with httpx.AsyncClient() as client:
        r = await client.post(
            f"{AUTH_URL}/token?grant_type=password",
            headers=HEADERS,
            json={
                "email": req.email,
                "password": req.password,
            },
        )

        if r.status_code != 200:
            raise HTTPException(status_code=401, detail="Invalid credentials")

        data = r.json()
        user = data.get("user", {})
        user_id = user.get("id", "")
        token = data.get("access_token", "")

        name = req.email
        role = "student"
        created_at = ""

        if SUPABASE_SERVICE_KEY:
            try:
                profile_r = await client.get(
                    f"{SUPABASE_URL}/rest/v1/user_profiles",
                    headers=SERVICE_HEADERS,
                    params={"id": f"eq.{user_id}", "select": "*"},
                )
                if profile_r.status_code == 200 and profile_r.json():
                    profile = profile_r.json()[0]
                    name = profile.get("name", req.email)
                    role = profile.get("role", "student")
                    created_at = profile.get("created_at", "")
            except Exception:
                pass

        return AuthResponse(
            token=token,
            user={
                "id": user_id,
                "name": name,
                "email": req.email,
                "role": role,
                "created_at": created_at,
            },
        )