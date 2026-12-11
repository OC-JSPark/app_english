"""Alembic 실행 환경. 관리자 계정(db/.env)으로 접속해 마이그레이션을 적용한다.

이 공장은 SQLAlchemy 모델 자동 생성(autogenerate)을 쓰지 않는다.
표·보안 규칙·DB 함수는 마이그레이션 파일에 SQL로 직접 적는다(검토하기 쉽게).
"""

from alembic import context
from settings import admin_url
from sqlalchemy import create_engine, pool

config = context.config


def run_migrations_offline() -> None:
    context.configure(
        url=admin_url().render_as_string(hide_password=False),
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
    )
    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    engine = create_engine(admin_url(), poolclass=pool.NullPool)
    with engine.connect() as connection:
        context.configure(connection=connection, transaction_per_migration=True)
        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
