import 'package:factory_core/factory_core.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// 빌드 시 주입되는 공개 링크(`--dart-define-from-file=.env`). 비어 있으면 "준비 중".
const privacyPolicyUrl = String.fromEnvironment('PRIVACY_POLICY_URL');
const accountDeletionUrl = String.fromEnvironment('ACCOUNT_DELETION_URL');

/// 에러를 사용자에게 보여 줄 한국어 문장으로
String errorMessage(Object error) => switch (error) {
      final AppFailure f => f.message,
      _ => '알 수 없는 오류가 발생했어요.',
    };

/// 서버 에러 코드(예: DAY_LOCKED)
String? errorCode(Object error) => error is ServerFailure ? error.code : null;

/// AsyncValue를 로딩/에러/데이터 화면으로 나눈다. 다시 불러오는 동안에는 이전 데이터를 그대로 보여 준다.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({
    super.key,
    required this.value,
    required this.data,
    this.onRetry,
    this.loadingMessage,
  });

  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final VoidCallback? onRetry;
  final String? loadingMessage;

  @override
  Widget build(BuildContext context) {
    final v = value;
    if (v.hasValue) return data(v.requireValue);
    if (v.hasError) return ErrorView(message: errorMessage(v.error!), onRetry: onRetry);
    return LoadingView(message: loadingMessage);
  }
}

/// 짧은 안내 스낵바
void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 외부 브라우저로 링크 열기. 실패하면 스낵바.
Future<void> openExternal(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)
      .catchError((_) => false);
  if (!ok && context.mounted) showSnack(context, '링크를 열지 못했어요.');
}

/// 오늘 날짜(로컬, 시간 제외)
DateTime today() => Formatters.dateOnly(DateTime.now());

/// 'YYYY-MM-DD' → DateTime(로컬)
DateTime? parseYmd(String s) {
  final d = DateTime.tryParse(s);
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

/// 페이즈 코드 → 짧은 이름
String phaseShortName(String code) => switch (code) {
      'P1' => '생존 회화 기초',
      'P2' => '생활 회화 확장',
      'P3' => '의견·업무 회화',
      _ => code,
    };

/// 본문 최대 폭과 좌우 여백을 맞춘 스크롤 영역
class PagePadding extends StatelessWidget {
  const PagePadding({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: child,
      );
}
