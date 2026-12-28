# Trivia proxy deploy

No credentials are bundled. Default endpoint is empty: the game uses local
fallback questions, buffer and Elo still work offline.

Self-host: `TRIVIA_UPSTREAM=https://example.org/questions.json PORT=8787 python3 tools/trivia_proxy.py`
Put it behind HTTPS, then set `trivia/endpoint` in `user://settings.cfg`
to `https://your-host/trivia`. Client prefetches `?count=10&elo=<rating>`
when buffer is low; failures keep local fallback. Logs: `[TRIVIA]`.

## Architecture options and recommendation

**Recommended: Cloudflare Workers + KV/D1 cache.** The Worker is the only
public endpoint the game calls. It fetches Open Trivia DB server-side,
decodes HTML entities, assigns deterministic IDs, maps difficulty to Elo
(900/1200/1500), translates RU/HE once and caches by question ID + language
(KV is enough; D1 if queryable stats are wanted), rate-limits per IP, and
returns the documented JSON. Translation and OpenTDB credentials stay in
Worker secrets, never in the APK. Edge caching makes repeat batches cheap
and fast from Israel/EU; the game keeps its offline local fallback, so a
Worker outage never blocks Study.

Alternatives:
- **Vercel Edge Function + Upstash Redis** — equally workable, nicer if the
  rest of the stack is already on Vercel; watch function/Redis quotas.
- **Self-hosted `tools/trivia_proxy.py` behind HTTPS** (Caddy/nginx reverse
  proxy) — zero vendor lock-in and already in this repo, but you own uptime,
  TLS, updates and abuse protection; fine for testing, weakest for players.
- **Direct OpenTDB from the client** — not recommended: no translation
  cache, API keys/quotas exposed to every install, no rate-limit control.

Deploy sketch (Workers): `wrangler deploy`, secrets `TRANSLATE_API_KEY`,
optional `PROXY_TOKEN`; route `GET /api/questions?lang=&difficulty=&amount=`;
then set `trivia/endpoint` in `user://settings.cfg` to the HTTPS URL.
No deployment was performed from this repo task (no hosting credentials);
the APK ships with empty endpoint and local fallback.
