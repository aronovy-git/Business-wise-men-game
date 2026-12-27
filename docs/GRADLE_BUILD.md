# Gradle Android build (plugin: shareFile + SpeechRecognizer)

The template export ships without the Android plugin: the diagnostic ZIP
is created but cannot be sent to WhatsApp as a file, and voice input is
unavailable. The Gradle export includes
`addons/speech_recognizer/bin/{debug,release}/SpeechRecognizerPlugin.aar`
(built from `android_plugin/`, Godot plugin v2), which provides:

- `shareFile(path, mime, title, text)` — sends the log+autosave ZIP to
  WhatsApp (`com.whatsapp` / `com.whatsapp.w4b`, system chooser fallback)
  through the read-only `DiagnosticFileProvider` content provider.
- `isAvailable/startListening/stopListening` — system SpeechRecognizer.

## Build

```bash
tools/build_gradle_apk.sh
```

Requires Godot 4.3, JDK 17, Android SDK 34 and network access to
`dl.google.com` / Maven Central for AGP 8.2.0. Behind a proxy, export
`https_proxy`; the script writes proxy/truststore settings only into the
local `GRADLE_USER_HOME/gradle.properties` (never committed).

## Known blocker in the Muse VM

Gradle's daemon client connects to the daemon over loopback TCP. The VM
permission `other_tcp=Deny` (Muse settings -> Permissions -> Direct
network protocols) intercepts that connection, so every Gradle invocation
fails with "Could not receive a message from the daemon" before any
dependency download. Set `other_tcp` to Ask (and approve), or run the
script on a regular machine, to produce the Gradle APK.

## Verify the APK

- `aapt2 dump badging` — package/version.
- Plugin present: `unzip -p app.apk classes.dex | strings | grep -i shareFile`
  and provider/meta-data in the merged manifest (`aapt2 dump xmltree`).
- `apksigner verify --verbose`.
- On the phone: log -> WhatsApp opens with the ZIP attached; microphone
  button visible when voice commands are enabled.
