set -euo pipefail
umask 077
app="$(cd "$(dirname "$0")/.." && pwd -P)"
work="$(mktemp -d /tmp/hhm-release.XXXXXXXX)"
trap 'rm -rf "$work"' EXIT
work="$(cd "$work" && pwd -P)"
cd "$app"
mkdir -p "$work/app"
git ls-files -co --exclude-standard -z -- . | tar -cf - --null -T - | tar -xf - -C "$work/app"
cache="${PUB_CACHE:-$HOME/.pub-cache}"
export PUB_CACHE="$work/pub"
for group in hosted hosted-hashes; do
  if [[ -d "$cache/$group/pub.dev" ]]; then
    mkdir -p "$PUB_CACHE/$group"
    cp -cR "$cache/$group/pub.dev" "$PUB_CACHE/$group/pub.dev" || cp -R "$cache/$group/pub.dev/." "$PUB_CACHE/$group/pub.dev/"
  fi
done
cd "$work/app"
core=native/acestep_core
src="$app/$core/acestep_src"
export ACESTEP_SRC="$work/acestep"
if [[ -d "$src/.git" && -e "$src/ggml/.git" ]]; then
  mkdir -p "$ACESTEP_SRC/ggml"
  for name in UPSTREAM GGML; do
    revision="$(sed -n "s/^${name}_SHA=\"\\([0-9a-f]*\\)\"$/\\1/p" tool/prepare_acestep_source.sh)"
    [[ ${#revision} == 40 ]]
    sub=""
    patch=acestep
    if [[ "$name" == GGML ]]; then
      sub=/ggml
      patch=ggml
    fi
    git -C "$src$sub" archive "$revision" | tar -xf - -C "$ACESTEP_SRC$sub"
    git -C "$ACESTEP_SRC$sub" apply --whitespace=nowarn "$work/app/$core/patches/${patch}_ghm.patch"
  done
else
  bash tool/prepare_acestep_source.sh "$ACESTEP_SRC"
fi
export CFLAGS="-ffile-prefix-map=$work=."
export CXXFLAGS="$CFLAGS"
bash tool/build_acestep_apple.sh
flutter pub get --offline --enforce-lockfile || flutter pub get --enforce-lockfile
printf '%s\n' 'DEPLOYMENT_POSTPROCESSING = YES' 'STRIP_INSTALLED_PRODUCT = YES' 'STRIP_STYLE = debugging' > "$work/release.xcconfig"
XCODE_XCCONFIG_FILE="$work/release.xcconfig" flutter build macos --release --no-pub
bundle=hue_heritage_music.app
cd build/macos/Build/Products/Release
codesign --verify --strict --deep "$bundle"
python3 - "$bundle" <<'PY'
import re
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
executable = root / "Contents" / "MacOS" / root.stem
commands = subprocess.check_output(["otool", "-l", executable], text=True)
paths = re.findall(r"cmd LC_RPATH\s+cmdsize \d+\s+path (.+?) \(offset ", commands)
fallbacks = [path for path in paths if path.endswith("/usr/lib/swift/macosx")]
if fallbacks:
    if "/usr/lib/swift" not in paths or "@executable_path/../Frameworks" not in paths:
        sys.exit("Missing runtime library search paths")
    for path in set(fallbacks):
        subprocess.run(["install_name_tool", "-delete_rpath", path, executable], check=True)
    subprocess.run(["codesign", "--force", "--sign", "-", "--preserve-metadata=identifier,entitlements,flags", root], check=True)
for file in root.rglob("*"):
    if file.is_symlink():
        if not file.resolve(strict=True).is_relative_to(root.resolve()):
            sys.exit("External symlink in application bundle")
    elif file.is_file():
        data = file.read_bytes()
        if file.name in {".env", "GHITA_API.json", "key.properties"} or bytes(Path.home()) in data or b"/Users/" in data or b".trycloudflare.com" in data:
            sys.exit(f"Private content detected in {file.name}")
PY
codesign --verify --strict --deep "$bundle"
out="$app/build/distribution"
mkdir -p "$out"
ditto -c -k --sequesterRsrc --keepParent "$bundle" "$work/hue-heritage-music-macos.zip"
mv "$work/hue-heritage-music-macos.zip" "$out/"
shasum -a 256 "$out/hue-heritage-music-macos.zip" | cut -d' ' -f1
