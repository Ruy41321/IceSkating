#!/usr/bin/env bash
# Prepares the Android Gradle build template (srcs/android/, gitignored) for EOS:
# installs the Godot 4.5.1 template if missing, then adds the EOS Android SDK (.aar shipped with EOSG,
# see tools/install_eosg.sh) and its initialization, as the EOSG README "Exporting for Android" asks.
# Idempotent: run it again after reinstalling the template. Then export the "Android" preset:
#   "$GODOT" --headless --path srcs --export-debug Android ../build/Android/IceSkating.apk
#
# Usage (Git Bash on Windows, or Linux): tools/setup_android_eos.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRCS="$ROOT/srcs"
TEMPLATES="${GODOT_TEMPLATES:-$APPDATA/Godot/export_templates/4.5.1.stable}"
AAR="$SRCS/addons/epic-online-services-godot/bin/android/eossdk-StaticSTDC-release.aar"
BUILD="$SRCS/android/build"

[ -f "$AAR" ] || { echo "EOS Android SDK not found: run tools/install_eosg.sh android first" >&2; exit 1; }
CLIENT_ID="$(sed -n 's/^client_id *= *"\(.*\)"/\1/p' "$SRCS/eos_credentials.cfg" 2>/dev/null || true)"
[ -n "$CLIENT_ID" ] || { echo "client_id not found in srcs/eos_credentials.cfg" >&2; exit 1; }

# 1. Gradle build template (what Project > Install Android Build Template does)
if [ ! -f "$BUILD/build.gradle" ]; then
	echo "Installing the Android build template from $TEMPLATES"
	mkdir -p "$BUILD"
	unzip -qo "$TEMPLATES/android_source.zip" -d "$BUILD"
	tr -d '\r\n' < "$TEMPLATES/version.txt" > "$SRCS/android/.build_version"
	touch "$BUILD/.gdignore"
fi

# 2. build.gradle: EOS SDK dependencies and the login protocol scheme resource it requires
if ! grep -q "EOS SDK dependencies" "$BUILD/build.gradle"; then
	awk -v aar="../../addons/epic-online-services-godot/bin/android/eossdk-StaticSTDC-release.aar" '
		{ print }
		/implementation "androidx.core:core-splashscreen/ {
			print "    // EOS SDK dependencies (tools/setup_android_eos.sh)"
			print "    implementation \"androidx.appcompat:appcompat:1.5.1\""
			print "    implementation \"androidx.constraintlayout:constraintlayout:2.1.4\""
			print "    implementation \"androidx.security:security-crypto:1.0.0\""
			print "    implementation \"androidx.browser:browser:1.4.0\""
			print "    implementation \"androidx.webkit:webkit:1.7.0\""
			print "    implementation files(\"" aar "\")"
		}' "$BUILD/build.gradle" > "$BUILD/build.gradle.tmp"
	mv "$BUILD/build.gradle.tmp" "$BUILD/build.gradle"
fi
# The EOS .aar needs core library desugaring (Java 8+ APIs on older Android versions)
if ! grep -q "coreLibraryDesugaringEnabled" "$BUILD/build.gradle"; then
	sed -i 's|^\(\s*\)targetCompatibility versions.javaVersion|&\n\1coreLibraryDesugaringEnabled true  // EOS SDK (tools/setup_android_eos.sh)|' "$BUILD/build.gradle"
	sed -i 's|^\(\s*\)// EOS SDK dependencies (tools/setup_android_eos.sh)|&\n\1coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.2"|' "$BUILD/build.gradle"
fi
# The resource value is rewritten every run so a new client id is picked up
sed -i '/eos_login_protocol_scheme/d' "$BUILD/build.gradle"
sed -i "s|^\(\s*\)missingDimensionStrategy 'products', 'template'|&\n\1resValue(\"string\", \"eos_login_protocol_scheme\", \"eos.${CLIENT_ID,,}\")  // EOS SDK (tools/setup_android_eos.sh)|" "$BUILD/build.gradle"

# 3. GodotApp.java: load and initialize the EOS SDK before Godot starts
APP="$BUILD/src/com/godot/game/GodotApp.java"
if ! grep -q "EOSSDK" "$APP"; then
	sed -i 's|^import android.os.Bundle;|import com.epicgames.mobile.eossdk.EOSSDK;\n&|' "$APP"
	sed -i 's|^\tstatic {|\tstatic {\n\t\tSystem.loadLibrary("EOSSDK");  // EOS SDK (tools/setup_android_eos.sh)|' "$APP"
	sed -i 's|^\t\tsuper.onCreate(savedInstanceState);|\t\tEOSSDK.init(this);  // EOS SDK (tools/setup_android_eos.sh)\n&|' "$APP"
fi

# 4. No Gradle daemon: a headless --export keeps waiting for the daemon's output and never exits
if ! grep -q "^org.gradle.daemon=false" "$BUILD/gradle.properties"; then
	printf '\norg.gradle.daemon=false\n' >> "$BUILD/gradle.properties"
fi

grep -q "coreLibraryDesugaringEnabled" "$BUILD/build.gradle" && grep -q "EOSSDK.init" "$APP" && grep -q "eossdk-StaticSTDC-release.aar" "$BUILD/build.gradle" && grep -q "eos_login_protocol_scheme" "$BUILD/build.gradle"
echo "Android build template ready for EOS in $BUILD"
