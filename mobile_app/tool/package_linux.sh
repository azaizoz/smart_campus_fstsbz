#!/bin/bash
# Package the Linux release bundle as a portable tar.gz.
#
#   flutter build linux --release <prod dart-defines>
#   bash tool/package_linux.sh
#
# Output: dist/mon-campus-linux-x64.tar.gz
# libmpv (just_audio backend) is copied into the bundle when found
# on the build machine (/usr/lib64, or $LIBMPV_DIR); otherwise the
# target machine needs: sudo dnf install mpv-libs
set -euo pipefail
cd "$(dirname "$0")/.."
BUNDLE=build/linux/x64/release/bundle
if [ ! -x "$BUNDLE/mon_campus" ]; then
  echo "No Linux bundle. Build first: flutter build linux --release" >&2
  exit 1
fi

# Bundle libmpv + its small deps. Fedora does not install libmpv by
# default and media_kit_libs_linux bundles nothing, so when it is not
# on the build machine, download the Fedora RPMs (no sudo) and
# extract them: the tar.gz must play music/YouTube on stock Fedora.
MPV_LIBS="libmpv.so.2.5.0 libmujs.so.0.1 liblua-5.1.so libvapoursynth.so.0 libvapoursynth.so.0.1.0 libvapoursynth-script.so.0 libvapoursynth-script.so.0.0.0 libXpresent.so.1 libXpresent.so.1.0.0"
if [ ! -e /usr/lib64/libmpv.so.2.5.0 ] && [ -z "${LIBMPV_DIR:-}" ] && command -v dnf >/dev/null; then
  TMP_MPV="$(mktemp -d)"
  (cd "$TMP_MPV" && timeout 180 dnf download --skip-unavailable --arch=x86_64 \
      mpv-libs mujs compat-lua-libs vapoursynth-libs libXpresent >/dev/null 2>&1) || true
  mkdir -p "$TMP_MPV/x"
  for rpm in "$TMP_MPV"/*x86_64.rpm; do
    [ -f "$rpm" ] && rpm2cpio "$rpm" | (cd "$TMP_MPV/x" && cpio -idmu --quiet) || true
  done
  if [ -e "$TMP_MPV/x/usr/lib64/libmpv.so.2.5.0" ]; then
    LIBMPV_DIR="$TMP_MPV/x/usr/lib64"
    echo "libmpv fetched from Fedora RPMs (no sudo)"
  fi
fi
for lib in $MPV_LIBS; do
  for dir in "${LIBMPV_DIR:-}" /usr/lib64; do
    if [ -n "$dir" ] && [ -e "$dir/$lib" ]; then
      cp -L "$dir/$lib" "$BUNDLE/lib/$lib"
      break
    fi
  done
done
if [ -e "$BUNDLE/lib/libmpv.so.2.5.0" ]; then
  ln -sf libmpv.so.2.5.0 "$BUNDLE/lib/libmpv.so.2"
  echo "libmpv bundled into the tar.gz"
else
  echo "WARNING: libmpv not found here; target needs: sudo dnf install mpv-libs" >&2
fi

cat > "$BUNDLE/mon-campus.sh" <<'LAUNCH'
#!/bin/bash
# Mon Campus Linux launcher (keeps bundled libmpv discoverable).
DIR="$(cd "$(dirname "$0")" && pwd)"
export LD_LIBRARY_PATH="$DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
# mpv file cache needs a writable cache dir (mkv: Failed to create file cache)
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache/mon-campus}"
mkdir -p "$XDG_CACHE_HOME/mpv" 2>/dev/null || true
exec "$DIR/mon_campus" "$@"
LAUNCH
chmod +x "$BUNDLE/mon-campus.sh"

cat > "$BUNDLE/README-LINUX.txt" <<'README'
Mon Campus — Linux (Fedora) v1
==============================

Lancer / تشغيل :
  ./mon-campus.sh
  ./mon-campus.sh /timetable     (ouvrir directement un écran)

Prérequis système (une fois) :
  sudo dnf install mpv-libs      (audio musique/YouTube/ambiance;
                                  déjà inclus dans ce tar.gz si présent
                                  dans lib/libmpv.so.2)
  # Le reste (GTK3) est présent sur Fedora KDE/GNOME.

Connexion : même compte que l'app Android. Sur Linux, la session est
gardée dans KDE Wallet / le trousseau système (libsecret), sinon
dans ~/.config/mon-campus/session.json (0600).

Différences desktop v1 :
  - Pas de scan caméra : présence par code FACNA saisi à la main.
  - Pas de push : boîte de notifications dans l'app (polling 60 s).
  - Pas de widgets écran d'accueil, pas de micro assistant.
  - PDF des cours : ouvert dans le lecteur système (Okular/Evince).
  - Musique locale : dossier choisi sur le PC (scan récursif).
  - Fenêtre >= 820 px : barre latérale ; en dessous : layout mobile.

Installer l'icône dans le menu (optionnel) :
  mkdir -p ~/.local/share/applications ~/.local/share/icons
  cp mon-campus.png ~/.local/share/icons/
  sed "s|^Exec=.*|Exec=$PWD/mon-campus.sh|" mon-campus.desktop \
    > ~/.local/share/applications/mon-campus.desktop
README

mkdir -p dist
tar -czf dist/mon-campus-linux-x64.tar.gz \
  --transform 's,^bundle,mon-campus-linux,' \
  -C build/linux/x64/release bundle
echo "dist/mon-campus-linux-x64.tar.gz"
du -h dist/mon-campus-linux-x64.tar.gz
du -sh "$BUNDLE"
