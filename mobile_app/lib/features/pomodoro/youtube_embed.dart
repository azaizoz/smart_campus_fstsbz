import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';
import 'package:youtube_player/youtube_player.dart';

/// Official YouTube IFrame player session (Android + Windows only;
/// Linux keeps its previous yt-dlp path untouched, guarded by
/// `useOfficialYouTubePlayer` in core/platform.dart).
///
/// Android uses the `youtube_player` package (official IFrame API
/// in a native WebView, app id sent as origin). Windows serves the
/// same IFrame API page from a loopback-only HTTP server into
/// WebView2, so YouTube sees a real http://localhost origin
/// (embedding from data:/file: origins is rejected, error 153).
///
/// Playback only ever happens while the player is visible in
/// Focus: leaving the page, switching tab or locking the screen
/// pauses it, position is kept, and returning never auto-resumes
/// (approved preview mon-campus-youtube-api-preview).
class YoutubeEmbedSession extends ChangeNotifier {
  YoutubeEmbedSession._() {
    if (Platform.isAndroid || Platform.isIOS) {
      _android = YoutubePlayerController(
        onLoadError: (_) => markLoadError(),
      );
      _android!.listen((value) {
        ready = value.isReady;
        final wasPlaying = playing;
        playing = value.playerState == PlayerState.playing;
        if (value.playerState == PlayerState.ended) positionSeconds = 0;
        if (value.hasError) hasError = true;
        if (playing != wasPlaying || value.hasError) notifyListeners();
      });
      _android!.videoStateStream.listen((state) {
        positionSeconds = state.position.inMilliseconds / 1000;
      });
    }
  }
  static final YoutubeEmbedSession instance = YoutubeEmbedSession._();

  String? videoId;
  String title = '';
  bool playing = false;
  bool ready = false;
  bool hasError = false;
  double positionSeconds = 0;

  YoutubePlayerController? _android;
  WebviewController? _windows;
  StreamSubscription<dynamic>? _windowsSub;
  HttpServer? _server;
  int? _port;
  bool _pendingAutoplay = false;
  double _pendingStart = 0;

  bool get hasVideo => videoId != null;
  YoutubePlayerController? get androidController => _android;

  Future<String> _ensureServer() async {
    if (_server == null) {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _port = _server!.port;
      _server!.listen((request) {
        request.response
          ..headers.contentType = ContentType.html
          ..write(_playerHtml)
          ..close();
      });
    }
    return 'http://localhost:$_port/';
  }

  void attachWindows(WebviewController controller) {
    _windows = controller;
    _windowsSub?.cancel();
    _windowsSub = controller.webMessage.listen((message) {
      if (message is! Map) return;
      final kind = message['kind']?.toString();
      if (kind == 'ready') {
        ready = true;
        hasError = false;
        final id = videoId;
        if (id != null) _loadWindows(id, _pendingStart, _pendingAutoplay);
        notifyListeners();
      } else if (kind == 'state') {
        final state = (message['state'] as num?)?.toInt() ?? -1;
        positionSeconds =
            (message['position'] as num?)?.toDouble() ?? positionSeconds;
        final wasPlaying = playing;
        playing = state == 1;
        if (state == 0) positionSeconds = 0;
        if (playing != wasPlaying || state == 0) notifyListeners();
      } else if (kind == 'error') {
        markLoadError();
      }
    });
  }

  void detachWindows(WebviewController controller) {
    if (_windows == controller) {
      _windows = null;
      ready = false;
      playing = false;
      _windowsSub?.cancel();
      _windowsSub = null;
    }
  }

  void _loadWindows(String id, double start, bool autoplay) {
    _windows?.executeScript(
        "loadVideo('${id.replaceAll("'", '')}', $start, ${autoplay ? 1 : 0});");
  }

  /// Selects [id] in the official player. Tapping a list row plays
  /// it; re-selecting the same video toggles play/pause instead of
  /// restarting it.
  void load(String id, {required String videoTitle, bool autoplay = true}) {
    if (videoId == id && !hasError && (ready || _android != null)) {
      toggle();
      return;
    }
    videoId = id;
    title = videoTitle;
    hasError = false;
    playing = false;
    positionSeconds = 0;
    _pendingAutoplay = autoplay;
    _pendingStart = 0;
    final android = _android;
    if (android != null) {
      if (autoplay) {
        android.loadVideoById(videoId: id);
      } else {
        android.cueVideoById(videoId: id);
      }
    } else if (ready) {
      _loadWindows(id, 0, autoplay);
    }
    notifyListeners();
  }

  void play() {
    _pendingAutoplay = true;
    _android?.playVideo();
    _windows?.executeScript('playVideo();');
  }

  /// Pauses and keeps the position. Safe to call when nothing is
  /// loaded (Linux path, no video yet).
  void pause() {
    _pendingAutoplay = false;
    if (playing) playing = false;
    _android?.pauseVideo();
    _windows?.executeScript('pauseVideo();');
    notifyListeners();
  }

  void toggle() => playing ? pause() : play();

  void markLoadError() {
    hasError = true;
    playing = false;
    notifyListeners();
  }
}

const _playerHtml = r'''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
  html,body{margin:0;padding:0;background:#000;height:100%;overflow:hidden}
  #player{position:absolute;inset:0;width:100%;height:100%}
</style>
<script src="https://www.youtube.com/iframe_api"></script>
</head>
<body>
<div id="player"></div>
<script>
var player = null;
var apiReady = false;
var pending = null;
function send(kind, state, position) {
  if (window.chrome && window.chrome.webview) {
    window.chrome.webview.postMessage({kind: kind, state: state, position: position});
  }
}
function onYouTubeIframeAPIReady() {
  player = new YT.Player('player', {
    width: '100%', height: '100%',
    playerVars: {controls: 1, rel: 0, playsinline: 1, origin: location.origin},
    events: {
      onReady: function() {
        apiReady = true;
        send('ready');
        if (pending) { var p = pending; pending = null; loadVideo(p[0], p[1], p[2]); }
        setInterval(function() {
          if (player && player.getPlayerState && player.getPlayerState() === 1) {
            send('state', 1, player.getCurrentTime() || 0);
          }
        }, 1000);
      },
      onStateChange: function(e) {
        send('state', e.data,
             (player.getCurrentTime && player.getCurrentTime()) || 0);
      },
      onError: function(e) { send('error', e.data); }
    }
  });
}
function loadVideo(id, start, autoplay) {
  if (!apiReady || !player) { pending = [id, start, autoplay]; return; }
  if (autoplay) { player.loadVideoById({videoId: id, startSeconds: start || 0}); }
  else { player.cueVideoById({videoId: id, startSeconds: start || 0}); }
}
function playVideo() { if (player && player.playVideo) player.playVideo(); }
function pauseVideo() { if (player && player.pauseVideo) player.pauseVideo(); }
</script>
</body>
</html>
''';

/// The official player, fully visible, 16/9. Shown only on
/// Android/Windows; the caller guards Linux out.
class YoutubeEmbedPlayer extends StatefulWidget {
  const YoutubeEmbedPlayer({super.key});

  @override
  State<YoutubeEmbedPlayer> createState() => _YoutubeEmbedPlayerState();
}

class _YoutubeEmbedPlayerState extends State<YoutubeEmbedPlayer>
    with WidgetsBindingObserver {
  final YoutubeEmbedSession _session = YoutubeEmbedSession.instance;
  WebviewController? _windows;
  bool _windowsReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (Platform.isWindows) _initWindows();
  }

  Future<void> _initWindows() async {
    final controller = WebviewController();
    _windows = controller;
    try {
      await controller.initialize();
      _session.attachWindows(controller);
      await controller.loadUrl(await _session._ensureServer());
      if (mounted) setState(() => _windowsReady = true);
    } catch (_) {
      _session.markLoadError();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Leaving Focus: pause, keep position, never auto-resume.
    _session.pause();
    final windows = _windows;
    if (windows != null) {
      _session.detachWindows(windows);
      windows.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Lock screen / background: the official player must not keep
    // playing unseen (YouTube terms, approved preview).
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _session.pause();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: ColoredBox(
          color: Colors.black,
          child: Platform.isWindows
              ? (_windowsReady && _windows != null
                  ? Webview(_windows!)
                  : const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ))
              : YoutubePlayer(controller: _session.androidController!),
        ),
      ),
    );
  }
}
