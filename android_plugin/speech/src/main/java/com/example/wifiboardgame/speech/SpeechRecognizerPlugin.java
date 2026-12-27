package com.example.wifiboardgame.speech;

import android.Manifest;
import android.app.Activity;
import android.content.ClipData;
import android.content.Intent;
import android.net.Uri;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;

import android.os.Build;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.io.File;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.Set;

/**
 * Godot Android plugin v2 wrapping the system SpeechRecognizer.
 * No recognition model is bundled: the phone's own speech service
 * (usually Google's) does the work, so the APK grows by only a few KB.
 *
 * GDScript API (Engine.get_singleton("SpeechRecognizerPlugin")):
 *   isAvailable() -> bool
 *   startListening(languageTag: String)  e.g. "ru-RU", "he-IL", "en-US"
 *   stopListening()
 *   shareFile(absolutePath, mimeType, title, text, phone) -> bool
 *     Shares one unzipped text file straight to WhatsApp
 *     (com.whatsapp, ACTION_SEND, text/plain) via
 *     DiagnosticFileProvider. A non-empty phone adds the jid extra
 *     (<phone>@s.whatsapp.net) so WhatsApp opens that chat directly;
 *     empty phone lets WhatsApp show its contact list. No chooser.
 *   shareText(title, text) -> bool
 *     Generic Android ACTION_SEND text/plain chooser (AdvisorExporter).
 * Signals:
 *   speech_result(text: String)
 *   speech_error(code: int, message: String)
 *     code 9 = SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS
 *              (microphone permission missing; it is requested first)
 */
public class SpeechRecognizerPlugin extends GodotPlugin {
    private static final int PERMISSION_REQUEST_CODE = 7311;

    private SpeechRecognizer recognizer;
    private String pendingLanguageTag;

    public SpeechRecognizerPlugin(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "SpeechRecognizerPlugin";
    }

    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> signals = new HashSet<>();
        signals.add(new SignalInfo("speech_result", String.class));
        signals.add(new SignalInfo("speech_error", Integer.class, String.class));
        return signals;
    }

    @UsedByGodot
    public boolean isAvailable() {
        try {
            Activity activity = getActivity();
            return activity != null && SpeechRecognizer.isRecognitionAvailable(activity);
        } catch (Throwable t) {
            return false;
        }
    }

    @UsedByGodot
    public void startListening(final String languageTag) {
        final Activity activity = getActivity();
        if (activity == null) {
            emitSignal("speech_error", SpeechRecognizer.ERROR_CLIENT, "No activity");
            return;
        }
        activity.runOnUiThread(() -> {
          try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M
                    && activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO)
                    != PackageManager.PERMISSION_GRANTED) {
                pendingLanguageTag = languageTag;
                activity.requestPermissions(
                        new String[]{Manifest.permission.RECORD_AUDIO},
                        PERMISSION_REQUEST_CODE);
                // The user grants or denies in the system dialog; the
                // game asks them to tap again, which then starts listening.
                emitSignal("speech_error",
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS,
                        "Microphone permission requested");
                return;
            }
            startListeningOnUiThread(activity, languageTag);
          } catch (Throwable t) {
            emitSignal("speech_error", SpeechRecognizer.ERROR_CLIENT, String.valueOf(t.getMessage()));
          }
        });
    }

    @UsedByGodot
    public boolean shareFile(final String absolutePath, final String mimeType,
                             final String title, final String text,
                             final String phone) {
        final Activity activity = getActivity();
        if (activity == null || absolutePath == null) return false;
        try {
            activity.getPackageManager().getPackageInfo("com.whatsapp", 0);
        } catch (Exception e) {
            return false;  // WhatsApp absent: GDScript fallback runs
        }
        try {
            File file = new File(absolutePath).getCanonicalFile();
            String relative = DiagnosticFileProvider.relativeToAllowedRoot(activity, file);
            if (relative == null || !file.isFile()) return false;
            Uri uri = new Uri.Builder()
                    .scheme("content")
                    .authority(activity.getPackageName() + ".diagnosticfileprovider")
                    .build();
            for (String segment : relative.split("/")) {
                uri = Uri.withAppendedPath(uri, segment);
            }
            final Uri streamUri = uri;
            activity.runOnUiThread(() -> {
                try {
                    Intent intent = new Intent(Intent.ACTION_SEND);
                    intent.setPackage("com.whatsapp");
                    intent.setType("text/plain");
                    intent.putExtra(Intent.EXTRA_STREAM, streamUri);
                    if (text != null && !text.isEmpty()) {
                        intent.putExtra(Intent.EXTRA_TEXT, text);
                    }
                    if (phone != null && !phone.isEmpty()) {
                        intent.putExtra("jid", phone + "@s.whatsapp.net");
                    }
                    intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    intent.setClipData(ClipData.newRawUri(title, streamUri));
                    activity.grantUriPermission("com.whatsapp", streamUri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    activity.startActivity(intent);
                } catch (Throwable ignored) { }
            });
            return true;
        } catch (Throwable t) {
            return false;
        }
    }

    @UsedByGodot
    public boolean shareText(final String title, final String text) {
        final Activity activity = getActivity();
        if (activity == null || text == null || text.isEmpty()) return false;
        activity.runOnUiThread(() -> {
            try {
                Intent intent = new Intent(Intent.ACTION_SEND);
                intent.setType("text/plain");
                intent.putExtra(Intent.EXTRA_SUBJECT, title);
                intent.putExtra(Intent.EXTRA_TEXT, text);
                activity.startActivity(Intent.createChooser(intent, title));
            } catch (Throwable ignored) { }
        });
        return true;
    }

    @UsedByGodot
    public void stopListening() {
        Activity activity = getActivity();
        if (activity == null) {
            return;
        }
        activity.runOnUiThread(() -> {
            try {
                if (recognizer != null) recognizer.stopListening();
            } catch (Throwable ignored) { }
        });
    }

    private void startListeningOnUiThread(Activity activity, String languageTag) {
      try {
        if (!SpeechRecognizer.isRecognitionAvailable(activity)) {
            emitSignal("speech_error", SpeechRecognizer.ERROR_CLIENT,
                    "Speech recognition is not available on this device");
            return;
        }
        if (recognizer != null) {
            recognizer.destroy();
            recognizer = null;
        }
        recognizer = SpeechRecognizer.createSpeechRecognizer(activity);
        recognizer.setRecognitionListener(new RecognitionListener() {
            @Override public void onReadyForSpeech(Bundle params) { }
            @Override public void onBeginningOfSpeech() { }
            @Override public void onRmsChanged(float rmsdB) { }
            @Override public void onBufferReceived(byte[] buffer) { }
            @Override public void onEndOfSpeech() { }

            @Override
            public void onError(int error) {
                emitSignal("speech_error", error, "SpeechRecognizer error " + error);
            }

            @Override
            public void onResults(Bundle results) {
                ArrayList<String> matches =
                        results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
                String text = (matches != null && !matches.isEmpty()) ? matches.get(0) : "";
                emitSignal("speech_result", text);
            }

            @Override public void onPartialResults(Bundle partialResults) { }
            @Override public void onEvent(int eventType, Bundle params) { }
        });

        Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, languageTag);
        intent.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false);
        intent.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1);
        recognizer.startListening(intent);
      } catch (Throwable t) {
        emitSignal("speech_error", SpeechRecognizer.ERROR_CLIENT, String.valueOf(t.getMessage()));
      }
    }

    @Override
    public void onMainDestroy() {
        Activity activity = getActivity();
        Runnable cleanup = () -> {
            try {
                if (recognizer != null) recognizer.destroy();
            } catch (Throwable ignored) { }
            recognizer = null;
        };
        if (activity != null) activity.runOnUiThread(cleanup); else cleanup.run();
        super.onMainDestroy();
    }
}
