"""새 마이그레이션 파일 만들기. 띄어쓰기가 있는 설명도 그대로 받는다.

사용: melos run db:new -- "create diary schema"
"""

import sys
from pathlib import Path

from alembic import command
from alembic.config import Config

message = " ".join(sys.argv[1:]).strip()
if not message:
    sys.exit('설명을 적어 주세요. 예) melos run db:new -- "create diary schema"')

command.revision(Config(str(Path(__file__).with_name("alembic.ini"))), message=message)
