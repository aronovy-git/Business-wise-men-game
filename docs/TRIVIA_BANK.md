# Trivia: one bank, no proxy

Single source: `data/trivia_bank.json` in this repo. GitHub Actions
(`.github/workflows/trivia-bank.yml`, Mondays 03:17 UTC + manual dispatch)
runs `tools/build_trivia_bank.py`. The bank is split into four confession
domains (judaism, islam, christianity, science), seeded with 30 questions
each (120 total) from the local English pools. Every run preserves the
existing bank, deduplicates by SHA-256 of the normalized question, tops any
domain below 30 back up, then adds up to 30 new questions per domain
(remaining local questions first, then keyword-classified Open Trivia DB
questions; science also uses its science/computers/maths/gadgets categories).
Actual additions can be below 30/domain when no new matching source
questions are available; existing questions are never dropped.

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
