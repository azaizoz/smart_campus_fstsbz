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

/// Linux audio (just_audio on libmpv) availability, set in main().
/// False when libmpv is missing (`sudo dnf install mpv-libs` on
/// Fedora): the app still runs, music playback fails friendly.
bool linuxAudioAvailable = true;
