"""공장 공통 API 서버.

- /v1/auth/*  로그인 API (AUTH_URL)
- /v1/*       Data API (DATA_API_URL) — 로그인 필수, RLS로 자기 데이터만
- /v1/workout/* workout 앱 전용 Data API (routers/workout/)
- /health     상태 확인
- /docs, /redoc, /openapi.json  API 문서 (ENABLE_DOCS=false면 모두 꺼짐 → 404)
"""

from fastapi import APIRouter, FastAPI

from app.config import Settings, get_settings
from app.errors import install_error_handlers
from app.routers import auth, profile, workout


async def health() -> dict[str, str]:
    return {"status": "ok"}


def create_app(settings: Settings | None = None) -> FastAPI:
    """서버 앱을 만든다. 테스트에서 설정을 바꿔 새로 만들 수 있도록 함수로 둔다."""
    settings = settings or get_settings()
    docs = settings.enable_docs
    application = FastAPI(
        title="App Factory API",
        version="0.1.0",
        # 운영에서는 문서·스키마 주소를 모두 끈다(openapi_url=None이면 /docs·/redoc도 함께 꺼짐)
        docs_url="/docs" if docs else None,
        redoc_url="/redoc" if docs else None,
        openapi_url="/openapi.json" if docs else None,
    )
    install_error_handlers(application)

    v1 = APIRouter(prefix="/v1")
    v1.include_router(auth.router)
    v1.include_router(profile.router)
    v1.include_router(workout.router)
    application.include_router(v1)
    application.add_api_route("/health", health, methods=["GET"], tags=["system"])
    return application


app = create_app()
