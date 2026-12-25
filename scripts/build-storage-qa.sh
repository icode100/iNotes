#!/bin/bash
# Build a local, isolated Apple silicon test app without installing or opening it.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
MODE="${1:-release}"
if [[ "$#" -gt 2 || ! "${2:-storage}" =~ ^(storage|markdown|resize)$ ]]; then
  echo "Usage: bash scripts/build-storage-qa.sh [debug|release|prepare] [storage|markdown|resize]" >&2
  exit 2
fi
case "$MODE" in
  debug|release|prepare) ;;
  *) echo "Usage: bash scripts/build-storage-qa.sh [debug|release|prepare] [storage|markdown|resize]" >&2; exit 2 ;;
esac
NAME="iNotes Storage QA 1"
IDENTIFIER="io.inotes.qa.workbook-storage1"
BUILD="$ROOT/.build/storage-qa"
QA_VERSION="2.0.0"
QA_BUILD="1"
if [[ "${2:-}" == markdown ]]; then
  NAME="iNotes Markdown QA 3"
  IDENTIFIER="io.inotes.qa.markdown201b3"
  BUILD="$ROOT/.build/markdown-qa"
  QA_VERSION="2.0.1"
  QA_BUILD="3"
elif [[ "${2:-}" == resize ]]; then
  NAME="iNotes Text Box Resize QA 1"
  IDENTIFIER="io.inotes.qa.textboxresize1"
  BUILD="$ROOT/.build/resize-qa"
  QA_VERSION="2.0.1"
fi
QA_DIR="$HOME/Library/Application Support/$NAME"
PKG="$BUILD/source"
mkdir -p "$BUILD/modules" "$BUILD/cache" "$PKG"
export CLANG_MODULE_CACHE_PATH="$BUILD/modules" SWIFTPM_MODULECACHE_OVERRIDE="$BUILD/modules"
STAGE="$(mktemp -d "$BUILD/package.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

# Use the exact source pinned by the project. Never modify a SwiftPM checkout.
REVISION="$(python3 -c 'import json; print(next(p["state"]["revision"] for p in json.load(open("Package.resolved"))["pins"] if p["identity"] == "swiftmath"))')"
MATH="$STAGE/SwiftMath"
mkdir -p "$MATH"
for REPO in "${SWIFTMATH_REPOSITORY:-}" "$HOME/Library/Caches/org.swift.swiftpm/repositories"/SwiftMath-* "$ROOT/.build/cache/repositories"/SwiftMath-* "$ROOT/.build/checkouts/SwiftMath"; do
  if [[ -d "$REPO" ]] && git -C "$REPO" cat-file -e "$REVISION^{commit}" 2>/dev/null; then
    git -C "$REPO" archive "$REVISION" | tar -x -C "$MATH"
    break
  fi
done
if [[ ! -f "$MATH/Package.swift" ]]; then
  echo "Set SWIFTMATH_REPOSITORY to a Git checkout containing SwiftMath $REVISION." >&2
  exit 2
fi
patch -p1 -d "$MATH" < patches/SwiftMath-1.7.3-resource-bundle.patch
ditto Sources "$STAGE/Sources"
# Remove the updater from the QA dependency graph and UI. Keep the real static
# feed configuration validator for its offline smoke-test fixtures.
python3 - "$STAGE" <<'PY'
from pathlib import Path
import sys
stage = Path(sys.argv[1])
manifest = Path("Package.swift").read_text()
manifest = '\n'.join(line for line in manifest.splitlines()
                     if 'Sparkle' not in line and '.testTarget(' not in line)
manifest = manifest.replace('.package(url: "https://github.com/mgriebling/SwiftMath", exact: "1.7.3")',
                            '.package(path: "SwiftMath")')
assert '.package(path: "SwiftMath")' in manifest and '.package(url:' not in manifest
(stage / "Package.swift").write_text(manifest + '\n')
app = stage / "Sources/NotesApp"
updater = app / "AppUpdater.swift"
source = updater.read_text()
updater.write_text('''#if os(macOS)
import AppKit
import Combine
@MainActor
final class AppUpdater: ObservableObject {
    var prepareForInstallation: (() -> Bool)?
''' + source[source.index("    static func configuration(in "):])
commands = app / "MacFileActions.swift"
source = commands.read_text()
commands.write_text(source[:source.index("        CommandGroup(after: .appInfo)")] +
                    source[source.index("        CommandGroup(replacing: .newItem)"):])
PY

# Keep generated source paths stable so debug rebuilds reuse compiled modules.
rsync -a --checksum --delete "$STAGE/Sources" "$STAGE/SwiftMath" "$STAGE/Package.swift" "$PKG/"
OPTIONS=(--package-path "$PKG" --build-system native --disable-sandbox --cache-path "$BUILD/cache"
  --scratch-path "$BUILD/products" --config-path "$BUILD/config" --security-path "$BUILD/security"
  --triple arm64-apple-macosx14.0 -Xswiftc -DINOTES_STORAGE_QA)
case "${2:-storage}" in
  markdown) OPTIONS+=(-Xswiftc -DINOTES_MARKDOWN_QA) ;;
  resize) OPTIONS+=(-Xswiftc -DINOTES_RESIZE_QA) ;;
esac
if [[ "$MODE" == prepare ]]; then
  swift build "${OPTIONS[@]}" -c debug --target SwiftMath
  swift scripts/make-icon.swift "$STAGE/iNotes.iconset"
  iconutil -c icns "$STAGE/iNotes.iconset" -o "$BUILD/AppIcon.icns"
  exit 0
fi
# Refuse to produce an app if someone runs the script against pre-isolation sources.
grep -qr 'INOTES_STORAGE_QA' "$PKG/Sources/NotesApp" && grep -qr 'INotesQADataDirectory' "$PKG/Sources/NotesApp" || {
  echo "Missing the compiled storage QA isolation guard." >&2; exit 2
}
swift build "${OPTIONS[@]}" -c "$MODE" --product iNotes
BIN="$(swift build "${OPTIONS[@]}" -c "$MODE" --show-bin-path)"
APP="$STAGE/$NAME.app"
RES="$APP/Contents/Resources"
EXE="$APP/Contents/MacOS/iNotes"
mkdir -p "$APP/Contents/MacOS" "$RES"
cp "$BIN/iNotes" "$EXE"
cp LICENSE "$RES/"
cp "$PKG/SwiftMath/LICENSE" "$RES/SwiftMath-LICENSE"
ditto "$BIN/iNotes_NotesApp.bundle" "$RES/iNotes_NotesApp.bundle"
ditto "$BIN/SwiftMath_SwiftMath.bundle" "$RES/SwiftMath_SwiftMath.bundle"
bash scripts/trim-math-fonts.sh "$RES/SwiftMath_SwiftMath.bundle"
if [[ ! -s "$BUILD/AppIcon.icns" || scripts/make-icon.swift -nt "$BUILD/AppIcon.icns" ]]; then
  swift scripts/make-icon.swift "$STAGE/iNotes.iconset"
  iconutil -c icns "$STAGE/iNotes.iconset" -o "$BUILD/AppIcon.icns"
fi
cp "$BUILD/AppIcon.icns" "$RES/AppIcon.icns"
python3 - "$APP" "$NAME" "$IDENTIFIER" "$QA_DIR" "$QA_VERSION" "$QA_BUILD" <<'PY'
from pathlib import Path
import plistlib, sys
app, name, identifier, directory, version, build = sys.argv[1:]
assert Path(directory).is_absolute() and Path(directory).name == name
contents = Path(app) / "Contents"
resources = contents / "Resources"
source = Path("Sources/NotesApp/Resources/WorkspaceThemes")
themes = resources / "iNotes_NotesApp.bundle/WorkspaceThemes"
assert len(list(themes.glob("*.png"))) == 12
for file in source.glob("*.png"):
    assert file.read_bytes() == (themes / file.name).read_bytes(), file.name
fonts = resources / "SwiftMath_SwiftMath.bundle/mathFonts.bundle"
assert (fonts / "latinmodern-math.otf").read_bytes()[:4] == b"OTTO"
assert plistlib.loads((fonts / "latinmodern-math.plist").read_bytes())["version"] == "1.3"
assert (resources / "AppIcon.icns").read_bytes()[:4] == b"icns"
# No document ownership, update channel or automatic launch configuration.
info = dict(CFBundleName=name, CFBundleDisplayName=name, CFBundleIdentifier=identifier,
            CFBundleShortVersionString=version, CFBundleVersion=build,
            CFBundleExecutable="iNotes", CFBundleIconFile="AppIcon", CFBundlePackageType="APPL",
            LSMinimumSystemVersion="14.0", NSHighResolutionCapable=True,
            NSPrincipalClass="NSApplication", NSSupportsAutomaticTermination=False,
            NSSupportsSuddenTermination=False, INotesQADataDirectory=directory)
(contents / "Info.plist").write_bytes(plistlib.dumps(info))
PY
plutil -lint "$APP/Contents/Info.plist"
lipo "$EXE" -verify_arch arm64
otool -L "$EXE" > "$STAGE/libraries"
if grep -q Sparkle "$STAGE/libraries"; then echo "QA linked Sparkle." >&2; exit 2; fi
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
python3 - "$APP" <<'PY'
from pathlib import Path
import sys
size = sum(f.stat().st_size for f in Path(sys.argv[1]).rglob("*") if f.is_file())
print(f"Verified signed QA app ({size:,} bytes), twelve themes and math resources.")
if size > 200_000_000:
    raise SystemExit("QA app exceeded the installed size limit.")
PY
mkdir -p dist
OUTPUT="$ROOT/dist/$NAME.app"
if [[ "$MODE" == debug && "$QA_VERSION" == 2.0.1 ]]; then OUTPUT="$BUILD/$NAME.app"; fi
if [[ -d "$OUTPUT" ]] && pgrep -f -x "$OUTPUT/Contents/MacOS/iNotes" >/dev/null; then
  echo "Refusing to replace a running QA app at $OUTPUT." >&2
  exit 2
fi
if [[ -e "$OUTPUT" || -L "$OUTPUT" ]]; then
  if [[ -L "$OUTPUT" || "$(plutil -extract CFBundleIdentifier raw "$OUTPUT/Contents/Info.plist")" != "$IDENTIFIER" ]]; then
    echo "Refusing to replace an unrelated bundle at $OUTPUT." >&2; exit 2
  fi
  mv "$OUTPUT" "$STAGE/previous.app"
fi
if ! mv "$APP" "$OUTPUT"; then
  if [[ -d "$STAGE/previous.app" ]]; then mv "$STAGE/previous.app" "$OUTPUT"; fi
  exit 1
fi
echo "Built $OUTPUT ($MODE, Swift retention)"
