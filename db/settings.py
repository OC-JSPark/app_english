"""db/.env를 읽어 접속 URL을 만든다. 마이그레이션과 DB 테스트가 같이 쓴다."""

import os
import re
from pathlib import Path

from dotenv import load_dotenv
from sqlalchemy import URL

DB_DIR = Path(__file__).resolve().parent
load_dotenv(DB_DIR / ".env")  # 이미 있는 환경변수가 우선

_ROLE_NAME = re.compile(r"^[a-z_][a-z0-9_]{0,62}$")


def env(name: str) -> str:
    value = os.environ.get(name)
    if not value:
        raise RuntimeError(f"db/.env에 {name}가 없습니다. db/.env.example을 참고하세요.")
    return value


def role_name(name: str) -> str:
    value = env(name)
    if not _ROLE_NAME.match(value):
        raise RuntimeError(f"{name}는 소문자·숫자·밑줄만 쓸 수 있습니다: {value!r}")
    return value


def _url(user: str, password: str) -> URL:
    return URL.create(
        "postgresql+psycopg",
        username=user,
        password=password,
        host=env("POSTGRES_HOST"),
        port=int(env("POSTGRES_PORT")),
        database=env("POSTGRES_DB"),
    )


def admin_url() -> URL:
    return _url(env("POSTGRES_ADMIN_USER"), env("POSTGRES_ADMIN_PASSWORD"))


def api_url() -> URL:
    return _url(role_name("APP_API_DB_USER"), env("APP_API_DB_PASSWORD"))


def libpq(url: URL) -> str:
    """psycopg.connect()용 접속 문자열"""
    return url.set(drivername="postgresql").render_as_string(hide_password=False)
