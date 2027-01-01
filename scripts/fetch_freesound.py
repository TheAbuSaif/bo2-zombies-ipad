#!/usr/bin/env python3
"""Fetch audio assets from Freesound API v2 using OAuth2."""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import secrets
import sys
import time
from pathlib import Path
from typing import Any
from urllib.parse import unquote, urlencode

import requests
from dotenv import load_dotenv

PROJECT_ROOT = Path(__file__).resolve().parent.parent
ENV_PATH = PROJECT_ROOT / ".env"
TOKEN_PATH = PROJECT_ROOT / ".freesound_token.json"

AUTHORIZE_URL = "https://freesound.org/apiv2/oauth2/authorize/"
TOKEN_URL = "https://freesound.org/apiv2/oauth2/access_token/"
SEARCH_URL = "https://freesound.org/apiv2/search/"
DOWNLOAD_URL_TEMPLATE = "https://freesound.org/apiv2/sounds/{sound_id}/download/"
DEFAULT_REDIRECT_URI = "https://freesound.org/home/app_permissions/permission_granted/"

DEFAULT_TOKEN_TTL_SECONDS = 24 * 60 * 60


def load_credentials() -> tuple[str, str]:
    load_dotenv(ENV_PATH)
    client_id = os.getenv("FREESOUND_CLIENT_ID")
    client_secret = os.getenv("FREESOUND_CLIENT_SECRET")
    if not client_id or not client_secret:
        raise SystemExit(
            f"Missing FREESOUND_CLIENT_ID or FREESOUND_CLIENT_SECRET in {ENV_PATH}"
        )
    return client_id, client_secret


def save_token(token_data: dict[str, Any]) -> None:
    TOKEN_PATH.write_text(json.dumps(token_data, indent=2) + "\n", encoding="utf-8")


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _post_token(data: dict[str, str], client_secret: str) -> dict[str, Any]:
    resp = requests.post(TOKEN_URL, data=data, timeout=30)
    if resp.status_code == 401 and client_secret:
        resp = requests.post(
            TOKEN_URL, data={**data, "client_secret": client_secret}, timeout=30
        )
    if not resp.ok:
        raise SystemExit(f"Token request failed ({resp.status_code}): {resp.text}")
    return resp.json()


def authorize_new_token(client_id: str, client_secret: str) -> dict[str, Any]:
    redirect_uri = os.getenv("FREESOUND_REDIRECT_URI", DEFAULT_REDIRECT_URI)
    state = _b64url(secrets.token_bytes(32))
    code_verifier = _b64url(secrets.token_bytes(32))
    code_challenge = _b64url(hashlib.sha256(code_verifier.encode("ascii")).digest())

    query_params = urlencode(
        {
            "client_id": client_id,
            "response_type": "code",
            "redirect_uri": redirect_uri,
            "code_challenge": code_challenge,
            "code_challenge_method": "S256",
            "state": state,
        }
    )
    auth_url = f"{AUTHORIZE_URL}?{query_params}"
    print(auth_url)
    code = input("Paste the authorization code: ").strip()
    if not code:
        raise SystemExit("Authorization code cannot be empty.")

    payload = _post_token(
        {
            "client_id": client_id,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirect_uri,
            "code_verifier": code_verifier,
        },
        client_secret,
    )

    expires_in = int(payload.get("expires_in", DEFAULT_TOKEN_TTL_SECONDS))
    token_data = {
        "access_token": payload["access_token"],
        "refresh_token": payload["refresh_token"],
        "expires_at": time.time() + expires_in,
    }
    save_token(token_data)
    return token_data


def refresh_access_token(
    client_id: str, client_secret: str, refresh_token: str
) -> dict[str, Any]:
    payload = _post_token(
        {
            "client_id": client_id,
            "grant_type": "refresh_token",
            "refresh_token": refresh_token,
        },
        client_secret,
    )

    expires_in = int(payload.get("expires_in", DEFAULT_TOKEN_TTL_SECONDS))
    token_data = {
        "access_token": payload["access_token"],
        "refresh_token": payload.get("refresh_token", refresh_token),
        "expires_at": time.time() + expires_in,
    }
    save_token(token_data)
    return token_data


def get_access_token(client_id: str, client_secret: str) -> str:
    if not TOKEN_PATH.exists():
        return authorize_new_token(client_id, client_secret)["access_token"]

    token_data = json.loads(TOKEN_PATH.read_text(encoding="utf-8"))
    if time.time() >= float(token_data.get("expires_at", 0)):
        token_data = refresh_access_token(
            client_id, client_secret, token_data["refresh_token"]
        )
    return token_data["access_token"]


def _extract_filename_from_cd(content_disposition: str | None) -> str | None:
    if not content_disposition:
        return None

    # RFC 5987 extended parameter: filename*=UTF-8''...
    ext_match = re.search(
        r"filename\*\s*=\s*(?:[^']*'[^']*')?([^;\r\n]+)",
        content_disposition,
        flags=re.IGNORECASE,
    )
    if ext_match:
        return unquote(ext_match.group(1).strip().strip('"'))

    # Standard parameter: filename="..." or filename=...
    std_match = re.search(
        r'filename\s*=\s*(?:"([^"]+)"|([^;\r\n]+))',
        content_disposition,
        flags=re.IGNORECASE,
    )
    if std_match:
        return (std_match.group(1) or std_match.group(2)).strip()

    return None


def _sanitize_filename(filename: str | None) -> str | None:
    if not filename:
        return None
    name = filename.replace("\\", "/").split("/")[-1].replace("\x00", "").strip()
    if not name or name in {".", ".."}:
        return None
    return name


def resolve_filename(resp: requests.Response, sound: dict[str, Any]) -> str:
    from_header = _sanitize_filename(
        _extract_filename_from_cd(resp.headers.get("Content-Disposition"))
    )
    sound_type = str(sound.get("type") or "").strip().lstrip(".")

    if from_header:
        filename = from_header
    else:
        raw_name = str(sound.get("name") or f"sound_{sound['id']}")
        filename = _sanitize_filename(raw_name) or f"sound_{sound['id']}"

    if sound_type and not filename.lower().endswith(f".{sound_type.lower()}"):
        if not Path(filename).suffix:
            filename = f"{filename}.{sound_type}"

    return filename


def search_sounds(
    access_token: str, query: str, sound_filter: str | None, limit: int
) -> list[dict[str, Any]]:
    params: dict[str, Any] = {
        "query": query,
        "fields": "id,name,type,license",
        "page_size": limit,
    }
    if sound_filter:
        params["filter"] = sound_filter

    resp = requests.get(
        SEARCH_URL,
        headers={"Authorization": f"Bearer {access_token}"},
        params=params,
        timeout=30,
    )
    resp.raise_for_status()
    results = resp.json().get("results", [])
    return results[:limit]


def download_sound(access_token: str, sound: dict[str, Any], out_dir: Path) -> Path:
    url = DOWNLOAD_URL_TEMPLATE.format(sound_id=sound["id"])
    with requests.get(
        url,
        headers={"Authorization": f"Bearer {access_token}"},
        stream=True,
        timeout=60,
    ) as resp:
        resp.raise_for_status()
        filename = resolve_filename(resp, sound)
        dest_path = out_dir / filename
        with dest_path.open("wb") as fh:
            for chunk in resp.iter_content(chunk_size=65536):
                if chunk:
                    fh.write(chunk)
    return dest_path


def write_credits(out_dir: Path, new_entries: list[dict[str, Any]]) -> Path:
    credits_path = out_dir / "credits.json"
    existing: list[dict[str, Any]] = []
    if credits_path.exists():
        try:
            loaded = json.loads(credits_path.read_text(encoding="utf-8"))
            if isinstance(loaded, list):
                existing = loaded
        except json.JSONDecodeError:
            existing = []

    by_id: dict[Any, dict[str, Any]] = {
        entry["id"]: entry for entry in existing if isinstance(entry, dict) and "id" in entry
    }
    for entry in new_entries:
        by_id[entry["id"]] = entry

    credits_path.write_text(
        json.dumps(list(by_id.values()), indent=2) + "\n", encoding="utf-8"
    )
    return credits_path


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Search and download original audio files from Freesound API v2."
    )
    parser.add_argument("--query", required=True, help="Search query string.")
    parser.add_argument(
        "--filter",
        dest="sound_filter",
        default=None,
        help="Optional Freesound filter expression (e.g. 'duration:[0 TO 3]').",
    )
    parser.add_argument(
        "--limit",
        type=int,
        default=3,
        help="Maximum number of sounds to download (default: 3).",
    )
    parser.add_argument(
        "--out",
        default="assets/audio",
        help='Output directory for downloaded audio and credits.json (default: "assets/audio").',
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if args.limit < 1:
        raise SystemExit("--limit must be at least 1.")

    client_id, client_secret = load_credentials()
    access_token = get_access_token(client_id, client_secret)

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)

    sounds = search_sounds(access_token, args.query, args.sound_filter, args.limit)
    if not sounds:
        print(f"No sounds found for query: {args.query!r}")
        return 0

    credits_entries: list[dict[str, Any]] = []
    for sound in sounds:
        dest = download_sound(access_token, sound, out_dir)
        print(f"Downloaded [{sound['id']}] -> {dest}")
        credits_entries.append(
            {
                "id": sound["id"],
                "name": sound["name"],
                "license": sound["license"],
            }
        )

    credits_path = write_credits(out_dir, credits_entries)
    print(f"Wrote credits to {credits_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
