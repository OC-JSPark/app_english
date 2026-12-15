// 테스트용 서버 응답 예시. backend/app/routers/workout/schemas.py(= /openapi.json)의 모양을 그대로 따른다.
// 모든 키를 채워 round-trip(fromJson → toJson)을 검사한다.

const settingsJson = {
  'nickname': '지수',
  'subtitle_pref': 'en',
  'tts_rate': 0.9,
  'drill_auto': true,
  'gap_factor': 2.0,
  'timezone': 'Asia/Seoul',
  'onboarded': true,
  'onboarded_at': '2026-12-10T00:00:00.000Z',
};

const homeJson = {
  'nickname': '지수',
  'onboarded': true,
  'current_day': {
    'code': 'W01D2',
    'week_no': 1,
    'day_no': 2,
    'type': 'study',
    'is_ready': true,
    'unit_title': '자기소개',
    'phase_code': 'P1',
  },
  'week_checks': [
    {'date': '2026-12-07', 'done': true},
    {'date': '2026-12-08', 'done': false},
  ],
  'streak': {'current': 1, 'longest': 3},
  'today': {
    'day_code': 'W01D2',
    'steps_done': 4,
    'steps_total': 14,
    'next_step': 'ted_shadow',
    'stages': [
      {'stage': 1, 'done': 4, 'total': 5},
      {'stage': 2, 'done': 0, 'total': 5},
      {'stage': 3, 'done': 0, 'total': 4},
    ],
  },
  'review_due_count': 7,
  'ted': {'title': 'Try Something New for 30 Days', 'speaker': 'Matt Cutts', 'youtube_id': null},
  'today_words': [
    {'id': 'l1', 'text': 'hello', 'meaning_ko': '안녕'},
  ],
  'last_test': {'day_code': 'W01D1', 'score': 85, 'passed': true},
  'dialogue': {'week_no': 1, 'learned_lines': 3, 'total_lines': 12},
};

const curriculumJson = {
  'current_week_no': 1,
  'phases': [
    {
      'code': 'P1',
      'title': '기초',
      'description': '생존 회화',
      'target_level': 'A1→A2',
      'can_do': ['인사할 수 있다'],
      'week_from': 1,
      'week_to': 8,
      'weeks': [
        {
          'week_no': 1,
          'unit_title': '자기소개',
          'ted_title': 'Try Something New',
          'status': 'in_progress',
          'progress_pct': 20,
          'assessment': 'none',
          'is_ready': true,
        },
        {
          'week_no': 4,
          'unit_title': '길 묻기',
          'ted_title': null,
          'status': 'locked',
          'progress_pct': 0,
          'assessment': 'monthly',
          'is_ready': false,
        },
      ],
    },
  ],
};

const tedTalkJson = {
  'id': 't-uuid',
  'code': 'T01',
  'title': 'Try Something New for 30 Days',
  'speaker': 'Matt Cutts',
  'youtube_id': 'abc',
  'duration_sec': 207,
  'level': 1,
};

const weekJson = {
  'week_no': 1,
  'phase_code': 'P1',
  'unit_title': '자기소개',
  'situation_ko': '처음 만난 사람과 인사',
  'can_do': ['이름을 말할 수 있다', '직업을 말할 수 있다'],
  'assessment': 'none',
  'status': 'in_progress',
  'progress_pct': 17,
  'ted': tedTalkJson,
  'days': [
    {
      'code': 'W01D1',
      'day_no': 1,
      'type': 'study',
      'status': 'done',
      'is_ready': true,
      'steps_done': 14,
      'test_score': 90,
      'completed_at': '2026-12-10T11:02:00.000Z',
    },
    {
      'code': 'W01D7',
      'day_no': 7,
      'type': 'rest',
      'status': 'rest',
      'is_ready': true,
      'steps_done': 0,
      'test_score': null,
      'completed_at': null,
    },
  ],
  'dialogue': {
    'title': 'Nice to meet you',
    'situation_ko': '처음 만남',
    'total_lines': 12,
    'revealed_lines': [
      {'id': 'dl1', 'seq': 1, 'speaker': 'A', 'text_en': 'Hi, I am Alex.', 'text_ko': '안녕, 나는 알렉스야.'},
    ],
  },
  'weekly_check': {
    'completed_at': '2026-12-12T10:00:00.000Z',
    'recitation_rating': 'smooth',
    'roleplay_ratings': {'A': 'success', 'B': 'partial'},
    'can_do_results': {'0': true, '1': false},
    'next_goal': '더 크게',
  },
};

const dayJson = {
  'day': {
    'id': 'day-uuid',
    'code': 'W01D1',
    'week_no': 1,
    'day_no': 1,
    'type': 'study',
    'is_ready': true,
    'status': 'current',
    'unit_title': '자기소개',
    'situation_ko': '처음 만남',
    'phase_code': 'P1',
    'subtitle_default': 'ko',
    'completion_mode': false,
    'roleplay_text_mode': 'full',
    'started_at': '2026-12-11T09:00:00.000Z',
    'completed_at': null,
    'preview': false,
  },
  'lexemes': [
    {
      'id': 'l1',
      'code': 'w0001',
      'kind': 'word',
      'text': 'name',
      'ipa': 'neɪm',
      'pos': 'noun',
      'meaning_ko': '이름',
      'is_new': true,
      'example': {'en': 'My name is Jisu.', 'ko': '내 이름은 지수야.'},
      'self_mark': null,
      'box': null,
    },
  ],
  'patterns': [
    {
      'id': 'p1',
      'code': 'P-W01-1',
      'template_en': "I'm {slot}.",
      'meaning_ko': '나는 ~이다',
      'structure_note_ko': 'I am의 줄임',
      'model_en': "I'm Alex.",
      'model_ko': '나는 알렉스야.',
      'question_en': 'Are you Alex?',
      'question_ko': '너 알렉스야?',
      'negative_en': "I'm not Alex.",
      'negative_ko': '나는 알렉스가 아니야.',
      'source_line': {'id': 'dl1', 'seq': 1, 'speaker': 'A', 'text_en': 'Hi, I am Alex.', 'text_ko': '안녕, 나는 알렉스야.'},
      'cues': [
        {'id': 'c1', 'cue_en': 'a student', 'answer_en': "I'm a student.", 'answer_ko': '나는 학생이야.', 'lexeme_id': null},
      ],
    },
  ],
  'dialogue': {
    'id': 'd1',
    'title': 'Nice to meet you',
    'situation_ko': '처음 만남',
    'role_a_name': 'Alex',
    'role_a_desc_ko': '학생',
    'role_b_name': 'Jisu',
    'role_b_desc_ko': '나',
    'total_lines': 12,
    'lines': [
      {
        'id': 'dl1',
        'seq': 1,
        'speaker': 'A',
        'text_en': 'Hi, I am Alex.',
        'text_ko': '안녕, 나는 알렉스야.',
        'buildup_chunks': ['Alex.', 'I am Alex.'],
        'is_new': true,
      },
      {
        'id': 'dl2',
        'seq': 2,
        'speaker': 'B',
        'text_en': 'Nice to meet you.',
        'text_ko': '만나서 반가워.',
        'buildup_chunks': null,
        'is_new': false,
      },
    ],
  },
  'ted': {
    'talk': tedTalkJson,
    'listen_start_ms': 0,
    'listen_end_ms': 60000,
    'segments': [
      {'id': 's1', 'seq': 1, 'start_ms': 1000, 'end_ms': 4000, 'hint_ko': '몇 년 전에'},
    ],
  },
  'prompts': {
    'pronunciation_tip_ko': 'th 발음',
    'retell_keywords': ['30 days', 'new'],
    'retell_guide_ko': '무엇을 해 봤나요?',
    'impromptu_topic_en': 'Introduce yourself at a party',
    'impromptu_topic_ko': '파티에서 자기소개',
    'writing_prompt_ko': '나를 소개하세요',
    'writing_prompt_en': null,
  },
  'steps': [
    {
      'step': 'word_sound',
      'no': 1,
      'stage': 1,
      'state': {
        'cards': {
          'l1': {'repeats': 3, 'recalled': true},
        },
      },
      'active_sec': 300,
      'completed_at': '2026-12-11T01:02:03.000Z',
      'locked': false,
    },
    {'step': 'example_speak', 'no': 2, 'stage': 1, 'state': <String, dynamic>{}, 'active_sec': 0, 'completed_at': null, 'locked': false},
    {'step': 'dialogue_mimmem', 'no': 3, 'stage': 1, 'state': <String, dynamic>{}, 'active_sec': 0, 'completed_at': null, 'locked': true},
  ],
  'journal': {
    'body_en': 'My name is Jisu.',
    'unknown_notes': null,
    'ted_notes': null,
    'sentence_count': 1,
    'used_lexeme_ids': ['l1'],
    'updated_at': '2026-12-11T09:30:00.000Z',
  },
  'recall': [
    {'step': 'example_speak', 'ref_id': 'l1', 'set_no': 1, 'result': 'correct'},
  ],
  'speaking_logs': [
    {
      'id': 'r1',
      'step': 'dialogue_mimmem',
      'ref_type': 'dialogue',
      'ref_id': 'd1',
      'meta': {'role': 'B'},
      'duration_ms': 21000,
      'self_rating': 'some_stops',
      'recorded_at': '2026-12-11T09:20:00.000Z',
    },
  ],
};

const statsJson = {
  'streak_current': 2,
  'streak_longest': 5,
  'total_active_sec': 7200,
  'total_speaking_sec': 600,
  'mastered_words': 10,
  'learned_words': 40,
  'mastered_expressions': 2,
  'learned_expressions': 5,
  'total_words': 800,
  'total_expressions': 480,
  'overlearn_total': 120,
  'dialogues_memorized': 1,
  'completed_days': 6,
  'test_avg': 82.5,
  'test_pass_rate': 0.75,
  'completed_dates': ['2026-12-10', '2026-12-11'],
  'recent_tests': [
    {'day_code': 'W01D1', 'score': 85},
  ],
  'speaking_count': 42,
  'can_do_by_phase': [
    {'phase_code': 'P1', 'title': '생존 회화', 'achieved': 3, 'total': 20, 'weeks_checked': 2, 'weeks_total': 8},
  ],
};

const historyItemJson = {
  'day_code': 'W01D1',
  'week_no': 1,
  'day_no': 1,
  'type': 'study',
  'unit_title': '자기소개',
  'completed_at': '2026-12-10T11:00:00.000Z',
  'completed_local_date': '2026-12-10',
  'active_sec': 6000,
  'test_score': 85,
  'journal_first_line': 'My name is Jisu.',
};

const lexemeItemJson = {
  'id': 'l1',
  'code': 'w0001',
  'kind': 'word',
  'text': 'name',
  'meaning_ko': '이름',
  'pos': 'noun',
  'level': 1,
  'box': 3,
  'self_mark': 'known',
  'next_review_on': '2026-12-15',
  'status': 'mastered',
};

const lexemeDetailJson = {
  'id': 'l1',
  'code': 'w0001',
  'kind': 'word',
  'text': 'name',
  'ipa': 'neɪm',
  'pos': 'noun',
  'meaning_ko': '이름',
  'level': 1,
  'freq_rank': 120,
  'topic': 'people',
  'examples': [
    {'en': 'My name is Jisu.', 'ko': '내 이름은 지수야.', 'is_primary': true},
  ],
  'state': {
    'box': 1,
    'self_mark': 'known',
    'first_learned_on': '2026-12-11',
    'last_reviewed_on': '2026-12-11',
    'next_review_on': '2026-12-12',
    'fully_mastered': false,
    'correct_count': 1,
    'wrong_count': 0,
  },
  'dialogue_lines': [
    {'week_no': 1, 'seq': 2, 'speaker': 'B', 'text_en': 'My name is Jisu.', 'text_ko': '내 이름은 지수야.'},
  ],
};

const quizJson = {
  'quiz_id': 'q1',
  'kind': 'daily_final',
  'total': 1,
  'items': [
    {
      'id': 'i1',
      'seq': 1,
      'item_type': 'lexeme',
      'qtype': 'listen',
      'ref_id': 'l1',
      'prompt': '들리는 단어를 고르세요',
      'prompt_ko': null,
      'audio_text': 'name',
      'choices': ['name', 'game', 'same', 'fame'],
    },
  ],
};

const completeJson = {
  'day_code': 'W01D1',
  'completed_at': '2026-12-11T12:00:00.000Z',
  'completed_local_date': '2026-12-11',
  'newly_completed': true,
  'next_day_code': 'W01D2',
  'streak': {'current': 2, 'longest': 2},
};
