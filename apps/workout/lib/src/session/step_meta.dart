import '../data/data.dart';

/// 단계 정보 (PRD 2.5)
class StageInfo {
  const StageInfo(this.number, this.title, this.minutes);
  final int number;
  final String title;
  final int minutes;

  List<StepKey> get steps => StepKey.values.where((s) => s.stage == number).toList();
}

const stages = [
  StageInfo(1, '듣기·모방·암기', 60),
  StageInfo(2, '회화 적용', 32),
  StageInfo(3, '과잉학습·점검', 28),
];

/// 스텝 이름·권장 시간
extension StepKeyUi on StepKey {
  String get title => switch (this) {
        StepKey.wordSound => '단어 소리 ↔ 의미',
        StepKey.exampleSpeak => '예문 말하기',
        StepKey.dialogueMimmem => '대화문 Mim-Mem',
        StepKey.patternDrill => 'ALM 패턴 드릴',
        StepKey.tedShadow => 'TED 리스닝·쉐도잉',
        StepKey.dialogueRoleplay => '대화문 롤플레이',
        StepKey.retell => '내 말로 재구성',
        StepKey.fiveSentences => '오늘의 단어 5문장',
        StepKey.impromptu => '즉흥 말하기',
        StepKey.writing => '글쓰기 + 낭독',
        StepKey.wordSets => '단어 3세트 말하기',
        StepKey.patternOverlearn => '패턴 과잉훈련',
        StepKey.tedRecall => 'TED 문장 회상',
        StepKey.finalTest => '종합 테스트',
      };

  int get minutes => switch (this) {
        StepKey.wordSound => 8,
        StepKey.exampleSpeak => 7,
        StepKey.dialogueMimmem => 15,
        StepKey.patternDrill => 12,
        StepKey.tedShadow => 18,
        StepKey.dialogueRoleplay => 8,
        StepKey.retell => 6,
        StepKey.fiveSentences => 4,
        StepKey.impromptu => 5,
        StepKey.writing => 9,
        StepKey.wordSets => 6,
        StepKey.patternOverlearn => 9,
        StepKey.tedRecall => 5,
        StepKey.finalTest => 8,
      };

  /// "S3"
  String get label => 'S$number';

  /// "1단계 · S3 대화문 Mim-Mem"
  String get fullTitle => '$stage단계 · $label $title';

  StageInfo get stageInfo => stages[stage - 1];
}

/// 스텝 이전 단계/스텝이 모두 끝났는지(잠금 판정). 서버 locked 값이 있으면 그것을 우선한다.
bool isStepLocked(DayContent day, StepKey key) {
  final p = day.step(key);
  if (p != null) return p.locked;
  for (final s in StepKey.values) {
    if (s == key) return false;
    if (!(day.step(s)?.isCompleted ?? false)) return true;
  }
  return false;
}
