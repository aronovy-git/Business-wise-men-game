#!/usr/bin/env python3
"""Extract all player-facing texts of «Праведник и Бизнесмен» into review tables.

Sources: scripts/i18n.gd, board_data.gd, rules_text.gd, questions.gd,
confession_questions.gd. Game code is only read, never modified.
Outputs (next to this script): texts.md, texts.csv, questions.md, questions.csv
"""
import csv
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "scripts"
OUT = pathlib.Path(__file__).resolve().parent


# ---------- tiny GDScript literal parser ----------
class Parser:
    def __init__(self, text, pos=0):
        self.s = text
        self.i = pos

    def skip(self):
        while self.i < len(self.s):
            c = self.s[self.i]
            if c in " \t\r\n":
                self.i += 1
            elif c == "#":
                while self.i < len(self.s) and self.s[self.i] != "\n":
                    self.i += 1
            else:
                break

    def parse(self):
        self.skip()
        c = self.s[self.i]
        if c == '"':
            return self.string()
        if c == "[":
            return self.array()
        if c == "{":
            return self.dict()
        if c == "(":
            self.i += 1
            vals = []
            while True:
                self.skip()
                if self.s[self.i] == ")":
                    self.i += 1
                    return vals
                vals.append(self.parse())
                self.skip()
                if self.s[self.i] == ",":
                    self.i += 1
        m = re.match(r"-?\d+(?:\.\d+)?", self.s[self.i:])
        if m:
            self.i += len(m.group(0))
            return float(m.group(0)) if "." in m.group(0) else int(m.group(0))
        m = re.match(r"[A-Za-z_][A-Za-z0-9_]*", self.s[self.i:])
        if m:
            self.i += len(m.group(0))
            return {"true": True, "false": False, "null": None}.get(m.group(0), m.group(0))
        raise ValueError(f"unexpected {c!r} at {self.i}: {self.s[self.i:self.i+60]!r}")

    def string(self):
        if self.s.startswith('"""', self.i):
            end = self.s.index('"""', self.i + 3)
            val = self.s[self.i + 3:end]
            self.i = end + 3
            return val
        self.i += 1
        out = []
        while True:
            c = self.s[self.i]
            if c == "\\":
                n = self.s[self.i + 1]
                out.append({"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\"}.get(n, n))
                self.i += 2
            elif c == '"':
                self.i += 1
                return "".join(out)
            else:
                out.append(c)
                self.i += 1

    def array(self):
        self.i += 1
        vals = []
        while True:
            self.skip()
            if self.s[self.i] == "]":
                self.i += 1
                return vals
            vals.append(self.parse())
            self.skip()
            if self.s[self.i] == ",":
                self.i += 1

    def dict(self):
        self.i += 1
        vals = {}
        while True:
            self.skip()
            if self.s[self.i] == "}":
                self.i += 1
                return vals
            key = self.parse()
            self.skip()
            assert self.s[self.i] == ":", self.s[self.i:self.i + 40]
            self.i += 1
            vals[key] = self.parse()
            self.skip()
            if self.s[self.i] == ",":
                self.i += 1


def const_value(text, name):
    m = re.search(rf"^const {name} := ", text, re.M)
    assert m, name
    return Parser(text, m.end()).parse()


def read(name):
    return (SCRIPTS / name).read_text(encoding="utf-8")


# ---------- categorisation ----------
def area_of(key):
    k = key
    rules = [
        (("card_", "cards_", "insider_"), "Карточки на круг (Благословение, карточки Бизнесмена)"),
        (("trade_",), "Обмен акциями"),
        (("donate",), "Пожертвование (цдака)"),
        (("buy_shares", "buy_counter", "profile_", "match_", "tip_profile"), "Переговоры о покупке акций"),
        (("stats_", "chart_", "standings"), "Статистика и рейтинг"),
        (("narr_",), "Озвучка событий (TTS)"),
        (("voice_",), "Вопрос по правилам (голос/текст)"),
        (("save_", "load_", "short_save", "short_load", "tip_save", "tip_load",
          "controls_group", "short_leave", "tip_leave"), "Сохранение, загрузка, выход"),
        (("settings", "theme", "contrast", "brightness", "language", "narration",
          "token_animation", "auto_end_turn", "satirical", "version", "update",
          "breadcrumb", "short_check_update", "tip_check_update", "short_update",
          "short_later"), "Настройки и обновление"),
        (("question_", "mitzvah", "tip_mitzvah", "short_mitzvah"), "Заповедь и вопросы"),
        (("trial", "tip_trial"), "Испытание при убытке бизнеса"),
        (("tithe",), "Десятина (маасер)"),
        (("contract", "break_contract"), "Трудовой контракт"),
        (("ability", "choose_skill", "choose_profession", "skill_choice",
          "profession_choice"), "Навыки и профессии"),
        (("popup_", "section_", "key_numbers", "your_share", "owner_", "dividends_line",
          "shareholders", "tab_", "object_log", "portfolio", "centre_card_tile"),
         "Карточки игрока и клетки"),
        (("test_", "short_test", "tip_test", "tip_stop"), "Тестовые прогоны"),
        (("turn_card", "tip_turn_card"), "Карточка итога хода"),
        (("op_",), "Названия операций (для комиссии банкира)"),
        (("group_",), "Группы предприятий"),
        (("lobby", "host", "join", "discovered", "status_", "players_", "game_length",
          "laps_", "play_bot", "bot", "character", "confession", "worship", "your_name",
          "your_role", "role_", "manual_ip", "short_host", "short_join", "short_play",
          "short_ip", "short_start", "tip_host", "tip_join", "tip_play_bot",
          "cancel_host", "tip_cancel_host", "name_note", "player_default", "app_title",
          "cancel_back", "start_game", "local_ip", "local_ip_none", "your_confession",
          "righteous", "businessman", "bank", "bots_caption"), "Лобби и подключение"),
        (("log_", "tile_"), "Доска и журнал (подписи)"),
        (("action_", "enterprise_choice", "business_", "roll", "end_turn", "your_turn",
          "turn_of", "dice_result", "open_question", "waiting", "agree", "refuse",
          "decline", "accept", "event_ok", "game_over", "coeff_suffix", "short_business",
          "short_table", "short_buy", "tip_business", "tip_dice_table"),
         "Ход и действия на клетке"),
        (("short_", "tip_", "close", "cancel", "leave", "stop", "rules_button", "nothing"), "Кнопки и тултипы (общие)"),
        (("coins", "shares_word", "points_short", "lap_word", "skills_word",
          "professions_word", "you_suffix", "disconnected", "skip_turn", "ranges_note"),
         "Доска и журнал (подписи)"),
    ]
    for prefixes, area in rules:
        if k.startswith(prefixes) or k in prefixes:
            return area
    return "Прочий интерфейс"


def kind_of(key):
    if key.startswith("short_"):
        return "короткая подпись кнопки (иконка + подпись)"
    if key.startswith("tip_"):
        return "тултип при удержании иконки"
    if key.endswith("_title") or key.endswith("_button"):
        return "заголовок окна / кнопка"
    if key.startswith("status_"):
        return "статусная строка"
    if key.startswith("narr_"):
        return "фраза озвучки"
    if key.startswith("card_name_"):
        return "название карточки"
    if key.startswith("card_tip_"):
        return "описание карточки (тултип)"
    if key.startswith("popup_"):
        return "строка карточки игрока/клетки"
    if key.startswith("stats_"):
        return "строка статистики"
    return "текст интерфейса"


rows = []  # (group, purpose, key, ru, he, en)


def add(group, purpose, key, ru, he, en):
    rows.append((group, purpose, str(key), ru or "", he or "", en or ""))


i18n = read("i18n.gd")
board = read("board_data.gd")

# 1. UI strings
strings = const_value(i18n, "STRINGS")
for key, vals in strings.items():
    add(area_of(key), kind_of(key), key, vals[0], vals[1], vals[2])

# 2. Log templates
for key, vals in const_value(i18n, "LOG_TEMPLATES").items():
    add("Журнал событий (записи операций)", "шаблон записи журнала", f"log:{key}", vals[0], vals[1], vals[2])

# 3. Board tiles: RU names/groups from board_data get_tiles, HE/EN from TILE_NAMES
tile_names = const_value(i18n, "TILE_NAMES")
tiles_ru = []
body = board[board.index("static func get_tiles"):]
for m in re.finditer(r'\{"name": "([^"]+)", "type": "(\w+)"|_(ent|loss|mitz)\("([^"]+)"(?:, \d+, \d+, "([^"]+)")?', body):
    if m.group(1):
        tiles_ru.append((m.group(1), m.group(2), "заповеди"))
    else:
        kind = {"ent": "enterprise", "loss": "loss", "mitz": "mitzvah"}[m.group(3)]
        tiles_ru.append((m.group(4), kind, m.group(5) or ("убытки" if kind == "loss" else "заповеди")))
    if len(tiles_ru) == 40:
        break
type_ru = {"start": "СТАРТ", "enterprise": "предприятие", "loss": "убыточная клетка",
           "mitzvah": "клетка заповедей"}
for idx, (name, kind, group) in enumerate(tiles_ru):
    he, en = tile_names[idx]
    add("Клетки доски (названия)", f"клетка {idx}: {type_ru[kind]}, группа «{group}»",
        f"tile_{idx}", name, he, en)

# 4. Skills / professions
for key, vals in const_value(i18n, "SKILL_NAMES").items():
    add("Навыки и профессии (названия)", "духовный навык", key, key, vals[0], vals[1])
for key, vals in const_value(i18n, "PROFESSION_NAMES").items():
    add("Навыки и профессии (названия)", "профессия Бизнесмена", key, key, vals[0], vals[1])

# 5. Mitzvah events (board EVENT_MAP RU + EVENT_NAMES HE/EN)
event_map = const_value(board, "EVENT_MAP")
event_names = const_value(i18n, "EVENT_NAMES")
for idx in sorted(event_map):
    skill, name = event_map[idx]
    he, en = event_names[idx]
    add("События заповеди (названия)", f"клетка {idx} «{tiles_ru[idx][0]}», нужен навык: {skill}",
        f"event_{idx}", name, he, en)

# 6. Service events (PROFESSION_MAP RU + SERVICE_EVENT_NAMES HE/EN)
prof_map = const_value(board, "PROFESSION_MAP")
service_names = const_value(i18n, "SERVICE_EVENT_NAMES")
for idx in sorted(prof_map):
    prof, name = prof_map[idx]
    he, en = service_names[idx]
    add("События услуги в бизнесе (названия)",
        f"предприятие {idx} «{tiles_ru[idx][0]}», нужна профессия: {prof}",
        f"service_event_{idx}", name, he, en)

# 7. Trials (board TRIALS RU + TRIAL_TEXTS HE/EN)
trials_ru = const_value(board, "TRIALS")
trials_i18n = const_value(i18n, "TRIAL_TEXTS")
for i, (ru, pair) in enumerate(zip(trials_ru, trials_i18n)):
    add("Испытание при убытке бизнеса", "заголовок испытания", f"trial_{i}_title",
        ru["title"], pair[0][0], pair[1][0])
    add("Испытание при убытке бизнеса", "текст соблазна схитрить", f"trial_{i}_text",
        ru["text"], pair[0][1], pair[1][1])

# 8. Confessions and mentor events
for key, vals in const_value(i18n, "CONFESSION_NAMES").items():
    add("Конфессии и наставники", "название конфессии (духовного пути)", key, vals[0], vals[1], vals[2])
for conf, kinds in const_value(i18n, "WORSHIP_EVENT_NAMES").items():
    for kind, vals in kinds.items():
        add("Конфессии и наставники", f"событие наставника: {conf}, вид {kind}",
            f"{conf}_{kind}", vals[0], vals[1], vals[2])

# 8b. Confession-adaptive tile/event names (v1.26)
for const_name, label in (("CONFESSION_TILE_NAMES", "клетка"), ("CONFESSION_EVENT_NAMES", "событие")):
    for idx, by_conf in const_value(i18n, const_name).items():
        for conf, vals in by_conf.items():
            add("Названия по конфессии", f"{label} {idx}, конфессия {conf}",
                f"{const_name.lower()}_{idx}_{conf}", vals[0], vals[1], vals[2])

# 8c. Light-comic mode strings (v1.26): full comic variants per language
comic = const_value(i18n, "COMIC")
for key in sorted(comic["ru"]):
    add("Лайт-комический режим", "комический вариант строки (фолбэк — обычный перевод)",
        f"comic:{key}", comic["ru"].get(key, ""), comic["he"].get(key, ""),
        comic["en"].get(key, ""))

# 9. Satire frames + term swaps (legacy fallback in satirise(), strings without comic variant)
for i, vals in enumerate(const_value(i18n, "SATIRE_FRAMES")):
    add("Сатирический режим", "бюрократическая рамка перед текстом журнала",
        f"satire_frame_{i}", vals[0], vals[1], vals[2])
swaps_src = re.search(r"var swaps := \{(.*?)\n\t\}", i18n, re.S).group(1)
swaps = Parser("{" + swaps_src + "}").parse()
swap_keys = list(swaps["ru"])
for i in range(max(len(v) for v in swaps.values())):
    def pair(lang):
        p = swaps[lang][i] if i < len(swaps[lang]) else ["", ""]
        return f"«{p[0]}» → «{p[1]}»"
    add("Сатирический режим", "замена термина в сатирическом режиме",
        f"satire_swap_{i}", pair("ru"), pair("he"), pair("en"))

# 10. Legacy log phrases (old-format journal entries only)
for i, vals in enumerate(const_value(i18n, "LOG_PHRASES")):
    add("Журнал: устаревшие фразы перевода",
        "фразовая замена для старых записей журнала (новые — шаблоны выше)",
        f"log_phrase_{i}", vals[0], vals[1], vals[2])

# 11. Rules text, section by section
rules = const_value(read("rules_text.gd"), "RULES")
def sections(text):
    parts = [p.strip() for p in text.strip().split("\n\n") if p.strip()]
    return [(p.split("\n")[0].strip(), p) for p in parts]
sec = {lang: sections(rules[lang]) for lang in ("ru", "he", "en")}
n_sec = max(len(v) for v in sec.values())
for i in range(n_sec):
    def get(lang):
        return sec[lang][i] if i < len(sec[lang]) else ("", "")
    add("Правила игры (текст в игре)", f"раздел правил: {get('ru')[0]}",
        f"rules_section_{i + 1}", get("ru")[1], get("he")[1], get("en")[1])

# ---------- questions (separate table) ----------
def parse_q_calls(text):
    out = []
    for m in re.finditer(r"_q\(", text):
        if "static func" in text[max(0, m.start() - 20):m.start()]:
            continue
        args = Parser(text, m.end() - 1).parse()
        out.append({"q": args[0], "options": args[1], "answer": args[2], "explain": args[3]})
    return out


conf_ru_name = {"judaism": "Иудаизм", "islam": "Ислам",
                "christianity": "Христианство", "atheism": "Безбожник (наука)"}
questions = {}  # confession -> lang -> list
questions["judaism"] = {"ru": parse_q_calls(read("questions.gd"))}
for lang, const in (("he", "QUESTIONS_HE"), ("en", "QUESTIONS_EN")):
    raw = const_value(i18n, const)
    questions["judaism"][lang] = [
        {"q": q, "options": opts, "answer": questions["judaism"]["ru"][i]["answer"],
         "explain": expl} for i, (q, opts, expl) in enumerate(raw)]
cq = read("confession_questions.gd")
for conf in ("islam", "christianity", "atheism"):
    questions[conf] = {}
    for lang in ("ru", "he", "en"):
        start = cq.index(f"static func _{conf}_{lang}()")
        nxt = cq.find("static func _", start + 10)
        questions[conf][lang] = parse_q_calls(cq[start:nxt if nxt > 0 else len(cq)])

qrows = []
for conf in ("judaism", "islam", "christianity", "atheism"):
    group = f"Вопросы заповеди: {conf_ru_name[conf]}"
    for i in range(len(questions[conf]["ru"])):
        base = f"{conf}_q{i + 1:02d}"
        qrows.append((group, f"вопрос {i + 1}", f"{base}_question",
                      questions[conf]["ru"][i]["q"], questions[conf]["he"][i]["q"],
                      questions[conf]["en"][i]["q"]))
        for j in range(len(questions[conf]["ru"][i]["options"])):
            correct = " (правильный ответ)" if j == questions[conf]["ru"][i]["answer"] else ""
            qrows.append((group, f"вопрос {i + 1}, вариант {j + 1}{correct}",
                          f"{base}_option_{j + 1}",
                          questions[conf]["ru"][i]["options"][j],
                          questions[conf]["he"][i]["options"][j],
                          questions[conf]["en"][i]["options"][j]))
        qrows.append((group, f"вопрос {i + 1}, пояснение ответа", f"{base}_explain",
                      questions[conf]["ru"][i]["explain"], questions[conf]["he"][i]["explain"],
                      questions[conf]["en"][i]["explain"]))

# ---------- output ----------
GROUP_ORDER = [
    "Лобби и подключение", "Ход и действия на клетке", "Кнопки и тултипы (общие)",
    "Переговоры о покупке акций", "Заповедь и вопросы", "Испытание при убытке бизнеса",
    "Обмен акциями", "Пожертвование (цдака)", "Десятина (маасер)", "Трудовой контракт",
    "Навыки и профессии", "Карточки на круг (Благословение, карточки Бизнесмена)",
    "Карточка итога хода", "Карточки игрока и клетки", "Статистика и рейтинг",
    "Сохранение, загрузка, выход", "Настройки и обновление", "Озвучка событий (TTS)",
    "Вопрос по правилам (голос/текст)", "Тестовые прогоны", "Доска и журнал (подписи)",
    "Клетки доски (названия)", "Группы предприятий", "Навыки и профессии (названия)",
    "События заповеди (названия)", "События услуги в бизнесе (названия)",
    "Конфессии и наставники", "Названия операций (для комиссии банкира)",
    "Журнал событий (записи операций)", "Сатирический режим",
    "Журнал: устаревшие фразы перевода", "Правила игры (текст в игре)",
    "Прочий интерфейс",
]


def write_table(data, md_name, csv_name, title, intro):
    groups = []
    for r in data:
        if r[0] not in groups:
            groups.append(r[0])
    groups.sort(key=lambda g: GROUP_ORDER.index(g) if g in GROUP_ORDER else 99)
    ordered = [r for g in groups for r in data if r[0] == g]

    with open(OUT / csv_name, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["№", "Группа", "Где / предназначение", "Ключ", "Русский", "Иврит", "Английский"])
        for i, r in enumerate(ordered, 1):
            w.writerow([i, r[0], r[1], r[2], r[3], r[4], r[5]])

    def cell(t):
        return t.replace("|", "\\|").replace("\r\n", "<br>").replace("\n", "<br>")

    lines = [f"# {title}", "", intro, "",
             f"Всего строк: **{len(ordered)}**. Группы и количество строк:", ""]
    for g in groups:
        lines.append(f"- {g}: {sum(1 for r in ordered if r[0] == g)}")
    n = 0
    for g in groups:
        lines += ["", f"## {g}", "",
                  "| № | Где / предназначение | Ключ | Русский | Иврит | Английский |",
                  "|---|---|---|---|---|---|"]
        for r in [x for x in ordered if x[0] == g]:
            n += 1
            lines.append(f"| {n} | {cell(r[1])} | `{r[2]}` | {cell(r[3])} | {cell(r[4])} | {cell(r[5])} |")
    (OUT / md_name).write_text("\n".join(lines) + "\n", encoding="utf-8")
    return ordered, groups


intro = (
    "Все тексты игры «Праведник и Бизнесмен», сопровождающие кнопки, операции, "
    "события и диалоги: извлечено из `scripts/i18n.gd`, `scripts/board_data.gd` "
    "и `scripts/rules_text.gd` (версия 1.25). Вопросы заповеди — в отдельном "
    "файле `questions.md` / `questions.csv`.\n\n"
    "Как править: меняйте текст в колонках «Русский» / «Иврит» / «Английский», "
    "колонку «Ключ» не трогайте — по ней текст вставляется обратно в код. "
    "Плейсхолдеры `%s` (подставляется имя/число/название) и `%d` (число), а также "
    "`%%` (знак процента) должны сохраняться и идти в том же порядке во всех трёх "
    "языках. Перенос строки внутри текста показан как `<br>` в Markdown и настоящим "
    "переносом в CSV."
)
ordered, groups = write_table(rows, "texts.md", "texts.csv",
                              "Тексты игры «Праведник и Бизнесмен» — таблица для правок", intro)
qordered, qgroups = write_table(
    qrows, "questions.md", "questions.csv",
    "Вопросы заповеди — таблица для правок",
    "Вопросы действия «Заповедь» по конфессиям: вопрос, варианты ответа "
    "(правильный отмечен в колонке «Где / предназначение») и пояснение, на трёх "
    "языках. Порядок вопросов и индекс правильного ответа одинаковы во всех языках; "
    "колонку «Ключ» не менять.")
print(f"texts: {len(ordered)} rows, {len(groups)} groups")
for g in groups:
    print(f"  {g}: {sum(1 for r in ordered if r[0] == g)}")
print(f"questions: {len(qordered)} rows")
for conf in questions:
    print(f"  {conf}: " + ", ".join(f"{l}={len(questions[conf][l])}" for l in questions[conf]))
print("rules sections:", {k: len(v) for k, v in sec.items()})
