"""workout 앱 전용 Data API (/v1/workout). 모든 라우트는 UserDb(로그인 필수 + RLS)를 쓴다.

쓰기는 모두 workout.* DB 함수로만 한다(사용자 표 쓰기 권한 없음).
요청·응답 모델은 schemas.py. 예시는 docs/workout-api.md.
"""

from fastapi import APIRouter

from app.routers.workout import assessments, days, lexemes, overview, quizzes, settings

router = APIRouter(prefix="/workout", tags=["workout"])
router.include_router(settings.router)
router.include_router(overview.router)
router.include_router(days.router)
router.include_router(quizzes.router)
router.include_router(lexemes.router)
router.include_router(assessments.router)
