"""
Thin async wrapper over Supabase's PostgREST API.

We talk to PostgREST over httpx rather than the blocking `supabase` SDK so that
FastAPI's event loop is never parked on a database call. The service key is used
because every request has already been authorised by our own role guards.
"""

from __future__ import annotations

import logging
from typing import Any, Optional

import httpx

from core.config import settings

logger = logging.getLogger(__name__)


class SupabaseError(RuntimeError):
    def __init__(self, message: str, status_code: int = 500, payload: Any = None):
        super().__init__(message)
        self.status_code = status_code
        self.payload = payload


class SupabaseClient:
    """Minimal PostgREST client: select / insert / upsert / update / delete / rpc."""

    def __init__(self) -> None:
        self._client: Optional[httpx.AsyncClient] = None

    @property
    def enabled(self) -> bool:
        return settings.supabase_ready

    def _headers(self, extra: dict[str, str] | None = None) -> dict[str, str]:
        headers = {
            "apikey": settings.supabase_service_key,
            "Authorization": f"Bearer {settings.supabase_service_key}",
            "Content-Type": "application/json",
        }
        if extra:
            headers.update(extra)
        return headers

    async def _get_client(self) -> httpx.AsyncClient:
        if self._client is None or self._client.is_closed:
            self._client = httpx.AsyncClient(
                base_url=settings.rest_url,
                timeout=httpx.Timeout(20.0),
            )
        return self._client

    async def close(self) -> None:
        if self._client and not self._client.is_closed:
            await self._client.aclose()
        self._client = None

    async def _request(
        self,
        method: str,
        path: str,
        *,
        params: dict[str, Any] | None = None,
        json: Any = None,
        headers: dict[str, str] | None = None,
    ) -> Any:
        if not self.enabled:
            raise SupabaseError("Supabase is not configured", status_code=503)

        client = await self._get_client()
        response = await client.request(
            method,
            path,
            params=params,
            json=json,
            headers=self._headers(headers),
        )

        if response.status_code >= 400:
            detail = _safe_json(response)
            logger.error("Supabase %s %s -> %s %s", method, path, response.status_code, detail)
            raise SupabaseError(
                _error_message(detail),
                status_code=response.status_code,
                payload=detail,
            )

        if response.status_code == 204 or not response.content:
            return []
        return response.json()

    # ---------------- Query helpers ----------------

    async def select(
        self,
        table: str,
        *,
        columns: str = "*",
        filters: dict[str, str] | None = None,
        order: str | None = None,
        limit: int | None = None,
    ) -> list[dict[str, Any]]:
        params: dict[str, Any] = {"select": columns}
        if filters:
            params.update(filters)
        if order:
            params["order"] = order
        if limit:
            params["limit"] = limit
        result = await self._request("GET", f"/{table}", params=params)
        return result if isinstance(result, list) else [result]

    async def select_one(
        self,
        table: str,
        *,
        columns: str = "*",
        filters: dict[str, str] | None = None,
        order: str | None = None,
    ) -> Optional[dict[str, Any]]:
        rows = await self.select(
            table, columns=columns, filters=filters, order=order, limit=1
        )
        return rows[0] if rows else None

    async def insert(
        self, table: str, data: dict[str, Any] | list[dict[str, Any]]
    ) -> list[dict[str, Any]]:
        result = await self._request(
            "POST",
            f"/{table}",
            json=data,
            headers={"Prefer": "return=representation"},
        )
        return result if isinstance(result, list) else [result]

    async def upsert(
        self,
        table: str,
        data: dict[str, Any] | list[dict[str, Any]],
        *,
        on_conflict: str,
    ) -> list[dict[str, Any]]:
        result = await self._request(
            "POST",
            f"/{table}",
            params={"on_conflict": on_conflict},
            json=data,
            headers={"Prefer": "resolution=merge-duplicates,return=representation"},
        )
        return result if isinstance(result, list) else [result]

    async def update(
        self, table: str, data: dict[str, Any], *, filters: dict[str, str]
    ) -> list[dict[str, Any]]:
        result = await self._request(
            "PATCH",
            f"/{table}",
            params=filters,
            json=data,
            headers={"Prefer": "return=representation"},
        )
        return result if isinstance(result, list) else [result]

    async def delete(self, table: str, *, filters: dict[str, str]) -> None:
        await self._request("DELETE", f"/{table}", params=filters)

    async def rpc(self, function: str, payload: dict[str, Any] | None = None) -> Any:
        return await self._request("POST", f"/rpc/{function}", json=payload or {})

    async def health(self) -> bool:
        if not self.enabled:
            return False
        try:
            await self.select("user_profiles", columns="id", limit=1)
            return True
        except SupabaseError:
            return False


def _safe_json(response: httpx.Response) -> Any:
    try:
        return response.json()
    except ValueError:
        return response.text


def _error_message(detail: Any) -> str:
    if isinstance(detail, dict):
        return str(
            detail.get("message") or detail.get("msg") or detail.get("hint") or detail
        )
    return str(detail)


supabase = SupabaseClient()
