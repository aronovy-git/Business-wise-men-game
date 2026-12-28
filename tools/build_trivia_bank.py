#!/usr/bin/env python3
"""Build the single Trivia bank (data/trivia_bank.json) from Open Trivia DB.
Run weekly by GitHub Actions; no credentials, no proxy server."""
import hashlib, html, json, random, urllib.request, pathlib, datetime
ELO={"easy":900,"medium":1200,"hard":1500}
out=[]
for diff in ELO:
    url=f"https://opentdb.com/api.php?amount=50&difficulty={diff}&type=multiple"
    with urllib.request.urlopen(url,timeout=30) as r:
        data=json.load(r)
    for q in data.get("results",[]):
        question=html.unescape(q["question"]); correct=html.unescape(q["correct_answer"])
        options=[html.unescape(x) for x in q["incorrect_answers"]]+[correct]
        random.Random(hashlib.sha256(question.encode()).hexdigest()).shuffle(options)
        out.append({"id":hashlib.sha256(question.encode()).hexdigest()[:16],
            "question":question,"answers":options,"correct":options.index(correct),
            "elo":ELO[diff],"difficulty":diff,"category":html.unescape(q.get("category","general"))})
bank={"generated_at":datetime.datetime.now(datetime.timezone.utc).isoformat(),"questions":out}
path=pathlib.Path("data/trivia_bank.json");path.parent.mkdir(exist_ok=True)
path.write_text(json.dumps(bank,ensure_ascii=False,indent=1))
print(f"wrote {len(out)} questions to {path}")
