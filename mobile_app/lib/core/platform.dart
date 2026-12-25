import 'dart:io' show Platform;

/// Linux desktop (Fedora) build. Firebase, FCM, the camera scanner,
/// home-screen widgets, the Android media session and the microphone
/// have no Linux implementation: those surfaces are replaced or
/// hidden on desktop instead of failing (see
/// docs in mon-campus-concepts/18-linux-fedora-plan.md).
bool get isLinuxDesktop => Platform.isLinux;
bool get isWindowsDesktop => Platform.isWindows;

/// Any desktop platform (window is resizable, sidebar layout applies
/// by width, not by platform).
bool get isDesktop => Platform.isLinux || Platform.isWindows;

/// Official YouTube IFrame player (approved preview
/// mon-campus-youtube-api-preview, 2026-12-24): Android and
/// Windows play YouTube only in the visible official player, so
/// the app can be handed to the faculty without YouTube-terms
/// risk. Linux is deliberately untouched for now (user order
/// 2026-12-24: start with Android + Windows, do not touch Linux)
/// and keeps its previous yt-dlp path.
/// Test seam: widget tests run on Linux, where the official
/// player (and its sticky timer strip) would never render.
bool? officialYouTubePlayerOverrideForTest;

bool get useOfficialYouTubePlayer =>
    officialYouTubePlayerOverrideForTest ?? !Platform.isLinux;

/// Linux audio (just_audio on libmpv) availability, set in main().
/// False when libmpv is missing (`sudo dnf install mpv-libs` on
/// Fedora): the app still runs, music playback fails friendly.
bool linuxAudioAvailable = true;
