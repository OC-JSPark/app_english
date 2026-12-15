import 'package:flutter_test/flutter_test.dart';
import 'package:workout/src/data/data.dart';

import 'fixtures.dart';

void main() {
  group('round-trip (fromJson → toJson이 원래 JSON과 같음)', () {
    test('WorkoutSettings', () {
      expect(WorkoutSettings.fromJson(settingsJson).toJson(), settingsJson);
    });
    test('HomeSummary', () {
      final h = HomeSummary.fromJson(homeJson);
      expect(h.today!.nextStep, StepKey.tedShadow);
      expect(h.ted?.youtubeId, isNull);
      expect(h.toJson(), homeJson);
    });
    test('Curriculum', () {
      final c = Curriculum.fromJson(curriculumJson);
      expect(c.weeks.last.assessment, AssessmentKind.monthly);
      expect(c.weeks.first.status, ProgressStatus.inProgress);
      expect(c.toJson(), curriculumJson);
    });
    test('WeekDetail', () {
      final w = WeekDetail.fromJson(weekJson);
      expect(w.days.last.status, ProgressStatus.rest);
      expect(w.weeklyCheck!.canDoResults, {0: true, 1: false});
      expect(w.dialogue!.revealedLines.single.seq, 1);
      expect(w.toJson(), weekJson);
    });
    test('DayContent', () {
      final d = DayContent.fromJson(dayJson);
      expect(d.dialogue!.newLines.single.id, 'dl1');
      expect(d.patterns.single.cues.single.answerEn, "I'm a student.");
      expect(d.step(StepKey.wordSound)!.isCompleted, isTrue);
      expect(d.step(StepKey.dialogueMimmem)!.locked, isTrue);
      expect(d.nextStep, StepKey.exampleSpeak);
      expect(d.completedCount, 1);
      expect(d.patterns.single.sourceLine!.id, 'dl1');
      expect(d.speakingLogs.single.meta, {'role': 'B'});
      expect(d.journal!.usedLexemeIds, ['l1']);
      expect(d.day.isCompletionDay, isFalse);
      expect(d.toJson(), dayJson);
    });
    test('WorkoutStats', () {
      final s = WorkoutStats.fromJson(statsJson);
      expect(s.totalActive, const Duration(hours: 2));
      expect(s.studyDays, 2);
      expect(s.speakingCount, 42);
      expect(s.canDoByPhase.single.achieved, 3);
      expect(s.toJson(), statsJson);
      // 0011 이전 서버 응답(새 키 없음)도 읽힌다
      final old = WorkoutStats.fromJson({...statsJson}..remove('speaking_count')..remove('can_do_by_phase'));
      expect(old.speakingCount, 0);
      expect(old.canDoByPhase, isEmpty);
    });
    test('HistoryItem / LexemeItem / Quiz / Complete', () {
      expect(HistoryItem.fromJson(historyItemJson).toJson(), historyItemJson);
      expect(LexemeItem.fromJson(lexemeItemJson).toJson(), lexemeItemJson);
      expect(LexemeItem.fromJson(lexemeItemJson).status, LexemeProgress.mastered);
      expect(Quiz.fromJson(quizJson).toJson(), quizJson);
      expect(DayCompleteResult.fromJson(completeJson).toJson(), completeJson);
    });
    test('LexemeDetail', () {
      final d = LexemeDetail.fromJson(lexemeDetailJson);
      expect(d.state!.box, 1);
      expect(d.examples.single.isPrimary, isTrue);
      expect(d.toJson(), lexemeDetailJson);
    });
    test('쓰기 모델들', () {
      const step = {
        'step': 'retell',
        'completed': false,
        'completed_at': null,
        'state': {'best_duration_ms': 48000},
        'active_sec': 95,
        'unmet': ['recording'],
      };
      expect(StepSaveResult.fromJson(step).toJson(), step);

      const log = {
        'id': '7f1c0c3e-0000-4000-8000-000000000001',
        'step': 'dialogue_roleplay',
        'ref_type': 'dialogue_role',
        'ref_id': 'd1',
        'meta': {'role': 'A', 'text_mode': 'off', 'attempt': 2},
        'duration_ms': 30500,
        'self_rating': 'success',
        'self_scores': {'intonation': 2, 'speed': 3, 'pronunciation': 2},
        'text_en': null,
        'recorded_at': '2026-12-11T10:01:00.000Z',
      };
      expect(SpeakingLog.fromJson(log).toJson(), log);

      const recall = {'step': 'word_sets', 'ref_id': 'l1', 'set_no': 2, 'result': 'close'};
      expect(RecallItem.fromJson(recall).toJson(), recall);

      const journal = {'body_en': 'I am Jisu.', 'unknown_notes': 'nice', 'ted_notes': null};
      expect(JournalInput.fromJson(journal).toJson(), journal);

      const journalRes = {'sentence_count': 4, 'used_lexeme_ids': ['l1', 'l2']};
      expect(JournalSaveResult.fromJson(journalRes).toJson(), journalRes);

      const weekly = {
        'recitation_rating': 'smooth',
        'roleplay_ratings': {'A': 'success', 'B': 'partial'},
        'quiz_id': 'q1',
        'can_do_results': {'0': true, '1': false},
        'next_goal': '매일 하기',
      };
      expect(WeeklyCheckInput.fromJson(weekly).toJson(), weekly);

      const weeklyRes = {
        'week_no': 1,
        'day_code': 'W01D6',
        'completed_at': '2026-12-12T10:00:00.000Z',
        'newly_completed': true,
        'streak': {'current': 6, 'longest': 6},
      };
      expect(WeeklyCheckResult.fromJson(weeklyRes).toJson(), weeklyRes);

      const start = {'day_code': 'W01D1', 'started_at': '2026-12-11T09:00:00.000Z', 'completed_at': null};
      expect(DayStartResult.fromJson(start).toJson(), start);

      const ans = {'item_id': 'i1', 'is_correct': false, 'correct_index': 2, 'box_before': 2, 'box_after': 1};
      expect(QuizAnswerResult.fromJson(ans).toJson(), ans);
      const res = {'quiz_id': 'q1', 'total': 10, 'correct': 8, 'score': 80, 'passed': true};
      expect(QuizResult.fromJson(res).toJson(), res);
    });

    test('Recording', () {
      final r = Recording(
        id: 'r1',
        userId: 'u1',
        step: StepKey.retell,
        refType: SpeakingRefType.none,
        dayCode: 'W01D1',
        weekNo: 1,
        filePath: '/docs/recordings/r1.m4a',
        durationMs: 31000,
        meta: const {'attempt': 1},
        selfScores: const {'speed': 2},
        createdAt: DateTime.utc(2026, 12, 11, 1, 2, 3),
      );
      expect(Recording.fromJson(r.toJson()).toJson(), r.toJson());
      expect(r.toSpeakingLog().toJson()['duration_ms'], 31000);
    });
  });

  group('너그러운 파싱', () {
    test('Decimal 문자열·빠진 키·모르는 enum', () {
      final s = WorkoutSettings.fromJson(const {'tts_rate': '1.25', 'subtitle_pref': '???'});
      expect(s.ttsRate, 1.25);
      expect(s.toUpdateJson().containsKey('nickname'), isFalse, reason: 'null 닉네임은 보내지 않음');
      expect(s.toUpdateJson().containsKey('onboarded_at'), isFalse);
      expect(s.gapFactor, 1.5);
      expect(s.subtitlePref, SubtitlePref.auto);
      expect(DayType.fromWire('weird'), DayType.unknown);
    });

    test('모르는 step은 건너뜀', () {
      final d = DayContent.fromJson(const {
        'day': {'code': 'W01D1'},
        'steps': [
          {'step': 'future_step'},
          {'step': 'retell', 'completed_at': null},
        ],
      });
      expect(d.steps.map((s) => s.step), [StepKey.retell]);
      expect(d.dialogue, isNull);
      expect(d.ted, isNull);
    });

    test('StepKey 순서', () {
      expect(StepKey.values, hasLength(14));
      expect(StepKey.wordSound.next, StepKey.exampleSpeak);
      expect(StepKey.finalTest.next, isNull);
      expect(StepKey.dialogueRoleplay.stage, 2);
    });
  });
}
