#!/bin/sh
# Build FarChat.app (远聊) into a TrollStore-installable IPA.
# arm64 + iPhoneOS16.5 SDK, adhoc signed, HTTP(S) relay chat client.
set -eu
export LC_ALL=C TZ=UTC PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TOOLS=${MONEYBOOK_TOOLS:-/var/minis/shared/toolchains}
SDK=$TOOLS/ios-sdks/iPhoneOS16.5.sdk
BIN=$TOOLS/theos-linux/linux/iphone/bin
RT=$TOOLS/glibc231
LOADER=$RT/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1
LIBS=$BIN/../lib:$RT/lib/aarch64-linux-gnu:$RT/usr/lib/aarch64-linux-gnu

WORK=$(mktemp -d /tmp/farchat-build.XXXXXX)
DONE=0
finish() {
    rc=$?
    if [ "$DONE" != 1 ]; then echo "BUILD FAILED (exit $rc); work kept at $WORK" >&2; fi
    if [ "$DONE" = 1 ]; then rm -rf "$WORK"; fi
}
trap finish EXIT

run() { "$LOADER" --library-path "$LIBS" "$@"; }

mkdir -p "$WORK/obj" "$WORK/Payload/FarChat.app" "$ROOT/dist/raw"

for src in "$ROOT"/src/*.m; do
    stem=$(basename "$src" .m)
    echo "CC $stem"
    run "$BIN/clang-11" -target arm64-apple-ios16.0 -isysroot "$SDK" \
        -resource-dir "$TOOLS/theos-linux/linux/iphone/lib/clang/11.1.0" \
        -fobjc-arc -fblocks -O2 -Wall -Wextra -fno-ident \
        -I"$ROOT/src" -c "$src" -o "$WORK/obj/$stem.o"
done

echo "LINK FarChat"
run "$BIN/ld" -arch arm64 -execute -e _main -platform_version ios 16.0 16.5 \
    -syslibroot "$SDK" -no_uuid \
    -framework Foundation -framework UIKit -framework CoreFoundation \
    -framework CoreGraphics -framework QuartzCore -framework UserNotifications \
    -framework PhotosUI -framework AVKit -framework AVFoundation -lobjc -lSystem \
    "$WORK"/obj/*.o -o "$WORK/FarChat"

echo "SIGN FarChat"
run "$BIN/ldid" -S -Cadhoc -Hsha256 -Icom.minis.farchat "$WORK/FarChat"
chmod 755 "$WORK/FarChat"

APP="$WORK/Payload/FarChat.app"
cp "$WORK/FarChat" "$APP/FarChat"
cp "$ROOT/Info.plist" "$APP/Info.plist"
cp "$ROOT/author.png" "$APP/author.png"
python3 "$ROOT/scripts/icon.py" "$APP"
chmod 644 "$APP/Info.plist" "$APP"/*.png

python3 - "$WORK/Payload" "$ROOT/dist/FarChat-2.1.ipa" <<'PY'
import os, sys, zipfile
payload, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for base, dirs, files in os.walk(payload):
        dirs.sort()
        files.sort()
        for name in files:
            full = os.path.join(base, name)
            rel = "Payload/" + os.path.relpath(full, payload).replace(os.sep, "/")
            st = os.stat(full)
            zi = zipfile.ZipInfo(rel)
            zi.external_attr = (st.st_mode & 0xFFFF) << 16
            zi.compress_type = zipfile.ZIP_DEFLATED
            with open(full, "rb") as fh:
                z.writestr(zi, fh.read())
print("IPA:", out)
PY

cp "$WORK/FarChat" "$ROOT/dist/raw/FarChat"
cp "$APP/AppIcon60x60@3x.png" "$ROOT/dist/raw/AppIcon.png"
echo "--- verify binary ---"
llvm-otool -h "$WORK/FarChat" | sed -n '1,8p'
llvm-otool -L "$WORK/FarChat"
echo "--- verify ipa ---"
python3 - "$ROOT/dist/FarChat-2.1.ipa" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    for i in z.infolist():
        print("%04o %7d %s" % (((i.external_attr >> 16) & 0o777), i.file_size, i.filename))
PY
sha256sum "$ROOT/dist/FarChat-2.1.ipa"
DONE=1
echo "PASS"