# Trivia proxy deploy

No credentials are bundled. Default endpoint is empty: the game uses local
fallback questions, buffer and Elo still work offline.

Self-host: `TRIVIA_UPSTREAM=https://example.org/questions.json PORT=8787 python3 tools/trivia_proxy.py`
Put it behind HTTPS, then set `trivia/endpoint` in `user://settings.cfg`
to `https://your-host/trivia`. Client prefetches `?count=10&elo=<rating>`
when buffer is low; failures keep local fallback. Logs: `[TRIVIA]`.
