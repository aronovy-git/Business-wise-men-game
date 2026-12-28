# Trivia: one bank, no proxy

Single source: `data/trivia_bank.json` in this repo. GitHub Actions
(`.github/workflows/trivia-bank.yml`, Mondays 03:17 UTC + manual dispatch)
runs `tools/build_trivia_bank.py`, which fetches Open Trivia DB
(easy/medium/hard -> Elo 900/1200/1500), decodes HTML entities, assigns
deterministic IDs and commits the bank if changed.

Client: downloads the bank from raw.githubusercontent.com at most once a
week, caches it in `user://trivia_bank_cache.json`; offline it uses the
cache, then the built-in local questions. Selection is 75% new questions /
25% history review; a question repeats only after at least 3 other
questions; mastered = answered correctly at least twice. Stats/history in
`user://trivia_stats.json`, shown in Statistics -> Trivia (reset is
debug-only: name yura/Yura/Юра).

If the Muse GitHub App cannot push `.github/workflows/*` (403), Yuri adds
the prepared `trivia-bank.yml` manually: repo -> Add file -> Create new
file -> `.github/workflows/trivia-bank.yml` -> paste -> Commit to main.
