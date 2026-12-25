# Prompt Templates

## /voice-task

Use for any speech / voice / `SpeechRecognizer` / `VoiceCommandController` task.

```text
/voice-task <describe the voice change>

Rules (always apply):
1. Duplicate check first: search open and closed-unmerged PRs/branches for
   speech, voice, SpeechRecognizer, VoiceCommandController.
   - Similar unfinished/closed PR exists: reopen it, continue in the same
     branch, add a comment. Do not create a duplicate.
   - No similar PR (or similar merged long ago): create a new Draft PR,
     labels: engine, wip, needs-visual-review (UI touched) or needs-review.
2. Scope: addons/speech_recognizer, android_plugin speech sources,
   scripts/voice_command_controller.gd, voice UI wiring in scripts/main.gd.
   Lazy plugin init on UI thread only; RECORD_AUDIO + RecognitionService
   queries; isRecognitionAvailable + try/catch; Engine.has_singleton guard.
3. Unavailable plugin/service (PC editor, missing AAR, no recognition
   service): hide microphone UI, show a safe notice, no errors in logs,
   game must start and play normally without voice.
4. Voice commands: direct highlight + confirm for critical actions,
   RU/HE/EN synonyms, language tag ru-RU/he-IL/en-US, modal priority.
5. No version bump, no APK, no Windows/ZIP until Yuri confirms PR review
   is complete (VERIFIED / ready-to-merge).
6. Report: PR number/branch (new or reopened), label + state machine status,
   headless checks (check-only, bot-test, GDScript lint) with runtime,
   what to verify on the phone. Screenshots only to Yuri in chat.
```
