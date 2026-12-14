import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../session/step_meta.dart';

/// S05–S07 온보딩 3단계
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  int _step = 0;
  final _nickname = TextEditingController();
  SubtitlePref _subtitle = SubtitlePref.auto;
  double _rate = 1.0;
  bool _saving = false;

  @override
  void dispose() {
    _nickname.dispose();
    super.dispose();
  }

  bool get _nicknameOk {
    final n = _nickname.text.trim();
    return n.length >= 2 && n.length <= 12;
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    try {
      final current = ref.read(workoutSettingsProvider).value ?? const WorkoutSettings();
      await ref.read(workoutSettingsProvider.notifier).save(current.copyWith(
            nickname: _nickname.text.trim(),
            subtitlePref: _subtitle,
            ttsRate: _rate,
            onboarded: true,
          ));
      // 라우터 redirect가 홈으로 보낸다(스택 초기화)
      if (mounted) context.go('/home');
    } catch (e) {
      if (mounted) showSnack(context, '저장하지 못했어요. ${errorMessage(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StepFormScaffold(
      stepCount: 3,
      currentStep: _step,
      onBack: _step == 0 ? null : () => setState(() => _step--),
      ctaLabel: _step < 2 ? '다음' : '학습 시작하기',
      isLoading: _saving,
      ctaKey: ValueKey(_step < 2 ? 'onboarding-next' : 'onboarding-finish'),
      onNext: _step < 2 ? () => setState(() => _step++) : (_nicknameOk ? _finish : null),
      body: switch (_step) {
        0 => const MethodIntro(),
        1 => const RoutineIntro(),
        _ => _settingsForm(context),
      },
    );
  }

  Widget _settingsForm(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Text('기본 설정', style: theme.textTheme.headlineSmall),
        const SizedBox(height: AppSpacing.lg),
        TextField(
          key: const ValueKey('onboarding-nickname'),
          controller: _nickname,
          maxLength: 12,
          decoration: InputDecoration(
            labelText: '닉네임 (2–12자, 필수)',
            errorText: _nickname.text.isNotEmpty && !_nicknameOk ? '2–12자로 정해 주세요' : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.md),
        Text('TED 자막 기본값', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        SegmentedButton<SubtitlePref>(
          segments: const [
            ButtonSegment(value: SubtitlePref.auto, label: Text('페이즈별 자동')),
            ButtonSegment(value: SubtitlePref.en, label: Text('항상 영어')),
            ButtonSegment(value: SubtitlePref.off, label: Text('항상 끔')),
          ],
          selected: {_subtitle},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _subtitle = v.first),
        ),
        const SizedBox(height: AppSpacing.md),
        Text('TTS 속도', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        SegmentedButton<double>(
          segments: const [
            ButtonSegment(value: 0.75, label: Text('0.75× 천천히')),
            ButtonSegment(value: 1.0, label: Text('1.0× 보통')),
          ],
          selected: {_rate},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _rate = v.first),
        ),
        const SizedBox(height: AppSpacing.md),
        Text('마이크 권한은 처음 녹음할 때 물어봐요.', style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// S05 내용: Army Method와 24주 목표 (학습 방법 다시 보기에서도 사용)
class MethodIntro extends StatelessWidget {
  const MethodIntro({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Text('Army Method로\n24주 동안 말하기', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: AppSpacing.md),
        for (final (icon, text) in const [
          (Icons.hearing, '말하기 우선: 소리를 먼저 듣고 따라 말한 뒤 글자를 봐요'),
          (Icons.forum_outlined, '대화문을 통째로 외워 상대역과 바로 써 봐요'),
          (Icons.repeat, '패턴을 생각하지 않아도 나올 때까지 과잉 반복해요'),
          (Icons.mic_none, '매주 녹음으로 말하기를 점검해요'),
        ])
          ListTile(contentPadding: EdgeInsets.zero, leading: Icon(icon, color: theme.colorScheme.primary), title: Text(text)),
        const SizedBox(height: AppSpacing.md),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('24주 목표', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              const Text('익숙한 일상·업무 상황에서 3–5분 대화를 이어 갈 수 있다 (CEFR A2+ ~ B1 진입).'),
              const SizedBox(height: AppSpacing.sm),
              const Text('• P1 (1–8주) 생존 회화: 자기소개·일과·약속을 짧게 말하기'),
              const Text('• P2 (9–16주) 생활 회화: 주문·쇼핑·길 찾기·예약 대화 끝까지 해내기'),
              const Text('• P3 (17–24주) 의견·업무: 회의에서 의견 말하기, 일정 조율'),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          '원래 Army Method는 원어민 교관과 주 15–17시간 하는 집중 과정이에요. 이 앱은 하루 2시간 독학이라 목표는 '
          '‘유창함’이 아니라 ‘기초 일상 회화를 혼자 해내는 수준’이에요.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// S06 내용: 하루·주 구조
class RoutineIntro extends StatelessWidget {
  const RoutineIntro({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Text('하루 3단계 14스텝', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: AppSpacing.md),
        for (final s in stages)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: AppCard(
              child: Row(
                children: [
                  CircleAvatar(child: Text('${s.number}')),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${s.title} · ${s.minutes}분', style: theme.textTheme.titleSmall),
                        Text(s.steps.map((k) => k.title).join(' → '), style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        Text('한 주의 흐름', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        const Text('Day 1–4 대화문 줄을 쌓아 외우기 → Day 5 전체 완성 → Day 6 말하기 점검 → Day 7 휴식'),
        const SizedBox(height: AppSpacing.md),
        Card(
          color: theme.colorScheme.secondaryContainer,
          child: const ListTile(
            leading: Icon(Icons.phone_android),
            title: Text('녹음은 기기에만 저장돼요'),
            subtitle: Text('서버에는 녹음 길이·자기 판정 같은 정보만 보내요. 앱을 지우면 녹음도 사라져요.'),
          ),
        ),
      ],
    );
  }
}

/// 학습 방법 다시 보기(프로필)
class GuidePage extends StatelessWidget {
  const GuidePage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('학습 방법'),
          bottom: const TabBar(tabs: [Tab(text: 'Army Method'), Tab(text: '하루·주 구조')]),
        ),
        body: const TabBarView(children: [MethodIntro(), RoutineIntro()]),
      ),
    );
  }
}
