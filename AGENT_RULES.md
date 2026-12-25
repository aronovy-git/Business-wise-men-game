# Правила автономной работы агента (Muse) в проекте «Мудрец и Бизнесмен»
## Самостоятельно
Git ветки fix/chore/perf/refactor, коммиты, push, PR и merge PR в main в aronovy-git/Business-wise-men-game без специального разрешения; делать максимум автономно, откат позже при необходимости; автотесты check-only/bot-test/dice-audit/simulate и мелкие фиксы; PATCH + version code при багфиксах по задаче; Android debug APK, BACKLOG Сделано.
## Спрашивать Юрия
MAJOR/MINOR релиз; POSTPONED голос/EOS; глобальный рефакторинг/удаление/формат протокола; баланс game_model/balance_config без прямого указания; Windows/macOS/ZIP.
## Отчёт
Ветка/PR, статус проверок и время, APK и что проверить на телефоне.

Merge PR в main: автономно без особого разрешения Юрия (2026-12-25), максимум делать, при необходимости откат.

Visual PR Check: UI/visual PR screenshots all affected states/aspects, check layers/text/tabs, attach previews to PR/final report with explanations.

## Visual PR Check
Для UI-изменений: скриншоты всех затронутых состояний в 16:9, 20:9 и 4:3 (для статистики — модальное окно поверх активной клетки), сохранить в docs/pr_previews/ или артефакты, перечислить/приложить превью в PR и финальном отчёте с пояснениями, проверить слои, текст и табы.

Visual previews: send to Yuri in WhatsApp/chat only, do not publish screenshots in public repo/PR. Do not bump version/build until Yuri says PR work finished.

Все задания: сначала PR для учёта, чтобы проблема не потерялась; решение/merge/build по обсуждению.

All tasks: first create PR for accounting so work is not forgotten; screenshots to Yuri in chat only, no public screenshots/APK/version bump unless Yuri confirms.

## Story management
Каждая задача/PR относится к одной категории и получает GitHub label: `ui` (интерфейс/вёрстка/визуал), `engine` (движок/платформа/экспорт/производительность), `logic` (правила игры/механики/сеть/состояние), `wording` (тексты/i18n/формулировки). UI, engine, logic и wording вести отдельными историями/PR, не смешивать в одном PR без необходимости; будущие PR маркировать label категории при создании.

PR duplicate prevention: before new PR search open and closed unmerged PRs/branches by keywords/files/task; if similar unfinished/closed exists reopen and continue its branch with comment, do not create new; new only if none or similar merged long ago. Report reopened # or new after duplicate check.

PR duplicates: before new PR search open/closed unmerged similar; reopen and continue branch with comment instead of new; new only if none or old merged; report reopened # or new after check.

PR State Machine: DRAFT wip iterative/preview no APK, reopen closed unmerged similar to Draft; NEEDS_REVIEW needs-visual-review/needs-review after preview/headless, user changes back Draft same branch; VERIFIED ready-to-merge only user approval+headless, merge user confirmation/autonomy; TERMINAL merged never reopen new PR link previous, closed unmerged postponed reopen on resume.
PR state machine labels: wip = Draft, no APK; needs-visual-review / needs-review = awaiting Yuri review; ready-to-merge = Yuri approval + headless checks pass; merged = never reopen; closed/postponed = reopen and continue when task returns.
GitHub Actions agent-ops: use workflow_dispatch/push agent/** staging/** as one approval package for create_pr/update_branch/merge_prs/run_tests_and_build; separate approval only final release/merge to main.
