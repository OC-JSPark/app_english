"""로그인 없는 Data API 요청은 DB에 가기 전에 401로 거절된다 (DB 없이도 실행되는 테스트)."""

from app.main import app
from fastapi.testclient import TestClient

client = TestClient(app)


def test_no_token_is_rejected():
    res = client.get("/v1/me/profile")
    assert res.status_code == 401
    assert res.json()["error"]["code"] == "UNAUTHORIZED"


def test_invalid_token_is_rejected():
    res = client.get("/v1/me/profile", headers={"Authorization": "Bearer not-a-jwt"})
    assert res.status_code == 401
    assert res.json()["error"]["code"] == "INVALID_TOKEN"


def test_update_without_token_is_rejected():
    res = client.patch("/v1/me/profile", json={"display_name": "x"})
    assert res.status_code == 401


def test_health():
    assert client.get("/health").json() == {"status": "ok"}
