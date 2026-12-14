import 'dart:io';

import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/audio.dart';
import '../session/step_meta.dart';

/// S42 녹음 보관함 (기기 로컬)
///
/// - 녹음은 **이 기기에만** 있다. 서버에는 메타데이터만 가고 오디오는 올리지 않는다(PRD 3절·6.2).
/// - 목록은 로그인한 사용자의 녹음만(최신순), 날짜 + Week·Day로 묶고 각 줄에 스텝 이름을 보여 준다.
/// - 오디오 파일이 지워졌으면(기기 정리 등) "파일 없음"으로 표시하고 재생은 막는다. 삭제는 된다.

/// 녹음 한 개 + 오디오 파일이 실제로 있는지
class RecordingItem {
  const RecordingItem(this.recording, {required this.fileExists});
  final Recording recording;
  final bool fileExists;
}

/// 오디오 파일 존재 확인 (테스트에서 가짜로 바꾼다)
final recordingFileExistsProvider = Provider<Future<bool> Function(String path)>(
  (ref) => (path) async {
    if (path.isEmpty) return false;
    try {
      return await File(path).exists();
    } catch (_) {
      return false;
    }
  },
);

/// 로그인한 사용자의 기기 녹음 목록 (최신순). 로그아웃 상태면 빈 목록.
final myRecordingsProvider = FutureProvider.autoDispose<List<RecordingItem>>((ref) async {
  final store = ref.watch(recordingStoreProvider);
  final exists = ref.watch(recordingFileExistsProvider);
  final uid = await ref.watch(authControllerProvider.selectAsync((u) => u?.id));
  if (uid == null) return const [];
  final list = await store.list(userId: uid);
  return [
    for (final r in list) RecordingItem(r, fileExists: await exists(r.filePath)),
  ];
});

/// 칩 필터 (PRD S42)
enum RecordingFilter {
  all('all', '전체'),
  today('today', '오늘'),
  dialogue('dialogue', '대화문'),
  roleplay('roleplay', '롤플레이'),
  pattern('pattern', '패턴'),
  ted('ted', 'TED 쉐도잉'),
  retell('retell', '재구성'),
  fiveSentences('five', '5문장'),
  impromptu('impromptu', '즉흥'),
  readAloud('read_aloud', '낭독'),
  interview('interview', '인터뷰');

  const RecordingFilter(this.wire, this.label);

  /// 경로 쿼리 값 (`/recordings?filter=today`)
  final String wire;
  final String label;

  static RecordingFilter fromWire(String? v) =>
      values.firstWhere((f) => f.wire == v, orElse: () => RecordingFilter.all);

  /// [now]는 "오늘" 판정 기준(테스트용)
  bool matches(Recording r, DateTime now) => switch (this) {
        all => true,
        today => Formatters.dateOnly(r.createdAt.toLocal()) == Formatters.dateOnly(now),
        dialogue => r.step == StepKey.dialogueMimmem || (r.step == null && r.refType == SpeakingRefType.dialogue),
        roleplay =>
          r.step == StepKey.dialogueRoleplay || (r.step == null && r.refType == SpeakingRefType.dialogueRole),
        pattern => r.step == StepKey.patternDrill || r.step == StepKey.patternOverlearn,
        ted => r.step == StepKey.tedShadow,
        retell => r.step == StepKey.retell,
        fiveSentences => r.step == StepKey.fiveSentences,
        impromptu => r.step == StepKey.impromptu,
        readAloud => r.step == StepKey.writing,
        interview => r.context == RecordingContext.assessment || r.refType == SpeakingRefType.question,
      };
}

class RecordingsPage extends ConsumerStatefulWidget {
  const RecordingsPage({super.key, this.initialFilter = RecordingFilter.all});
  final RecordingFilter initialFilter;

  @override
  ConsumerState<RecordingsPage> createState() => _RecordingsPageState();
}

class _RecordingsPageState extends ConsumerState<RecordingsPage> {
  late RecordingFilter _filter = widget.initialFilter;
  String? _playingId;

  /// 스와이프로 지운 줄은 목록을 다시 불러오기 전에도 바로 빼야 한다(Dismissible 규칙)
  final Set<String> _removed = {};
  late final PlaybackService _playback = ref.read(playbackServiceProvider);

  @override
  void dispose() {
    if (_playingId != null) _playback.stop().catchError((_) {});
    super.dispose();
  }

  Future<void> _togglePlay(RecordingItem item) async {
    final r = item.recording;
    final playback = ref.read(playbackServiceProvider);
    if (_playingId == r.id) {
      setState(() => _playingId = null);
      await playback.stop().catchError((_) {});
      return;
    }
    if (!item.fileExists) {
      showSnack(context, '녹음 파일을 찾을 수 없어요.');
      return;
    }
    if (_playingId != null) await playback.stop().catchError((_) {});
    setState(() => _playingId = r.id);
    try {
      await playback.playFile(r.filePath);
    } catch (_) {
      if (mounted) showSnack(context, '재생하지 못했어요. 파일이 손상됐을 수 있어요.');
    } finally {
      if (mounted && _playingId == r.id) setState(() => _playingId = null);
    }
  }

  Future<bool> _confirmDelete() => showConfirmDialog(
        context: context,
        title: '이 녹음을 삭제할까요?',
        message: '이 기기에서 녹음 파일이 지워지고 되돌릴 수 없어요.',
        confirmLabel: '삭제',
        destructive: true,
      );

  Future<void> _delete(Recording r) async {
    if (_playingId == r.id) {
      await ref.read(playbackServiceProvider).stop().catchError((_) {});
      _playingId = null;
    }
    setState(() => _removed.add(r.id));
    try {
      await ref.read(recordingStoreProvider).delete(r.id);
      if (mounted) showSnack(context, '녹음을 삭제했어요.');
    } catch (_) {
      if (mounted) {
        setState(() => _removed.remove(r.id));
        showSnack(context, '삭제하지 못했어요. 다시 시도해 주세요.');
      }
    }
    ref.invalidate(myRecordingsProvider);
  }

  Future<void> _deleteWithConfirm(Recording r) async {
    if (await _confirmDelete()) await _delete(r);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(myRecordingsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('녹음 보관함')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _PrivacyNotice(),
          ChipFilterBar<RecordingFilter>(
            options: RecordingFilter.values,
            selected: _filter,
            labelOf: (f) => f.label,
            onSelected: (f) => setState(() => _filter = f),
          ),
          const SizedBox(height: AppSpacing.xs),
          Expanded(
            child: AsyncView(
              value: async,
              onRetry: () => ref.invalidate(myRecordingsProvider),
              data: (items) => _list(context, items),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, List<RecordingItem> all) {
    final now = DateTime.now();
    final items = [
      for (final i in all)
        if (!_removed.contains(i.recording.id) && _filter.matches(i.recording, now)) i,
    ];
    if (items.isEmpty) {
      final noneAtAll = all.where((i) => !_removed.contains(i.recording.id)).isEmpty;
      return ListView(
        children: [
          EmptyState(
            icon: Icons.mic_none,
            title: noneAtAll ? '아직 녹음이 없어요' : '이 조건에 맞는 녹음이 없어요',
            message: noneAtAll
                ? '학습 중에 녹음하면 여기에 모여요. 내 목소리를 다시 들으며 성장을 확인해 보세요.'
                : '다른 필터를 골라 보세요.',
          ),
        ],
      );
    }
    final groups = groupRecordings([for (final i in items) i.recording]);
    final byId = {for (final i in items) i.recording.id: i};
    return RefreshIndicator(
      onRefresh: () => ref.refresh(myRecordingsProvider.future),
      child: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        children: [
          for (final g in groups) ...[
            SectionHeader(title: g.title, subtitle: g.subtitle),
            for (final r in g.recordings) _tile(context, byId[r.id]!),
          ],
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, RecordingItem item) {
    final theme = Theme.of(context);
    final r = item.recording;
    final playing = _playingId == r.id;
    final tag = recordingTag(r);
    final local = r.createdAt.toLocal();
    final time = '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    return Dismissible(
      key: ValueKey('recording-${r.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: AppColors.danger,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      confirmDismiss: (_) => _confirmDelete(),
      onDismissed: (_) => _delete(r),
      child: ListTile(
        minTileHeight: 64,
        leading: CircleAvatar(
          child: Icon(item.fileExists ? Icons.graphic_eq : Icons.error_outline, size: 20),
        ),
        title: Text(recordingTitle(r), maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (tag != null) Text(tag, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              item.fileExists
                  ? '$time · ${formatClock(r.duration)}'
                  : '$time · 파일을 찾을 수 없어요',
              style: item.fileExists ? null : TextStyle(color: theme.colorScheme.error),
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: ValueKey('recording-play-${r.id}'),
              tooltip: playing ? '정지' : '재생',
              onPressed: item.fileExists ? () => _togglePlay(item) : null,
              icon: Icon(playing ? Icons.stop_circle_outlined : Icons.play_circle_outline),
            ),
            IconButton(
              key: ValueKey('recording-delete-${r.id}'),
              tooltip: '삭제',
              onPressed: () => _deleteWithConfirm(r),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivacyNotice extends StatelessWidget {
  const _PrivacyNotice();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xs),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline, size: 20, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              '녹음은 이 기기에만 저장됩니다. 앱을 삭제하면 함께 지워집니다.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// 녹음 묶음: 같은 날짜 + 같은 Day(또는 같은 점검)
class RecordingGroup {
  const RecordingGroup({required this.title, this.subtitle, required this.recordings});
  final String title;
  final String? subtitle;
  final List<Recording> recordings;
}

/// 최신순 녹음을 (로컬 날짜, Day) 묶음으로. 묶음 안의 순서는 입력 순서를 그대로 따른다.
List<RecordingGroup> groupRecordings(List<Recording> recordings) {
  final keys = <String>[];
  final map = <String, List<Recording>>{};
  for (final r in recordings) {
    final ymd = Formatters.ymd(Formatters.dateOnly(r.createdAt.toLocal()));
    final key = '$ymd|${r.dayCode ?? 'w${r.weekNo ?? '-'}-${r.context.wire}'}';
    if (!map.containsKey(key)) keys.add(key);
    (map[key] ??= []).add(r);
  }
  return [
    for (final k in keys)
      RecordingGroup(
        title: _dateLabel(map[k]!.first.createdAt.toLocal()),
        subtitle: dayLabel(map[k]!.first),
        recordings: map[k]!,
      ),
  ];
}

String _dateLabel(DateTime d) {
  const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  return '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')} (${weekdays[d.weekday - 1]})';
}

final _dayCodeRe = RegExp(r'^W(\d+)D(\d+)$');

/// "Week 1 · Day 2" / "Week 4 · 월간 평가". 알 수 없으면 null.
String? dayLabel(Recording r) {
  final m = _dayCodeRe.firstMatch(r.dayCode ?? '');
  final week = m != null ? int.parse(m.group(1)!) : r.weekNo;
  final day = m != null ? int.parse(m.group(2)!) : null;
  final parts = [
    if (week != null) 'Week $week',
    if (day != null) 'Day $day',
    if (r.step == null) _contextLabel(r.context),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

String _contextLabel(RecordingContext c) => switch (c) {
      RecordingContext.step => '학습',
      RecordingContext.weeklyCheck => '주간 말하기 점검',
      RecordingContext.assessment => '월간 평가',
    };

/// 줄 제목: "S3 대화문 Mim-Mem" / "주간 말하기 점검 · 대화문 암송"
String recordingTitle(Recording r) {
  final step = r.step;
  if (step != null) return '${step.label} ${step.title}';
  final what = switch (r.refType) {
    SpeakingRefType.dialogue => '대화문 암송',
    SpeakingRefType.dialogueRole => '롤플레이',
    SpeakingRefType.question => '인터뷰 답변',
    SpeakingRefType.segment => '기준 문장',
    _ => null,
  };
  return [_contextLabel(r.context), ?what].join(' · ');
}

/// 태그(단어·문장·역할·도전 회차). 없으면 null.
String? recordingTag(Recording r) {
  final meta = r.meta ?? const <String, dynamic>{};
  final parts = <String>[
    if (meta['role'] case final String role when role.isNotEmpty) '$role 역할',
    if (meta['attempt'] case final int a) '$a번째 도전',
    if (meta['kind'] == 'read_aloud') '낭독',
    if (r.textEn case final String t when t.trim().isNotEmpty) '“${t.trim().split('\n').first}”',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// 0:42 / 1:05
String formatClock(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}
