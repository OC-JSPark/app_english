import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../brand.dart';
import '../common/common.dart';
import '../data/data.dart';

/// S01 스플래시: 로그인 상태·설정을 불러오는 동안. 설정을 못 불러오면 다시 시도/로그아웃.
class SplashPage extends ConsumerWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final user = auth.value;
    final settings = user == null ? null : ref.watch(workoutSettingsProvider);
    final error = auth.hasError && !auth.hasValue ? auth.error : (settings?.hasError ?? false) ? settings!.error : null;
    return Scaffold(
      body: Center(
        child: error == null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.record_voice_over, size: 72, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: AppSpacing.md),
                  Text(workoutBrand.name, style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: AppSpacing.lg),
                  const CircularProgressIndicator(),
                ],
              )
            : EmptyState(
                icon: Icons.cloud_off,
                title: '연결하지 못했어요',
                message: errorMessage(error),
                action: Column(
                  children: [
                    FilledButton(
                      onPressed: () {
                        if (user == null) {
                          ref.invalidate(authControllerProvider);
                        } else {
                          ref.invalidate(workoutSettingsProvider);
                        }
                      },
                      child: const Text('다시 시도'),
                    ),
                    if (user != null)
                      TextButton(
                        onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
                        child: const Text('로그아웃'),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// S02 웰컴
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Icon(Icons.record_voice_over, size: 80, color: theme.colorScheme.primary),
              const SizedBox(height: AppSpacing.lg),
              Text('말이 먼저 나오는\n24주 영어 회화', style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: AppSpacing.lg),
              for (final line in const ['미 육군식 집중 학습법', '24주 일상 회화', '하루 2시간'])
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, color: theme.colorScheme.primary),
                      const SizedBox(width: AppSpacing.sm),
                      Text(line, style: theme.textTheme.titleMedium),
                    ],
                  ),
                ),
              const Spacer(flex: 2),
              FilledButton(
                key: const ValueKey('welcome-signup'),
                onPressed: () => context.push('/signup'),
                child: const Text('이메일로 시작하기'),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton(
                key: const ValueKey('welcome-login'),
                onPressed: () => context.push('/login'),
                child: const Text('이미 계정이 있어요'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

String? validateEmail(String v) =>
    v.isEmpty ? null : (_emailRe.hasMatch(v.trim()) ? null : '이메일 형식이 아니에요');

/// 8자 이상, 영문+숫자 (PRD S03)
String? validatePassword(String v) {
  if (v.isEmpty) return null;
  if (v.length < 8) return '8자 이상 입력해 주세요';
  if (!RegExp('[A-Za-z]').hasMatch(v) || !RegExp('[0-9]').hasMatch(v)) return '영문과 숫자를 함께 써 주세요';
  return null;
}

/// S03 회원가입
class SignUpPage extends ConsumerStatefulWidget {
  const SignUpPage({super.key});

  @override
  ConsumerState<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends ConsumerState<SignUpPage> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  bool _agree = false;
  bool _obscure = true;
  String? _error;
  bool _duplicate = false;

  @override
  void dispose() {
    _email.dispose();
    _pw.dispose();
    _pw2.dispose();
    super.dispose();
  }

  bool get _valid =>
      _email.text.isNotEmpty &&
      validateEmail(_email.text) == null &&
      _pw.text.isNotEmpty &&
      validatePassword(_pw.text) == null &&
      _pw.text == _pw2.text &&
      _agree;

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _duplicate = false;
    });
    await ref.read(authControllerProvider.notifier).signUp(email: _email.text.trim(), password: _pw.text);
    final s = ref.read(authControllerProvider);
    if (!mounted || !s.hasError) return;
    final e = s.error!;
    setState(() {
      _duplicate = e is ServerFailure && e.statusCode == 409;
      _error = _duplicate ? '이미 가입된 이메일입니다' : errorMessage(e);
    });
  }

  @override
  Widget build(BuildContext context) {
    final loading = ref.watch(authControllerProvider).isLoading;
    return Scaffold(
      appBar: AppBar(title: const Text('회원가입')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          TextField(
            key: const ValueKey('signup-email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(labelText: '이메일', errorText: validateEmail(_email.text)),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey('signup-password'),
            controller: _pw,
            obscureText: _obscure,
            decoration: InputDecoration(
              labelText: '비밀번호 (8자 이상, 영문+숫자)',
              errorText: validatePassword(_pw.text),
              suffixIcon: IconButton(
                tooltip: _obscure ? '비밀번호 보기' : '비밀번호 숨기기',
                icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey('signup-password2'),
            controller: _pw2,
            obscureText: _obscure,
            decoration: InputDecoration(
              labelText: '비밀번호 확인',
              errorText: _pw2.text.isNotEmpty && _pw2.text != _pw.text ? '비밀번호가 같지 않아요' : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.md),
          CheckboxListTile(
            key: const ValueKey('signup-agree'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _agree,
            onChanged: (v) => setState(() => _agree = v ?? false),
            title: const Text('(필수) 이용약관 및 개인정보 수집·이용에 동의합니다'),
            subtitle: privacyPolicyUrl.isEmpty
                ? const Text('개인정보처리방침: 준비 중')
                : InkWell(
                    onTap: () => openExternal(context, privacyPolicyUrl),
                    child: const Text('개인정보처리방침 보기', style: TextStyle(decoration: TextDecoration.underline)),
                  ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_duplicate)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(onPressed: () => context.pushReplacement('/login'), child: const Text('로그인으로')),
              ),
          ],
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            key: const ValueKey('signup-submit'),
            label: '가입하기',
            isLoading: loading,
            onPressed: _valid ? _submit : null,
          ),
        ],
      ),
    );
  }
}

/// S04 로그인
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    await ref.read(authControllerProvider.notifier).signIn(email: _email.text.trim(), password: _pw.text);
    final s = ref.read(authControllerProvider);
    if (!mounted || !s.hasError) return;
    final e = s.error!;
    setState(() {
      _error = switch (e) {
        UnauthorizedFailure() => '이메일 또는 비밀번호가 올바르지 않습니다',
        ServerFailure(statusCode: 401) => '이메일 또는 비밀번호가 올바르지 않습니다',
        ServerFailure(statusCode: 429) => '잠시 후 다시 시도해 주세요',
        _ => errorMessage(e),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final loading = ref.watch(authControllerProvider).isLoading;
    final valid = _email.text.trim().isNotEmpty && _pw.text.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('로그인')),
      body: AutofillGroup(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            TextField(
              key: const ValueKey('login-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: '이메일'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const ValueKey('login-password'),
              controller: _pw,
              obscureText: _obscure,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: '비밀번호',
                suffixIcon: IconButton(
                  tooltip: _obscure ? '비밀번호 보기' : '비밀번호 숨기기',
                  icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => valid ? _submit() : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _error!,
                key: const ValueKey('login-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            AppButton(key: const ValueKey('login-submit'), label: '로그인', isLoading: loading, onPressed: valid ? _submit : null),
            const SizedBox(height: AppSpacing.sm),
            TextButton(onPressed: () => context.pushReplacement('/signup'), child: const Text('회원가입')),
          ],
        ),
      ),
    );
  }
}

/// 로그인 직후 못 보낸 녹음 메타데이터 재전송
Future<void> syncPendingRecordings(WidgetRef ref) async {
  final uid = ref.read(authControllerProvider).value?.id;
  if (uid == null) return;
  try {
    await ref.read(recordingSyncProvider).syncPending(userId: uid);
  } catch (_) {}
}

/// 설정 저장 등에서 쓰는 AppFailure 메시지
String failureText(Object e) => e is AppFailure ? e.message : '$e';
