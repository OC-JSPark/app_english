"""서버 설정. db/.env(DB 접속) → backend/.env(서버 비밀값) → 환경변수 순으로 덮어쓴다."""

from functools import lru_cache
from pathlib import Path

from pydantic import Field, SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict
from sqlalchemy import URL

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_DIR = BACKEND_DIR.parent


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=(REPO_DIR / "db" / ".env", BACKEND_DIR / ".env"),
        env_file_encoding="utf-8",
        extra="ignore",  # db/.env의 관리자 계정 등 서버가 쓰지 않는 값은 무시
    )

    # DB (db/.env) — 서버는 RLS를 받는 제한된 API 계정으로만 접속한다.
    postgres_host: str = "localhost"
    postgres_port: int = 54329
    postgres_db: str = "app_factory"
    app_api_db_user: str
    app_api_db_password: SecretStr

    # 인증 (backend/.env)
    jwt_secret: SecretStr = Field(min_length=32)
    jwt_access_ttl_minutes: int = 30
    jwt_refresh_ttl_days: int = 30
    allowed_app_ids: str = "workout"

    # API 문서(/docs, /redoc, /openapi.json). 개발은 켜 두고, 운영 backend/.env에서는 ENABLE_DOCS=false
    enable_docs: bool = True

    @property
    def database_url(self) -> URL:
        return URL.create(
            "postgresql+asyncpg",
            username=self.app_api_db_user,
            password=self.app_api_db_password.get_secret_value(),
            host=self.postgres_host,
            port=self.postgres_port,
            database=self.postgres_db,
        )

    @property
    def app_ids(self) -> set[str]:
        return {a.strip() for a in self.allowed_app_ids.split(",") if a.strip()}


@lru_cache
def get_settings() -> Settings:
    return Settings()
