#!/usr/bin/env python3
"""Extend the single Trivia bank by confession domain.

Each workflow run preserves the existing bank, removes duplicates, seeds any
domain below 30 questions from the game's local English question pools, then
adds up to 30 *new* questions per domain from Open Trivia DB when matching
questions are available. Domains: judaism, islam, christianity, science.
No credentials and no proxy server.
"""
import argparse, ast, datetime, hashlib, html, json, pathlib, random, re
import urllib.parse, urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
BANK_PATH = ROOT / "data" / "trivia_bank.json"
DOMAINS = ("judaism", "islam", "christianity", "science")
MIN_PER_DOMAIN = 30
ADD_PER_RUN = 30
ELO = {"easy": 900, "medium": 1200, "hard": 1500}
KEYWORDS = {
    "judaism": ("jewish", "judaism", "torah", "rabbi", "synagogue", "shabbat", "passover", "hanukkah", "moses", "hebrew", "israelite"),
    "islam": ("islam", "muslim", "quran", "koran", "muhammad", "mosque", "ramadan", "hajj", "allah", "mecca", "imam"),
    "christianity": ("christian", "jesus", "christ", "bible", "gospel", "church", "apostle", "pope", "catholic", "protestant"),
}
SCIENCE_CATEGORIES = (17, 18, 19, 30)
RELIGION_CATEGORIES = (20, 23, 9, 10, 25)

def norm(text):
    return " ".join(str(text).strip().lower().split())

def qid(question):
    return hashlib.sha256(norm(question).encode()).hexdigest()[:16]

def make(question, answers, correct, domain, difficulty="medium", source="local"):
    question = html.unescape(str(question)).strip()
    answers = [html.unescape(str(a)).strip() for a in answers]
    if difficulty not in ELO:
        difficulty = "medium"
    return {"id": qid(question), "question": question, "answers": answers,
            "correct": int(correct), "elo": ELO[difficulty],
            "difficulty": difficulty, "category": domain, "domain": domain,
            "source": source}

def strings_in(fragment):
    return [ast.literal_eval(m.group(0)) for m in re.finditer(r'"(?:\\.|[^"\\])*"', fragment)]

def local_pool():
    pools = {d: [] for d in DOMAINS}
    confession = (ROOT / "scripts/confession_questions.gd").read_text()
    for domain, func in (("islam", "_islam_en"), ("christianity", "_christianity_en"), ("science", "_atheism_en")):
        body = confession.split(f"static func {func}()", 1)[1].split("\nstatic func ", 1)[0]
        for line in body.splitlines():
            if "_q(" not in line:
                continue
            values = strings_in(line)
            match = re.search(r"\],\s*(\d+),", line)
            if len(values) >= 5 and match:
                pools[domain].append(make(values[0], values[1:-1], int(match.group(1)), domain))
    i18n = (ROOT / "scripts/i18n.gd").read_text()
    en = i18n.split("const QUESTIONS_EN := [", 1)[1].split("\n]\n", 1)[0]
    questions = (ROOT / "scripts/questions.gd").read_text()
    correct = [int(x) for x in re.findall(r"\],\s*(\d+),", questions)]
    rows = [v for v in (strings_in(line) for line in en.splitlines()) if len(v) >= 4]
    for values, answer in zip(rows, correct):
        pools["judaism"].append(make(values[0], values[1:-1], answer, "judaism"))
    return pools

def load_existing():
    if not BANK_PATH.exists():
        return []
    try:
        data = json.loads(BANK_PATH.read_text())
    except (ValueError, OSError):
        return []
    return data.get("questions", []) if isinstance(data, dict) else data

def classify(item):
    domain = str(item.get("domain") or item.get("category") or "").lower()
    if domain in DOMAINS:
        return domain
    text = norm(item.get("question", "") + " " + " ".join(item.get("answers", [])))
    for name, words in KEYWORDS.items():
        if any(word in text for word in words):
            return name
    return "science" if domain.startswith("science") else ""

def fetch_opentdb():
    found = {d: [] for d in DOMAINS}
    requests = [(c, "science") for c in SCIENCE_CATEGORIES] + [(c, "") for c in RELIGION_CATEGORIES]
    for category, forced in requests:
        for difficulty in ELO:
            query = urllib.parse.urlencode({"amount": 50, "category": category, "difficulty": difficulty, "type": "multiple"})
            try:
                with urllib.request.urlopen(f"https://opentdb.com/api.php?{query}", timeout=30) as r:
                    results = json.load(r).get("results", [])
            except Exception as exc:
                print(f"OpenTDB category={category} {difficulty}: {exc}")
                continue
            for raw in results:
                question = html.unescape(raw["question"])
                correct = html.unescape(raw["correct_answer"])
                options = [html.unescape(x) for x in raw["incorrect_answers"]] + [correct]
                random.Random(qid(question)).shuffle(options)
                item = make(question, options, options.index(correct), forced or "science", difficulty, "opentdb")
                domain = forced or classify(item)
                if domain:
                    item["category"] = item["domain"] = domain
                    found[domain].append(item)
    return found

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--seed", action="store_true", help="replace old seed with 30/domain")
    args = parser.parse_args()
    existing = [] if args.seed else load_existing()
    bank, seen = [], set()
    for raw in existing:
        if not isinstance(raw, dict) or not raw.get("question"):
            continue
        domain = classify(raw)
        if not domain:
            continue
        item = make(raw["question"], raw.get("answers", []), raw.get("correct", 0), domain, raw.get("difficulty", "medium"), raw.get("source", "bank"))
        if item["id"] not in seen and len(item["answers"]) >= 2:
            seen.add(item["id"]); bank.append(item)
    counts = {d: sum(q["domain"] == d for q in bank) for d in DOMAINS}
    added = {d: 0 for d in DOMAINS}
    local = local_pool()
    for domain in DOMAINS:
        for item in local[domain]:
            if counts[domain] >= MIN_PER_DOMAIN:
                break
            if item["id"] not in seen:
                seen.add(item["id"]); bank.append(item); counts[domain] += 1; added[domain] += 1
    if not args.seed:
        candidates = {d: list(local[d]) for d in DOMAINS}
        if not args.offline:
            remote = fetch_opentdb()
            for domain in DOMAINS:
                candidates[domain].extend(remote[domain])
        for domain in DOMAINS:
            for item in candidates[domain]:
                if added[domain] >= ADD_PER_RUN:
                    break
                if item["id"] not in seen:
                    seen.add(item["id"]); bank.append(item); counts[domain] += 1; added[domain] += 1
    bank.sort(key=lambda q: (DOMAINS.index(q["domain"]), q["elo"], q["id"]))
    payload = {"generated_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
               "domains": list(DOMAINS), "min_per_domain": MIN_PER_DOMAIN,
               "add_per_run": ADD_PER_RUN, "counts": counts, "questions": bank}
    BANK_PATH.parent.mkdir(exist_ok=True)
    BANK_PATH.write_text(json.dumps(payload, ensure_ascii=False, indent=1) + "\n")
    print(f"wrote {len(bank)} questions; counts={counts}; added={added}")
    if any(counts[d] < MIN_PER_DOMAIN for d in DOMAINS):
        raise SystemExit("domain below 30 questions")

if __name__ == "__main__":
    main()
