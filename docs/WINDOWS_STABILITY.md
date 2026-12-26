# Windows stability: Godot 4.3 / AMD crash and hang investigation

Status: **not fixed / not proven**. This document and the accompanying
launcher/diagnostics are an investigation package. The recurring
`0xC0000005` at offset `0x8BB5A` and the later `AppHangB1` must not be called
resolved until the affected AMD Windows 11 system passes the validation plan
below, ideally with a symbolized dump identifying the faulting function.

## Evidence and current configuration

- Distributed game releases 2.1, 4.1 and 4.7.0 all used the Godot 4.3 export
  template (PE version 4.3.0.0, timestamp `0x66BD3A9B`).
- Three crashes share offset `0x8BB5A`; one earlier crash used `0x2CA33A1`;
  v4.7.0 also produced `AppHangB1`. Crash and hang may be separate defects.
- Project renderer is `gl_compatibility`. Native OpenGL therefore loads the
  AMD OpenGL driver (`atio6axx.dll`). This is correlation, not proof.
- Windows preset previously had `modify_resources=false`, which explains why
  Explorer/WER showed engine-template version 4.3.0.0 instead of game 4.7.0.
  The preset now requests resource modification and sets file/product version
  from the release fields. Verify the exported PE metadata on every release;
  The local 2026-12-26 export warned `Could not start rcedit executable` and
  metadata remained unchanged; if the export host lacks `rcedit`, do not
  silently ship template metadata.
- The preset now requests ANGLE and D3D12 runtime libraries
  (`export_angle=1`, `export_d3d12=1`). A local Godot 4.3 export on
  2026-12-26 still produced only the `.exe` (no ANGLE/D3D12 sidecars), so the
  installed template package must be verified before assuming those modes can
  run. Ship the whole Windows folder/ZIP, not only the `.exe`, when testing
  alternate modes.

## Renderer modes (one variable at a time)

Copy `windows/Start-Game*` next to the game `.exe`, then use:

| Mode | Command | Meaning |
|---|---|---|
| Default | `Start-Game.bat` | Project default (`gl_compatibility`, native OpenGL) |
| OpenGL | `Start-Game-OpenGL.bat` | Explicit Compatibility + `opengl3` |
| ANGLE | `Start-Game-ANGLE.bat` | Compatibility + `opengl3_angle` (OpenGL ES over D3D) |
| Vulkan | `Start-Game-Vulkan.bat` | Mobile renderer + Vulkan |
| D3D12 | `Start-Game-D3D12.bat` | Mobile renderer + Direct3D 12, if the template was built with D3D12 support |
| Reset | `Start-Game.bat -Mode reset` | Forget saved renderer/marker |

Important limits:

- D3D12/Vulkan are RenderingDevice drivers for Forward+/Mobile, not drivers
  for `gl_compatibility`; hence the launcher switches rendering method too.
- In Godot 4.3, official Windows binaries could report
  `Unknown rendering driver 'd3d12'` when D3D12 was not compiled in. Treat that
  as “mode unavailable in this template”, not as a game crash.
- Mobile-renderer modes can change visuals/performance and must pass the same
  UI regression screenshots before becoming a default.
- Do not change renderer, engine version, AMD driver and overlays in the same
  test step; causality would be lost.

## Safe startup / recovery

`Start-Game.ps1` is deliberately external: it can act even if Godot crashes
before GDScript starts.

1. It writes `launcher_startup_in_progress.json` and the selected renderer in
   `%APPDATA%\Godot\app_userdata\The Sage and the Businessman\`.
2. It starts the game with `--verbose` and waits.
3. Clean exit clears the launcher marker. Nonzero exit keeps it.
4. Next launch reports the failed mode and offers exactly one next fallback:
   default/OpenGL → ANGLE → Vulkan → D3D12. It never auto-restarts in a loop.
5. `-Mode reset` restores defaults.

Inside Godot, `StartupDiagnostics` (first autoload) writes
`user://startup_in_progress.json` at autoload/main stages and clears it only
after the main scene reaches its first frames (`mark_success()`), leaving
`user://startup_last_success.json`. A leftover in-progress marker on the next
launch is logged as an incomplete previous startup.

## Diagnostic logs

Send these files after a crash/hang (review before public posting):

```text
%APPDATA%\Godot\app_userdata\The Sage and the Businessman\logs\windows_launcher.log
%APPDATA%\Godot\app_userdata\The Sage and the Businessman\logs\startup_diagnostics.log
%APPDATA%\Godot\app_userdata\The Sage and the Businessman\logs\game_*.log
%APPDATA%\Godot\app_userdata\The Sage and the Businessman\startup_in_progress.json
%APPDATA%\Godot\app_userdata\The Sage and the Businessman\startup_last_success.json
```

Startup diagnostics record app version, engine version, OS/display server,
requested vs actual rendering method/driver, GPU adapter/vendor/API version,
CPU, physical/free/available memory, renderer arguments, stage and elapsed
time. They do not record player names, room codes or credentials.

## Engine-upgrade evaluation

Recommendation: **trial upgrade in an isolated branch; do not mix it with the
renderer A/B test or a balance/content release.**

- Godot 4.3 is old relative to the current stable line. A newer stable branch
  brings years of Windows, Compatibility/OpenGL, Vulkan and D3D12 fixes, and
  D3D12 support/defaults changed materially after 4.3. That makes an upgrade a
  plausible fix, not a proven one for offset `0x8BB5A`.
- Trial order: duplicate-check → Draft `engine` PR → import project copy with
  matching editor/export templates → check-only, gdlint, bot-test → Android
  regression (SpeechRecognizer plugin/Gradle) → Windows renderer matrix →
  Shunya AMD validation. Keep 4.3 build available for rollback.
- Risks: GDScript/API deprecations, import/theme differences, Android plugin
  and export changes, renderer visual differences, larger regression surface.
- Acceptance requires the same validation plan as below. “It started once on
  a newer engine” is not acceptance.

## Crash dump collection (P0)

Run PowerShell as Administrator on the affected PC, reproduce once, then send
the dump privately for symbolized analysis. Full dumps can contain sensitive
process data; do not attach them to a public issue without review.

```powershell
$dumpFolder = "$env:LOCALAPPDATA\CrashDumps"
New-Item -ItemType Directory -Path $dumpFolder -Force | Out-Null
foreach ($app in @('Pravednik-i-Biznesmen.exe','Pravednik-i-Biznesmen-4.7.0.exe')) {
    $key = "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\$app"
    New-Item -Path $key -Force | Out-Null
    New-ItemProperty -Path $key -Name DumpFolder -Value $dumpFolder -PropertyType ExpandString -Force | Out-Null
    New-ItemProperty -Path $key -Name DumpType -Value 2 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $key -Name DumpCount -Value 3 -PropertyType DWord -Force | Out-Null
}
```

WinDbg:

```text
.symfix
.reload
!analyze -v
.exr -1
.ecxr
kv
lm
~* kb
```

Record read/write/execute, fault address, instruction, full stack, thread,
loaded AMD driver versions, and whether the frame is Godot, game native code or
a driver/overlay. Retain matching symbols/templates for each shipped build.
Remove the LocalDumps registry keys after collection if they are no longer
wanted. LocalDumps captures crashes, not ordinary hangs.

## Hang dump collection (P0, separate from crash)

While the game is unresponsive, before killing it:

```text
Task Manager -> Details -> Pravednik-i-Biznesmen.exe -> Create memory dump file
```

WinDbg: `!analyze -hang`, `~* kb`, `!runaway`. Record main/render thread stacks,
locks/waits and CPU-heavy threads. Also note the exact screen/action, elapsed
time, renderer mode and whether overlays were enabled.

## Validation plan

Change one variable at a time and keep logs for every row.

| Test | Configuration | Expected/record |
|---|---|---|
| T01 | Current build, AMD, default | Reproduce baseline; exact stage/action |
| T02 | Same build, explicit OpenGL | Stability + startup log |
| T03 | Same build, ANGLE | Stability + visual check |
| T04 | Same build, Vulkan Mobile | Stability + visual check |
| T05 | Same build, D3D12 Mobile if available | Stability or explicit unavailable-driver message |
| T06 | AMD overlay off, best mode from T01–T05 | Overlay impact |
| T07 | Epic overlay off | Overlay impact |
| T08 | Fresh user-data folder/config | Config impact |
| T09 | Current supported AMD driver | Driver impact |
| T10 | Intel/NVIDIA system | Hardware specificity |
| T11 | 30 consecutive launches, chosen mode | All reach lobby, no Event 1000/1002 |
| T12 | 2 hours representative play | No crash/hang |
| T13 | Forced bad renderer argument | Graceful error/fallback offer, no restart loop |
| T14 | Shutdown/restart repeatedly | No lifetime failure |
| T15 | Low available memory | Controlled behaviour, no access violation |
| T16 | Trial newer Godot, same content/mode | Compare against T01 baseline |

## Acceptance criteria

- [ ] Original signature reproduced or characterized with exact stage/action.
- [ ] Crash dump analyzed with matching symbols; `0x8BB5A` mapped to a function.
- [ ] Hang investigated separately with a hang dump.
- [ ] Root cause identified; change addresses that cause.
- [ ] 30 consecutive launches and 2 hours of play pass on Shunya's AMD system.
- [ ] No Event ID 1000/1002 recurrence during validation.
- [ ] Alternate renderer modes validated or explicitly marked unavailable.
- [ ] Startup/launcher logs contain the diagnostics listed above.
- [ ] PE metadata shows game release version, not only Godot template version.
- [ ] No UI/gameplay/rendering regression in the selected mode.
