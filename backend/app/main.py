"""공장 공통 API 서버.

- /v1/auth/*  로그인 API (AUTH_URL)
- /v1/*       Data API (DATA_API_URL) — 로그인 필수, RLS로 자기 데이터만
- /v1/workout/* workout 앱 전용 Data API (routers/workout/)
- /health     상태 확인
"""

from fastapi import APIRouter, FastAPI

from app.errors import install_error_handlers
from app.routers import auth, profile, workout

app = FastAPI(title="App Factory API", version="0.1.0")
install_error_handlers(app)

v1 = APIRouter(prefix="/v1")
v1.include_router(auth.router)
v1.include_router(profile.router)
v1.include_router(workout.router)
app.include_router(v1)


@app.get("/health", tags=["system"])
async def health() -> dict[str, str]:
    return {"status": "ok"}
