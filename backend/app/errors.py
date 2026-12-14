"""공통 에러 형식: {"error": {"code": "...", "message": "..."}} (앱의 packages/data가 이 형식을 읽는다)"""

import logging

from fastapi import FastAPI, Request, status
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from sqlalchemy.exc import DBAPIError
from starlette.exceptions import HTTPException as StarletteHTTPException

log = logging.getLogger(__name__)

# DB 함수가 core.raise_error(코드, 안내)로 던지는 에러(SQLSTATE P0001, MESSAGE = 코드) → HTTP 상태
DB_ERROR_STATUS: dict[str, int] = {
    "UNAUTHENTICATED": 401,
    "FORBIDDEN": 403,
    "DAY_LOCKED": 403,
    "NOT_READY": 403,
    "NOT_FOUND": 404,
    "STEP_LOCKED": 409,
    "STEP_INCOMPLETE": 409,
    "NOT_STUDY_DAY": 409,
    "NOT_WEEKLY_CHECK": 409,
    "NOT_ASSESSMENT": 409,
    "CHECK_INCOMPLETE": 409,
    "QUIZ_FINISHED": 409,
    "QUIZ_NOT_FINISHED": 409,
    "NOTHING_TO_REVIEW": 409,
    "ID_CONFLICT": 409,
    "INVALID_INPUT": 422,
    "INVALID_LOCAL_DATE": 422,
}


class ApiError(Exception):
    def __init__(self, status_code: int, code: str, message: str) -> None:
        self.status_code = status_code
        self.code = code
        self.message = message


def unauthorized(message: str = "로그인이 필요합니다.", code: str = "UNAUTHORIZED") -> ApiError:
    return ApiError(status.HTTP_401_UNAUTHORIZED, code, message)


def _body(code: str, message: str) -> dict:
    return {"error": {"code": code, "message": message}}


def install_error_handlers(app: FastAPI) -> None:
    @app.exception_handler(ApiError)
    async def _api_error(_: Request, exc: ApiError) -> JSONResponse:
        headers = {"WWW-Authenticate": "Bearer"} if exc.status_code == 401 else None
        return JSONResponse(_body(exc.code, exc.message), exc.status_code, headers=headers)

    @app.exception_handler(RequestValidationError)
    async def _validation(_: Request, exc: RequestValidationError) -> JSONResponse:
        first = exc.errors()[0] if exc.errors() else {}
        field = ".".join(str(p) for p in first.get("loc", [])[1:])
        message = f"입력값을 확인해 주세요: {field}" if field else "입력값을 확인해 주세요."
        return JSONResponse(_body("VALIDATION_ERROR", message), 422)

    @app.exception_handler(DBAPIError)
    async def _db_error(_: Request, exc: DBAPIError) -> JSONResponse:
        orig = exc.orig
        cause = getattr(orig, "__cause__", None)
        code = getattr(cause, "message", None)
        if getattr(orig, "sqlstate", None) == "P0001" and code in DB_ERROR_STATUS:
            message = getattr(orig, "detail", None) or getattr(cause, "detail", None) or code
            return JSONResponse(_body(code, message), DB_ERROR_STATUS[code])
        log.exception("DB 오류", exc_info=exc)
        return JSONResponse(_body("INTERNAL_ERROR", "서버 오류가 발생했습니다."), 500)

    @app.exception_handler(StarletteHTTPException)
    async def _http(_: Request, exc: StarletteHTTPException) -> JSONResponse:
        return JSONResponse(_body(f"HTTP_{exc.status_code}", str(exc.detail)), exc.status_code)
