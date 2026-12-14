"""회원가입 → Data API → 토큰 갱신 → 로그아웃 전체 흐름 (로컬 DB가 떠 있어야 실행).

DB가 없으면 건너뛴다. 실행: melos run db:up && melos run db:migrate && melos run api:test
"""

import uuid

import pytest
from app.main import app
from fastapi.testclient import TestClient

APP_ID = "workout"


@pytest.fixture(scope="module")
def client():
    with TestClient(app) as c:
        try:
            c.post("/v1/auth/login", json={"app_id": APP_ID, "email": "x@example.com", "password": "nope1234"})
        except OSError as exc:  # DB 연결 실패
            pytest.skip(f"로컬 DB에 연결할 수 없어 건너뜀: {exc}")
        yield c


def test_full_flow(client):
    email = f"flow-{uuid.uuid4().hex[:8]}@example.com"
    creds = {"app_id": APP_ID, "email": email, "password": "password123"}

    signup = client.post("/v1/auth/signup", json=creds)
    assert signup.status_code == 201, signup.text
    session = signup.json()
    auth = {"Authorization": f"Bearer {session['access_token']}"}

    try:
        assert client.post("/v1/auth/signup", json=creds).json()["error"]["code"] == "EMAIL_TAKEN"

        profile = client.get("/v1/me/profile", headers=auth)
        assert profile.status_code == 200
        assert profile.json()["user_id"] == session["user"]["id"]

        updated = client.patch("/v1/me/profile", headers=auth, json={"display_name": "민지"})
        assert updated.json()["display_name"] == "민지"

        bad = client.post("/v1/auth/login", json={**creds, "password": "wrongpass1"})
        assert bad.status_code == 401

        refreshed = client.post("/v1/auth/refresh", json={"refresh_token": session["refresh_token"]})
        assert refreshed.status_code == 200
        # 이미 쓴 refresh token 재사용 → 거절
        reused = client.post("/v1/auth/refresh", json={"refresh_token": session["refresh_token"]})
        assert reused.status_code == 401

        login = client.post("/v1/auth/login", json=creds)
        assert login.status_code == 200
        out = client.post("/v1/auth/logout", json={"refresh_token": login.json()["refresh_token"]})
        assert out.status_code == 204
    finally:
        # 실제 DB에 테스트 계정이 쌓이지 않도록 계정 삭제 API로 정리한다.
        deleted = client.delete("/v1/me", headers=auth)
        assert deleted.status_code == 204
    assert client.post("/v1/auth/login", json=creds).status_code == 401


def test_unknown_app_is_rejected(client):
    res = client.post(
        "/v1/auth/signup",
        json={"app_id": "other_app", "email": "a@example.com", "password": "password123"},
    )
    assert res.json()["error"]["code"] == "UNKNOWN_APP"
