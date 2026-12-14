import 'dart:async';
import 'dart:io';

import 'package:factory_data/factory_data.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/audio.dart';

/// 추천 학습 자료(정적 링크, PRD S50)
const _resources = [
  ('BBC Learning English', 'https://www.bbc.co.uk/learningenglish'),
  ('VOA Learning English', 'https://learningenglish.voanews.com'),
  ('EngVid', 'https://www.engvid.com'),
  ('TED-Ed', 'https://ed.ted.com'),
];

/// S50 프로필 (탭 5)
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authControllerProvider).value;
    final settings = ref.watch(workoutSettingsProvider).value;
    final cd = ref.watch(homeProvider).value?.currentDay;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('프로필')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: AppCard(
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    child: Text(
                      (settings?.nickname?.isNotEmpty ?? false) ? settings!.nickname!.characters.first : '?',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(settings?.nickname ?? '닉네임 없음', style: theme.textTheme.titleLarge),
                        Text(user?.email ?? '', style: theme.textTheme.bodyMedium),
                        if (cd != null)
                          Text('지금 Week ${cd.weekNo} · Day ${cd.dayNo} · ${cd.unitTitle}', style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('설정'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings'),
          ),
          ListTile(
            leading: const Icon(Icons.school_outlined),
            title: const Text('학습 방법 다시 보기'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/guide'),
          ),
          ExpansionTile(
            leading: const Icon(Icons.public),
            title: const Text('추천 학습 자료'),
            children: [
              for (final (name, url) in _resources)
                ListTile(
                  title: Text(name),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => openExternal(context, url),
                ),
              const ListTile(
                title: Text('언어교환 앱'),
                subtitle: Text('Tandem, HelloTalk 같은 언어교환 앱에서 원어민과 대화해 보세요.'),
              ),
            ],
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('개인정보처리방침'),
            subtitle: privacyPolicyUrl.isEmpty ? const Text('준비 중') : null,
            trailing: privacyPolicyUrl.isEmpty ? null : const Icon(Icons.open_in_new, size: 18),
            onTap: privacyPolicyUrl.isEmpty ? null : () => openExternal(context, privacyPolicyUrl),
          ),
          if (accountDeletionUrl.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.help_outline),
              title: const Text('계정 삭제 안내'),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => openExternal(context, accountDeletionUrl),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('로그아웃'),
            onTap: () async {
              final ok = await showConfirmDialog(context: context, title: '로그아웃할까요?', confirmLabel: '로그아웃');
              if (ok) await ref.read(authControllerProvider.notifier).signOut();
            },
          ),
          ListTile(
            key: const ValueKey('delete-account'),
            leading: const Icon(Icons.person_remove_outlined, color: AppColors.danger),
            title: const Text('회원 탈퇴 (계정 삭제)', style: TextStyle(color: AppColors.danger)),
            onTap: user == null ? null : () => deleteAccountFlow(context, ref, user.email),
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }
}

/// 계정 삭제: 이메일 재입력 확인 → 서버 삭제 + 이 기기의 녹음 삭제 → 웰컴(라우터 redirect)
Future<void> deleteAccountFlow(BuildContext context, WidgetRef ref, String email) async {
  final ok = await showTypeToConfirmDialog(
    context: context,
    title: '계정을 삭제할까요?',
    message: '계정과 모든 학습 기록이 영구 삭제되고, 이 기기의 녹음도 함께 지워져요. '
        '되돌릴 수 없어요.\n확인을 위해 이메일($email)을 입력해 주세요.',
    expected: email,
    hint: email,
    confirmLabel: '영구 삭제',
  );
  if (!ok || !context.mounted) return;
  // 진행 표시 대화상자. 삭제에 성공하면 로그인 상태가 바뀌어 라우터가 화면 스택을 통째로 바꾸는 중이므로,
  // 그 와중에 pop()을 부르면 Navigator가 잠겨 있어 assertion 에러(빨간 화면)가 난다.
  // 그래서 route를 직접 들고 있다가 프레임이 끝난 뒤 아직 남아 있을 때만 지운다.
  final navigator = Navigator.of(context, rootNavigator: true);
  final progress = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(canPop: false, child: Center(child: CircularProgressIndicator())),
  );
  unawaited(navigator.push(progress));
  void closeProgress() {
    if (progress.isActive) progress.navigator?.removeRoute(progress);
  }

  try {
    await ref.read(workoutAccountServiceProvider).deleteAccount();
    WidgetsBinding.instance.addPostFrameCallback((_) => closeProgress());
  } catch (e) {
    closeProgress();
    if (context.mounted) showSnack(context, '계정을 삭제하지 못했어요. ${errorMessage(e)}');
  }
}

/// S51 설정
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool _saving = false;
  Future<(int count, int bytes)>? _usage;

  @override
  void initState() {
    super.initState();
    _usage = _computeUsage();
  }

  Future<(int, int)> _computeUsage() async {
    final uid = ref.read(authControllerProvider).value?.id;
    if (uid == null) return (0, 0);
    final list = await ref.read(recordingStoreProvider).list(userId: uid);
    var bytes = 0;
    for (final r in list) {
      try {
        bytes += await File(r.filePath).length();
      } catch (_) {}
    }
    return (list.length, bytes);
  }

  Future<void> _save(WorkoutSettings s) async {
    setState(() => _saving = true);
    try {
      await ref.read(workoutSettingsProvider.notifier).save(s);
      await ref.read(ttsServiceProvider).setRate(s.ttsRate);
    } catch (e) {
      if (mounted) showSnack(context, '저장하지 못했어요. ${errorMessage(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editNickname(WorkoutSettings s) async {
    final controller = TextEditingController(text: s.nickname ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('닉네임 수정'),
        content: TextField(controller: controller, maxLength: 12, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('저장')),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    if (value.length < 2) {
      if (mounted) showSnack(context, '닉네임은 2–12자로 정해 주세요.');
      return;
    }
    await _save(s.copyWith(nickname: value));
  }

  Future<void> _deleteRecordings() async {
    final ok = await showConfirmDialog(
      context: context,
      title: '모든 녹음을 삭제할까요?',
      message: '이 기기에 저장된 내 녹음 파일이 모두 지워져요.',
      confirmLabel: '삭제',
      destructive: true,
    );
    final uid = ref.read(authControllerProvider).value?.id;
    if (!ok || uid == null) return;
    final n = await ref.read(recordingStoreProvider).deleteAllForUser(uid);
    if (!mounted) return;
    showSnack(context, '녹음 $n개를 삭제했어요.');
    setState(() => _usage = _computeUsage());
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(workoutSettingsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('설정'),
        bottom: _saving ? const PreferredSize(preferredSize: Size.fromHeight(4), child: LinearProgressIndicator()) : null,
      ),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(workoutSettingsProvider),
        data: (s) => ListView(
          children: [
            ListTile(
              title: const Text('닉네임'),
              subtitle: Text(s.nickname ?? '-'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _editNickname(s),
            ),
            const SectionHeader(title: '학습'),
            _choice<SubtitlePref>(
              '자막 기본값 (TED 전체 듣기)',
              s.subtitlePref,
              const {
                SubtitlePref.auto: '페이즈별 자동',
                SubtitlePref.en: '항상 영어',
                SubtitlePref.off: '항상 끔',
              },
              (v) => _save(s.copyWith(subtitlePref: v)),
            ),
            _choice<double>('TTS 속도', s.ttsRate, {0.75: '0.75×', 1.0: '1.0×'},
                (v) => _save(s.copyWith(ttsRate: v))),
            _choice<double>('말할 시간(gap) 배율', s.gapFactor, {1.0: '1.0×', 1.5: '1.5×', 2.0: '2.0×'},
                (v) => _save(s.copyWith(gapFactor: v))),
            SwitchListTile(
              title: const Text('드릴 자동 모드 기본값'),
              subtitle: const Text('모델 → 말할 시간 → 다음 회차를 자동으로'),
              value: s.drillAuto,
              onChanged: (v) => _save(s.copyWith(drillAuto: v)),
            ),
            ListTile(
              title: const Text('대화문 음성 미리 듣기'),
              subtitle: const Text('A/B 역할은 서로 다른 음성(또는 높낮이)으로 읽어요'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => ref.read(ttsServiceProvider).speak('Hi, I am speaker A.', voice: TtsVoice.a),
                    child: const Text('A'),
                  ),
                  TextButton(
                    onPressed: () => ref.read(ttsServiceProvider).speak('Hello, I am speaker B.', voice: TtsVoice.b),
                    child: const Text('B'),
                  ),
                ],
              ),
            ),
            const SectionHeader(title: '녹음'),
            FutureBuilder<(int, int)>(
              future: _usage,
              builder: (context, snap) {
                final (n, bytes) = snap.data ?? (0, 0);
                return ListTile(
                  title: const Text('녹음 저장 공간'),
                  subtitle: Text(snap.hasData
                      ? '$n개 · ${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB\n녹음은 이 기기에만 저장돼요. 앱을 삭제하면 함께 지워져요.'
                      : '계산 중…'),
                  isThreeLine: true,
                  trailing: TextButton(
                    onPressed: n == 0 ? null : _deleteRecordings,
                    child: const Text('모두 삭제'),
                  ),
                );
              },
            ),
            const SectionHeader(title: '앱 정보'),
            const ListTile(title: Text('앱 버전'), subtitle: Text('0.1.0 (1)')),
          ],
        ),
      ),
    );
  }

  Widget _choice<T>(String title, T value, Map<T, String> options, ValueChanged<T> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<T>(
              segments: [for (final e in options.entries) ButtonSegment(value: e.key, label: Text(e.value))],
              selected: {if (options.containsKey(value)) value},
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              onSelectionChanged: (v) {
                if (v.isNotEmpty) onChanged(v.first);
              },
            ),
          ),
        ],
      ),
    );
  }
}
