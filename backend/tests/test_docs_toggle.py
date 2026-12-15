"""ENABLE_DOCS 설정: 운영(false)에서는 /docs, /redoc, /openapi.json이 모두 404 (DB 없이도 실행되는 테스트)."""

import pytest
from app.config import get_settings
from app.main import create_app
from fastapi.testclient import TestClient

DOC_PATHS = ["/docs", "/docs/oauth2-redirect", "/redoc", "/openapi.json"]


def _client(enable_docs: bool) -> TestClient:
    settings = get_settings().model_copy(update={"enable_docs": enable_docs})
    return TestClient(create_app(settings))


def test_enable_docs_default_is_true():
    # 개발 기본값은 켜짐. 운영은 backend/.env에서 ENABLE_DOCS=false로 끈다.
    assert type(get_settings()).model_fields["enable_docs"].default is True


@pytest.mark.parametrize("path", ["/docs", "/redoc", "/openapi.json"])
def test_docs_available_when_enabled(path: str):
    assert _client(True).get(path).status_code == 200


@pytest.mark.parametrize("path", DOC_PATHS)
def test_docs_hidden_when_disabled(path: str):
    assert _client(False).get(path).status_code == 404


def test_api_still_works_when_docs_disabled():
    client = _client(False)
    assert client.get("/health").json() == {"status": "ok"}
    assert client.get("/v1/me/profile").status_code == 401
