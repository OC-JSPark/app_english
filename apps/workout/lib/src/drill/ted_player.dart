import 'dart:async';

import 'package:factory_ui/factory_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

/// TED(YouTube) 플레이어 래퍼(PRD 2.7).
///
/// - 재생 중에는 플레이어를 가리거나 숨기지 않는다(YouTube 정책). 이 위젯은 항상 영상 영역을 그린다.
/// - 스크립트 원문은 표시하지 않는다. 자막(cc)만 켜고 끈다.
/// - [youtubeId]가 없거나 임베드가 실패하면 [YouTube에서 열기] 대체 버튼.
class TedVideo extends StatefulWidget {
  const TedVideo({
    super.key,
    required this.youtubeId,
    this.captionLanguage,
    this.onController,
    this.onPosition,
    this.small = false,
  });

  final String? youtubeId;

  /// 'ko' | 'en' | null(자막 끔)
  final String? captionLanguage;

  /// 컨트롤러가 준비되면 알려 준다(구간 재생·속도 조절에 사용)
  final ValueChanged<TedController>? onController;

  /// 재생 위치(ms)가 바뀔 때(시청 구간 기록)
  final void Function(int ms, bool playing)? onPosition;

  /// 작은 플레이어(S13 원음 확인)
  final bool small;

  @override
  State<TedVideo> createState() => _TedVideoState();
}

class _TedVideoState extends State<TedVideo> {
  YoutubePlayerController? _yt;
  StreamSubscription<YoutubeVideoState>? _sub;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  void _init() {
    final id = widget.youtubeId;
    if (id == null || id.isEmpty) return;
    final yt = YoutubePlayerController(
      params: YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: !widget.small,
        enableCaption: widget.captionLanguage != null,
        captionLanguage: widget.captionLanguage ?? 'en',
        strictRelatedVideos: true,
        playsInline: true,
      ),
      onWebResourceError: (_) {
        if (mounted) setState(() => _failed = true);
      },
    );
    // 에뮬레이터·일부 기기의 WebView는 사용자가 영상을 한 번 누르기 전까지 IFrame API가 준비되지 않아
    // 30초 뒤 TimeoutException이 난다. 플레이어는 그 뒤에도(사용자가 누르면) 정상 동작하므로 에러만 삼킨다.
    yt.cueVideoById(videoId: id).catchError((Object e) => debugPrint('TED 영상 준비 지연: $e'));
    _sub = yt.videoStateStream.listen((s) {
      final playing = yt.value.playerState == PlayerState.playing;
      widget.onPosition?.call(s.position.inMilliseconds, playing);
    });
    _yt = yt;
    // initState/didUpdateWidget(빌드 중)에서 부모가 setState 할 수 있도록 프레임이 끝난 뒤 알린다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(_yt, yt)) widget.onController?.call(TedController._(yt));
    });
  }

  @override
  void didUpdateWidget(TedVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.captionLanguage != widget.captionLanguage && _yt != null) {
      // 자막 설정은 플레이어 생성 값이라 새로 만든다.
      _dispose();
      _init();
    }
  }

  void _dispose() {
    unawaited(_sub?.cancel());
    unawaited(_yt?.close());
    _sub = null;
    _yt = null;
  }

  @override
  void dispose() {
    _dispose();
    super.dispose();
  }

  Future<void> _openExternal() async {
    final id = widget.youtubeId;
    if (id == null) return;
    await launchUrl(
      Uri.parse('https://www.youtube.com/watch?v=$id'),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_yt == null || _failed) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.youtubeId == null ? '영상 준비 중이에요' : '영상을 불러오지 못했어요'),
              if (widget.youtubeId != null)
                TextButton.icon(
                  onPressed: _openExternal,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('YouTube에서 열기'),
                ),
            ],
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: YoutubePlayer(controller: _yt!, aspectRatio: 16 / 9),
    );
  }
}

/// 구간 재생 등 화면에서 쓰는 최소 조작
class TedController {
  TedController._(this._yt);
  final YoutubePlayerController _yt;

  /// [startMs]–[endMs] 구간을 재생하고 끝에서 멈춘다. 재생이 끝나면 완료된다.
  Future<void> playSegment(int startMs, int endMs, {double rate = 1.0}) async {
    await _yt.setPlaybackRate(rate);
    await _yt.seekTo(seconds: startMs / 1000, allowSeekAhead: true);
    await _yt.playVideo();
    final done = Completer<void>();
    late StreamSubscription<YoutubeVideoState> sub;
    sub = _yt.videoStateStream.listen((s) {
      if (s.position.inMilliseconds >= endMs && !done.isCompleted) {
        done.complete();
      }
    });
    final expected = Duration(milliseconds: ((endMs - startMs) / rate).round() + 3000);
    await done.future.timeout(expected, onTimeout: () {});
    await sub.cancel();
    await _yt.pauseVideo();
  }

  Future<void> seekTo(int ms) => _yt.seekTo(seconds: ms / 1000, allowSeekAhead: true);
  Future<void> play() => _yt.playVideo();
  Future<void> pause() => _yt.pauseVideo();
}

/// ms → "mm:ss"
String formatMs(int ms) {
  final s = ms ~/ 1000;
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}
