#!/usr/bin/env bash
# Reproducible Gradle Android export with the SpeechRecognizerPlugin AAR
# (shareFile -> WhatsApp diagnostic ZIP + system speech recognition).
# Requires: Godot 4.3, JDK 17, Android SDK 34, network access to
# dl.google.com / Maven Central (directly or via https_proxy env).
# NOTE: Gradle's daemon client connects to the daemon over loopback TCP;
# sandboxes that block loopback TCP cannot run this build.
set -euo pipefail
cd "$(dirname "$0")/.."
export JAVA_HOME="${JAVA_HOME:-$HOME/workspace/tools/jdk17}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/workspace/tools/android-sdk}"
export GRADLE_USER_HOME="${GRADLE_USER_HOME:-$HOME/workspace/tools/gradle-home}"
GODOT="${GODOT:-$HOME/workspace/tools/Godot_v4.3-stable_linux.x86_64}"
mkdir -p "$GRADLE_USER_HOME"
# Proxy for Gradle dependency downloads, taken from the environment.
# Credentials are written only to the local GRADLE_USER_HOME, never committed.
python3 - <<'PY'
import os, urllib.parse, pathlib
home = pathlib.Path(os.environ["GRADLE_USER_HOME"]); home.mkdir(parents=True, exist_ok=True)
lines = []
proxy = os.environ.get("https_proxy") or os.environ.get("HTTPS_PROXY")
if proxy:
    u = urllib.parse.urlparse(proxy)
    for proto in ("http", "https"):
        lines += [f"systemProp.{proto}.proxyHost={u.hostname}",
                  f"systemProp.{proto}.proxyPort={u.port}",
                  f"systemProp.{proto}.nonProxyHosts=localhost|127.0.0.1"]
        if u.username: lines.append(f"systemProp.{proto}.proxyUser={urllib.parse.unquote(u.username)}")
        if u.password: lines.append(f"systemProp.{proto}.proxyPassword={urllib.parse.unquote(u.password)}")
trust = pathlib.Path.home() / "workspace/tools/cacerts-with-hatch"
if trust.exists():
    lines += [f"systemProp.javax.net.ssl.trustStore={trust}",
              "systemProp.javax.net.ssl.trustStorePassword=changeit"]
(home / "gradle.properties").write_text("\n".join(lines) + "\n")
os.chmod(home / "gradle.properties", 0o600)
PY
echo "sdk.dir=$ANDROID_HOME" > android_plugin/local.properties
# 1) Rebuild the plugin AAR from source (shareFile + SpeechRecognizer).
( cd android_plugin && ./gradlew --no-daemon :speech:assembleDebug :speech:assembleRelease )
cp android_plugin/speech/build/outputs/aar/speech-debug.aar \
   addons/speech_recognizer/bin/debug/SpeechRecognizerPlugin.aar
cp android_plugin/speech/build/outputs/aar/speech-release.aar \
   addons/speech_recognizer/bin/release/SpeechRecognizerPlugin.aar
# 2) Gradle export (preset has gradle_build/use_gradle_build=true).
mkdir -p build
"$GODOT" --headless --export-debug "Android" build/wifi-board-game-gradle.apk
echo "Built build/wifi-board-game-gradle.apk"
