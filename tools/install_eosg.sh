#!/usr/bin/env bash
# Installs the EOSG GDExtension (Epic Online Services for Godot) into srcs/addons/epic-online-services-godot/.
# Only the native libraries and the .gdextension file are installed: the game talks to the IEOS singleton
# directly (global_script/p2p/), so the addon's GDScript layer and its editor plugin are not needed.
# The folder is gitignored (the binaries are ~200 MB); run this once after cloning, and before exporting.
#
# Usage (Git Bash on Windows, or Linux):  tools/install_eosg.sh [windows] [android] [linux]
# With no arguments it installs all three platforms.
set -euo pipefail

VERSION="2.3.1"
COMMIT="56238973e2cd7ac9ac99ca14f88934465f0a8997"
declare -A SHA256=(
	[windows]="929d1fcb24c9f10834408f5c9fb80d76a6c942b2deadff553ff3f0ff57a30ee1"
	[android]="c29489008369a6f695d261f2e378c79e67fbb9bedb45cda102c6949afe58f851"
	[linux]="76f7afcd01247abbba140d0f6f9d8d4e3524a20e84e08af0acd124238d2575d4"
)

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/srcs/addons/epic-online-services-godot"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

platforms=("$@")
[ ${#platforms[@]} -eq 0 ] && platforms=(windows android linux)

mkdir -p "$DEST"
for platform in "${platforms[@]}"; do
	[ -n "${SHA256[$platform]:-}" ] || { echo "Unknown platform: $platform" >&2; exit 1; }
	zip="$WORK/eosg-$platform.zip"
	url="https://github.com/3ddelano/epic-online-services-godot/releases/download/$VERSION/epic-online-services-godot-$platform-$COMMIT.zip"
	echo "Downloading EOSG $VERSION ($platform)..."
	curl -fsSL -o "$zip" "$url"
	echo "${SHA256[$platform]}  $zip" | sha256sum -c --quiet -
	unzip -qo "$zip" -d "$WORK/$platform"
	src="$WORK/$platform/epic-online-services-godot/addons/epic-online-services-godot"
	cp "$src/eosg.gdextension" "$src/LICENSE.md" "$DEST/"
	mkdir -p "$DEST/bin"
	cp -r "$src/bin/"* "$DEST/bin/"
done

# Debug symbols are not needed to run or export the game
find "$DEST/bin" -name "*.pdb" -delete
echo "EOSG $VERSION installed in $DEST"
echo "Run once: Godot --headless --path srcs --import   (registers the extension in .godot/extension_list.cfg)"
