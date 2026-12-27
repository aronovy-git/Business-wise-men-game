extends Control
## «Мудрец и Бизнесмен» — настольная игра для телефонов в одной Wi-Fi сети.
##
## Архитектура:
## - Один игрок — хост (ENet, порт 7777) и единственная инстанция, которая
##   меняет состояние игры: кубики, деньги, очки праведности, контракты,
##   правильность ответов на вопросы. Клиенты шлют request_* RPC, хост
##   проверяет их (тот ли игрок, та ли фаза) и рассылает полное состояние
##   через sync_state(). Для игры на 2-4 человек это просто и надёжно.
## - Режим против ботов работает полностью офлайн и использует те же
##   host-функции правил: бот — просто игрок, чьи решения принимает
##   небольшая эвристика.
## - Поиск хоста в локальной сети — UDP broadcast (порт 7778) в лобби;
##   ручной ввод IP всегда работает как запасной вариант.

const BotAI := preload("res://scripts/bot_ai.gd")
const ConceptRules := preload("res://scripts/concept_rules.gd")
const BoardGeometry := preload("res://scripts/board_geometry.gd")
const LapEventManager := preload("res://scripts/lap_event_manager.gd")
const AdaptiveTabRow := preload("res://scripts/adaptive_tab_row.gd")
const VoiceCommandControllerScript := preload("res://scripts/voice_command_controller.gd")
const LobbyHubScript := preload("res://scripts/lobby_hub.gd")
const StartupDiagnosticsScript := preload("res://scripts/startup_diagnostics.gd")
const JsonConfig := preload("res://scripts/json_config.gd")
const VersionUtils := preload("res://scripts/version_utils.gd")
const ColorUtils := preload("res://scripts/color_utils.gd")
const LogHighlight := preload("res://scripts/log_highlight.gd")
const GameMath := preload("res://scripts/game_math.gd")
const HostCode := preload("res://scripts/host_code.gd")
const SaveRefs := preload("res://scripts/save_refs.gd")
const GAME_VERSION := "5.0.9"
const GAME_VERSION_CODE := 64
const CENTRE_PANEL_LINES := 4  # fixed height of centre info/mini-log panels
const CENTRE_PANELS_MAX_WIDTH := 600.0
const CENTRE_PANELS_WIDTH_FRACTION := 0.72  # of the inner board area
# п.47: адрес маленького файла последней версии (JSON или текст вида
# "1.24 https://.../wifi-board-game-debug.apk"). Пусто = проверка
# выключена и игра работает полностью офлайн; родитель при каждой
# сборке обновляет файл по этому адресу и вписывает адрес сюда.
const UPDATE_CHECK_URL := ""
const PORT := 7777
const DISCOVERY_PORT := 7778
const DISCOVERY_MAGIC := "WIFIBOARD1"
const MAX_PLAYERS := 8
const START_MONEY := 2000
const START_BUDGET := 2400
const COINS_PER_MORALITY := 15
const PASS_START_BONUS := 8500
const VIEW_W := 1280.0
const VIEW_H := 720.0
# п.38: периметр толще, центр компактнее — боковые клетки шире,
# верхние/нижние выше, чем при равномерной сетке 11×11.
const SIDE_W := 176.0  # п.9: клетки ещё крупнее за счёт компактного центра  # ширина левого/правого столбца клеток
const TOP_H := 104.0    # высота верхнего/нижнего ряда клеток
const BANK_EMPLOYER := -1
const MUNICIPALITY := -2
const NPC_EMPLOYER := -3  # invisible background NPC service pool
const CONTRACT_PENALTY := 80
const TITHE_POINTS_GAIN := 1
const TITHE_POINTS_LOSS := 1
const MITZVAH_POINTS := 3
const MITZVAH_ONLY_POINTS := 3  # клетки только заповедей дают чуть больше
const MITZVAH_CONSOLATION := 0  # wisdom pace: wrong study answer gives no wisdom
const DIVIDEND_RATE := 0.125  # дивиденды в конце круга: доля стоимости акций
# Победа — только по очкам заповедей (v1.7). Деньги и акции решают лишь
# при равенстве очков. Пожертвование превращает капитал в очки:
# DONATE_POINTS_PER_100 очков за каждые 100 монет стоимости.
const DONATE_POINTS_PER_100 := 4.0
# п.37 (мягкий бизнес): результат — непрерывный случайный процент ставки
# от −100% до +100% вместо полос бизнес-кубика. Смягчение: прибыль не-хозяина
# 60% деньгами / 40% акциями, услуга реже и дешевле (см. ниже).
const BUSINESS_CASH_SHARE := 0.60  # доля прибыли не-хозяина деньгами, остальное акциями
const SERVICE_FEE_SCALE := 0.80  # плата за услугу при бизнесе = 70% базовой
# Навыки Праведника: порог каждого навыка зависит от прибыльности
# (эксперимент после v1.12): сильные навыки открываются позже, слабые
# раньше. Три выбора (слоты) открываются при 30/80/120 очках; в каждом
# выборе доступны навыки, чей личный порог уже достигнут. Так в первом
# выборе только кантор/учитель, во втором — шохет/моэль/софер, цадик
# только в третьем. Всего не больше трёх навыков.
const SKILL_THRESHOLDS := {"цадик": 120, "имам": 120, "священник": 120, "учёный": 120, "шохет": 80, "моэль": 50, "софер": 50, "кантор": 30, "учитель": 30}
const SKILL_SLOT_THRESHOLDS := [30, 80, 120]
const SKILLS := ["шохет", "моэль", "цадик", "имам", "священник", "учёный", "софер", "кантор", "учитель"]
# Конфессии (духовные пути): игрок выбирает в лобби. Конфессия определяет
# только верхнего духовного наставника (цадик/имам/священник, порог 120,
# плата события 85 — равные), набор вопросов и название события наставника
# (синагога/мечеть/церковь и т.д.). Остальные навыки (шохет, моэль, софер,
# кантор, учитель) доступны всем независимо от конфессии.
const CONFESSIONS := ["judaism", "islam", "christianity", "science"]
const CONFESSION_LEADER := {"judaism": "цадик", "islam": "имам", "christianity": "священник", "science": "учёный"}
const LEADER_SKILLS := ["цадик", "имам", "священник", "учёный"]
const EVENT_CHANCE := 0.45  # шанс события вместо вопроса при выборе заповеди
const EVENT_POINTS := 6  # очки заповеди действующему игроку за событие
const EVENT_HOLDER_POINTS := 2  # очки исполнителю навыка
const EVENT_PAY := {"шохет": 75, "моэль": 100, "цадик": 95, "имам": 95, "священник": 95, "учёный": 95, "софер": 80, "кантор": 65, "учитель": 60}
# Профессии Бизнесмена: порог каждой профессии зависит от прибыльности
# (эксперимент после v1.12). Три выбора (слоты) открываются при капитале
# 1900/2500/3000; в каждом выборе доступны профессии, чей личный порог
# достигнут. Стартовый капитал 2100 открывает первый выбор, но в нём
# только адвокат/врач/банкир; строитель — только в третьем выборе.
# Всего не больше трёх профессий.
# v1.18 п.20: допуск Бизнесмена — по стоимости АКЦИЙ (не деньги+акции),
# сильные профессии позже: строитель/банкир/врач/адвокат дают больше дохода.
const CEO_COEFF := 1.25  # п.4: CEO — всё деловое улучшается на 25%
const SPIRITUAL_COEFF := 8.0 / 6.0  # п.5: у обычного 6, у Цадика/наставника 8
const PROFESSION_THRESHOLDS := {"CEO": 14000, "строитель": 9000, "банкир": 8000, "врач": 7000, "адвокат": 6000, "торговец": 5000, "повар": 4000, "водитель": 3000}  # стоимость акций в экономике ₪
const PROFESSION_SLOT_THRESHOLDS := [3000, 6500, 10000]  # стоимость акций
const PROFESSIONS := ["повар", "банкир", "торговец", "строитель", "врач", "водитель", "адвокат", "CEO"]
const ABILITY_CAP := 3
# Цены приобретения/продвижения (v1.14, пункт 3): сильные дороже, слабые дешевле.
# Порог очков/капитала — допуск, цена платится деньгами и для навыков, и для профессий.
const ABILITY_PRICES := {"цадик": [340, 260, 340], "имам": [340, 260, 340], "священник": [340, 260, 340], "учёный": [340, 260, 340], "шохет": [140, 110, 140], "софер": [130, 100, 130], "кантор": [110, 90, 110], "учитель": [120, 90, 120], "моэль": [100, 80, 100], "строитель": [3300, 2550, 3300], "банкир": [3300, 2550, 3300], "торговец": [2850, 2250, 2850], "повар": [2550, 1950, 2550], "адвокат": [2400, 1800, 2400], "врач": [2250, 1800, 2250], "водитель": [1950, 1500, 1950], "CEO": [9900, 7800, 9900]}  # п.4: CEO очень дорогой
const ABILITY_LEVEL_MULT := [1.0, 1.25, 1.5]  # плата L2 +25%, L3 +50% (настроено симуляциями v1.14)
const ABILITY_LEVEL_POINTS := [2, 3, 4]  # очки исполнителя по уровню
const BANKER_COMMISSION_RATE := 0.01  # банкир получает 1% с банковских операций: 5% давали ~600 монет/партию комиссии и перегревали профессию (симуляции эксперимента)
const PROFESSION_EVENT_CHANCE := 0.25  # шанс события услуги при выборе бизнеса (п.37: было 0.25)
const PROFESSION_EVENT_POINTS := 3  # очки заповеди плательщику за услугу
const PROFESSION_PAY := {"повар": 100, "банкир": 120, "торговец": 90, "строитель": 110, "врач": 115, "водитель": 80, "адвокат": 120}
const PENALTY_PROFESSION_SHARE := 0.5  # доля платежа штрафной клетки владельцу профессии (v1.12), остальное — банк
const REVALUATION_MAX_PCT := 0.20  # переоценка предприятий: ±20% за круг, сумма ноль
const TRIAL_WITHSTAND_POINTS := 2  # устоять в испытании: очки заповеди
const TRIAL_CHEAT_POINTS := -6  # схитрить: штраф очков (не делится по контракту)
# п.50/51: одноразовые карточки на круг. Цена пропорциональна
# крутости/усилиям и капиталу игрока (деньги+акции), а также
# оставшейся части круга: чем ближе СТАРТ позади, тем дешевле
# (минимум 40% полной цены). base + rate*капитал, округление до 10.
# Праведник покупает «Благословение», Бизнесмен — карточки ниже,
# включая «Всё схвачено». Каждая карточка — один раз за круг.
const CARD_DEFS := {
	"blessing": {"role": "sage", "base": 500, "rate": 0.09, "icon": "angel"},
	"good_name": {"role": "sage", "base": 150, "rate": 0.025, "icon": "scales"},
	"intercession": {"role": "sage", "base": 200, "rate": 0.035, "icon": "shield"},
	"inspiration": {"role": "sage", "base": 250, "rate": 0.04, "icon": "points"},
	"generous_hand": {"role": "sage", "base": 200, "rate": 0.03, "icon": "charity"},
	"bank_friend": {"role": "businessman", "base": 125, "rate": 0.02, "icon": "bank"},
	"accountant": {"role": "businessman", "base": 175, "rate": 0.025, "icon": "table"},
	"lawyer": {"role": "businessman", "base": 225, "rate": 0.035, "icon": "lawsuit"},
	"insider": {"role": "businessman", "base": 175, "rate": 0.025, "icon": "eye"},
	"lobbyist": {"role": "businessman", "base": 400, "rate": 0.05, "icon": "person"},
	"raider": {"role": "businessman", "base": 550, "rate": 0.065, "icon": "up"},
	"credit_line": {"role": "businessman", "base": 300, "rate": 0.04, "icon": "contract"},
	"monopolist": {"role": "businessman", "base": 500, "rate": 0.06, "icon": "chart"},
	"grey_scheme": {"role": "businessman", "base": 650, "rate": 0.075, "icon": "devil"},
	"all_fixed": {"role": "businessman", "base": 1000, "rate": 0.11, "icon": "shield"},
}
const PROFESSION_JOY_ACQUIRE := 6
const PROFESSION_JOY_PROMOTE := 3
const PROFESSION_JOY_LAP := 3  # половина регулярного кайфа профессии
const PROFESSION_JOY_BUSINESS := 3  # вторая половина: успешный Бизнес
const PROFESSION_STUDY_BONUS := 1  # +1 морали за верную Учёбу в круг профессии
const PROFESSION_EXPENSIVE_PRICE := 3300  # банкир/строитель/CEO: обучение 2 круга, остальные 1
const CARD_ORDER := ["blessing", "good_name", "intercession", "inspiration", "generous_hand", "bank_friend", "accountant", "lawyer", "insider", "lobbyist", "raider", "credit_line", "monopolist", "grey_scheme", "all_fixed"]
const TEST_RUN_MAX_STEPS := 8000
const TEST_RUN_STEP_DELAY := 0.42

const THEMES := {
	"classic": {"name": "Классическая", "bg": "#e8f3e8", "panel": "#ffffff", "centre": "#f7fbf3", "tile": "#ffffff", "text": "#1d2b1f", "accent": "#2e7d32"},
	# Элегантная карточная тема в голубых тонах (v1.6): глубокий синий,
	# бледно-голубые акценты и серебристо-белый текст. accent_pressed
	# темнее акцента-рамки, чтобы белый текст нажатой кнопки читался.
	"blue": {"name": "Голубая элегантная", "bg": "#07182f", "panel": "#10294d", "centre": "#0c2140", "tile": "#17365f", "text": "#f4f8ff", "accent": "#7fc4f0", "accent_pressed": "#1d5f9e"},
	"dark": {"name": "Тёмная контрастная", "bg": "#101418", "panel": "#1c242e", "centre": "#161e27", "tile": "#232e3a", "text": "#f2f5f7", "accent": "#ffd54f"},
	"light": {"name": "Светлая", "bg": "#f5f7fa", "panel": "#ffffff", "centre": "#ffffff", "tile": "#ffffff", "text": "#20242a", "accent": "#1565c0"},
	"colorblind": {"name": "Для дальтоников", "bg": "#eef2f5", "panel": "#ffffff", "centre": "#f7f9fb", "tile": "#ffffff", "text": "#111111", "accent": "#0072b2"},
	# v4.2: Нео-Монополия / премиальный финтех. Стеклянные панели
	# реализуются полупрозрачной заливкой + тонкой рамкой + тенью:
	# настоящее размытие фона в Compatibility renderer недоступно.
	"neo": {"name": "Нео-Монополия", "bg": "#121619", "panel": "#1B2226", "centre": "#121619", "tile": "#232B30", "text": "#E6EDF3", "accent": "#2EA043", "accent2": "#D4A72C", "accent_pressed": "#1B8A5A", "border": "#2A3441", "secondary": "#30363D", "tile_business": "#388BFD", "tile_mitzvah": "#1B8A5A", "tile_penalty": "#D9531E", "tile_start": "#2EA043", "radius": 8, "panel_alpha": 1.0},
	# v4.2: Восточная миниатюра и пергамент.
	"parchment": {"name": "Пергамент", "bg": "#E8DCC0", "panel": "#F5EEDB", "centre": "#EFE3C8", "tile": "#F8F1DE", "text": "#2C221E", "accent": "#4A6B53", "accent2": "#B8860B", "accent_pressed": "#38523F", "border": "#B8860B", "secondary": "#E7DCC0", "tile_business": "#B8860B", "tile_mitzvah": "#4A6B53", "tile_penalty": "#A65A3E", "tile_start": "#4A6B53", "radius": 10, "panel_alpha": 1.0},
}
const THEME_ORDER := ["neo", "parchment", "classic", "blue", "dark", "light", "colorblind"]

# --- состояние игры (синхронизируется хостом) ---
var tiles: Array = []
var players: Dictionary = {}   # peer id -> словарь игрока
var player_order: Array = []
var phase: String = "lobby"    # lobby | playing | finished
var current_index: int = 0
var has_rolled: bool = false
var pending: Dictionary = {}   # ожидаемое решение: {kind, actor, ...}
var trade_offers: Array = []  # п.36: асинхронные предложения обмена, не блокируют ход
var turn_cards: Array = []  # п.42: завершённые карточки ходов {id, player, lap, entries}, синхронизируются
var turn_card_counter: int = 0
var _current_turn_card: Dictionary = {}  # только хост: собираемая карточка текущего хода
var trade_offer_counter: int = 0
var weights_random_enabled: bool = true  # п.29; самотест может выключить для точных legacy-проверок
var last_dice: Array = [0, 0]
var last_business_pct: int = 0  # п.37: последний процент бизнеса −100…+100
var last_business_shown: bool = false
var total_laps: int = 10
var standings: Array = []
var used_lap_event_ids: Array = []  # v0.3: события начала круга без повторов
var lap_event_overlay: Control = null
var lap_event_label: Label = null
var lap_event_buttons: HBoxContainer = null
var _lap_event_shown_key: String = ""
var log_lines: Array = []   # записи журнала: {lap, key, args} — структурированные, рендерятся на языке устройства
var test_run_active: bool = false   # идёт тестовый случайный круг (синхронизируется)
var test_run_generation: int = 0
var test_run_steps: int = 0
var test_run_start_laps: Dictionary = {}
var test_run_included: Dictionary = {}
var test_run_target_laps: int = 1  # выбранное число кругов тестового прогона
var test_selected_laps: int = 1  # селектор числа кругов, по умолчанию 1
var test_visualization_enabled: bool = true  # toggle: анимация/задержки или быстрый прогон
var _log_lap_override: int = 0
# Текущие рыночные стоимости предприятий (индекс клетки -> стоимость).
# Акции хранятся в номинальных единицах от базовой стоимости клетки,
# поэтому доля в процентах при переоценке не меняется, а денежная
# стоимость акций = доля × текущая стоимость предприятия.
var enterprise_values: Dictionary = {}
var enterprise_changes: Dictionary = {}  # индекс -> % изменения за последнюю переоценку
var game_stats: Dictionary = {"players": {}, "enterprises": {}, "tiles": {}}  # статистика партии (v1.11; штрафные клетки v1.12), синхронизируется хостом
var last_revalued_lap: int = 0  # последний круг, за который рынок уже переоценён
# Озвучка событий (v1.12): хост кладёт структурированные события в
# narration_events, они синхронизируются клиентам, и каждый телефон
# проговаривает их на своём языке/настройках (локально).
var narration_events: Array = []  # {id, key, args, important}
var narration_counter: int = 0
var _last_narration_id: int = 0
var _narration_initialized: bool = false
var _narration_queue: Array[String] = []
var _narration_voice_cache: Dictionary = {}
var narration_suppressed: bool = false
var _tts_turn: Dictionary = {}  # v4.5.1 агрегатор одного хода
var _tts_last_leader: int = -1
var _tts_examples: Array[String] = []
var _update_http: HTTPRequest = null  # п.47: проверка обновления при запуске
var update_overlay: Control = null
var update_label: Label = null
var _update_download_url: String = ""  # п.19: локальный игрок действует — озвучка молчит до конца хода

# --- только на хосте ---
var question_decks: Dictionary = {}  # конфессия -> колода индексов вопросов (только хост)
var question_counter: int = 0
var stats := {"questions": 0, "business": 0, "tithe": 0, "contracts": 0, "dividends": 0, "trades": 0, "prison": 0, "loss_money": 0, "majority": {}, "skills": 0, "events": 0, "event_payments": 0, "event_to_players": 0, "revaluations": 0, "market_abs_change": 0, "trials": 0, "trial_withstand": 0, "trial_cheat": 0, "trial_cheat_points_total": 0, "trial_withstand_points_total": 0, "trials_righteous": 0, "trial_withstand_righteous": 0, "trials_businessman": 0, "trial_withstand_businessman": 0, "donations": 0, "donation_value": 0, "donation_points": 0, "professions": 0, "profession_events": 0, "profession_payments": 0, "profession_to_players": 0, "min_money": {}, "negative_players": {}, "tithe_paid": 0, "tithe_skipped": 0, "share_purchases": 0, "share_purchase_spend": 0, "negotiations": 0, "neg_accepted": 0, "neg_counter": 0, "neg_refused": 0, "neg_counter_accepted": 0, "neg_counter_declined": 0, "neg_price_pct_sum": 0, "negative_occurrences": 0, "penalty_events": 0, "penalty_payments": 0, "penalty_to_players": 0, "banker_commission_total": 0, "banker_commission_count": 0, "ability_promotions": 0, "event_owner_share_total": 0, "event_performer_share_total": 0, "event_bank_share_total": 0, "tithe_profit_total": 0, "tithe_amount_total": 0, "tithe_none": 0, "cards_bought": 0, "card_spend": 0, "card_uses": 0}
var event_chance: float = EVENT_CHANCE  # можно переопределить в тестах
var profession_event_chance: float = PROFESSION_EVENT_CHANCE  # можно переопределить в тестах
var balance_config: Dictionary = {}  # v3.0 п.7: веса из balance_config.json / user:// override
var balance_config_source: String = "res://balance_config.json"
var balance_config_warning: String = ""  # broken user JSON -> defaults + screen warning
var config_package_mtimes: Dictionary = {}  # Downloads config hot-reload watch
const CONFIG_PACKAGE_FILES := ["balance_config.json", "game_model.json", "economy_presets.json", "board_themes.json", "data/balance_weights.json", "data/lap_events.json", "config/developers.json", "presets/optimistic.json", "presets/random.json", "presets/apocalypse.json"]
var relay_room_code: String = ""  # v3.0: код комнаты relay-интернета
var relay_status_text: String = ""
var relay_broker_reached: bool = false
var model_preset: String = "classic"  # v4.1 п.4: classic|optimistic|random|apocalypse|custom
var invite_link_android: String = ""
var invite_link_windows: String = ""
var invite_link_macos: String = ""
var invite_button: Button = null
var preset_option: OptionButton = null
var preset_path_edit: LineEdit = null
var preset_status_label: Label = null
var ability_view_index: int = 0  # v4.1 п.5: листаемый игрок в окне профессий
var stats_tab: String = "resources"  # v4.1 п.10: активный саб-таб статистики
var stats_tabs_box: HBoxContainer = null
var stats_tabs_row = null  # AdaptiveTabRow: прокрутка+стрелки вкладок статистики
var board_layer: CanvasLayer = null  # v4.5.4: поле/лобби, layer=1
var modal_layer: CanvasLayer = null  # v4.5.4: все модальные окна, layer=10
var developer_layer: CanvasLayer = null  # YURA test buttons, layer=5 below modals
var stats_tab_buttons: Array[Button] = []
var stats_outer: VBoxContainer = null
var stats_header_box: VBoxContainer = null
var stats_title_label: Label = null
var stats_close_x: Button = null
var stats_content_scroll: ScrollContainer = null
var stats_bottom_box: HBoxContainer = null
var stats_close_button: Button = null
var stats_row_height: float = 48.0
var question_result_label: Label = null
var question_continue_button: Button = null
var _question_pending_answer: int = -1

var is_host: bool = false
var is_connected: bool = false
var is_connecting: bool = false  # клиент ещё подключается (можно отменить)
var is_bot_game: bool = false
var bot_turn_running: bool = false
var bot_generation: int = 0
var suppress_bot_auto: bool = false
var sim_fast: bool = false  # симуляции баланса: без перерисовки UI на каждый шаг
var sim_strategy: String = ""
var sim_player_count: int = 4
var sim_ability_stats: Dictionary = {}  # только симуляции: доход/очки по навыкам и профессиям  # "" — обычные эвристики; "extreme" — Праведник только «Заповедь», Бизнесмен только «Бизнес» (только симуляции)
var my_name: String = "Player"
var saved_name: String = ""  # п.7: имя запоминается на устройстве
var my_role: String = "sage"
var my_confession: String = "judaism"
var my_profile_index: int = 0
var profile_manual: bool = false
var npc_background_count: int = 24  # invisible NPCs: demand + services, calculations only
var npc_count_user_set: bool = false
var npc_calc_running: bool = false
var npc_calc_generation: int = 0
var npc_calc_cursor: int = 0
var npc_calc_count: int = -1
var npc_calc_weight_sum: float = 0.0
var npc_calc_spending_sum: int = 0
var npc_calc_service_counts: Dictionary = {}
var npc_calc_result: Dictionary = {}
var npc_calc_slices: int = 0
var npc_calc_last_slice_ms: int = 0

# --- настройки внешнего вида (user://settings.cfg) ---
var language: String = "ru"  # ru | he | en, локальная настройка устройства
var theme_name: String = "neo"
var custom_themes: Dictionary = {}  # v4.2: сохранённые пользователем дизайны id -> colours
var custom_theme_name_edit: LineEdit = null
var design_status_label: Label = null
var contrast: float = 1.0
var brightness: float = 1.0
var narration_enabled: bool = true  # озвучка событий включена по умолчанию (v1.12)
var narration_rate: float = 1.0
var token_animation_enabled: bool = true
var animate_bot_turns: bool = false
var sfx_volume: float = 0.7
var sfx_volume_slider: HSlider = null
var _sfx_players: Array = []
var _sfx_cache: Dictionary = {}
var _last_current_for_sfx: int = -999
var _last_dice_sig: String = ""
var _last_pending_sig: String = ""
var last_action_result: Dictionary = {}
var _human_turns_since_quip: int = 0
var _quip_threshold: int = 3
var _quip_deck: Array = []  # v4.3: по умолчанию боты мгновенно
var animate_bot_turns_check: CheckBox = null
var _live_stats_signature: String = ""
var auto_end_turn: bool = false
var satirical_mode: bool = false  # п.35: локальный режим текстов устройства
var board_layout_position: int = 1  # v4.3 п.4: 0=LEFT, 1=CENTER, 2=RIGHT
var board_skin: String = "stained_track"  # accordion|floating_cards|stained_track|focus_lens
var board_skin_option: OptionButton = null
var board_theme: String = "classic_parchment"
var board_theme_option: OptionButton = null
var board_themes: Dictionary = {}
const BOARD_THEME_ORDER := ["classic_parchment", "emerald_manuscript", "night_sapphire", "ruby_velvet"]
const BOARD_THEME_FALLBACK := {
	"classic_parchment": {"bg_arena": "#121619", "bg_tile": "#232B30", "bg_parchment": "#F4EFE6", "text": "#231A10", "icon_primary_color": "#7A5A24", "icon_accent_color": "#F3D98B", "trim_gold_color": "#B89F6D", "glow_color": "#D9B86C", "button_primary": "#2D5A43", "button_secondary": "#2B5B84", "button_danger": "#B8532A"},
	"emerald_manuscript": {"bg_arena": "#0D2118", "bg_tile": "#173528", "bg_parchment": "#DDE8C8", "text": "#10251A", "icon_primary_color": "#14532D", "icon_accent_color": "#B7E4C7", "trim_gold_color": "#8FAE5D", "glow_color": "#52B788", "button_primary": "#1B6B4A", "button_secondary": "#256D85", "button_danger": "#A44A2A"},
	"night_sapphire": {"bg_arena": "#0B1628", "bg_tile": "#162A47", "bg_parchment": "#DCE8F5", "text": "#101E33", "icon_primary_color": "#1D4E89", "icon_accent_color": "#BDE0FE", "trim_gold_color": "#7FA8C9", "glow_color": "#4CC9F0", "button_primary": "#145DA0", "button_secondary": "#2A6F97", "button_danger": "#9D3B54"},
	"ruby_velvet": {"bg_arena": "#260D16", "bg_tile": "#3D1624", "bg_parchment": "#F0DCC8", "text": "#2B1018", "icon_primary_color": "#7F1D3A", "icon_accent_color": "#FFC8A2", "trim_gold_color": "#C08A5A", "glow_color": "#E85D75", "button_primary": "#7F1D3A", "button_secondary": "#5B3A8E", "button_danger": "#B23A2E"},
}
var skin_card: Panel = null  # floating/stained: пергаментная карточка/плашка активной клетки
var skin_card_icon: TileIcon = null
var skin_card_label: Label = null
var skin_card_detail: Label = null
var stained_bridge: ColorRect = null
var stained_medallion: Panel = null
var stained_medallion_icon: TileIcon = null
var main_layout: HBoxContainer = null
var board_panel: PanelContainer = null
var player_info_panel: PanelContainer = null
var action_log_panel: PanelContainer = null
var game_margin: MarginContainer = null
var top_hud: PanelContainer = null  # v4.4 Top HUD Bar
var right_sidebar: VBoxContainer = null  # v4.4 RightSidebar (journal/quick/professions)
var centre_board_hub: PanelContainer = null  # v4.4 CenterBoardHub inside board
var hud_resources_label: Label = null
var hud_stat_labels: Array = []  # 4 HUD pills: wallet/shares/wisdom/joy
var hud_counter_buttons: Array = []  # right counters: collection/upgrades
var hud_capital_label: Label = null
var centre_card_plate: PanelContainer = null
var centre_tile_info_label: Label = null
var centre_content_box: VBoxContainer = null  # centred panels block, max width capped
var centre_info_scroll: ScrollContainer = null  # turn/tile info, fixed 4 lines
var centre_log_panel: PanelContainer = null  # mini-log card, fixed 4 lines
var centre_log_view: RichTextLabel = null
var _centre_log_press_pos := Vector2.INF
var sidebar_journal_label: Label = null
var sidebar_quick_label: Label = null
var sidebar_professions_label: Label = null
var board_w: float = VIEW_W
var board_h: float = VIEW_H
var board_side: float = 640.0  # legacy: min(board rect) for zoom sizing
var board_origin: Vector2 = Vector2.ZERO
var board_cols: int = 11
var board_rows: int = 11
var board_tile_size: float = 58.0
var quick_action_buttons: Array = []
var _settings_log_snapshot: Dictionary = {}
var match_seed: int = 0
var _i18n_missing_logged: Dictionary = {}
var developer_tools_container: VBoxContainer = null
var logs_local_group: VBoxContainer = null
var logs_debug_group: VBoxContainer = null
var logs_whatsapp_group: VBoxContainer = null
var log_level_option: OptionButton = null
var network_diag_label: Label = null
var match_logs_box: VBoxContainer = null
var match_log_checks: Array = []
var developers: Array = []  # [{name, phone}] from config/developers.json
var developer_selected: int = 0  # index into developers; -1 = manual choice
var log_recipient_option: OptionButton = null
var developer_name_edit: LineEdit = null
var developer_phone_edit: LineEdit = null
var current_log_label: Label = null
var sim_stop_requested: bool = false  # stop flag for async simulations
var logs_overlay: Control = null
var logs_top_button: Button = null
var logs_test_slot: VBoxContainer = null
var test_row_ref: HBoxContainer = null
var board_layout_option: OptionButton = null
var character_save_mode: bool = false  # п.34: false = случайно каждый запуск (по умолчанию)
var saved_role: String = "sage"
var saved_confession: String = "judaism"
var identity_token: String = ""  # локальный токен реконнекта этого устройства
var host_identity_tokens: Dictionary = {}  # только хост: peer_id -> токен (не синхронизируется)
var disconnected_identities: Dictionary = {}  # только хост: токен -> старый peer_id
var lobby_bot_count: int = 0  # боты, которых хост добавит в сетевую партию

var test_mode: String = ""
var test_started: bool = false
var test_acted: bool = false
var test_deadline_msec: int = 0

var discovery_listener := PacketPeerUDP.new()
var discovery_sender := PacketPeerUDP.new()
var discovered_hosts: Dictionary = {}
var auto_filled_host_ip: String = ""
var broadcast_timer: float = 0.0
var discovery_refresh_timer: float = 0.0

# --- UI ---
var bg_rect: ColorRect
var lobby_box: Control
var lobby_hub: Control
var lobby_scroll: ScrollContainer = null  # v1.17: лобби без скролла, оставлен для совместимости тестов
var lobby_margin: MarginContainer
var safe_insets := Vector4.ZERO  # left, top, right, bottom в координатах 1280x720
var simulated_safe_insets := Vector4.ZERO  # для скриншотов/тестов Safe Area
var role_righteous_button: Button
var role_businessman_button: Button
var join_overlay: Control
var manual_ip_button: Button
var lobby_tabs: TabContainer
var lobby_tabs_row = null  # AdaptiveTabRow поверх скрытого TabBar лобби
var lobby_tab_buttons: Array = []
var lobby_join_button: Button
var internet_button: Button
var internet_help_label: Label
var _upnp_thread: Thread = null
var _upnp_result: String = ""
var bot_count_label: Label
var lobby_bot_count_label: Label
var settings_scroll: ScrollContainer
var game_box: Control
var name_edit: LineEdit
var join_ip_edit: LineEdit
var role_option: OptionButton
var confession_option: OptionButton
var laps_option: OptionButton
var host_button: Button
var relay_host_button: Button
var connect_started_msec: int = 0
var join_button: Button
var cancel_network_button: Button
var start_button: Button
var bot_button: Button
var bot_count_option: OptionButton
var local_ip_label: Label
var lobby_players_label: Label
var discovered_box: VBoxContainer
var status_label: Label
var board_container: Control
var board_bg: Panel
var centre_panel: PanelContainer
var tile_panels: Array = []
var tile_labels: Array = []
var tile_detail_labels: Array = []  # детали активной клетки, fade по expand amount
var tile_icons: Array = []
var tile_strips: Array = []
var top_tab_buttons: Array = []  # верхние табы: никогда не прячутся/не удаляются
var top_tab_group: ButtonGroup = null
var _top_tabs_ready: bool = false  # фиксированный пул: после ready не пересоздаётся
var active_tile_index: int = -1  # разжатая клетка текущего игрока
var _tile_expand_amounts: Dictionary = {}  # tile index -> 0..1
var _tile_scale_tween: Tween = null
var _tile_step_busy: Dictionary = {}  # peer_id -> шаг фишки/твин ещё идёт
var _energy_last_activity_msec: int = 0
var _energy_fps: int = 60
var _energy_focused: bool = true
var _energy_dim: ColorRect = null
var _energy_turn_signature: String = ""
var _energy_poll_accum: float = 0.0
var _energy_narration_accum: float = 0.0
var _energy_turn_card_accum: float = 0.0
var token_layer: Control
# п.39: увеличение клетки при остановке фишки (~1/3 экрана, фон, не блокирует).
var zoom_layer: Control
var zoom_panel: Panel
var zoom_strip: ColorRect
var zoom_icon: TileIcon
var zoom_label: Label
var zoom_tile_index: int = -1
var zoom_t: float = 0.0
var zoom_active: bool = false
var _zoom_pending: Dictionary = {}  # peer_id -> клетка, ждём остановки фишки
var token_nodes: Dictionary = {}      # peer id -> Panel
var displayed_pos: Dictionary = {}    # peer id -> индекс клетки на экране
var anim_queues: Dictionary = {}      # peer id -> Array индексов клеток
var anim_timer: float = 0.0
var turn_label: Label
var dice_label: Label
var dice_face_a: DiceFace
var dice_face_b: DiceFace
var business_pct_label: Label
var dice_audit_move: Array = [0,0,0,0,0,0]
var dice_audit_business: Array = [0,0,0]  # п.37: [отрицательных, нулевых, положительных] процентов бизнеса
var business_pct_sum: int = 0
var players_scroll: ScrollContainer
var players_box: VBoxContainer
var players_tabs: HBoxContainer  # п.11: тени-имена сверху, в AdaptiveTabRow
var players_tabs_row = null
var _centre_selected_id: int = -1  # п.11: выбранный в центре игрок
var _centre_last_current_id: int = -1
var _turn_card_muted_test: bool = false  # п.8: закрыл карточки в тесте — больше не показывать в этом прогоне
var players_up_button: Button
var players_down_button: Button
var touch_scrolls: Array = []  # ScrollContainer-ы с перетаскиванием пальцем
var _drag_scroll: ScrollContainer = null
var _drag_log: bool = false
var _drag_start_y: float = 0.0
var _drag_start_value: float = 0.0
var _drag_moved: bool = false
var log_view: RichTextLabel
var journal_overlay: Control
var log_line_button: Button
var log_links_box: HFlowContainer
var stats_links_box: HFlowContainer
var safe_mode: bool = false
var _breadcrumb_last: String = ""
var log_prev_button: Button
var log_next_button: Button
var log_top_button: Button
var log_bottom_button: Button
var _log_programmatic_scroll: bool = false
var _log_last_scroll_value: float = 0.0
var _log_bottom_follow: bool = false
var log_page_label: Label
var log_player_filter: OptionButton
var log_tile_type_filter: OptionButton
var log_filter_player_id: int = -1
var log_filter_tile_type: String = "all"
var log_page: int = 1
var log_follow_latest: bool = true
var log_has_new: bool = false
var _log_signature: String = ""
var _log_swipe_active: bool = false
var _log_swipe_done: bool = false
var _log_swipe_start: Vector2 = Vector2.ZERO
var _log_last_swipe_msec: int = 0
var test_button: Button
var test_count_spin: SpinBox
var test_visual_toggle: Button
var test_stop_button: Button
var trade_overlay: Control
var trade_recipient_option: OptionButton
var trade_give_option: OptionButton
var trade_get_option: OptionButton
var trade_give_amount: int = 0
var trade_get_amount: int = 0
var trade_cash: int = 0  # >0: предлагающий доплачивает; <0: просит доплату
var trade_give_label: Label
var trade_get_label: Label
var trade_cash_label: Label
var trade_summary_label: RichTextLabel
var test_status_label: Label
var action_title: Label
var action_warning_label: Label
var action_box: VBoxContainer
var fixed_action_row: HBoxContainer = null  # постоянный каркас Бизнес/Учёба/Удовольствие: создаётся один раз, никогда не прячется/не пересоздаётся
var fixed_action_buttons: Dictionary = {}  # choice -> Button (тот же пул на всю партию)
var popup_overlay: Control
var popup_header_panel: PanelContainer
var popup_sections_box: VBoxContainer
var popup_title: Label
var popup_header_icon: TileIcon = null
var buy_profile_icon: TileIcon = null
var popup_prev_button: Button
var popup_next_button: Button
var popup_by_type_button: Button  # п.9: листать только клетки того же типа
var popup_owner_option: OptionButton  # фильтр предприятий по владельцу
var popup_owner_filter_id: int = -1  # -1 = все игроки
var popup_scroll: ScrollContainer
var popup_kind: String = ""  # "tile" | "player" | "" (листание карточек v1.12)
var popup_tile_index: int = -1
var popup_player_id: int = -1
var _popup_swipe_active: bool = false
var _popup_swipe_done: bool = false
var _popup_swipe_start: Vector2 = Vector2.ZERO
var _last_popup_swipe_msec: int = 0
var popup_body: RichTextLabel
var popup_body_bottom: RichTextLabel
var popup_dice_button: Button
var popup_dice_label: Label
var popup_dice_stake: int = 0
var popup_opened_msec: int = 0
var _last_tile_tap_msec: int = 0
var _last_tile_tap_index: int = -1
var _last_tile_tap_was_touch: bool = false
var _last_token_tap_msec: int = 0
var _last_token_tap_id: int = -1
var _last_token_tap_was_touch: bool = false
var popup_pie_row: HBoxContainer
var popup_pie: OwnershipPie
var popup_legend_box: VBoxContainer
var donate_overlay: Control
var consultation_overlay: Control
var consultation_body: RichTextLabel
var consultation_button: Button
var consultation_cache_text: String = ""
var consultation_cache_lap: int = -999
var consultation_export_status: Label
var consultation_copy_button: Button
var consultation_share_button: Button
var donate_cash_amount: int = 0
var donate_share_amount: int = 0
var donate_cash_label: Label
var donate_cash_caption: Label
var donate_ent_option: OptionButton
var donate_share_label: Label
var donate_preview_label: RichTextLabel
var donate_confirm_button: Button
var settings_overlay: Control
var breadcrumb_label: Label
var rules_overlay: Control
var rules_body: Label
var rules_section_box: VBoxContainer
var rules_scroll: ScrollContainer
var rules_section_index: int = 0
var rules_voice_button: Button
var rules_question_edit: LineEdit
var rules_answer_label: Label
var speech_plugin: Object = null
var voice_commands_enabled: bool = false  # default off: battery, lazy mic
var voice_controller: Node = null
var voice_mic_button: Button = null
var voice_status_label: Label = null
var voice_commands_check: CheckBox = null
var exit_overlay: Control = null
var lobby_exit_button: Button = null
var _speech_mode: String = "command"  # command|rules
var stats_overlay: Control
var stats_body: RichTextLabel
var stats_chart_box: VBoxContainer  # п.7: бары ресурсов по игрокам
var chart_overlay: Control
var chart_box: VBoxContainer
var buy_overlay: Control
var buy_title: Label
var buy_note: Label
var buy_amount_label: Label
var buy_cost_label: RichTextLabel
var buy_badge_labels: Array = []
var buy_percent_slider: HSlider
var buy_confirm_button: Button
var buy_max_button: Button
var buy_percent: int = 0
var _buy_shown_key: String = ""
var theme_option: OptionButton
var language_option: OptionButton
var narration_check: CheckBox
var token_animation_check: CheckBox
var auto_end_check: CheckBox
var satirical_check: CheckBox
var character_random_button: Button
var character_save_button: Button
var _character_mode_guard: bool = false
var popup_tabs_box: HBoxContainer
var popup_tabs_row = null  # AdaptiveTabRow вкладок карточки
var popup_tab: String = "resources"
var trade_banner: PanelContainer
var trade_banner_label: Label
var trade_banner_buttons: HBoxContainer
var lobby_bot_option: OptionButton
var save_overlay: Control  # п.8/10: слоты сохранения
var save_box: VBoxContainer
var centre_card_header: PanelContainer  # п.9: шапка карточки клетки по центру
var centre_card_icon: TileIcon = null
var centre_card_label: Label
var controls_save_button: Button
var controls_load_button: Button
var controls_leave_button: Button
var cards_overlay: Control
var cards_box: VBoxContainer
var cards_title_label: Label
var ability_overlay: Control
var ability_box: VBoxContainer
var ability_title_label: Label
var ability_replace_target: String = ""
var narration_rate_slider: HSlider
var narration_rate_value: Label
var contrast_slider: HSlider
var contrast_value: Label
var brightness_slider: HSlider
var brightness_value: Label
var question_overlay: Control
var question_label: Label
var question_options_box: VBoxContainer
var shown_question_key: String = ""
var standings_shown: bool = false
var tooltip_overlay: Control
var tooltip_label: Label
var _tooltip_press_msec: int = 0
var _tooltip_press_text: String = ""
var _tooltip_generation: int = 0  # п.41: поколение плашки, старые таймеры не прячут/не воскрешают её
var turn_card_overlay: Control
var turn_card_icon: TileIcon = null
var turn_card_title: Label
var turn_card_counter_label: Label
var turn_card_body: Label
var turn_card_prev_button: Button
var turn_card_next_button: Button
var _turn_card_index: int = -1  # локально: какая карточка открыта
var _turn_card_seen_id: int = 0  # локально: последняя показанная карточка
var _turn_card_queue: Array = []  # локально: id карточек, ждущих показа
var themed_labels: Array = []
var themed_buttons: Array = []
var themed_edits: Array = []
var suppress_themed_register: bool = false
var _players_signature: String = ""
var _action_signature: String = ""
var _tile_style_keys: Array = []
var _style_cache: Dictionary = {}  # StyleBoxFlat по параметрам, сброс в _apply_theme
var _token_style_keys: Dictionary = {}


var _startup_breadcrumb_prev := ""

func _write_breadcrumb(stage: String) -> void:
	if stage == _breadcrumb_last:
		return
	_breadcrumb_last = stage
	var f := FileAccess.open("user://startup_breadcrumb.txt", FileAccess.WRITE)
	if f != null:
		f.store_string(stage)
		f.close()

func _read_json_dict(path: String) -> Dictionary:
	return _read_json_dict_checked(path).get("data", {})


func _read_json_dict_checked(path: String) -> Dictionary:
	return JsonConfig.read_dict_checked(path)


func _flatten_game_model(model: Dictionary) -> Dictionary:
	return JsonConfig.flatten_game_model(model, {
		"start_budget": START_BUDGET, "coins_per_morality": COINS_PER_MORALITY,
		"event_chance": EVENT_CHANCE, "event_points": EVENT_POINTS,
		"mitzvah_only_points": MITZVAH_ONLY_POINTS, "mitzvah_points": MITZVAH_POINTS,
		"mitzvah_consolation": MITZVAH_CONSOLATION,
		"profession_event_chance": PROFESSION_EVENT_CHANCE,
		"profession_event_points": PROFESSION_EVENT_POINTS,
		"service_fee_scale": SERVICE_FEE_SCALE, "business_cash_share": BUSINESS_CASH_SHARE,
		"tithe_points_gain": TITHE_POINTS_GAIN, "tithe_points_loss": TITHE_POINTS_LOSS})


func _config_package_dir() -> String:
	# Downloads/<package>/config — visible/editable on the phone.
	var downloads := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if downloads == "" and OS.get_name() == "Android":
		downloads = "/storage/emulated/0/Download"
	if downloads == "":
		downloads = ProjectSettings.globalize_path("user://")
	return downloads.path_join("com.example.wifiboardgame").path_join("config")


func _unpack_config_package(target_dir: String = "") -> Dictionary:
	# Copy bundled configs to Downloads package config. Existing files
	# are NEVER overwritten: user edits survive updates/re-unpack.
	var dir_path := target_dir if target_dir != "" else _config_package_dir()
	var copied := 0
	var skipped := 0
	var failed := 0
	for rel in CONFIG_PACKAGE_FILES:
		var dest := dir_path.path_join(rel)
		if FileAccess.file_exists(dest):
			skipped += 1
			continue
		DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		var src: String = "res://" + str(rel)
		if not FileAccess.file_exists(src) or DirAccess.copy_absolute(src, dest) != OK:
			failed += 1
		else:
			copied += 1
	var readme := dir_path.path_join("README.txt")
	if not FileAccess.file_exists(readme):
		DirAccess.make_dir_recursive_absolute(dir_path)
		var f := FileAccess.open(readme, FileAccess.WRITE)
		if f != null:
			f.store_string("Life Balance Simulator config package.\nEdit JSON here; this folder has priority over bundled and user:// configs.\nFiles are never overwritten by the game. Return to the game (focus) or press the reload button for hot reload.\nBroken JSON is ignored with an on-screen warning; defaults stay.\n")
			f.close()
		else:
			failed += 1
	_refresh_config_package_mtimes(dir_path)
	if _logger() != null:
		_logger().info("CONFIG", "unpack dir=%s copied=%d skipped=%d failed=%d" % [dir_path, copied, skipped, failed])
	return {"dir": dir_path, "copied": copied, "skipped": skipped, "failed": failed}


func _refresh_config_package_mtimes(dir_path: String = "") -> void:
	var base := dir_path if dir_path != "" else _config_package_dir()
	config_package_mtimes.clear()
	for rel in CONFIG_PACKAGE_FILES:
		var path := base.path_join(rel)
		if FileAccess.file_exists(path):
			config_package_mtimes[path] = FileAccess.get_modified_time(path)


func _config_package_changed() -> bool:
	var base := _config_package_dir()
	for rel in CONFIG_PACKAGE_FILES:
		var path := base.path_join(rel)
		var mtime := FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0
		if int(config_package_mtimes.get(path, 0)) != mtime:
			return true
	return false


func _hot_reload_config_package(reason: String) -> void:
	_refresh_config_package_mtimes()
	_load_developers_config()
	_reload_model_config()
	if _logger() != null:
		_logger().info("CONFIG", "hot reload (%s) source=%s" % [reason, balance_config_source])
	_set_status(_tr("config_reloaded") % balance_config_source)
	if preset_status_label != null:
		preset_status_label.text = _bidi(_tr("preset_loaded") % balance_config_source)


func _on_unpack_config_pressed() -> void:
	# Permissions first (Android storage), then unpack without
	# overwriting, then hot-reload so edits apply immediately.
	if OS.get_name() == "Android":
		OS.request_permissions()
	var result := _unpack_config_package()
	_hot_reload_config_package("button")
	var msg := _tr("config_unpack_status") % [str(result.get("dir", "")), int(result.get("copied", 0)), int(result.get("skipped", 0)), int(result.get("failed", 0))]
	if int(result.get("failed", 0)) > 0:
		msg += " " + _tr("config_permission_hint")
	_set_status(msg)
	if preset_status_label != null:
		preset_status_label.text = _bidi(msg)


func _load_balance_config() -> void:
	balance_config_warning = ""
	balance_config = _flatten_game_model(_read_json_dict("res://game_model.json"))
	balance_config_source = "res://game_model.json"
	for key in _read_json_dict("res://balance_config.json").keys():
		balance_config[key] = _read_json_dict("res://balance_config.json")[key]
	# v4.1 п.4: пресет модели из настроек — слой поверх базовой модели.
	if model_preset in ["optimistic", "random", "apocalypse"]:
		var preset_cfg := _read_json_dict("res://presets/%s.json" % model_preset)
		for key in preset_cfg.keys():
			balance_config[key] = preset_cfg[key]
		balance_config_source = "res://presets/%s.json" % model_preset
	for path in ["user://game_model.json", "user://balance_config.json"]:
		if not FileAccess.file_exists(path):
			continue
		var checked := _read_json_dict_checked(path)
		if not bool(checked.get("ok", false)):
			# Defaults stay; warn in log and on screen, never crash.
			balance_config_warning = path + " (" + str(checked.get("error", "")) + ")"
			if _logger() != null:
				_logger().warn("BALANCE", "broken user config %s: %s; defaults used" % [path, str(checked.get("error", ""))])
			continue
		var user_cfg: Dictionary = checked.get("data", {})
		if not user_cfg.is_empty():
			var flat := _flatten_game_model(user_cfg) if user_cfg.has("tile_types") else user_cfg
			for key in flat.keys():
				balance_config[key] = flat[key]
			balance_config_source = path
	# Downloads config package has priority over user:// and bundled
	# res:// (cmdline --balance-config still wins for tests/tools).
	var package_dir := _config_package_dir()
	for rel in ["game_model.json", "balance_config.json"]:
		var ext_path := package_dir.path_join(rel)
		if not FileAccess.file_exists(ext_path):
			continue
		var ext_checked := _read_json_dict_checked(ext_path)
		if not bool(ext_checked.get("ok", false)):
			balance_config_warning = ext_path + " (" + str(ext_checked.get("error", "")) + ")"
			continue
		var ext_cfg: Dictionary = ext_checked.get("data", {})
		if not ext_cfg.is_empty():
			var ext_flat := _flatten_game_model(ext_cfg) if ext_cfg.has("tile_types") else ext_cfg
			for key in ext_flat.keys():
				balance_config[key] = ext_flat[key]
			balance_config_source = ext_path
	for arg in OS.get_cmdline_user_args():
		if str(arg).begins_with("--balance-config=") or str(arg).begins_with("--game-model="):
			var path := str(arg).split("=", false, 1)[1]
			var extra := _read_json_dict(path)
			if not extra.is_empty():
				var flat2 := _flatten_game_model(extra) if extra.has("tile_types") else extra
				for key in flat2.keys():
					balance_config[key] = flat2[key]
				balance_config_source = path
	_apply_npc_config_default()
	event_chance = _cfg_float("event_chance", EVENT_CHANCE)
	profession_event_chance = _cfg_float("profession_event_chance", PROFESSION_EVENT_CHANCE)


func _apply_npc_config_default() -> void:
	if not npc_count_user_set and balance_config.has("npc_background_count"):
		npc_background_count = clampi(int(balance_config.get("npc_background_count", npc_background_count)), 0, 200)


func _cfg_float(key: String, fallback: float) -> float:
	return float(balance_config.get(key, fallback))


func _cfg_int(key: String, fallback: int) -> int:
	return int(balance_config.get(key, fallback))


func _apply_balance_config_to_tiles() -> void:
	var scale := _cfg_float("penalty_tile_scale", 1.0)
	var model: Dictionary = balance_config.get("_game_model", {})
	var model_tiles: Array = model.get("tiles", [])
	for i in mini(tiles.size(), model_tiles.size()):
		var ex: Dictionary = (model_tiles[i] as Dictionary).get("explicit", {})
		if ex.has("enterprise_value"):
			tiles[i]["value"] = int(ex["enterprise_value"])
		if ex.has("business_stake"):
			tiles[i]["stake"] = int(ex["business_stake"])
		if ex.has("moral_profile"):
			tiles[i]["moral"] = int(ex["moral_profile"])
		if ex.has("penalty_base"):
			tiles[i]["loss"] = int(ex["penalty_base"])
		if ex.has("prison_skip_turn"):
			tiles[i]["prison"] = bool(ex["prison_skip_turn"])
	for tile in tiles:
		# Israel ILS economy: game_model.json explicit values are in the old
		# coin scale; convert once (board_data already scaled, explicit
		# overwrote it above). Guard by magnitude so custom ILS models and
		# repeated reloads are not double-scaled.
		if str(tile.get("type", "")) == "enterprise":
			# v0.3-balanced-nis: asset_cost 18000 base, ranked 12000..30000;
			# stake = base_income 2200 (business exposure per action).
			var old_value := int(tile.get("value", 0))
			if old_value < 12000 or old_value > 30000:
				var rank := clampf(float(old_value - 50000) / 455000.0, 0.0, 1.0) if old_value > 30000 else clampf(float(old_value - 500) / 700.0, 0.0, 1.0)
				tile["value"] = int(round(12000.0 + rank * 18000.0))
			tile["stake"] = 2200
		elif str(tile.get("type", "")) == "loss":
			# v0.3: base_penalty 3500, scaled by tile severity 0.6..1.15.
			var base_loss := int(tile.get("loss", 0))
			var severity := clampf(float(base_loss) / 40.0, 0.6, 1.15)
			if base_loss > 2530:
				severity = clampf(float(base_loss) / 3500.0, 0.6, 1.15)
			elif base_loss > 100:
				severity = clampf(float(base_loss) / 2200.0, 0.6, 1.15)
			tile["loss"] = int(round(2200.0 * severity * scale))


func _reload_model_config() -> void:
	# v4.1 п.4: перечитать модель/пресет без пересборки; клетки с нуля,
	# чтобы штрафной масштаб не накапливался при повторном применении.
	tiles = BoardData.get_tiles()
	_load_balance_config()
	_apply_balance_config_to_tiles()
	if _logger() != null:
		_logger().info("BALANCE", "loaded mode=%s source=%s warning=%s" % [model_preset, balance_config_source, balance_config_warning])
	if balance_config_warning != "":
		var msg := _tr("balance_config_broken") % balance_config_warning
		if preset_status_label != null:
			preset_status_label.text = _bidi(msg)
		_set_status(msg)


func _on_preset_selected(index: int) -> void:
	var ids := ["classic", "optimistic", "random", "apocalypse", "custom"]
	if index < 0 or index >= ids.size():
		return
	var previous_preset := model_preset
	var previous_config := balance_config.duplicate(true)
	var previous_source := balance_config_source
	model_preset = ids[index]
	_reload_model_config()
	if balance_config_warning != "" and model_preset == "custom":
		# Mode switch rollback: broken custom JSON keeps previous mode.
		model_preset = previous_preset
		balance_config = previous_config
		balance_config_source = previous_source
		tiles = BoardData.get_tiles()
		_apply_balance_config_to_tiles()
		if preset_option != null:
			preset_option.select(ids.find(previous_preset))
		if _logger() != null:
			_logger().warn("BALANCE", "mode switch to custom rolled back to %s: %s" % [previous_preset, balance_config_warning])
	_save_settings()
	if preset_status_label != null and balance_config_warning == "":
		preset_status_label.text = _bidi(_tr("preset_loaded") % balance_config_source)


func _on_load_custom_model_pressed() -> void:
	# v4.1 п.4: свой JSON по пути; вложенная модель -> user://game_model.json,
	# плоские веса -> user://balance_config.json, затем пресет custom.
	if preset_path_edit == null:
		return
	var path := preset_path_edit.text.strip_edges()
	var checked := _read_json_dict_checked(path)
	if not bool(checked.get("ok", false)):
		balance_config_warning = path + " (" + str(checked.get("error", "")) + ")"
		if _logger() != null:
			_logger().warn("BALANCE", "custom config rejected, mode %s kept: %s" % [model_preset, balance_config_warning])
		if preset_status_label != null:
			preset_status_label.text = _bidi(_tr("balance_config_broken") % balance_config_warning)
		_set_status(_tr("balance_config_broken") % balance_config_warning)
		return
	var data: Dictionary = checked.get("data", {})
	var target := "user://game_model.json" if data.has("tile_types") else "user://balance_config.json"
	var f := FileAccess.open(target, FileAccess.WRITE)
	if f == null:
		if preset_status_label != null:
			preset_status_label.text = _bidi(_tr("preset_failed") % target)
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	model_preset = "custom"
	if preset_option != null:
		preset_option.select(4)
	_save_settings()
	_reload_model_config()
	if preset_status_label != null:
		preset_status_label.text = _bidi(_tr("preset_loaded") % target)


func _invite_text() -> String:
	var lines: Array[String] = [_tr("invite_text") % [GAME_VERSION, relay_room_code]]
	if invite_link_android != "":
		lines.append("Android: " + invite_link_android)
	if invite_link_windows != "":
		lines.append("Windows: " + invite_link_windows)
	if invite_link_macos != "":
		lines.append("macOS: " + invite_link_macos)
	return "\n".join(lines)


func _on_invite_whatsapp_pressed() -> void:
	# v4.1 п.8: код комнаты + ссылки на сборки в WhatsApp. Android и
	# десктоп: wa.me с готовым текстом; текст также в буфер обмена.
	if relay_room_code == "":
		_set_status(_tr("relay_failed"))
		return
	var text := _invite_text()
	DisplayServer.clipboard_set(text)
	OS.shell_open("https://wa.me/?text=" + text.uri_encode())


func _startup_diagnostics() -> Node:
	return get_node_or_null("/root/StartupDiagnostics")


func _ready() -> void:
	randomize()
	_energy_wake()
	# п.23: персонаж по умолчанию случайный, игрок меняет в лобби.
	my_profile_index = CharacterProfiles.random_index()
	_apply_my_profile(false)
	if FileAccess.file_exists("user://startup_breadcrumb.txt"):
		var bf := FileAccess.open("user://startup_breadcrumb.txt", FileAccess.READ)
		if bf != null:
			_startup_breadcrumb_prev = bf.get_as_text().strip_edges()
			bf.close()
	# v1.16: предыдущий краш был в партии; если прошлый запуск не
	# завершился штатно (first_frame пишется только после лобби, а в
	# партии breadcrumb обновляется по действиям), включаем safe-mode:
	# журнал/статистика простым текстом, карточки — обычными кнопками.
	safe_mode = _startup_breadcrumb_prev.begins_with("in_game") or _startup_breadcrumb_prev.begins_with("open_")
	_write_breadcrumb("ready_start")
	_startup_diagnostics().mark_stage("main_ready_start")
	tiles = BoardData.get_tiles()
	_load_settings()
	if OS.get_name() == "Android" and test_mode == "":
		_unpack_config_package()  # no overwrite; edits survive
	else:
		_refresh_config_package_mtimes()
	_load_developers_config()
	_load_balance_config()
	_apply_balance_config_to_tiles()
	layout_direction = Control.LAYOUT_DIRECTION_RTL if language == "he" else Control.LAYOUT_DIRECTION_LTR
	_build_ui()
	# Speech plugin is lazy: no singleton/init at startup (crash isolation).
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_start_discovery_listener()
	_rebuild_discovered_buttons()
	_update_local_ip_label()
	_set_status(_tr("balance_config_broken") % balance_config_warning if balance_config_warning != "" else _tr("status_initial"))
	_apply_theme()
	_refresh_ui()
	_write_breadcrumb("ready_done")
	_startup_diagnostics().mark_stage("main_ready_done")
	# v1.17 п.18: техническая строка breadcrumb — только в настройках,
	# не в лобби.
	# Первый отрисованный кадр = запуск реально дошёл до экрана.
	await get_tree().process_frame
	await get_tree().process_frame
	_write_breadcrumb("first_frame")
	_startup_diagnostics().mark_success()
	_setup_self_test()
	if test_mode == "":
		_check_for_update(false)  # п.47: тихо, офлайн не мешает игре


func _energy_wake() -> void:
	_energy_last_activity_msec = Time.get_ticks_msec()
	_energy_focused = true
	_energy_set_fps(60, 0.0)


func _energy_set_fps(fps: int, dim_alpha: float) -> void:
	if _energy_fps != fps:
		_energy_fps = fps
		Engine.max_fps = fps
	if _energy_dim != null and is_instance_valid(_energy_dim):
		_energy_dim.color = Color(0, 0, 0, dim_alpha)
		_energy_dim.visible = dim_alpha > 0.001


func _update_energy_mode() -> void:
	if test_mode != "" or sim_fast:
		_energy_set_fps(60, 0.0)
		return
	if not _energy_focused:
		_energy_set_fps(1, 0.35)
		return
	# Сетевой/локальный ход ко мне будит интерфейс.
	var turn_sig := "%s|%d|%s|%d" % [phase, _current_player_id(), str(pending.get("kind", "")), int(pending.get("actor", -1))]
	if turn_sig != _energy_turn_signature:
		_energy_turn_signature = turn_sig
		if phase == "playing" and (_current_player_id() == _my_id() or int(pending.get("actor", -1)) == _my_id()):
			_energy_last_activity_msec = Time.get_ticks_msec()
	var idle_msec := Time.get_ticks_msec() - _energy_last_activity_msec
	if idle_msec >= 60000:
		_energy_set_fps(5, 0.35)
	elif idle_msec >= 10000:
		_energy_set_fps(15, 0.18)
	else:
		_energy_set_fps(60, 0.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_show_exit_confirm()
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_energy_focused = false
		_energy_set_fps(1, 0.35)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_energy_wake()
		if test_mode == "" and _config_package_changed():
			_hot_reload_config_package("focus")


func _process(delta: float) -> void:
	_update_energy_mode()
	if test_mode != "":
		_test_tick()
	_energy_poll_accum += delta
	if _energy_poll_accum >= 0.25:
		_energy_poll_accum = 0.0
		_poll_discovery()
	if is_connecting and connect_started_msec > 0 and Time.get_ticks_msec() - connect_started_msec > (75000 if relay_room_code != "" else 25000):
		var was_relay := relay_room_code != ""
		var broker_reached := relay_broker_reached
		_logger().log_error("connect timeout relay=%s broker_reached=%s status=%s" % [str(was_relay), str(broker_reached), relay_status_text], "NET")
		_reset_to_lobby()
		if was_relay:
			_set_status(_tr("relay_error_not_found") if broker_reached else _tr("relay_error_broker"))
		else:
			_set_status(_tr("status_connect_failed"))
	if is_host and phase == "lobby" and not is_bot_game and relay_room_code == "":
		broadcast_timer -= delta
		if broadcast_timer <= 0.0:
			broadcast_timer = 1.0
			_broadcast_discovery()
	discovery_refresh_timer -= delta
	if discovery_refresh_timer <= 0.0:
		discovery_refresh_timer = 1.0
		_prune_discovered_hosts()
		if phase == "lobby" and not is_host and not is_connected:
			_rebuild_discovered_buttons()
	_animate_tokens(delta)
	_animate_zoom(delta)
	_energy_turn_card_accum += delta
	if _energy_turn_card_accum >= 0.25:
		_energy_turn_card_accum = 0.0
		_maybe_show_queued_turn_card()
	_energy_narration_accum += delta
	if _energy_narration_accum >= 0.1:
		_energy_narration_accum = 0.0
		_process_narration_queue()


# --- п.47: проверка обновления при запуске. Файл последней версии —
# JSON {"version":"1.24","version_code":26,"url":"https://...apk"} или
# текст "1.24 https://...apk". Нет сети/адреса/ответа — тихий no-op,
# офлайн-игра не страдает. Родитель обновляет файл при каждой сборке.

func _parse_version_info(body: String) -> Dictionary:
	return VersionUtils.parse_version_info(body)


func _version_is_newer(info: Dictionary) -> bool:
	return VersionUtils.version_is_newer(info, GAME_VERSION, GAME_VERSION_CODE)


func _check_for_update(manual: bool) -> void:
	if UPDATE_CHECK_URL == "":
		if manual:
			_show_update_dialog(_tr("update_not_configured") % GAME_VERSION, "")
		return
	if _update_http != null and is_instance_valid(_update_http):
		return  # проверка уже идёт
	_update_http = HTTPRequest.new()
	_update_http.timeout = 6.0
	add_child(_update_http)
	_update_http.request_completed.connect(_on_update_check_completed.bind(manual))
	if _update_http.request(UPDATE_CHECK_URL) != OK:
		_update_http.queue_free()
		_update_http = null
		if manual:
			_show_update_dialog(_tr("update_check_failed"), "")


func _on_update_check_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray, manual: bool) -> void:
	if _update_http != null and is_instance_valid(_update_http):
		_update_http.queue_free()
	_update_http = null
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		if manual:
			_show_update_dialog(_tr("update_check_failed"), "")
		return
	var info := _parse_version_info(body.get_string_from_utf8())
	if info.is_empty():
		if manual:
			_show_update_dialog(_tr("update_check_failed"), "")
		return
	if _version_is_newer(info):
		_show_update_dialog(_tr("update_available") % [str(info.get("version", "?")), GAME_VERSION], str(info.get("url", "")))
	elif manual:
		_show_update_dialog(_tr("update_latest") % GAME_VERSION, "")


func _show_update_dialog(text: String, url: String) -> void:
	_update_download_url = url
	if update_overlay == null:
		update_overlay = _build_overlay(Vector2(640, 420), true)
		var outer := _overlay_vbox(update_overlay)
		_overlay_header(update_overlay, outer, _tr("update_title"), 28, "refresh")
		update_label = _make_label("", 20)
		outer.add_child(update_label)
		var spacer := Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		outer.add_child(spacer)
		var open_button := _make_button(_tr("short_update"), 20, true, "refresh", _tr("tip_check_update"))
		open_button.name = "UpdateOpenButton"
		open_button.pressed.connect(func():
			if _update_download_url != "":
				OS.shell_open(_update_download_url)
			update_overlay.visible = false)
		outer.add_child(open_button)
		var later_button := _make_button(_tr("short_later"), 20, false, "close", _tr("tip_close"))
		later_button.pressed.connect(func(): update_overlay.visible = false)
		outer.add_child(later_button)
	update_label.text = _bidi(text)
	var open_btn := update_overlay.find_child("UpdateOpenButton", true, false) as Button
	if open_btn != null:
		open_btn.visible = url != ""
	update_overlay.visible = true
	_raise_overlay(update_overlay)


# ------------------------------------------------------------------ темы

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		var custom_json := str(cfg.get_value("appearance", "custom_themes_json", "{}"))
		var parsed_custom: Variant = JSON.parse_string(custom_json)
		custom_themes = parsed_custom if parsed_custom is Dictionary else {}
		theme_name = str(cfg.get_value("appearance", "theme", "neo"))
		if not _all_themes().has(theme_name):
			theme_name = "neo"
		contrast = clampf(float(cfg.get_value("appearance", "contrast", 1.0)), 0.7, 1.4)
		brightness = clampf(float(cfg.get_value("appearance", "brightness", 1.0)), 0.8, 1.2)
		language = str(cfg.get_value("appearance", "language", "ru"))
		if language not in I18n.LANGS:
			language = "ru"
		narration_enabled = bool(cfg.get_value("appearance", "narration_enabled", true))
		voice_commands_enabled = bool(cfg.get_value("appearance", "voice_commands_enabled", false))
		narration_rate = clampf(float(cfg.get_value("appearance", "narration_rate", 1.0)), 0.7, 1.4)
		token_animation_enabled = bool(cfg.get_value("appearance", "token_animation", true))
		animate_bot_turns = bool(cfg.get_value("appearance", "animate_bot_turns", false))
		sfx_volume = clampf(float(cfg.get_value("appearance", "sfx_volume", 0.7)), 0.0, 1.0)
		auto_end_turn = bool(cfg.get_value("appearance", "auto_end_turn", false))
	satirical_mode = bool(cfg.get_value("appearance", "satirical_mode", false))
	board_layout_position = clampi(int(cfg.get_value("appearance", "board_layout_position", 1)), 0, 2)
	board_skin = str(cfg.get_value("appearance", "board_skin", "stained_track"))
	if board_skin not in ["accordion", "floating_cards", "stained_track", "focus_lens"]:
		board_skin = "accordion"
	board_theme = str(cfg.get_value("appearance", "board_theme", "classic_parchment"))
	if board_theme not in BOARD_THEME_ORDER:
		board_theme = "classic_parchment"
	model_preset = str(cfg.get_value("model", "preset", "classic"))
	if model_preset not in ["classic", "optimistic", "random", "apocalypse", "custom"]:
		model_preset = "classic"
	invite_link_android = str(cfg.get_value("invite", "android", ""))
	invite_link_windows = str(cfg.get_value("invite", "windows", ""))
	invite_link_macos = str(cfg.get_value("invite", "macos", ""))
	saved_name = str(cfg.get_value("profile", "name", "")).strip_edges().substr(0, 16)
	if saved_name != "":
		my_name = saved_name
	character_save_mode = bool(cfg.get_value("character", "save_mode", false))
	saved_role = I18n.normalize_role(str(cfg.get_value("character", "role", my_role)))
	saved_confession = I18n.normalize_path(str(cfg.get_value("character", "confession", my_confession)))
	profile_manual = bool(cfg.get_value("character", "profile_manual", false))
	npc_count_user_set = cfg.has_section_key("character", "npc_background_count")
	npc_background_count = clampi(int(cfg.get_value("character", "npc_background_count", npc_background_count)), 0, 200)
	my_profile_index = clampi(int(cfg.get_value("character", "profile_index", my_profile_index)), 0, CharacterProfiles.count() - 1)
	if not profile_manual:
		my_profile_index = CharacterProfiles.random_index()
	_apply_my_profile(false)
	if character_save_mode and not profile_manual:
		my_confession = saved_confession
		identity_token = str(cfg.get_value("identity", "token", ""))
	if identity_token == "":
		identity_token = "%d-%d-%d" % [Time.get_ticks_msec(), randi(), randi()]
		_save_settings()


func _save_settings() -> void:
	var snap := {"theme": theme_name, "contrast": contrast, "brightness": brightness, "language": language, "narration": narration_enabled, "narration_rate": narration_rate, "token_animation": token_animation_enabled, "animate_bot_turns": animate_bot_turns, "sfx_volume": sfx_volume, "auto_end_turn": auto_end_turn, "satirical_mode": satirical_mode, "board_layout": board_layout_position, "board_skin": board_skin, "board_theme": board_theme, "preset": model_preset}
	if not _settings_log_snapshot.is_empty():
		for key in snap.keys():
			if str(_settings_log_snapshot.get(key, "")) != str(snap[key]):
				_logger().info("SETTINGS", "%s: %s -> %s" % [key, str(_settings_log_snapshot.get(key, "")), str(snap[key])])
	_settings_log_snapshot = snap
	var cfg := ConfigFile.new()
	cfg.set_value("appearance", "theme", theme_name)
	cfg.set_value("appearance", "custom_themes_json", JSON.stringify(custom_themes))
	cfg.set_value("appearance", "contrast", contrast)
	cfg.set_value("appearance", "brightness", brightness)
	cfg.set_value("appearance", "language", language)
	cfg.set_value("appearance", "narration_enabled", narration_enabled)
	cfg.set_value("appearance", "voice_commands_enabled", voice_commands_enabled)
	cfg.set_value("appearance", "narration_rate", narration_rate)
	cfg.set_value("appearance", "token_animation", token_animation_enabled)
	cfg.set_value("appearance", "animate_bot_turns", animate_bot_turns)
	cfg.set_value("appearance", "sfx_volume", sfx_volume)
	cfg.set_value("appearance", "auto_end_turn", auto_end_turn)
	cfg.set_value("appearance", "satirical_mode", satirical_mode)
	cfg.set_value("appearance", "board_layout_position", board_layout_position)
	cfg.set_value("appearance", "board_skin", board_skin)
	cfg.set_value("appearance", "board_theme", board_theme)
	cfg.set_value("model", "preset", model_preset)
	cfg.set_value("invite", "android", invite_link_android)
	cfg.set_value("invite", "windows", invite_link_windows)
	cfg.set_value("invite", "macos", invite_link_macos)
	cfg.set_value("profile", "name", saved_name)
	cfg.set_value("character", "save_mode", character_save_mode)
	cfg.set_value("character", "role", saved_role)
	cfg.set_value("character", "confession", saved_confession)
	cfg.set_value("character", "profile_manual", profile_manual)
	cfg.set_value("character", "profile_index", my_profile_index)
	cfg.set_value("character", "npc_background_count", npc_background_count)
	cfg.set_value("identity", "token", identity_token)
	cfg.save("user://settings.cfg")



# --- п.29: рандомизатор весов. Базовые константы = средние значения;
# диапазоны симметричны вокруг них, поэтому ожидаемое значение сохраняется.
# п.37: бизнес — непрерывный процент −100…+100 вместо полос кубика.

func _rand_int_range(lo: int, hi: int, fallback: int) -> int:
	if not weights_random_enabled:
		return fallback
	return randi_range(lo, hi)

func _rand_money(base: int, spread: float = 0.20) -> int:
	if not weights_random_enabled or base <= 0:
		return base
	return maxi(1, int(round(float(base) * randf_range(1.0 - spread, 1.0 + spread))))

func _rand_points(base: int) -> int:
	# base-1 .. base+1, среднее = base (для base>=1; 0..2 при base=1).
	return _rand_int_range(maxi(base - 1, 0), base + 1, base)

func _roll_business_pct() -> int:
	# п.37: честный непрерывный разброс −100…+100% ставки, среднее 0,
	# средний модуль ≈50% ставки (было ≈60% полосами кубика).
	return randi_range(_cfg_int("business_pct_min", -35), _cfg_int("business_pct_max", 110))

func _business_pct_text(pct: int) -> String:
	return GameMath.business_pct_text(pct)

func _record_business_pct(pct: int) -> void:
	last_business_pct = pct
	last_business_shown = true
	business_pct_sum += pct
	if pct < 0:
		dice_audit_business[0] += 1
	elif pct > 0:
		dice_audit_business[2] += 1
	else:
		dice_audit_business[1] += 1

# --- п.44: наказание за обман зависит от уровня праведности.
# Грешнику терять нечего — наказание маленькое; праведник падает с
# высоты — наказание огромное. Граница зависит от морального рейтинга
# (−100…+100, п.43), внутри границы значение разыгрывается случайно.
# Награда за стойкость наоборот и скромнее: грешнику устоять труднее.
# Примеры: рейтинг −100 → обман −1…−2, стойкость +1…+6;
# рейтинг 0 → обман −5…−10, стойкость +1…+4;
# рейтинг +100 → обман −9…−18, стойкость +1…+2.

func _trial_cheat_boundary(rating: int) -> int:
	return GameMath.trial_cheat_boundary(rating)

func _trial_withstand_boundary(rating: int) -> int:
	return GameMath.trial_withstand_boundary(rating)

func _roll_trial_cheat_points(peer_id: int) -> int:
	if not weights_random_enabled:
		return absi(TRIAL_CHEAT_POINTS)
	var boundary := _trial_cheat_boundary(_player_moral_rating(peer_id))
	return randi_range(maxi(1, int(ceil(float(boundary) / 2.0))), boundary)

func _roll_trial_withstand_points(peer_id: int) -> int:
	if not weights_random_enabled:
		return TRIAL_WITHSTAND_POINTS
	return randi_range(1, _trial_withstand_boundary(_player_moral_rating(peer_id)))

# ------------------------------------------------------------------ озвучка (TTS, v1.12)
# Хост добавляет структурированные события озвучки (_queue_narration),
# они едут клиентам в sync_state, и каждый телефон проговаривает новые
# события на своём языке интерфейса и со своими настройками. Во время
# быстрого тестового прогона озвучка молчит, кроме старта/стопа теста.

func _queue_narration(key: String, args: Array = [], important: bool = false, force: bool = false) -> void:
	if sim_fast:
		return
	if test_run_active and not force:
		return
	narration_counter += 1
	narration_events.append({"id": narration_counter, "key": key, "args": args.duplicate(true), "important": important})
	while narration_events.size() > 60:
		narration_events.pop_front()


func _narration_arg_text(arg: Variant) -> Variant:
	# Аргументы кодируются словарями, чтобы имя игрока/клетки/профессии
	# произносилось на языке именно этого телефона.
	if arg is Dictionary:
		if arg.has("player"):
			return _display_name(int(arg["player"]))
		if arg.has("tile"):
			return _tile_name(int(arg["tile"]))
		if arg.has("ability"):
			return I18n.skill_name(str(arg["ability"]), language, my_confession)
		if arg.has("card"):
			return I18n.t("card_name_" + str(arg["card"]), language)
	# Числа остаются числами: шаблоны используют %d.
	return arg


func _tts_tr(key: String) -> String:
	# TTS is factual only: comic/satirical dictionaries are for text UI,
	# never for spoken narration in RU/HE/EN.
	return I18n.t(key, language, false)


func _narration_text(event: Dictionary) -> String:
	var template := _tts_tr(str(event.get("key", "")))
	var args: Array = []
	for arg in event.get("args", []):
		args.append(_narration_arg_text(arg))
	if args.is_empty():
		return template
	return template % args


func _interrupt_narration_for_local_action() -> void:
	# П.19: игрок начал ходить/действовать — остановить текущую речь и
	# не рассказывать происходящее до конца его хода.
	if not narration_enabled:
		return
	narration_suppressed = true
	_narration_queue.clear()
	_tts_stop_safe()


func _resume_narration_after_turn() -> void:
	# Ход закончен: озвучка продолжается со следующего события; уже
	# пропущенные события не догоняем (очередь не накапливалась).
	narration_suppressed = false
	_narration_queue.clear()


func _tts_clean(text: String) -> String:
	# v4.5.1 чёрный список TTS: никаких технических ключей, формул,
	# знаков плюс/минус; сокращения раскрываем перед озвучкой.
	var out := text
	for phrase in ["Комментатор доволен.", "Комментатор доволен", "הקריין מרוצה.", "הקריין מרוצה", "The commentator approves.", "The commentator approves"]:
		out = out.replace(phrase, "")
	var abbr := {"Книжный маг.": "Книжный магазин", "Строит. фирма": "Строительная фирма", "Налоговая пров.": "Налоговая проверка", "маг.": "магазин", "ст.": "ставка"}
	for k in abbr.keys():
		out = out.replace(str(k), str(abbr[k]))
	var re := RegEx.new()
	re.compile("(money_[a-z_]+|passive_income_in|good_deeds_events|player\\s*=\\s*\\d+|coeff\\s*=?\\s*[0-9.]*|delta\\s*=?\\s*[+-]?\\d+|\\d+\\s*->\\s*\\d+)")
	out = re.sub(out, "", true)
	out = out.replace("+", " " + _tts_tr("tts_plus") + " ").replace("−", " " + _tts_tr("tts_minus") + " ").replace("-", " " + _tts_tr("tts_minus") + " ")
	out = out.replace("%", " " + _tts_tr("tts_percent"))
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.strip_edges()


func _tts_majority_tiles(player_id: int) -> Array:
	var owned: Array = []
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise" and _majority_owner(i) == player_id:
			owned.append(i)
	return owned


func _tts_new_turn(player_id: int) -> void:
	# Snapshot at turn start: flush narrates only critical changes
	# (money/joy/morality/majority/leader), qualitatively, no dry numbers.
	var p: Dictionary = players.get(player_id, {})
	_tts_turn = {"player": player_id, "tile": -1, "spent": 0, "gained": 0, "wisdom": 0, "highlights": [],
		"money0": int(p.get("money", 0)), "joy0": int(p.get("joy", 0)), "points0": int(p.get("points", 0)),
		"majority0": _tts_majority_tiles(player_id)}


func _tts_highlight(text: String) -> void:
	if _tts_turn.is_empty():
		return
	var hl: Array = _tts_turn.get("highlights", [])
	if text != "" and text not in hl:
		hl.append(text)
	_tts_turn["highlights"] = hl


func _tts_leader_id() -> int:
	var best := -1
	var best_points := -100000
	for pid_variant in player_order:
		var pid := int(pid_variant)
		if players.has(pid) and int(players[pid].get("points", 0)) > best_points:
			best_points = int(players[pid].get("points", 0))
			best = pid
	return best


func _tts_flush_turn() -> String:
	# Одно связное предложение за весь ход; фон (пассив 1-5, обычный
	# бросок) не озвучивается, только значимые события и итоги.
	if _tts_turn.is_empty():
		return ""
	var turn := _tts_turn.duplicate(true)
	_tts_turn = {}
	var parts: Array[String] = []
	for hl in turn.get("highlights", []):
		parts.append(str(hl))
	var player_now: Dictionary = players.get(int(turn.get("player", -1)), {})
	if not player_now.is_empty() and turn.has("money0"):
		var money_delta := int(player_now.get("money", 0)) - int(turn.get("money0", 0))
		var joy_now := int(player_now.get("joy", 0))
		var joy_delta := joy_now - int(turn.get("joy0", 0))
		var points_now := int(player_now.get("points", 0))
		var points_delta := points_now - int(turn.get("points0", 0))
		if int(player_now.get("money", 0)) < 3000 and money_delta < 0:
			parts.append(_tts_tr("tts_money_low"))
		elif money_delta >= 1000:
			parts.append(_tts_tr("tts_money_up"))
		elif money_delta <= -1000:
			parts.append(_tts_tr("tts_money_down"))
		if joy_now <= 0 and int(turn.get("joy0", 0)) > 0:
			parts.append(_tts_tr("tts_joy_crash"))
		elif joy_delta >= 10:
			parts.append(_tts_tr("tts_joy_up"))
		elif joy_delta <= -10:
			parts.append(_tts_tr("tts_joy_down"))
		if points_now >= 50 and int(turn.get("points0", 0)) < 50:
			parts.append(_tts_tr("tts_shield_full"))
		elif points_delta >= 3:
			parts.append(_tts_tr("tts_morality_up"))
		elif points_delta <= -3:
			parts.append(_tts_tr("tts_morality_down"))
		var majority_now := _tts_majority_tiles(int(turn.get("player", -1)))
		for tile_i in majority_now:
			if tile_i not in turn.get("majority0", []):
				parts.append(_tts_tr("tts_majority_gained") % _tile_name(int(tile_i)))
		for tile_i in turn.get("majority0", []):
			if tile_i not in majority_now:
				parts.append(_tts_tr("tts_majority_lost") % _tile_name(int(tile_i)))
	var leader := _tts_leader_id()
	if leader > 0 and _tts_last_leader > 0 and leader != _tts_last_leader:
		parts.append(_tts_tr("tts_leader_self") if leader == int(turn.get("player", -1)) else _tts_tr("tts_leader") % _display_name(leader))
	if leader > 0:
		_tts_last_leader = leader
	if parts.is_empty():
		return ""
	var player_id := int(turn.get("player", -1))
	var name := _display_name(player_id) if player_id > 0 else ""
	var sentence := _tts_clean(_tts_tr("tts_turn") % [name, ", ".join(parts)])
	if sentence != "":
		_tts_examples.append(sentence)
		while _tts_examples.size() > 20:
			_tts_examples.pop_front()
		_logger().debug("TTS", sentence)
	return sentence


func _tts_absorb_event(event: Dictionary) -> void:
	var key := str(event.get("key", ""))
	var args: Array = event.get("args", [])
	var player_id := -1
	if not args.is_empty() and args[0] is Dictionary and (args[0] as Dictionary).has("player"):
		player_id = int(args[0]["player"])
	if key == "narr_turn":
		var sentence := _tts_flush_turn()
		if sentence != "":
			_narration_queue.append(sentence)
		if player_id > 0:
			_tts_new_turn(player_id)
		return
	if key in ["narr_winner", "narr_test_start", "narr_test_stop", "narr_reconnected", "narr_revaluation"]:
		var flushed := _tts_flush_turn()
		if flushed != "":
			_narration_queue.append(flushed)
		_narration_queue.append(_tts_clean(_narration_text(event)))
		return
	if _tts_turn.is_empty() and player_id > 0:
		_tts_new_turn(player_id)
	if _tts_turn.is_empty():
		return
	match key:
		"narr_roll_detail":
			if args.size() >= 3 and args[2] is Dictionary:
				_tts_turn["tile"] = int(args[2].get("tile", -1))
			if args.size() >= 4:
				var coeff := float(args[3])
				if coeff > 1.05:
					_tts_highlight(_tts_tr("tts_coeff_high"))
				elif coeff < 0.93:
					_tts_highlight(_tts_tr("tts_coeff_low"))
		"narr_penalty":
			_tts_turn["spent"] = int(_tts_turn.get("spent", 0)) + int(args[1])
			if args.size() >= 3 and args[2] is Dictionary:
				_tts_highlight(_tts_tr("tts_disaster") % _tile_name(int(args[2].get("tile", -1))))
		"narr_event_detail", "narr_service_detail":
			_tts_turn["spent"] = int(_tts_turn.get("spent", 0)) + int(args[3])
			_tts_turn["wisdom"] = int(_tts_turn.get("wisdom", 0)) + int(args[4])
		"narr_business_profit_detail":
			_tts_turn["gained"] = int(_tts_turn.get("gained", 0)) + int(args[2])
		"narr_business_loss_detail", "narr_trial":
			_tts_turn["spent"] = int(_tts_turn.get("spent", 0)) + int(args[2] if key == "narr_business_loss_detail" else args[1])
		"narr_trial_withstand":
			_tts_turn["wisdom"] = int(_tts_turn.get("wisdom", 0)) + int(args[1])
		"narr_trial_cheat":
			_tts_turn["wisdom"] = int(_tts_turn.get("wisdom", 0)) - int(args[1])
		"narr_answer_correct_detail", "narr_answer_wrong_detail":
			_tts_turn["wisdom"] = int(_tts_turn.get("wisdom", 0)) + int(args[args.size() - 1])
		"narr_buy_shares_detail":
			_tts_turn["spent"] = int(_tts_turn.get("spent", 0)) + int(args[3])
			if args[2] is Dictionary:
				_tts_highlight(_tts_tr("tts_shares") % _tile_name(int(args[2].get("tile", -1))))
		"narr_donate_detail":
			_tts_turn["spent"] = int(_tts_turn.get("spent", 0)) + int(args[1])
			_tts_turn["wisdom"] = int(_tts_turn.get("wisdom", 0)) + int(args[2])
			if int(args[1]) >= 100:
				_tts_highlight(_tts_tr("tts_donate"))
		"narr_skill_gained", "narr_profession_gained", "narr_ability_promoted":
			_tts_highlight(_tts_tr("tts_ability") % str(_narration_arg_text(args[1])))
		"narr_card_bought_detail":
			_tts_turn["spent"] = int(_tts_turn.get("spent", 0)) + int(args[2])
			_tts_highlight(_tts_tr("tts_card") % str(_narration_arg_text(args[1])))
		"narr_tithe_paid":
			_tts_turn["spent"] = int(_tts_turn.get("spent", 0)) + int(args[1])
			_tts_turn["wisdom"] = int(_tts_turn.get("wisdom", 0)) + int(args[2])
		"narr_tithe_skipped":
			_tts_turn["wisdom"] = int(_tts_turn.get("wisdom", 0)) - int(args[1])
		"narr_contract_detail", "narr_contract_needed", "narr_contract_ended":
			_tts_highlight(_tts_clean(_narration_text(event)).trim_suffix("."))
		_:
			pass  # вопрос и прочий фон не озвучиваем по отдельности


func _tts_example_phrases() -> Array[String]:
	# 5 примеров для отчёта/теста: синтетические ходы через тот же агрегатор.
	var saved_turn := _tts_turn.duplicate(true)
	var saved_leader := _tts_last_leader
	var out: Array[String] = []
	var samples := [
		{"player": 1, "spent": 171, "gained": 0, "wisdom": 6, "highlights": [_tts_tr("tts_disaster") % _tile_name(13)]},
		{"player": 1, "spent": 0, "gained": 120, "wisdom": 0, "highlights": [_tts_tr("tts_double")]},
		{"player": 1, "spent": 200, "gained": 0, "wisdom": 0, "highlights": [_tts_tr("tts_shares") % _tile_name(1)]},
		{"player": 1, "spent": 150, "gained": 0, "wisdom": 5, "highlights": [_tts_tr("tts_donate")]},
		{"player": 1, "spent": 29, "gained": 0, "wisdom": 6, "highlights": [_tts_tr("tts_coeff_high")]},
	]
	for sample in samples:
		_tts_turn = (sample as Dictionary).duplicate(true)
		out.append(_tts_flush_turn())
	_tts_turn = saved_turn
	_tts_last_leader = saved_leader
	return out


func _process_narration_events() -> void:
	if narration_events.is_empty():
		_narration_initialized = true
		return
	var max_id := 0
	for event in narration_events:
		max_id = maxi(max_id, int(event.get("id", 0)))
	if not _narration_initialized:
		_narration_initialized = true
		_last_narration_id = max_id
		return
	for event in narration_events:
		var event_id := int(event.get("id", 0))
		if event_id <= _last_narration_id:
			continue
		_last_narration_id = event_id
		if narration_suppressed:
			_tts_turn = {}
			continue
		if bool(event.get("important", false)) and str(event.get("key", "")) == "narr_winner":
			_narration_queue.clear()
			_tts_stop_safe()
		_tts_absorb_event(event)
		while _narration_queue.size() > 3:
			_narration_queue.pop_front()


func _tts_stop_safe() -> void:
	# На десктопе без speech-dispatcher tts_stop роняет движок; останавливаем
	# только когда голос для языка реально есть (на Android — как раньше).
	if _narration_voice_id() != "" and DisplayServer.has_method("tts_stop"):
		DisplayServer.tts_stop()

func _narration_voice_id() -> String:
	if test_mode in ["bot", "simulate", "screenshot"]:
		return ""
	# Голос телефона для языка интерфейса; иврит на Android бывает и как
	# "he", и как устаревший "iw". Нет голоса — озвучка молчит.
	if _narration_voice_cache.has(language):
		return str(_narration_voice_cache[language])
	var voice_id := ""
	if DisplayServer.has_method("tts_get_voices_for_language"):
		var codes := [language]
		if language == "he":
			codes.append("iw")
		for code in codes:
			var voices: Array = DisplayServer.tts_get_voices_for_language(str(code))
			if not voices.is_empty():
				voice_id = str(voices[0])
				break
	_narration_voice_cache[language] = voice_id
	return voice_id


func _process_narration_queue() -> void:
	if narration_suppressed:
		_narration_queue.clear()
		return
	if not narration_enabled or _narration_queue.is_empty():
		return
	if test_mode in ["bot", "simulate", "screenshot"]:
		_narration_queue.clear()
		return
	if not DisplayServer.has_method("tts_speak"):
		_narration_queue.clear()
		return
	if DisplayServer.has_method("tts_is_speaking") and DisplayServer.tts_is_speaking():
		return
	var voice_id := _narration_voice_id()
	if voice_id == "":
		_narration_queue.clear()
		return
	var text: String = _narration_queue.pop_front()
	DisplayServer.tts_speak(text, voice_id, 50, 1.0, narration_rate)


func _on_narration_toggled(enabled: bool) -> void:
	narration_enabled = enabled
	_save_settings()
	if not enabled:
		narration_suppressed = false
		_narration_queue.clear()
		_tts_stop_safe()


func _on_narration_rate_changed(value: float) -> void:
	narration_rate = clampf(value, 0.7, 1.4)
	if narration_rate_value != null:
		narration_rate_value.text = _bidi("%.2f" % narration_rate)
	_save_settings()


func _on_token_animation_toggled(enabled: bool) -> void:
	token_animation_enabled = enabled
	_save_settings()
	if not enabled:
		for peer_id in player_order:
			if players.has(peer_id):
				displayed_pos[peer_id] = int(players[peer_id].get("position", 0))
				anim_queues[peer_id] = []
		_sync_tokens()


func _on_auto_end_toggled(enabled: bool) -> void:
	auto_end_turn = enabled
	_save_settings()
	_maybe_auto_end_turn()


func _on_satirical_toggled(enabled: bool) -> void:
	satirical_mode = enabled
	_save_settings()
	_log_signature = ""
	_action_signature = ""
	_refresh_ui()
	if rules_overlay != null and rules_overlay.visible:
		_open_rules_overlay()


func _set_character_save_mode(save_mode: bool) -> void:
	# П.34: «Сохранить мой выбор» фиксирует текущие роль+конфессию;
	# «Случайно каждый раз» — при следующем запуске персонаж перебросится.
	if _character_mode_guard:
		return
	_character_mode_guard = true
	character_save_mode = save_mode
	if save_mode:
		_sync_my_character_from_lobby()
		saved_role = my_role
		saved_confession = my_confession
	_save_settings()
	_refresh_character_mode_buttons()
	_character_mode_guard = false


func _my_profile() -> Dictionary:
	return CharacterProfiles.by_index(my_profile_index)

func _apply_my_profile(sync_path: bool = true) -> void:
	var profile := _my_profile()
	my_role = str(profile.get("archetype", "sage"))
	if sync_path:
		my_confession = I18n.normalize_path(str(profile.get("path", my_confession)))
	if role_option != null:
		role_option.select(1 if my_role == "businessman" else (2 if my_role == "ordinary" else 0))
	if sync_path and confession_option != null:
		confession_option.select(maxi(CONFESSIONS.find(my_confession), 0))
	saved_role = my_role
	saved_confession = my_confession

func _select_profile(index: int, manual: bool = true) -> void:
	my_profile_index = clampi(index, 0, CharacterProfiles.count() - 1)
	profile_manual = manual
	_apply_my_profile(true)
	_save_settings()
	_refresh_ui()

func _set_profile_manual(manual: bool) -> void:
	profile_manual = manual
	if not manual:
		my_profile_index = CharacterProfiles.random_index(my_profile_index)
	_apply_my_profile(true)
	_save_settings()
	_refresh_ui()

func _reroll_profile() -> void:
	profile_manual = false
	my_profile_index = CharacterProfiles.random_index(my_profile_index)
	_apply_my_profile(true)
	_save_settings()
	_refresh_ui()

func _profile_summary_text(index: int) -> String:
	var profile := CharacterProfiles.by_index(index)
	var inclination_names: Array[String] = []
	for ability in CharacterProfiles.inclinations(profile):
		inclination_names.append(I18n.skill_name(str(ability), language, str(profile.get("path", "judaism"))))
	return (_tr("profile_summary") % [_tr("profile_" + str(profile.get("id", ""))), _tr("archetype_" + str(profile.get("archetype", "sage"))), int(profile.get("wisdom", 0)), int(profile.get("cash", 0)), CharacterProfiles.lap_income(profile, ConceptRules.BASE_SALARY)]) + " · " + _tr("profile_inclinations") % ", ".join(inclination_names)


func _profile_preview_text(index: int) -> String:
	var profile := CharacterProfiles.by_index(index)
	var inclination_names: Array[String] = []
	for ability in CharacterProfiles.inclinations(profile):
		inclination_names.append(I18n.skill_name(str(ability), language, str(profile.get("path", "judaism"))))
	var assets: Array = profile.get("assets", [])
	var asset_line := ""
	if assets.is_empty():
		asset_line = _tr("profile_preview_no_assets") % ConceptRules.BASE_SALARY
	else:
		var each: Array[String] = []
		for asset_variant in assets:
			var asset: Dictionary = asset_variant
			each.append("+%d/%d ₪" % [int(asset.get("income", 0)), int(asset.get("value", 0))])
		asset_line = _tr("profile_preview_assets") % [assets.size(), CharacterProfiles.asset_income(profile), CharacterProfiles.asset_value(profile), ", ".join(each)]
	return _profile_summary_text(index) + "\n" + asset_line + "\n" + _tr("profile_preview_skills") % ", ".join(inclination_names)


func _npc_count() -> int:
	return clampi(npc_background_count, 0, 200)


func _set_npc_background_count(value: int) -> void:
	npc_background_count = clampi(value, 0, 200)
	_reset_npc_calc()
	npc_count_user_set = true
	_save_settings()
	_logger().info("SETTINGS", "npc_background_count=%d" % npc_background_count)


func _npc_demand_bonus_for(asset_income: int) -> int:
	var n := _npc_count()
	if n <= 0:
		return 0
	# Diminishing demand: 24 NPCs ~= +8.1%, 200 ~= +20% of asset
	# income plus a quarter-salary base, capped so NPCs enrich but
	# do not replace play. Invisible: no tokens, cards or turns.
	var factor := 0.25 * float(n) / float(n + 50)
	var base := float(maxi(asset_income, 0)) + float(ConceptRules.BASE_SALARY) * 0.25
	var weight := 1.0
	if int(npc_calc_result.get("count", -1)) == n:
		weight = clampf(float(npc_calc_result.get("avg_weight", 1.0)), 0.7, 1.3)
	return mini(int(round(base * factor * weight)), 4000)


func _reset_npc_calc() -> void:
	npc_calc_generation += 1
	npc_calc_running = false
	npc_calc_cursor = 0
	npc_calc_count = -1
	npc_calc_weight_sum = 0.0
	npc_calc_spending_sum = 0
	npc_calc_service_counts = {}
	npc_calc_result = {}
	npc_calc_slices = 0
	npc_calc_last_slice_ms = 0


func _npc_decision_active() -> bool:
	if sim_fast or phase != "playing" or pending.is_empty():
		return false
	if not (is_host or is_bot_game):
		return false
	var actor := _pending_actor()
	if actor <= 0 or not players.has(actor) or bool(players[actor].get("is_bot", false)):
		return false
	return str(pending.get("kind", "")) in ["action", "action_roll", "buy_shares", "buy_counter", "question", "tithe", "trial", "lap_event", "contract_employer", "contract_duration", "contract_consent", "contract_end_offer"]


func _npc_service_available(required: String) -> bool:
	var n := _npc_count()
	if n <= 0:
		return false
	if int(npc_calc_result.get("count", -1)) == n:
		var counts: Dictionary = npc_calc_result.get("service_counts", {})
		return int(counts.get(required, 0)) > 0
	# Before the async pool is ready, deterministic rotation coverage:
	# NPC i covers ability i mod 17, so availability is exact, not random.
	var abilities: Array = []
	abilities.append_array(SKILLS)
	abilities.append_array(PROFESSIONS)
	var index := abilities.find(required)
	return index >= 0 and index < n


func _maybe_start_npc_calc() -> void:
	if npc_calc_running or _npc_count() <= 0 or not _npc_decision_active():
		return
	if int(npc_calc_result.get("count", -1)) == _npc_count():
		return
	if npc_calc_count != _npc_count():
		_reset_npc_calc()
		npc_calc_count = _npc_count()
	npc_calc_running = true
	npc_calc_generation += 1
	call_deferred("_run_npc_calc_async", npc_calc_generation)


func _run_npc_calc_async(generation: int) -> void:
	# Background NPC pool is calculated only while a human is deciding,
	# in short slices (<=4 ms and <=24 NPCs, then a frame yield), so
	# input/UI never freeze. Partial work resumes at the next decision.
	var abilities: Array = []
	abilities.append_array(SKILLS)
	abilities.append_array(PROFESSIONS)
	while generation == npc_calc_generation and npc_calc_cursor < _npc_count():
		if not _npc_decision_active():
			break
		var slice_started := Time.get_ticks_msec()
		var in_slice := 0
		while npc_calc_cursor < _npc_count() and in_slice < 24 and Time.get_ticks_msec() - slice_started < 4:
			var i := npc_calc_cursor
			var hash_value := int(abs(sin(float(i + 1) * 12.9898) * 43758.5453) * 1000.0) % 1000
			var weight := 0.7 + float(hash_value) / 1000.0 * 0.6
			npc_calc_weight_sum += weight
			npc_calc_spending_sum += int(round(8500.0 * weight * 0.35))
			var ability := str(abilities[i % abilities.size()])
			npc_calc_service_counts[ability] = int(npc_calc_service_counts.get(ability, 0)) + 1
			npc_calc_cursor += 1
			in_slice += 1
		npc_calc_slices += 1
		npc_calc_last_slice_ms = int(Time.get_ticks_msec() - slice_started)
		if npc_calc_cursor < _npc_count():
			await get_tree().process_frame
	if generation != npc_calc_generation:
		return
	npc_calc_running = false
	if npc_calc_cursor >= _npc_count() and _npc_count() > 0:
		npc_calc_result = {"count": _npc_count(), "avg_weight": npc_calc_weight_sum / float(_npc_count()), "spending": npc_calc_spending_sum, "service_counts": npc_calc_service_counts.duplicate(true), "slices": npc_calc_slices}
		if not sim_fast:
			_logger().info("ECONOMY", "npc async calc ready count=%d slices=%d avg_weight=%.3f spending=%d" % [_npc_count(), npc_calc_slices, float(npc_calc_result.get("avg_weight", 1.0)), npc_calc_spending_sum])


func _pay_npc_demand(peer_id: int) -> int:
	var bonus := _npc_demand_bonus_for(_asset_income_of(peer_id))
	if bonus <= 0:
		return 0
	_add_money(peer_id, bonus, "money_npc_demand_in")
	_log_key("npc_demand_income", [_npc_count(), {"player": peer_id}, bonus])
	if not sim_fast:
		_logger().info("ECONOMY", "player=%d npc_demand=%d npc_count=%d reason money_npc_demand_in" % [peer_id, bonus, _npc_count()])
	stats["npc_demand_total"] = int(stats.get("npc_demand_total", 0)) + bonus
	return bonus


func _inclinations_of(peer_id: int) -> Array:
	if not players.has(peer_id):
		return []
	return CharacterProfiles.inclinations(CharacterProfiles.by_id(str(players[peer_id].get("profile_id", ""))))


func _has_inclination(peer_id: int, ability: String) -> bool:
	return peer_id > 0 and ability in _inclinations_of(peer_id)


func _wisdom_cap(peer_id: int) -> int:
	if not players.has(peer_id):
		return ConceptRules.MAX_WISDOM
	return CharacterProfiles.wisdom_cap(CharacterProfiles.by_id(str(players[peer_id].get("profile_id", ""))), ConceptRules.MAX_WISDOM)

func _sync_my_character_from_lobby() -> void:
	_apply_my_profile(false)
	if confession_option != null:
		my_confession = str(CONFESSIONS[clampi(confession_option.get_selected_id(), 0, CONFESSIONS.size() - 1)])


func _refresh_character_mode_buttons() -> void:
	if character_random_button != null:
		character_random_button.set_pressed_no_signal(not character_save_mode)
	if character_save_button != null:
		character_save_button.set_pressed_no_signal(character_save_mode)


func _on_character_changed_in_lobby() -> void:
	_sync_my_character_from_lobby()
	if character_save_mode:
		saved_role = my_role
		saved_confession = my_confession
		_save_settings()


func _select_confession(index: int) -> void:
	# Player 1 confession selector (legacy lobby + LobbyHub hero/solo):
	# explicit choice is persisted and applied to the lobby player at once.
	var clamped := clampi(index, 0, CONFESSIONS.size() - 1)
	my_confession = str(CONFESSIONS[clamped])
	saved_confession = my_confession
	saved_role = my_role
	character_save_mode = true
	if confession_option != null and confession_option.selected != clamped:
		confession_option.select(clamped)
	_save_settings()
	_refresh_character_mode_buttons()
	if phase == "lobby" and players.has(1) and not bool(players[1].get("is_bot", false)):
		players[1]["confession"] = my_confession
		_broadcast_state()
	_refresh_ui()


func _reset_network_for_singleplayer() -> void:
	# Switching to Solo/bots must never inherit ENet/MQTT waiting state.
	var had_network := _network_active() or is_host or is_connected or is_connecting or relay_room_code != ""
	if had_network or phase != "lobby" or not players.is_empty():
		_reset_to_lobby()
	is_host = false
	is_connected = false
	is_connecting = false
	is_bot_game = false
	relay_room_code = ""
	relay_broker_reached = false
	connect_started_msec = 0
	if bot_button != null:
		bot_button.disabled = false
		bot_button.visible = true
	if start_button != null:
		start_button.disabled = false
	if cancel_network_button != null:
		cancel_network_button.visible = false
	_logger().log_info("singleplayer mode selected: network state reset", "NET")
	if game_box == null:
		return
	_refresh_ui()
	if bot_button != null:
		bot_button.disabled = false


func _maybe_auto_end_turn() -> void:
	# Пункт 11: галочка включена — ход заканчивается сам после основного
	# действия (pending пуст, бросок сделан). Локальная настройка устройства.
	if not auto_end_turn or test_run_active or sim_fast:
		return
	if phase != "playing" or not has_rolled or not pending.is_empty():
		return
	var my_id := _my_id()
	if my_id <= 0 or _current_player_id() != my_id:
		return
	if players.has(my_id) and bool(players[my_id].get("is_bot", false)):
		return
	call_deferred("_on_end_turn_pressed")


func _tr(key: String) -> String:
	# Лайт-комический режим: сначала комический словарь, фолбэк — обычный
	# перевод. Озвучка (narr_*) в v2.0 только информативная: никаких
	# бюрократических рамок «печать поставлена» даже без комического варианта.
	var translated := I18n.t(key, language, satirical_mode)
	if translated == key and not _i18n_missing_logged.has(key + "|" + language):
		_i18n_missing_logged[key + "|" + language] = true
		_logger().warn("I18N", "missing key %s lang=%s" % [key, language])
	return translated


func _tr_path(key: String, path_id: String = "") -> String:
	# v4.3 п.3: динамический текст по пути игрока (judaism/islam/
	# christianity/science), нейтральный фолбэк — обычный _tr.
	return I18n.tr_path(key, my_confession if path_id == "" else path_id, language, satirical_mode)


func _logger() -> Node:
	# Autoload GameLogger (scripts/game_logger.gd); доступ через узел,
	# чтобы --check-only компилировал main.gd без автозагрузок.
	return get_node_or_null("/root/GameLogger")


func is_developer_mode() -> bool:
	# Служебные кнопки только для латинского имени YURA (регистр не важен).
	# Юра/Юрий/Yuri/יורי специально не подходят.
	var current := name_edit.text if name_edit != null and name_edit.text.strip_edges() != "" else (saved_name if saved_name != "" else my_name)
	return current.strip_edges().to_upper() == "YURA"

func _refresh_developer_tools() -> void:
	var dev := is_developer_mode()
	_ensure_canvas_layers()
	if developer_layer != null:
		developer_layer.visible = dev
	if developer_tools_container != null:
		developer_tools_container.visible = dev
	if logs_top_button != null:
		logs_top_button.visible = dev
	if test_row_ref != null:
		test_row_ref.visible = dev
		for button in [test_button, test_visual_toggle]:
			if button != null:
				button.visible = dev
				button.mouse_filter = Control.MOUSE_FILTER_STOP
	_refresh_test_controls()


func _journal_text_newest_first() -> String:
	var lines: Array[String] = ["Game journal", "Order: newest first", "---"]
	for i in range(log_lines.size() - 1, maxi(log_lines.size() - 1001, -1), -1):
		var entry: Dictionary = log_lines[i]
		lines.append("[lap %d] %s" % [int(entry.get("lap", 1)), _render_log_entry(entry, language, false)])
	return _mask_codes_in_text(str(_logger().mask_sensitive("\n".join(lines))))


func _prune_log_exports(keep_path: String) -> void:
	# Keep only the newest few unzipped log files in user://exports.
	var dir := DirAccess.open("user://exports")
	if dir == null:
		return
	var files: Array[String] = []
	for file_name in dir.get_files():
		if file_name.begins_with("mudrets-") and (file_name.ends_with(".txt") or file_name.ends_with(".ndjson")):
			files.append(file_name)
	files.sort()
	files.reverse()  # newest first
	for i in range(files.size()):
		var path := "user://exports/" + files[i]
		if i >= 5 and path != keep_path:
			DirAccess.remove_absolute(path)


func _copy_log_to_downloads(file_path: String) -> String:
	# Fallback copy in the public Downloads folder so WhatsApp's
	# document picker can see the file (user:// is app-private).
	var candidates: Array[String] = []
	var downloads := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if downloads != "":
		candidates.append(downloads)
	if OS.get_name() == "Android":
		candidates.append("/storage/emulated/0/Download")
		candidates.append("/storage/emulated/0/Downloads")
	for dir_path in candidates:
		if dir_path == "":
			continue
		DirAccess.make_dir_recursive_absolute(dir_path)
		if not DirAccess.dir_exists_absolute(dir_path):
			continue
		var dest := dir_path.path_join(file_path.get_file())
		if FileAccess.file_exists(dest):
			DirAccess.remove_absolute(dest)
		if DirAccess.copy_absolute(file_path, dest) == OK and FileAccess.file_exists(dest):
			if FileAccess.get_file_as_bytes(dest).size() > 0:
				return dest
	return ""


func _normalize_phone(phone: String) -> String:
	var digits := ""
	for ch in phone:
		if ch >= "0" and ch <= "9":
			digits += ch
	return digits


func _load_developers_config() -> void:
	# Default list ships in res://config/developers.json; on first run
	# it is copied to user://debug_config.cfg so edits survive updates.
	developers.clear()
	developer_selected = 0
	var cfg := ConfigFile.new()
	if cfg.load("user://debug_config.cfg") == OK:
		var parsed: Variant = JSON.parse_string(str(cfg.get_value("developers", "list_json", "[]")))
		if parsed is Array:
			for item in parsed:
				if item is Dictionary:
					developers.append({"name": str(item.get("name", "")), "phone": str(item.get("phone", ""))})
		developer_selected = int(cfg.get_value("developers", "selected", 0))
	var ext_dev_path := _config_package_dir().path_join("config/developers.json")
	if FileAccess.file_exists(ext_dev_path):
		var parsed_ext: Variant = JSON.parse_string(FileAccess.get_file_as_string(ext_dev_path))
		if parsed_ext is Array and not (parsed_ext as Array).is_empty():
			developers.clear()
			for item in parsed_ext:
				if item is Dictionary:
					developers.append({"name": str(item.get("name", "")), "phone": str(item.get("phone", ""))})
	if developers.is_empty() and FileAccess.file_exists("res://config/developers.json"):
		var parsed_default: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://config/developers.json"))
		if parsed_default is Array:
			for item in parsed_default:
				if item is Dictionary:
					developers.append({"name": str(item.get("name", "")), "phone": str(item.get("phone", ""))})
		developer_selected = 0 if not developers.is_empty() else -1
		_save_developers_config()
	if developer_selected >= developers.size():
		developer_selected = developers.size() - 1


func _save_developers_config() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("developers", "list_json", JSON.stringify(developers))
	cfg.set_value("developers", "selected", developer_selected)
	cfg.save("user://debug_config.cfg")


func _selected_developer_phone() -> String:
	# "" means: no developer chosen (or placeholder phone) -> WhatsApp
	# opens its own contact list; a real number becomes the jid extra.
	if developer_selected < 0 or developer_selected >= developers.size():
		return ""
	var digits := _normalize_phone(str(developers[developer_selected].get("phone", "")))
	return digits if digits.length() >= 9 and digits.length() <= 15 else ""


func _refresh_recipient_option() -> void:
	if log_recipient_option == null:
		return
	log_recipient_option.clear()
	log_recipient_option.add_item(_tr("log_recipient_none"), -1)
	for i in range(developers.size()):
		log_recipient_option.add_item(str(developers[i].get("name", "")), i)
	log_recipient_option.select(developer_selected + 1)
	_fill_developer_edits()


func _fill_developer_edits() -> void:
	if developer_name_edit == null or developer_phone_edit == null:
		return
	if developer_selected >= 0 and developer_selected < developers.size():
		developer_name_edit.text = str(developers[developer_selected].get("name", ""))
		developer_phone_edit.text = str(developers[developer_selected].get("phone", ""))
	else:
		developer_name_edit.text = ""
		developer_phone_edit.text = ""


func _on_recipient_selected(index: int) -> void:
	developer_selected = index - 1
	_save_developers_config()
	_fill_developer_edits()


func _on_developer_save_pressed() -> void:
	if developer_name_edit == null or developer_phone_edit == null:
		return
	var entry := {"name": developer_name_edit.text.strip_edges(),
		"phone": _normalize_phone(developer_phone_edit.text)}
	if entry["name"] == "":
		return
	if developer_selected >= 0 and developer_selected < developers.size():
		developers[developer_selected] = entry
	else:
		developers.append(entry)
		developer_selected = developers.size() - 1
	_save_developers_config()
	_refresh_recipient_option()
	_set_status(_tr("log_recipient_saved") % str(entry["name"]))


func _on_developer_add_pressed() -> void:
	if developer_name_edit == null or developer_phone_edit == null:
		return
	var entry := {"name": developer_name_edit.text.strip_edges(),
		"phone": _normalize_phone(developer_phone_edit.text)}
	if entry["name"] == "":
		developer_name_edit.grab_focus()
		return
	developers.append(entry)
	developer_selected = developers.size() - 1
	_save_developers_config()
	_refresh_recipient_option()
	_set_status(_tr("log_recipient_saved") % str(entry["name"]))


func _share_log_file(file_path: String) -> bool:
	# One unzipped text file straight into WhatsApp through the
	# Android plugin FileProvider: ACTION_SEND, type text/plain,
	# package com.whatsapp, jid extra only for a chosen developer.
	# No system share sheet, no chunks, no ZIP.
	var absolute_path := ProjectSettings.globalize_path(file_path)
	var phone := _selected_developer_phone()
	if Engine.has_singleton("SpeechRecognizerPlugin"):
		var plugin: Object = Engine.get_singleton("SpeechRecognizerPlugin")
		if plugin != null and plugin.has_method("shareFile"):
			var shared: bool = bool(plugin.call("shareFile", absolute_path, "text/plain", _tr("log_send_whatsapp"), "Mudrets i Biznesmen log (%s)" % GAME_VERSION, phone))
			if shared:
				_set_status(_tr("log_file_opening"))
				_logger().info("UI", "log file WhatsApp path=%s jid=%s" % [file_path, "yes" if phone != "" else "manual"])
				return true
	# Fallback (template export without the plugin, desktop): copy the
	# same single file to Downloads and open WhatsApp for manual attach.
	var downloads_path := _copy_log_to_downloads(file_path)
	var visible_path := downloads_path if downloads_path != "" else absolute_path
	DisplayServer.clipboard_set("%s\n%s" % [file_path.get_file(), visible_path])
	_set_status(_tr("log_file_downloads") % visible_path)
	_logger().warning("UI", "log file plugin unavailable, Downloads copy=%s" % downloads_path)
	OS.shell_open("https://wa.me/?text=" + (_tr("log_file_downloads") % file_path.get_file()).uri_encode())
	return false


func _telemetry_ndjson(level: int) -> String:
	# Compact NDJSON: line 1 is the schema, then one event per line.
	# Short keys keep the WhatsApp payload small; codes are masked.
	var lines: Array[String] = []
	var schema := {
		"s": "mudrets.telemetry", "v": 1, "app": GAME_VERSION,
		"code": GAME_VERSION_CODE, "phase": phase, "level": level,
		"delta": "t/l/c/lap carry forward, emitted only on change", "fields": {"q": "seq", "t": "time", "l": "level", "c": "category",
			"m": "message", "j": "journal", "lap": "lap", "k": "key", "a": "args"},
	}
	lines.append(JSON.stringify(schema))
	var seq := 0
	var prev_time := ""
	var prev_level := -1
	var prev_category := ""
	for entry_variant in _logger().entries:
		var entry: Dictionary = entry_variant
		if int(entry.get("level", 0)) < level:
			continue
		seq += 1
		# Delta encoding: t/l/c are emitted only when they change;
		# the schema line above defines this carry-forward rule.
		var event := {"q": seq, "m": str(entry.get("message", ""))}
		if str(entry.get("timestamp", "")) != prev_time:
			prev_time = str(entry.get("timestamp", ""))
			event["t"] = prev_time
		if int(entry.get("level", 0)) != prev_level:
			prev_level = int(entry.get("level", 0))
			event["l"] = prev_level
		if str(entry.get("tag", "APP")) != prev_category:
			prev_category = str(entry.get("tag", "APP"))
			event["c"] = prev_category
		lines.append(JSON.stringify(event))
	var prev_lap := -1
	for entry_variant in log_lines:
		var entry: Dictionary = entry_variant
		seq += 1
		var journal_event := {
			"q": seq, "j": 1, "k": str(entry.get("key", "")),
			"a": entry.get("args", []),
			"m": _render_log_entry(entry, language, false),
		}
		if int(entry.get("lap", 1)) != prev_lap:
			prev_lap = int(entry.get("lap", 1))
			journal_event["lap"] = prev_lap
		lines.append(JSON.stringify(journal_event))
	return _mask_codes_in_text(str(_logger().mask_sensitive("\n".join(lines))))


func _clean_snapshot_value(value: Variant) -> Variant:
	if value is Dictionary:
		var clean := {}
		for key_variant in value.keys():
			var key := str(key_variant)
			var lowered := key.to_lower()
			if lowered.contains("token") or lowered.contains("password") \
					or lowered.contains("secret") or lowered.contains("room_code") \
					or lowered.contains("relay") or lowered.contains("invite_link") \
					or lowered == "ip" or lowered.ends_with("_ip"):
				continue
			clean[key] = _clean_snapshot_value(value[key_variant])
		return clean
	if value is Array:
		var clean_array: Array = []
		for item in value:
			clean_array.append(_clean_snapshot_value(item))
		return clean_array
	if value is String:
		return _mask_codes_in_text(str(_logger().mask_sensitive(value)))
	return value


func build_clean_autosave_snapshot() -> Dictionary:
	if phase == "playing" and not test_run_active:
		_autosave_game()
	var data := _read_save_slot(0)
	if data.is_empty() and phase in ["playing", "finished"] and not player_order.is_empty():
		data = _save_game_data()
	if data.is_empty():
		return {"autosave": null, "note": "no autosave yet"}
	return _clean_snapshot_value(data)


func _write_log_file(file_name: String, payload: String) -> String:
	DirAccess.make_dir_recursive_absolute("user://exports")
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var path := "user://exports/mudrets-%s-%s" % [stamp, file_name]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(payload)
	file.close()
	_prune_log_exports(path)
	return path


func _send_log_package(full_package: bool) -> void:
	if not is_developer_mode():
		return
	var level: int = log_level_option.selected if log_level_option != null else int(_logger().min_level)
	_logger().set_min_level(level)
	var telemetry := _telemetry_ndjson(level)
	var payload := telemetry
	var file_name := "telemetry.ndjson"
	if full_package:
		file_name = "full-package.txt"
		payload = "[AUTOSAVE_CLEAN]\n%s\n[TELEMETRY_NDJSON]\n%s" % [
			JSON.stringify(build_clean_autosave_snapshot()), telemetry]
	var path := _write_log_file(file_name, payload)
	if path == "":
		_set_status(_tr("log_package_failed"))
		return
	_logger().info("UI", "log file type=%s path=%s bytes=%d" % [
		"FULL_PACKAGE" if full_package else "LOG_ONLY", path, payload.to_utf8_buffer().size()])
	_share_log_file(path)


func _on_send_telemetry_pressed() -> void:
	_send_log_package(false)


func _on_send_full_package_pressed() -> void:
	_send_log_package(true)


func _network_diag_text() -> String:
	var peer := multiplayer.multiplayer_peer
	var peer_kind := "offline"
	if peer is RelayPeer:
		peer_kind = "relay"
	elif peer is ENetMultiplayerPeer:
		peer_kind = "enet"
	return "version=%s code=%d peer=%s host=%s connected=%s connecting=%s room=%s relay_status=%s phase=%s players=%d" % [
		GAME_VERSION, GAME_VERSION_CODE, peer_kind, str(is_host), str(is_connected),
		str(is_connecting), _masked_room_code(), _mask_codes_in_text(relay_status_text), phase, player_order.size()]


func _on_network_diag_copy_pressed() -> void:
	if not is_developer_mode():
		return
	var text := _network_diag_text()
	DisplayServer.clipboard_set(text)
	_logger().log_info("network diag copied: " + text, "NET")
	if network_diag_label != null:
		network_diag_label.text = _bidi(text)


func _bidi(text: String) -> String:
	# Числа/проценты/диапазоны/IP внутри ивритского RTL-текста рендерятся
	# слева направо (bidi-изоляция LRI…PDI); для ru/en текст не меняется.
	return I18n.bidi_numbers(text, language)


func _tile_name(tile_index: int) -> String:
	if tile_index < 0 or tile_index >= tiles.size():
		return "?"
	var tile_id := int(tiles[tile_index].get("id", tile_index))
	if tile_id == 1:
		# Клетка пути называется по пути смотрящего игрока (tr_path).
		var place := _tr_path("path_place")
		return place.substr(0, 1).to_upper() + place.substr(1)
	return I18n.tile_name(tile_id, language, str(tiles[tile_index].get("name", "?")), my_confession)


func _display_name(peer_id: int) -> String:
	# Имя для интерфейса на языке устройства; боты нумеруются на нём же.
	if players.has(peer_id) and bool(players[peer_id].get("is_bot", false)):
		var digits := ""
		for ch in _player_name(peer_id):
			if ch >= "0" and ch <= "9":
				digits += ch
		return "%s %s" % [_tr("bot"), digits] if digits != "" else _tr("bot")
	return _player_name(peer_id)


func _display_short_name(peer_id: int) -> String:
	if players.has(peer_id) and bool(players[peer_id].get("is_bot", false)):
		var digits := ""
		for ch in _player_name(peer_id):
			if ch >= "0" and ch <= "9":
				digits += ch
		var prefix := "Б" if language == "ru" else ("ב" if language == "he" else "B")
		return prefix + digits if digits != "" else prefix
	return _short_name(peer_id)


func _on_language_selected(index: int) -> void:
	var new_language := str(I18n.LANGS[clampi(index, 0, I18n.LANGS.size() - 1)])
	if new_language == language:
		return
	language = new_language
	_narration_voice_cache.clear()
	_save_settings()
	layout_direction = Control.LAYOUT_DIRECTION_RTL if language == "he" else Control.LAYOUT_DIRECTION_LTR
	# Перестраиваем интерфейс на новом языке без перезапуска игры.
	var saved_name := name_edit.text if name_edit != null else ""
	var saved_ip := join_ip_edit.text if join_ip_edit != null else ""
	var saved_role := role_option.selected if role_option != null else 0
	var saved_confession := confession_option.selected if confession_option != null else 0
	var saved_laps := laps_option.selected if laps_option != null else 2
	var saved_bots := bot_count_option.selected if bot_count_option != null else 0
	var saved_lobby_bots := lobby_bot_option.selected if lobby_bot_option != null else 0
	for child in get_children():
		remove_child(child)
		child.queue_free()
	themed_labels.clear()
	themed_buttons.clear()
	themed_edits.clear()
	tile_panels.clear()
	tile_icons.clear()
	quick_action_buttons.clear()
	fixed_action_row = null  # полная перестройка языка создаёт новый постоянный каркас
	fixed_action_buttons.clear()
	match_log_checks.clear()
	top_tab_buttons.clear()
	top_tab_group = null
	_top_tabs_ready = false  # только полная перестройка языка создаёт новый пул
	board_layer = null
	modal_layer = null
	developer_layer = null
	logs_overlay = null
	logs_top_button = null
	logs_test_slot = null
	stats_tab_buttons.clear()
	tile_labels.clear()
	tile_detail_labels.clear()
	tile_strips.clear()
	token_nodes.clear()
	_tile_style_keys.clear()
	_token_style_keys.clear()
	_players_signature = ""
	_action_signature = ""
	_log_signature = ""
	shown_question_key = ""
	_build_ui()
	name_edit.text = saved_name
	join_ip_edit.text = saved_ip
	_select_role(saved_role)
	confession_option.select(saved_confession)
	laps_option.select(saved_laps)
	bot_count_option.select(saved_bots)
	if lobby_bot_option != null:
		lobby_bot_option.select(saved_lobby_bots)
	_update_local_ip_label()
	_rebuild_discovered_buttons()
	if phase == "lobby":
		_set_status(_tr("status_initial"))
	_apply_theme()
	_refresh_ui()
	call_deferred("_reset_all_tabs")
	settings_overlay.visible = true


func _adjust(colour: Color) -> Color:
	return ColorUtils.adjust(colour, brightness, contrast)


func _all_themes() -> Dictionary:
	var result := THEMES.duplicate(true)
	for key in custom_themes.keys():
		result[key] = custom_themes[key]
	return result


func _theme_dict() -> Dictionary:
	var all := _all_themes()
	return _normalize_theme_fields(all.get(theme_name, all["neo"]))


func _normalize_theme_fields(theme: Dictionary) -> Dictionary:
	# Theme fields only in matching combinations: dark fields with dark
	# (bg/panel/centre/tile/secondary all dark, light text) or light with
	# light (all light, dark text). A mismatched field (e.g. light panel
	# on dark bg from a custom/random theme) is re-derived from bg.
	var result := theme.duplicate(true)
	if not result.has("bg"):
		return result
	var bg := Color.html(str(result["bg"]))
	var dark := _relative_luminance(bg) < 0.18
	for key in ["panel", "centre", "tile", "secondary"]:
		if not result.has(key):
			continue
		var field := Color.html(str(result[key]))
		var field_dark := _relative_luminance(field) < 0.18
		if field_dark != dark:
			var fixed := bg.lightened(0.10) if dark else bg.lightened(0.06)
			result[key] = "#" + fixed.to_html(false)
	if result.has("text"):
		var text := Color.html(str(result["text"]))
		if (_relative_luminance(text) < 0.18) == dark:
			result["text"] = "#F8FAFC" if dark else "#1F2937"
	result.erase("bg_text")
	return result


func _theme_order() -> Array:
	var result: Array = THEME_ORDER.duplicate()
	for key in custom_themes.keys():
		if str(key) not in result:
			result.append(str(key))
	return result


func _theme_label(theme_id: String) -> String:
	if custom_themes.has(theme_id):
		return str((custom_themes[theme_id] as Dictionary).get("name", theme_id))
	return _tr("theme_" + theme_id)


func _generate_random_theme() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var dark := rng.randf() < 0.55
	var hue := rng.randf()
	var accent_hue := fmod(hue + rng.randf_range(0.25, 0.65), 1.0)
	var bg := Color.from_hsv(hue, rng.randf_range(0.25, 0.55), rng.randf_range(0.08, 0.18)) if dark else Color.from_hsv(hue, rng.randf_range(0.08, 0.28), rng.randf_range(0.88, 0.97))
	var panel := bg.lightened(0.10) if dark else bg.darkened(0.04)
	var centre := bg.lightened(0.05) if dark else bg.lightened(0.03)
	var tile := panel.lightened(0.06) if dark else Color.WHITE.lerp(bg, 0.25)
	var text := Color("#F8FAFC") if dark else Color("#1F2937")
	var accent := Color.from_hsv(accent_hue, rng.randf_range(0.55, 0.85), rng.randf_range(0.55, 0.85))
	if _contrast_ratio(text, panel) < 4.5:
		text = _readable_on(panel)
	return {
		"name": _tr("random_design_preview"), "bg": "#" + bg.to_html(false), "panel": "#" + panel.to_html(false),
		"centre": "#" + centre.to_html(false), "tile": "#" + tile.to_html(false), "text": "#" + text.to_html(false),
		"accent": "#" + accent.to_html(false), "accent2": "#" + Color.from_hsv(fmod(accent_hue + 0.5, 1.0), 0.7, 0.8).to_html(false),
		"accent_pressed": "#" + accent.darkened(0.25).to_html(false), "border": "#" + accent.lightened(0.15).to_html(false),
		"secondary": "#" + (panel.lightened(0.08) if dark else panel.darkened(0.05)).to_html(false),
		"tile_business": "#" + Color.from_hsv(fmod(hue + 0.12, 1.0), 0.75, 0.8).to_html(false),
		"tile_mitzvah": "#" + accent.to_html(false),
		"tile_penalty": "#" + Color.from_hsv(0.02, 0.65, 0.72).to_html(false),
		"tile_start": "#" + accent.to_html(false), "radius": rng.randi_range(8, 18), "panel_alpha": rng.randf_range(0.92, 1.0),
		"contrast": contrast, "brightness": brightness,
	}


func _preview_random_theme() -> void:
	custom_themes["custom_preview"] = _generate_random_theme()
	theme_name = "custom_preview"
	_refresh_theme_option()
	_apply_theme()
	if design_status_label != null:
		design_status_label.text = _bidi(_tr("random_design_hint"))


func _save_custom_theme(design_name: String) -> String:
	var clean := design_name.strip_edges().substr(0, 40)
	if clean == "":
		clean = _tr("custom_design_default")
	var theme_id := "custom_" + str(Time.get_unix_time_from_system())
	var copy := _theme_dict().duplicate(true)
	copy["name"] = clean
	copy["contrast"] = contrast
	copy["brightness"] = brightness
	custom_themes[theme_id] = copy
	custom_themes.erase("custom_preview")
	theme_name = theme_id
	_save_settings()
	_refresh_theme_option()
	_apply_theme()
	return theme_id


func _export_settings_json() -> String:
	var payload := {
		"format": "pravednik-i-biznesmen-settings", "version": GAME_VERSION,
		"appearance": {"theme": theme_name, "custom_themes": custom_themes, "contrast": contrast, "brightness": brightness, "language": language, "satirical_mode": satirical_mode, "board_skin": board_skin, "board_theme": board_theme, "board_themes": _board_themes()},
		"model_preset": model_preset, "balance_config": balance_config,
		"invite_links": {"android": invite_link_android, "windows": invite_link_windows, "macos": invite_link_macos},
	}
	var path := "user://pravednik_settings_model.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	DisplayServer.clipboard_set(ProjectSettings.globalize_path(path))
	return ProjectSettings.globalize_path(path)


func _refresh_theme_option() -> void:
	if theme_option == null:
		return
	theme_option.clear()
	var order := _theme_order()
	for i in order.size():
		theme_option.add_item(_bidi(_theme_label(str(order[i]))), i)
	theme_option.select(maxi(order.find(theme_name), 0))


func _theme_colour(key: String) -> Color:
	var theme: Dictionary = _theme_dict()
	if theme.has(key):
		return _adjust(Color.html(str(theme[key])))
	if key == "border" or key == "accent2":
		return _adjust(Color.html(str(theme["accent"])))
	if key == "secondary":
		return _adjust(Color.html(str(theme["panel"])))
	return _adjust(Color.html(str(theme["accent"])))


func _theme_radius(default_radius: int = 10) -> int:
	return int(_theme_dict().get("radius", default_radius))


func _tile_type_colour(tile: Dictionary) -> Color:
	var kind := str(tile.get("kind", tile.get("type", "")))
	var key := "tile_business" if kind == "enterprise" or kind == "business" else ("tile_penalty" if kind == "loss" or kind == "penalty" else ("tile_start" if kind == "start" else "tile_mitzvah"))
	if _theme_dict().has(key):
		return _theme_colour(key)
	return _adjust(Color.html(str(tile.get("colour", "#d9d9d9"))))


func _heading_font() -> Font:
	# Манускриптные заголовки: антиква/serif во всех темах поля.
	var path := "res://fonts/NotoSerifHebrew-Bold.ttf" if language == "he" else "res://fonts/DejaVuSerif-Bold.ttf"
	return load(path) as Font if ResourceLoader.exists(path) else null


# Относительная яркость по WCAG (Color.get_luminance() считает иначе,
# поэтому для проверки контраста текста нужна именно эта формула).
func _relative_luminance(colour: Color) -> float:
	return ColorUtils.relative_luminance(colour)


func _readable_on(bg: Color) -> Color:
	return ColorUtils.readable_on(bg)


func _contrast_ratio(a: Color, b: Color) -> float:
	return ColorUtils.contrast_ratio(a, b)


func _contrast_safe(colour: Color, bg: Color, minimum: float = 4.5) -> Color:
	return ColorUtils.contrast_safe(colour, bg, minimum)


func _player_colour(colour_index: int) -> Color:
	return ColorUtils.player_colour(colour_index, theme_name, brightness, contrast)


func _centre_four_line_height(font_size: int) -> float:
	# Exactly CENTRE_PANEL_LINES text lines at this font size.
	var font := get_theme_default_font()
	var line_height := font.get_height(font_size) if font != null else float(font_size) * 1.25
	return ceilf(line_height * float(CENTRE_PANEL_LINES))


func _centre_panel_card_style(bg: Color, border: Color) -> StyleBoxFlat:
	# Centre info/mini-log cards: radius 10, margins 14/10, thin frame.
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.corner_detail = 8
	style.anti_aliasing = true
	style.shadow_color = Color(0, 0, 0, 0.38)
	style.shadow_size = 6
	style.shadow_offset = Vector2(0, 2)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	return style


func _panel_style(bg: Color, border: Color, border_width: int = 1, radius: int = 8, margin_left: float = 14.0, margin_right: float = 14.0, margin_top: float = 7.0, margin_bottom: float = 7.0) -> StyleBoxFlat:
	var cache_key := "%s|%s|%s|%d|%d|%f|%f|%f|%f" % [theme_name, bg.to_html(true), border.to_html(true), border_width, radius, margin_left, margin_right, margin_top, margin_bottom]
	if _style_cache.has(cache_key):
		return _style_cache[cache_key] as StyleBoxFlat
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	if theme_name == "blue":
		radius += 4
		style.shadow_color = Color(0.0, 0.04, 0.12, 0.5)
		style.shadow_size = 6
		style.shadow_offset = Vector2(0, 3)
	elif theme_name == "neo":
		radius = mini(radius, 8)  # v4.4 DESIGN_STYLE 6-8px
		style.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
		style.shadow_size = 10
		style.shadow_offset = Vector2(0, 4)
	elif theme_name == "parchment":
		style.shadow_color = Color(0.12, 0.07, 0.02, 0.38)
		style.shadow_size = 7
		style.shadow_offset = Vector2(0, 3)
	style.set_corner_radius_all(radius)
	# v4.2 UX: единый внутренний отступ, иконки/текст не липнут к углам.
	style.content_margin_left = margin_left
	style.content_margin_right = margin_right
	style.content_margin_top = margin_top
	style.content_margin_bottom = margin_bottom
	_style_cache[cache_key] = style
	return style


func _disabled_colours() -> Array:
	# п.6: неактивная кнопка должна читаться в каждой теме: фон лишь
	# слегка приглушён, текст почти основной, рамка акцентная.
	var panel := _theme_colour("panel")
	var text := _theme_colour("text")
	var bg := panel.lerp(text, 0.16)
	var font := text.lerp(panel, 0.18)
	if _contrast_ratio(font, bg) < 4.5:
		font = _readable_on(bg)
	return [bg, font, _theme_colour("accent")]


func _scrollbar_colours() -> Array:
	# п.6: дорожка и ползунок скроллера контрастны к панели и друг к другу.
	var panel := _theme_colour("panel")
	var track := panel.lerp(_readable_on(panel), 0.28)
	var grabber := _theme_colour("accent")
	if _contrast_ratio(grabber, track) < 3.0:
		grabber = _readable_on(track)
	return [track, grabber]


func _style_button(button: Button) -> void:
	var margin_left := 14.0
	var margin_right := 14.0
	if button.has_meta("icon_kind"):
		var compact0 := bool(button.get_meta("compact_top", false))
		var icon_margin0 := 38.0 if compact0 else 46.0
		var far_margin0 := 6.0 if compact0 else 10.0
		margin_left = far_margin0 if language == "he" else icon_margin0
		margin_right = icon_margin0 if language == "he" else far_margin0
	var accent := _theme_colour("accent")
	var panel := _theme_colour("panel")
	var primary := bool(button.get_meta("primary", false))
	if button.has_meta("accent_colour"):
		primary = true
		accent = _skin_colour(str(button.get_meta("accent_colour")))
	if bool(button.get_meta("primary_yellow", false)):
		var yellow := _theme_colour("accent2")
		button.add_theme_stylebox_override("normal", _panel_style(yellow, yellow.darkened(0.25), 2, 12, margin_left, margin_right, 10.0, 10.0))
		button.add_theme_stylebox_override("hover", _panel_style(yellow.lightened(0.08), yellow.darkened(0.25), 2, 12, margin_left, margin_right, 10.0, 10.0))
		button.add_theme_stylebox_override("pressed", _panel_style(yellow.darkened(0.10), yellow.darkened(0.3), 2, 12, margin_left, margin_right, 10.0, 10.0))
		button.add_theme_stylebox_override("disabled", _panel_style(yellow.darkened(0.35), yellow.darkened(0.4), 1, 12, margin_left, margin_right, 10.0, 10.0))
		button.add_theme_color_override("font_color", _readable_on(yellow))
		button.add_theme_color_override("font_hover_color", _readable_on(yellow))
		button.add_theme_color_override("font_pressed_color", _readable_on(yellow))
		button.add_theme_color_override("font_disabled_color", _readable_on(yellow.darkened(0.35)))
		for child in button.get_children():
			if child is TileIcon:
				(child as TileIcon).set_icon(str(button.get_meta("icon_kind", "points")), _readable_on(yellow))
		return
	# У голубой темы акцент-рамка бледный, а фон нажатой кнопки темнее,
	# иначе белый текст на бледно-голубом не читается.
	var pressed_bg := accent
	if button.has_meta("accent_colour"):
		pressed_bg = accent
	elif _theme_dict().has("accent_pressed"):
		pressed_bg = _adjust(Color.html(str(_theme_dict()["accent_pressed"])))
	if primary:
		# П.18: главные действия — плотная акцентная заливка.
		button.add_theme_stylebox_override("normal", _panel_style(pressed_bg, accent, 1, _theme_radius(14), margin_left, margin_right, 10.0, 10.0))
		button.add_theme_stylebox_override("hover", _panel_style(pressed_bg.lightened(0.10), accent, 1, _theme_radius(14), margin_left, margin_right, 10.0, 10.0))
		button.add_theme_stylebox_override("pressed", _panel_style(pressed_bg.darkened(0.12), accent, 1, _theme_radius(14), margin_left, margin_right, 10.0, 10.0))
	else:
		# Второстепенные — прозрачный фон и тонкая рамка.
		# Вторичная: нейтральная заливка/прозрачность + тонкая рамка.
		var ghost := _theme_colour("secondary")
		ghost.a = 0.55 if theme_name == "neo" else 0.92
		button.add_theme_stylebox_override("normal", _panel_style(ghost, _theme_colour("border"), 1, _theme_radius(14), margin_left, margin_right, 10.0, 10.0))
		button.add_theme_stylebox_override("hover", _panel_style(panel.lightened(0.08), accent, 1, _theme_radius(14), margin_left, margin_right, 10.0, 10.0))
		button.add_theme_stylebox_override("pressed", _panel_style(pressed_bg, accent, 1, _theme_radius(14), margin_left, margin_right, 10.0, 10.0))
	var disabled_colours := _disabled_colours()
	button.add_theme_stylebox_override("disabled", _panel_style(disabled_colours[0], disabled_colours[2], 1, _theme_radius(14), margin_left, margin_right, 10.0, 10.0))
	var primary_font := _readable_on(pressed_bg)
	var normal_font := primary_font if primary else _theme_colour("text")
	# п.6: шрифт hover считается по фону hover, а не по обычному фону.
	var hover_bg := pressed_bg.lightened(0.10) if primary else panel.lightened(0.08)
	var hover_font := _readable_on(hover_bg) if primary else _contrast_safe(_theme_colour("text"), hover_bg)
	button.add_theme_color_override("font_color", normal_font)
	button.add_theme_color_override("font_hover_color", hover_font)
	button.add_theme_color_override("font_pressed_color", primary_font)
	button.add_theme_color_override("font_disabled_color", disabled_colours[1])
	# п.24: иконка внутри кнопки красится в цвет текста и не спорит с фоном.
	for child in button.get_children():
		if child is TileIcon:
			(child as TileIcon).set_icon(str(button.get_meta("icon_kind", "points")), normal_font)
	if bool(button.get_meta("central_action", false)):
		# Компактные тактильные Заповедь/Бизнес: изумруд, золотая рамка, тень.
		button.add_theme_stylebox_override("normal", _central_action_style(_theme_colour("accent_pressed") if _theme_dict().has("accent_pressed") else _theme_colour("accent")))
		button.add_theme_stylebox_override("hover", _central_action_style(_theme_colour("accent").lightened(0.15)))
		button.add_theme_stylebox_override("pressed", _central_action_style(_theme_colour("accent").darkened(0.20)))
		button.add_theme_stylebox_override("focus", _central_action_style(_theme_colour("accent").lightened(0.15)))
		button.add_theme_stylebox_override("disabled", _central_action_style(_theme_colour("secondary")))
		for colour_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			button.add_theme_color_override(colour_name, Color.WHITE)
		for child in button.get_children():
			if child is TileIcon:
				(child as TileIcon).set_icon(str(button.get_meta("icon_kind", "points")), Color.WHITE)
	if button.has_meta("accent_colour") and not bool(button.get_meta("top_tab", false)):
		var vbg := _skin_colour(str(button.get_meta("accent_colour")))
		button.add_theme_stylebox_override("normal", _volumetric_style(vbg))
		button.add_theme_stylebox_override("hover", _volumetric_style(vbg.lightened(0.10), _board_palette("glow_color")))
		button.add_theme_stylebox_override("pressed", _volumetric_style(vbg.darkened(0.14)))
		button.add_theme_stylebox_override("focus", _volumetric_style(vbg, _board_palette("glow_color")))
		var vfont := _readable_on(vbg)
		for vname in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			button.add_theme_color_override(vname, vfont)
		for vchild in button.get_children():
			if vchild is TileIcon:
				(vchild as TileIcon).set_icon(str(button.get_meta("icon_kind", "points")), vfont)
		if not button.has_meta("volumetric_highlight"):
			button.set_meta("volumetric_highlight", true)
			var hl := ColorRect.new()
			hl.color = Color(1, 1, 1, 0.16)
			hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hl.set_anchors_preset(Control.PRESET_TOP_WIDE)
			hl.offset_left = 6.0
			hl.offset_right = -6.0
			hl.offset_top = 3.0
			hl.offset_bottom = 16.0
			button.add_child(hl)
			button.move_child(hl, 0)
	if bool(button.get_meta("stats_tab", false)):
		# Компактные отступы: 6 вкладок гарантированно в один ряд.
		var tab_bg2 := _theme_colour("accent") if button.button_pressed else _theme_colour("secondary")
		var tab_border2 := _theme_colour("accent2") if button.button_pressed else _theme_colour("border")
		var tab_font2 := _readable_on(tab_bg2)
		tab_font2.a = 1.0
		button.add_theme_stylebox_override("normal", _panel_style(tab_bg2, tab_border2, 2 if button.button_pressed else 1, 8, 24.0, 4.0, 5.0, 5.0))
		button.add_theme_stylebox_override("hover", _panel_style(tab_bg2.lightened(0.08), _theme_colour("accent2"), 2, 8, 24.0, 4.0, 5.0, 5.0))
		button.add_theme_stylebox_override("pressed", _panel_style(_theme_colour("accent"), _theme_colour("accent2"), 2, 8, 24.0, 4.0, 5.0, 5.0))
		button.add_theme_stylebox_override("focus", _panel_style(tab_bg2, _theme_colour("accent2"), 3, 8, 24.0, 4.0, 5.0, 5.0))
		for colour_name2 in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			button.add_theme_color_override(colour_name2, tab_font2)
		for child2 in button.get_children():
			if child2 is TileIcon:
				(child2 as TileIcon).set_icon(str(button.get_meta("icon_kind", "points")), tab_font2)
				(child2 as TileIcon).custom_minimum_size = Vector2(20, 20)
				(child2 as TileIcon).size = Vector2(20, 20)
	if bool(button.get_meta("top_tab", false)):
		# Активный верхний таб подсвечен, но фон/текст/иконка никогда не прозрачны.
		var tab_bg := _theme_colour("accent") if button.button_pressed else _theme_colour("secondary")
		var tab_border := _theme_colour("accent2") if button.button_pressed else _theme_colour("border")
		button.add_theme_stylebox_override("normal", _panel_style(tab_bg, tab_border, 2 if button.button_pressed else 1, 8, margin_left, margin_right, 6.0, 6.0))
		button.add_theme_stylebox_override("hover", _panel_style(tab_bg.lightened(0.08), _theme_colour("accent2"), 2, 8, margin_left, margin_right, 6.0, 6.0))
		button.add_theme_stylebox_override("pressed", _panel_style(_theme_colour("accent"), _theme_colour("accent2"), 2, 8, margin_left, margin_right, 6.0, 6.0))
		button.add_theme_stylebox_override("focus", _panel_style(tab_bg, _theme_colour("accent2"), 2, 8, margin_left, margin_right, 6.0, 6.0))
		var tab_font := _readable_on(tab_bg)
		tab_font.a = 1.0
		button.add_theme_stylebox_override("disabled", _panel_style(tab_bg, tab_border, 1, 8, margin_left, margin_right, 6.0, 6.0))
		for colour_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
			button.add_theme_color_override(colour_name, tab_font)
		button.visible = true
		button.modulate = Color.WHITE
		button.self_modulate = Color.WHITE
		for child in button.get_children():
			if child is TileIcon:
				(child as TileIcon).set_icon(str(button.get_meta("icon_kind", "points")), tab_font)
				(child as TileIcon).modulate = Color.WHITE
	if bool(button.get_meta("square_dice", false)):
		var dice_bg := _board_palette("button_primary")
		button.custom_minimum_size = Vector2(104, 104)
		button.set("custom_maximum_size", Vector2(104, 104))
		button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.clip_text = true
		button.add_theme_font_size_override("font_size", 15)
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			var state_bg := dice_bg.lightened(0.10) if state == "hover" else (dice_bg.darkened(0.14) if state == "pressed" else dice_bg)
			var dice_style := _volumetric_style(state_bg, _board_palette("glow_color") if state in ["hover", "focus"] else _board_palette("trim_gold_color"))
			dice_style.set_corner_radius_all(8)
			dice_style.content_margin_left = 4.0
			dice_style.content_margin_right = 4.0
			dice_style.content_margin_top = 4.0
			dice_style.content_margin_bottom = 5.0
			button.add_theme_stylebox_override(state, dice_style)
		for colour_name3 in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			button.add_theme_color_override(colour_name3, _board_palette("icon_accent_color"))
		for child3 in button.get_children():
			if child3 is TileIcon:
				var dice_icon := child3 as TileIcon
				dice_icon.set_icon("dice_pair", Color.WHITE)
				dice_icon.anchor_left = 0.5
				dice_icon.anchor_right = 0.5
				dice_icon.anchor_top = 0.0
				dice_icon.anchor_bottom = 0.0
				dice_icon.offset_left = -44.0
				dice_icon.offset_right = 44.0
				dice_icon.offset_top = 8.0
				dice_icon.offset_bottom = 96.0
		return
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	if button.has_meta("icon_kind"):
		# Текст не залезает под иконку даже в многострочных кнопках.
		# п.38: кнопки верхнего ряда компактнее, чтобы имя хода не обрезалось.
		# Иврит (RTL): иконка справа, отступ текста зеркальный.
		for child in button.get_children():
			if child is TileIcon:
				var icon := child as TileIcon
				icon.anchor_top = 0.5
				icon.anchor_bottom = 0.5
				icon.offset_top = -15.0
				icon.offset_bottom = 15.0
				if language == "he":
					icon.anchor_left = 1.0
					icon.anchor_right = 1.0
					icon.offset_left = -38.0
					icon.offset_right = -8.0
				else:
					icon.anchor_left = 0.0
					icon.anchor_right = 0.0
					icon.offset_left = 8.0
					icon.offset_right = 38.0


func _central_action_style(bg: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = _board_palette("trim_gold_color")
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 4
	style.shadow_offset = Vector2(0, 2)
	style.content_margin_left = 46.0 if language != "he" else 10.0
	style.content_margin_right = 10.0 if language != "he" else 46.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style


func _volumetric_style(bg: Color, border: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	if border.a <= 0.0:
		border = _board_palette("trim_gold_color")
	# Объёмная кнопка: двойная латунная рамка, тень, блик — дочерний
	# полупрозрачный ColorRect сверху (см. _style_button).
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.corner_detail = 10
	style.anti_aliasing = true
	style.shadow_color = Color(0, 0, 0, 0.5)
	style.shadow_size = 5
	style.shadow_offset = Vector2(0, 3)
	style.content_margin_left = 46.0 if language != "he" else 12.0
	style.content_margin_right = 12.0 if language != "he" else 46.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	return style


func _plaque_style() -> StyleBoxFlat:
	# Фигурный пергаментный свиток: сильная скруглённость боков + золото.
	var style := _skin_style(_skin_colour("#E8DEC3"), _skin_colour("#B8860B"), 3, 26, Color(0, 0, 0, 0.45))
	style.corner_detail = 16
	style.content_margin_left = 34.0
	style.content_margin_right = 34.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


func _manuscript_ornament() -> Label:
	var ornament := _make_label("❦", 20)
	themed_labels.erase(ornament)
	ornament.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ornament.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ornament.add_theme_color_override("font_color", _board_palette("trim_gold_color"))
	var font := _heading_font()
	if font != null:
		ornament.add_theme_font_override("font", font)
	return ornament


func _style_manuscript_label(label: Label, on_parchment: bool = true) -> void:
	themed_labels.erase(label)
	var font := _heading_font()
	if font != null:
		label.add_theme_font_override("font", font)
	label.add_theme_color_override("font_color", _board_palette("text") if on_parchment else _board_palette("bg_parchment"))


func _top_tab_side() -> float:
	var panel_h := top_hud.size.y if top_hud != null and top_hud.size.y > 20.0 else 56.0
	return clampf(panel_h - 12.0, 38.0, 44.0)

func _sync_top_tabs(active: Button = null) -> void:
	# Только состояние/размер существующего пула: без queue_free/recreate.
	var side := _top_tab_side()
	for tab_variant in top_tab_buttons:
		var tab := tab_variant as Button
		if tab == null or not is_instance_valid(tab):
			continue
		tab.visible = true
		tab.modulate = Color.WHITE
		tab.self_modulate = Color.WHITE
		tab.custom_minimum_size = Vector2(side, side)
		tab.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		tab.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if active != null:
			tab.set_pressed_no_signal(tab == active)
		_style_button(tab)

func _register_top_tab(button: Button) -> void:
	if _top_tabs_ready:
		return  # пул создан один раз в _ready/_build_ui
	if button in top_tab_buttons:
		_sync_top_tabs()
		return
	if top_tab_group == null:
		top_tab_group = ButtonGroup.new()
		top_tab_group.allow_unpress = true
	button.set_meta("top_tab", true)
	button.set_meta("compact_top", true)
	button.toggle_mode = true
	button.button_group = top_tab_group
	button.visible = true
	button.modulate = Color.WHITE
	button.text = ""  # квадратный таб: только иконка, подпись в тултипе
	top_tab_buttons.append(button)
	button.pressed.connect(_on_top_tab_pressed.bind(button))
	_sync_top_tabs()

func _on_top_tab_pressed(active: Button) -> void:
	_sync_top_tabs(active)

func _make_adaptive_tab_row(min_height: float = 48.0):
	# Глобальное правило: все ряды вкладок — AdaptiveTabRow (ScrollContainer
	# без скроллбара + стрелки по необходимости). Стрелки в стиле интерфейса.
	var row = AdaptiveTabRow.new()
	row.custom_minimum_size = Vector2(0, min_height)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for arrow in [row.left_button, row.right_button]:
		arrow.set_meta("primary", false)
		if arrow not in themed_buttons:
			themed_buttons.append(arrow)
		_style_button(arrow)
	return row


func _all_overlays() -> Array:
	return [popup_overlay, settings_overlay, logs_overlay, question_overlay, lap_event_overlay, trade_overlay, donate_overlay, consultation_overlay, rules_overlay, stats_overlay, buy_overlay, ability_overlay, chart_overlay, join_overlay, journal_overlay, turn_card_overlay, cards_overlay, save_overlay, exit_overlay, update_overlay]

func _apply_theme() -> void:
	_sync_icon_palette()
	_style_cache.clear()
	suppress_themed_register = false
	_players_signature = ""
	_action_signature = ""
	_tile_style_keys.clear()
	_token_style_keys.clear()
	if bg_rect == null:
		return
	bg_rect.color = _theme_colour("bg")
	if lobby_hub != null and is_instance_valid(lobby_hub) and lobby_hub.has_method("apply_palette"):
		lobby_hub.call("apply_palette")
	themed_labels = themed_labels.filter(func(l): return is_instance_valid(l))
	for label in themed_labels:
		label.add_theme_color_override("font_color", _theme_colour("bg_text") if bool(label.get_meta("on_bg", false)) and _theme_dict().has("bg_text") else _theme_colour("text"))
	themed_buttons = themed_buttons.filter(func(b): return is_instance_valid(b))
	for button in themed_buttons:
		_style_button(button)
		if button is CheckBox:
			(button as CheckBox).alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.add_theme_constant_override("h_separation", 12)
	themed_edits = themed_edits.filter(func(e): return is_instance_valid(e))
	for edit in themed_edits:
		edit.add_theme_stylebox_override("normal", _panel_style(_theme_colour("panel"), _theme_colour("accent"), 1, 8))
		edit.add_theme_color_override("font_color", _theme_colour("text"))
		edit.add_theme_color_override("font_placeholder_color", _theme_colour("text").lerp(_theme_colour("panel"), 0.5))
	for rich_label in [popup_body, popup_body_bottom, stats_body, donate_preview_label, buy_cost_label]:
		if rich_label != null:
			rich_label.add_theme_color_override("default_color", _theme_colour("text"))
	if log_view != null:
		log_view.add_theme_color_override("default_color", _theme_colour("text"))
		log_view.add_theme_stylebox_override("normal", _panel_style(_theme_colour("panel"), _theme_colour("accent"), 1, 8))
		_style_wide_scrollbar(log_view.get_v_scroll_bar())
	for scroll_variant in touch_scrolls:
		var scroll := scroll_variant as ScrollContainer
		if scroll != null and is_instance_valid(scroll):
			_style_wide_scrollbar(scroll.get_v_scroll_bar())
	for plate_node in get_tree().get_nodes_in_group("themed_plates"):
		if plate_node is PanelContainer:
			(plate_node as PanelContainer).add_theme_stylebox_override("panel", _panel_style(_theme_colour("panel"), _theme_colour("border"), 1, _theme_radius(14)))
	if lobby_tabs != null:
		lobby_tabs.add_theme_color_override("font_selected_color", _readable_on(_theme_colour("accent")))
		lobby_tabs.add_theme_color_override("font_unselected_color", _theme_colour("text"))
		lobby_tabs.add_theme_stylebox_override("panel", _panel_style(_theme_colour("centre"), _theme_colour("border"), 1, _theme_radius(14)))
		lobby_tabs.add_theme_stylebox_override("tab_selected", _panel_style(_theme_colour("accent"), _theme_colour("accent"), 1, _theme_radius(12)))
		lobby_tabs.add_theme_stylebox_override("tab_unselected", _panel_style(_theme_colour("panel"), _theme_colour("border"), 1, _theme_radius(12)))
		lobby_tabs.add_theme_stylebox_override("tab_hovered", _panel_style(_theme_colour("secondary"), _theme_colour("accent"), 1, _theme_radius(12)))
	if centre_panel != null:
		var centre_style := _panel_style(_theme_colour("centre"), _theme_colour("border"), 1, _theme_radius(16), 8.0, 8.0, 5.0, 5.0)
		centre_panel.add_theme_stylebox_override("panel", centre_style)
		if player_info_panel != null:
			player_info_panel.add_theme_stylebox_override("panel", centre_style)
		if board_panel != null:
			board_panel.add_theme_stylebox_override("panel", _panel_style(_theme_colour("bg"), _theme_colour("border"), 1, 8))
		if top_hud != null:
			top_hud.add_theme_stylebox_override("panel", _panel_style(_theme_colour("panel"), _theme_colour("border"), 1, 8))
		if centre_board_hub != null:
			centre_board_hub.add_theme_stylebox_override("panel", _panel_style(_theme_colour("centre"), _theme_colour("border"), 1, 8, 0.0, 0.0, 0.0, 0.0))
	if board_bg != null:
		board_bg.add_theme_stylebox_override("panel", _panel_style(_theme_colour("bg"), _theme_colour("accent"), 2, 6))
	for overlay in _all_overlays():
		if overlay != null and overlay.get_child_count() > 1:
			var panel := overlay.get_child(1) as Panel
			if panel != null:
				var panel_bg := _theme_colour("panel")
				panel_bg.a = float(_theme_dict().get("panel_alpha", 1.0))
				panel.add_theme_stylebox_override("panel", _panel_style(panel_bg, _theme_colour("border"), 1 if theme_name == "neo" else 2, _theme_radius(16)))
	_apply_skin_chrome()
	if centre_card_plate != null:
		centre_card_plate.add_theme_stylebox_override("panel", _centre_panel_card_style(_theme_colour("tile"), _theme_colour("accent2")))
	if centre_log_panel != null:
		var log_bg := _theme_colour("centre")
		log_bg.a = 0.85
		centre_log_panel.add_theme_stylebox_override("panel", _centre_panel_card_style(log_bg, _theme_colour("border")))
	if centre_log_view != null:
		centre_log_view.add_theme_color_override("default_color", _theme_colour("text"))
	if centre_tile_info_label != null:
		centre_tile_info_label.add_theme_color_override("font_color", _readable_on(_theme_colour("tile")))
	if action_warning_label != null:
		action_warning_label.add_theme_color_override("font_color", _contrast_safe(Color.html(LogHighlight.COLOUR_LOSS), _theme_colour("tile")))
	_log_signature = ""
	_refresh_board()
	_refresh_sidebar()
	_refresh_log()


# ------------------------------------------------------------------ Safe Area (п.18)

func _compute_safe_insets() -> Vector4:
	# Отступы статус-бара/навигации Android в координатах вьюпорта
	# 1280x720. DisplayServer.get_display_safe_area() — в пикселях окна.
	if simulated_safe_insets != Vector4.ZERO:
		return simulated_safe_insets
	if not DisplayServer.has_method("get_display_safe_area"):
		return Vector4.ZERO
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	var win: Vector2i = DisplayServer.window_get_size()
	if win.x <= 0 or win.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return Vector4.ZERO
	# Stretch aspect=keep: viewport 1280x720 центрируется внутри окна.
	# Safe area приходит в физических пикселях; сначала вычитаем letterbox-
	# смещение контента, иначе фантомный левый inset сдвигает поле вправо.
	var scale := minf(float(win.x) / VIEW_W, float(win.y) / VIEW_H)
	if scale <= 0.0:
		return Vector4.ZERO
	var content_size := Vector2(VIEW_W, VIEW_H) * scale
	var content_origin := (Vector2(win) - content_size) * 0.5
	var safe_end := Vector2(safe.position + safe.size)
	var insets := Vector4(
		clampf((float(safe.position.x) - content_origin.x) / scale, 0.0, 160.0),
		clampf((float(safe.position.y) - content_origin.y) / scale, 0.0, 120.0),
		clampf((content_origin.x + content_size.x - safe_end.x) / scale, 0.0, 160.0),
		clampf((content_origin.y + content_size.y - safe_end.y) / scale, 0.0, 120.0))
	# Android: прозрачный статус-бар может дать safe area на весь экран,
	# но часы/иконки всё равно рисуются поверх — минимальный верхний отступ.
	if OS.has_feature("android"):
		insets.y = maxf(insets.y, 30.0)
		insets.x = maxf(insets.x, 16.0)
		# Right edge: landscape navigation bar / camera cutout often
		# reports a zero safe-area inset in immersive mode, yet the
		# system buttons still draw over the right column.
		insets.z = maxf(insets.z, 48.0)
	if insets.length() < 1.0:
		return Vector4.ZERO
	return insets


func _safe_rect() -> Rect2:
	return Rect2(safe_insets.x, safe_insets.y, VIEW_W - safe_insets.x - safe_insets.z, VIEW_H - safe_insets.y - safe_insets.w)


func _apply_safe_area() -> void:
	safe_insets = _compute_safe_insets()
	if lobby_margin != null:
		lobby_margin.add_theme_constant_override("margin_left", int(24.0 + safe_insets.x))
		lobby_margin.add_theme_constant_override("margin_right", int(24.0 + safe_insets.z))
		lobby_margin.add_theme_constant_override("margin_top", int(12.0 + safe_insets.y))
		lobby_margin.add_theme_constant_override("margin_bottom", int(12.0 + safe_insets.w))
	# Поле/центр/фишки масштабируются в безопасный прямоугольник, чтобы
	# верхний ряд клеток не уходил под часы, а правый — под навигацию.
	var rect := _safe_rect()
	if lobby_hub != null and lobby_hub.has_method("apply_safe_area"):
		lobby_hub.call("apply_safe_area", safe_insets)
	if game_margin != null:
		game_margin.add_theme_constant_override("margin_left", int(safe_insets.x))
		game_margin.add_theme_constant_override("margin_right", int(safe_insets.z))
		game_margin.add_theme_constant_override("margin_top", int(safe_insets.y))
		game_margin.add_theme_constant_override("margin_bottom", int(safe_insets.w))
	for overlay in _all_overlays():
		if overlay != null and overlay.get_child_count() > 1:
			var panel := overlay.get_child(1) as Panel
			if panel != null and panel.has_meta("relative_stats"):
				_layout_stats_overlay()
			elif panel != null and panel.has_meta("panel_fraction"):
				var fraction: Vector2 = panel.get_meta("panel_fraction")
				var relative_size := Vector2(rect.size.x * fraction.x, rect.size.y * fraction.y)
				panel.size = relative_size
				panel.custom_minimum_size = Vector2.ZERO
				panel.position = rect.position + (rect.size - relative_size) * 0.5
			elif panel != null and panel.has_meta("panel_size"):
				var wanted: Vector2 = panel.get_meta("panel_size")
				var clamped := Vector2(minf(wanted.x, rect.size.x - 24.0), minf(wanted.y, rect.size.y - 24.0))
				panel.size = clamped
				panel.custom_minimum_size = clamped
				panel.position = rect.position + (rect.size - clamped) * 0.5


# ------------------------------------------------------------------ построение UI

func _make_label(text: String, font_size: int = 18) -> Label:
	var label := Label.new()
	label.text = _bidi(text)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", _theme_colour("text"))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not suppress_themed_register:
		themed_labels.append(label)
	return label


func _make_rich_label(font_size: int = 18) -> RichTextLabel:
	# Информационные окна: только [b]/[color], без кликабельных [url].
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.selection_enabled = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("normal_font_size", font_size)
	label.add_theme_font_size_override("bold_font_size", font_size)
	label.add_theme_color_override("default_color", _theme_colour("text"))
	return label


func _highlight_colour(kind: String, bg: Color) -> String:
	return str(LogHighlight.palette_for_background(bg).get(kind, "#ffffff"))


func _set_parameter_text(label: RichTextLabel, text: String, already_bbcode: bool = false, bg: Color = Color(0, 0, 0, 0)) -> void:
	if label == null:
		return
	var surface := _theme_colour("panel") if bg.a <= 0.0 else bg
	label.add_theme_color_override("default_color", _contrast_safe(_theme_colour("text"), surface))
	var rendered := text if already_bbcode else LogHighlight.bbcode_escape(text)
	label.layout_direction = Control.LAYOUT_DIRECTION_RTL if language == "he" else Control.LAYOUT_DIRECTION_LTR
	label.text = _bidi(LogHighlight.highlight_log_numbers(rendered, surface))


func _make_button(text: String, font_size: int = 20, primary: bool = false, icon_kind: String = "", tooltip: String = "") -> Button:
	# п.24: каждая кнопка — нарисованная иконка + очень краткая подпись;
	# подробное объяснение — тултип по удержанию (п.21).
	var button := Button.new()
	button.set_meta("primary", primary)
	button.text = _bidi(text)
	button.custom_minimum_size = Vector2(0, 50)
	button.add_theme_font_size_override("font_size", font_size)
	if icon_kind != "":
		button.set_meta("icon_kind", icon_kind)
		var icon := TileIcon.new()
		icon.add_to_group("board_theme_icons")
		icon.custom_minimum_size = Vector2(30, 30)
		icon.size = Vector2(30, 30)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.set_anchors_preset(Control.PRESET_CENTER_LEFT)
		icon.position = Vector2(8, -15)
		button.add_child(icon)
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		# Текст сдвигаем вправо от иконки пробелами в подписи.
		if text != "":
			button.text = _bidi(text)
	if tooltip != "":
		_set_tooltip(button, tooltip)
	_style_button(button)
	if not suppress_themed_register:
		themed_buttons.append(button)
	return button


# ------------------------------------------------------------------ иконки и тултипы (п.21)

func _ability_icon_kind(ability: String) -> String:
	return {"повар": "cafe", "банкир": "bank", "торговец": "shop", "строитель": "construction", "врач": "pharmacy", "водитель": "station", "адвокат": "lawsuit", "CEO": "briefcase", "шохет": "knife", "моэль": "hospital", "цадик": "synagogue", "имам": "crescent", "священник": "church", "учёный": "school", "софер": "bookshop", "кантор": "music", "учитель": "school"}.get(ability, "points")


func _make_icon(kind: String, size_px: float = 34.0, tooltip: String = "") -> TileIcon:
	var icon := TileIcon.new()
	icon.add_to_group("board_theme_icons")
	icon.custom_minimum_size = Vector2(size_px, size_px)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.set_icon(kind, _theme_colour("accent"))
	if tooltip != "":
		_set_tooltip(icon, tooltip)
	return icon


func _set_tooltip(control: Control, text: String) -> void:
	# Подробное пояснение — тултип: наведение (десктоп) и удержание
	# пальцем ~0.45 c (телефон) показывают плашку; обычный тап не мешает.
	# п.41: текст хранится в метаданных и обновляется при повторном
	# вызове (раньше bind(text) навсегда фиксировал первый текст).
	control.tooltip_text = _bidi(text)
	control.mouse_filter = Control.MOUSE_FILTER_STOP
	control.set_meta("tooltip_text_value", text)
	if not bool(control.get_meta("tooltip_connected", false)):
		control.set_meta("tooltip_connected", true)
		control.gui_input.connect(_on_tooltip_gui_input.bind(control))


func _hide_tooltip() -> void:
	# п.41: плашка прячется при отпускании, новом нажатии и открытии
	# окна; поколение инвалидирует все старые таймеры, поэтому плашка
	# не может зависнуть навсегда (прежний баг: таймер сверялся с
	# _tooltip_press_msec, который сбрасывался отпусканием).
	_tooltip_generation += 1
	_tooltip_press_msec = 0
	_tooltip_press_text = ""
	if tooltip_overlay != null:
		tooltip_overlay.visible = false


func _on_tooltip_gui_input(event: InputEvent, control: Control) -> void:
	var text := str(control.get_meta("tooltip_text_value", "")) if is_instance_valid(control) else ""
	var pressed: bool = (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed)
	var released: bool = (event is InputEventMouseButton and not event.pressed) or (event is InputEventScreenTouch and not event.pressed)
	if pressed:
		_hide_tooltip()
		_tooltip_press_msec = Time.get_ticks_msec()
		_tooltip_press_text = text
		var stamp := _tooltip_press_msec
		var generation := _tooltip_generation
		get_tree().create_timer(0.45).timeout.connect(func():
			if generation == _tooltip_generation and _tooltip_press_msec == stamp and _tooltip_press_text == text and text != "":
				_show_tooltip_plate(text))
	elif released:
		_hide_tooltip()


func _show_tooltip_plate(text: String) -> void:
	if tooltip_overlay == null:
		return
	tooltip_label.text = _bidi(text)
	tooltip_overlay.visible = true
	_raise_overlay(tooltip_overlay)
	_tooltip_generation += 1
	var generation := _tooltip_generation
	if not _manual_close_only():
		get_tree().create_timer(2.6).timeout.connect(func():
			if generation == _tooltip_generation and not test_run_active:
				_hide_tooltip())


func _build_tooltip_overlay() -> void:
	tooltip_overlay = Control.new()
	tooltip_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	tooltip_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip_overlay.visible = false
	_ensure_canvas_layers()
	modal_layer.add_child(tooltip_overlay)
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override("panel", _panel_style(_theme_colour("centre"), _theme_colour("accent"), 2, 12))
	plate.position = Vector2(340, 18)
	plate.size = Vector2(600, 64)
	plate.custom_minimum_size = Vector2(600, 64)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip_overlay.add_child(plate)
	tooltip_label = _make_label("", 19)
	tooltip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tooltip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	plate.add_child(tooltip_label)


func _icon_caption(kind: String, caption: String, tooltip: String = "", icon_px: float = 32.0, font_size: int = 17) -> HBoxContainer:
	# Иконка + маленькое сокращённое пояснение; детали — в тултипе.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	row.add_child(_make_icon(kind, icon_px, tooltip))
	var label := _make_label(caption, font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if tooltip != "":
		_set_tooltip(label, tooltip)
	row.add_child(label)
	return row


func _section_heading(parent: Control, kind: String, caption: String, tooltip: String = "") -> void:
	var plate_box := _plate(parent)
	plate_box.add_child(_icon_caption(kind, caption, tooltip, 30.0, 20))


func _make_line_edit(placeholder: String) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = _bidi(placeholder)
	edit.custom_minimum_size = Vector2(0, 50)
	edit.add_theme_font_size_override("font_size", 20)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	themed_edits.append(edit)
	return edit


func _make_option(items: Array, font_size: int = 20, icon_kind: String = "") -> OptionButton:
	var option := OptionButton.new()
	option.custom_minimum_size = Vector2(0, 50)
	option.add_theme_font_size_override("font_size", font_size)
	for item in items:
		option.add_item(_bidi(str(item[0])), int(item[1]))
	if icon_kind != "":
		option.set_meta("icon_kind", icon_kind)
		var oicon := TileIcon.new()
		oicon.custom_minimum_size = Vector2(28, 28)
		oicon.size = Vector2(28, 28)
		oicon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		oicon.set_anchors_preset(Control.PRESET_CENTER_LEFT)
		oicon.position = Vector2(8, -14)
		option.add_child(oicon)
	_style_button(option)
	themed_buttons.append(option)
	return option


func _style_wide_scrollbar(bar: VScrollBar) -> void:
	# Широкая видимая полоса прокрутки: за неё легко ухватиться пальцем.
	if bar == null:
		return
	bar.custom_minimum_size = Vector2(28, 0)
	var colours := _scrollbar_colours()  # п.6
	var track: Color = colours[0]
	var grabber: Color = colours[1]
	bar.add_theme_stylebox_override("scroll", _panel_style(track, _readable_on(track), 2, 8))
	bar.add_theme_stylebox_override("grabber", _panel_style(grabber, _readable_on(grabber), 2, 8))
	bar.add_theme_stylebox_override("grabber_highlight", _panel_style(grabber.lightened(0.15), _readable_on(grabber), 2, 8))
	bar.add_theme_stylebox_override("grabber_pressed", _panel_style(grabber.darkened(0.15), _readable_on(grabber), 2, 8))


func _register_touch_scroll(scroll: ScrollContainer) -> ScrollContainer:
	# Прокрутка перетаскиванием за любую часть области (см. _input):
	# кнопки внутри ScrollContainer иначе перехватывают касание, и на
	# телефоне список игроков пальцем не прокручивался (v1.9).
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_style_wide_scrollbar(scroll.get_v_scroll_bar())
	if scroll not in touch_scrolls:
		touch_scrolls.append(scroll)
	return scroll


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouseButton or event is InputEventMouseMotion or event is InputEventKey:
		_energy_wake()
	# Перетаскивание пальцем/мышью прокручивает список игроков, журнал и
	# всплывающие окна за любую их часть. Короткое нажатие без движения
	# остаётся обычным нажатием (карточка игрока, кнопки).
	var press_pos := Vector2.ZERO
	var is_press := false
	var is_release := false
	var is_motion := false
	if event is InputEventScreenTouch:
		press_pos = event.position
		is_press = event.pressed
		is_release = not event.pressed
	elif event is InputEventScreenDrag:
		press_pos = event.position
		is_motion = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		press_pos = event.position
		is_press = event.pressed
		is_release = not event.pressed
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		press_pos = event.position
		is_motion = true
	else:
		return
	if is_press:
		_hide_tooltip()  # п.41: любое новое нажатие прячет плашку
		_popup_swipe_active = popup_overlay != null and popup_overlay.visible and popup_kind in ["tile", "player"] and (popup_overlay.get_child(1) as Control).get_global_rect().has_point(press_pos)
		_popup_swipe_done = false
		_popup_swipe_start = press_pos
		_drag_scroll = null
		_drag_log = false
		_drag_moved = false
		_drag_start_y = press_pos.y
		for scroll_variant in touch_scrolls:
			var scroll := scroll_variant as ScrollContainer
			if scroll != null and is_instance_valid(scroll) and scroll.is_visible_in_tree() and scroll.get_global_rect().has_point(press_pos):
				_drag_scroll = scroll
				_drag_start_value = float(scroll.scroll_vertical)
				break
		if _drag_scroll == null and log_view != null and is_instance_valid(log_view) and log_view.is_visible_in_tree() and log_view.get_global_rect().has_point(press_pos):
			_drag_log = true
			_drag_start_value = log_view.get_v_scroll_bar().value
	elif is_motion and _popup_swipe_active and not _popup_swipe_done and _try_popup_swipe(press_pos):
		_drag_moved = true
		_drag_scroll = null
		_drag_log = false
		get_viewport().set_input_as_handled()
	elif is_motion and (_drag_scroll != null or _drag_log):
		var dy := press_pos.y - _drag_start_y
		if not _drag_moved and absf(dy) < 12.0:
			return
		_drag_moved = true
		if _drag_scroll != null and is_instance_valid(_drag_scroll):
			_drag_scroll.scroll_vertical = int(_drag_start_value - dy)
			if _drag_scroll == players_scroll:
				_update_players_scroll_buttons()
		elif _drag_log and log_view != null and is_instance_valid(log_view):
			log_view.get_v_scroll_bar().value = _drag_start_value - dy
			if dy > 0.0:
				log_follow_latest = false
		get_viewport().set_input_as_handled()
	elif is_release:
		_popup_swipe_active = false
		if _drag_moved:
			# Это была прокрутка, а не нажатие: кнопка под пальцем не срабатывает.
			get_viewport().set_input_as_handled()
		_drag_scroll = null
		_drag_log = false
		_drag_moved = false


func _players_scroll_by(delta: int) -> void:
	if players_scroll == null:
		return
	players_scroll.scroll_vertical = maxi(players_scroll.scroll_vertical + delta, 0)
	_update_players_scroll_buttons()


func _update_players_scroll_buttons() -> void:
	if players_scroll == null or players_up_button == null or players_down_button == null:
		return
	var max_scroll := 0
	if players_box != null:
		max_scroll = maxi(int(players_box.get_combined_minimum_size().y - players_scroll.size.y), 0)
	players_up_button.disabled = players_scroll.scroll_vertical <= 0
	players_down_button.disabled = players_scroll.scroll_vertical >= max_scroll


func _board_geometry() -> Dictionary:
	return BoardGeometry.choose(Vector2(maxf(board_w, 50.0), maxf(board_h, 50.0)))

func _board_cell() -> float:
	return float(_board_geometry()["tile"])

func _side_w() -> float:
	return _board_cell()

func _top_h() -> float:
	return _board_cell()

func _board_cell_size() -> float:
	# 40 equal square tiles, cols+rows=22, tile maximised for avail rect.
	return float(_board_geometry()["tile"])

func _board_rect() -> Rect2:
	var g := _board_geometry()
	return Rect2(board_origin, g["size"])

func _board_square_rect() -> Rect2:
	return _board_rect()  # legacy name; now adaptive rectangle

func _centre_panel_rect() -> Rect2:
	var g := _board_geometry()
	return BoardGeometry.hub_rect(int(g["cols"]), int(g["rows"]), float(g["tile"]), board_origin)

func _network_active() -> bool:
	# По умолчанию Godot ставит OfflineMultiplayerPeer — это не сеть.
	var peer := multiplayer.multiplayer_peer
	return is_connected or is_connecting or (peer != null and not (peer is OfflineMultiplayerPeer))


func _manual_close_only() -> bool:
	return test_run_active  # v4.5.1: в тест-прогоне окна закрывает только человек


func _hide_blocking_overlays(force: bool = false) -> void:
	if _manual_close_only() and not force:
		_logger().debug("UI", "window auto-hide blocked in test run (manual close only)")
		return
	# Полноэкранные окна перехватывают нажатия на поле. При старте/остановке
	# тестового прогона прячем их все, чтобы клетки снова нажимались.
	for overlay in [popup_overlay, settings_overlay, logs_overlay, question_overlay, trade_overlay, donate_overlay, consultation_overlay, ability_overlay, chart_overlay, journal_overlay, turn_card_overlay, buy_overlay, rules_overlay, stats_overlay, save_overlay, cards_overlay]:
		if overlay != null:
			overlay.visible = false
	# После остановки теста следующее нажатие на клетку — новое, а не
	# дубликат касания до остановки.
	_last_tile_tap_index = -1
	_last_token_tap_id = -1
	popup_opened_msec = 0
	_hide_tooltip()



func apply_board_layout(position_mode: int) -> void:
	# Adaptive rectangle: board takes the full safe-area width below the
	# top panel; journal/quick actions live in the centre hub, player
	# tabs in the top panel. Legacy position setting is kept but no
	# longer reserves a right sidebar.
	board_layout_position = clampi(position_mode, 0, 2)
	if main_layout == null or board_panel == null:
		return
	if board_panel.get_parent() != main_layout:
		if board_panel.get_parent() != null:
			board_panel.get_parent().remove_child(board_panel)
		main_layout.add_child(board_panel)
	if right_sidebar != null:
		right_sidebar.visible = false
		if right_sidebar.get_parent() == main_layout:
			main_layout.remove_child(right_sidebar)
	board_panel.size_flags_stretch_ratio = 1.0
	board_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	call_deferred("_on_board_panel_resized")

func _on_board_panel_resized() -> void:
	if board_container == null:
		return
	if board_container.size.x < 50.0 or board_container.size.y < 50.0:
		var retries := int(get_meta("board_resize_retries", 0))
		if retries < 10:
			set_meta("board_resize_retries", retries + 1)
			call_deferred("_on_board_panel_resized")  # размер ещё не посчитан
		return
	set_meta("board_resize_retries", 0)
	board_w = board_container.size.x
	board_h = board_container.size.y
	var g := _board_geometry()
	board_cols = int(g["cols"])
	board_rows = int(g["rows"])
	board_tile_size = float(g["tile"])
	var board_size: Vector2 = g["size"]
	board_side = minf(board_size.x, board_size.y)
	board_origin = (Vector2(board_w, board_h) - board_size) * 0.5
	_layout_board_tiles()
	_sync_tokens()


func _corner_tile_indices() -> Array:
	# Geometric corners of the adaptive perimeter (Start bottom-right).
	var g := _board_geometry()
	var cols := int(g["cols"])
	var rows := int(g["rows"])
	return [0, cols - 1, cols + rows - 2, cols + rows + cols - 3]


func _layout_board_tiles() -> void:
	if board_bg != null:
		board_bg.position = Vector2.ZERO
		board_bg.size = Vector2(board_w, board_h)
	if centre_board_hub != null:
		var hub_rect := _centre_panel_rect()
		centre_board_hub.anchor_left = 0.0
		centre_board_hub.anchor_top = 0.0
		centre_board_hub.anchor_right = 0.0
		centre_board_hub.anchor_bottom = 0.0
		centre_board_hub.offset_left = hub_rect.position.x
		centre_board_hub.offset_top = hub_rect.position.y
		centre_board_hub.offset_right = hub_rect.position.x + hub_rect.size.x
		centre_board_hub.offset_bottom = hub_rect.position.y + hub_rect.size.y
		centre_board_hub.custom_minimum_size = Vector2.ZERO
		if centre_content_box != null:
			# Panels block: 72% of the inner area, never wider than 600px
			# and never wider than the hub minus the 20px margins.
			var avail_w := maxf(hub_rect.size.x - 40.0, 0.0)
			var block_w := minf(minf(hub_rect.size.x * CENTRE_PANELS_WIDTH_FRACTION, CENTRE_PANELS_MAX_WIDTH), avail_w)
			centre_content_box.custom_minimum_size = Vector2(block_w, 0)
	var corner_indices := _corner_tile_indices()
	for i in tile_panels.size():
		var rect := _tile_rect(i)
		if i in corner_indices:
			var corner_grow := rect.size * 0.06
			rect = Rect2(rect.position - corner_grow, rect.size + corner_grow * 2.0)
			rect.position.x = clampf(rect.position.x, 1.0, maxf(board_w - rect.size.x - 1.0, 1.0))
			rect.position.y = clampf(rect.position.y, 1.0, maxf(board_h - rect.size.y - 1.0, 1.0))
		var amount := clampf(float(_tile_expand_amounts.get(i, 1.0 if i == active_tile_index else 0.0)), 0.0, 1.0)
		if amount > 0.01:
			# Активная клетка 1.15x: слегка выступает внутрь, но не перекрывает хаб/предложение.
			var grow := rect.size * 0.075 * amount
			var to_centre := (Vector2(board_w, board_h) * 0.5 - rect.get_center()).normalized()
			rect = Rect2(rect.position - grow + to_centre * grow.length() * 0.35, rect.size + grow * 2.0)
			rect.position.x = clampf(rect.position.x, 2.0, maxf(board_w - rect.size.x - 2.0, 2.0))
			rect.position.y = clampf(rect.position.y, 2.0, maxf(board_h - rect.size.y - 2.0, 2.0))
		var panel: Panel = tile_panels[i]
		panel.position = rect.position
		panel.size = rect.size
		panel.z_index = 25 if i == active_tile_index else (10 + int(amount * 9.0) if amount > 0.01 else 0)
		var expanded := board_skin in ["accordion", "focus_lens"] and amount > 0.35
		if i < tile_strips.size():
			var strip: ColorRect = tile_strips[i]
			if board_skin == "focus_lens" and not expanded:
				# Бейдж-флажок типа клетки в углу.
				strip.position = Vector2(rect.size.x - 20.0, 0)
				strip.size = Vector2(20, 12)
				strip.visible = true
			elif board_skin == "stained_track":
				strip.visible = false  # непрерывный трек без полос
			else:
				strip.position = Vector2.ZERO
				strip.size = Vector2(rect.size.x, 5.0)
				strip.visible = not expanded
		if i < tile_icons.size() and i < tile_labels.size():
			var icon: Control = tile_icons[i]
			var label: Label = tile_labels[i]
			if expanded and rect.size.x < 135.0:
				# Узкая карточка фокус-лупы: иконка сверху, имя под ней.
				var icon_size0 := minf(rect.size.x * 0.38, 38.0)
				icon.position = Vector2((rect.size.x - icon_size0) * 0.5, 6)
				icon.size = Vector2(icon_size0, icon_size0)
				icon.modulate.a = 1.0
				label.visible = true
				label.clip_text = true
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
				label.offset_left = 3.0
				label.offset_right = -3.0
				label.offset_top = icon_size0 + 8.0
				label.offset_bottom = -30.0
				label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				label.add_theme_font_size_override("font_size", 13)
			elif expanded:
				# Пергаментная карточка: иконка слева, имя и эффект справа.
				var icon_size := minf(rect.size.y * 0.55, 44.0)
				icon.position = Vector2(8, 10)
				icon.size = Vector2(icon_size, icon_size)
				icon.modulate.a = 1.0
				label.visible = true
				label.clip_text = true
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
				label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
				label.offset_left = icon_size + 14.0
				label.offset_right = -4.0
				label.offset_top = 8.0
				label.offset_bottom = -44.0
				label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				label.add_theme_font_size_override("font_size", 15)
			else:
				# Token slots occupy top third; icon+price live in lower 2/3.
				var icon_size2 := minf(rect.size.x, rect.size.y) * 0.44
				icon.position = Vector2((rect.size.x - icon_size2) * 0.5, rect.size.y * 0.36)
				icon.size = Vector2(icon_size2, icon_size2)
				icon.modulate.a = 1.0
				label.visible = (i in corner_indices or i == active_tile_index) and not (board_skin == "stained_track" and i == active_tile_index)
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
				label.offset_left = 2.0
				label.offset_right = -2.0
				label.offset_top = rect.size.y - 24.0
				label.offset_bottom = -2.0
				label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				label.clip_text = false
				label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
				label.custom_minimum_size = Vector2(rect.size.x - 4.0, 24.0) if i == active_tile_index else Vector2.ZERO
				label.add_theme_font_size_override("font_size", 12)
		if i < tile_detail_labels.size():
			var detail: Label = tile_detail_labels[i]
			detail.offset_left = 10.0
			detail.offset_right = -6.0
			detail.offset_top = maxf(rect.size.y - 46.0, 30.0)
			detail.offset_bottom = rect.size.y - 4.0
			detail.visible = expanded and detail.text != ""
			detail.modulate.a = smoothstep(0.35, 0.95, amount)
	_update_skin_card()
	_update_stained_overlay()
	if token_layer != null:
		_sync_tokens()


func _set_tile_expand_amount(value: float, tile_index: int) -> void:
	_tile_expand_amounts[tile_index] = clampf(value, 0.0, 1.0)
	_layout_board_tiles()
	_sync_tokens()


func _set_active_tile(tile_index: int, animate: bool = true) -> Tween:
	if tile_index == active_tile_index and float(_tile_expand_amounts.get(tile_index, 0.0)) >= 0.99:
		return null
	var previous := active_tile_index
	active_tile_index = tile_index
	_tile_style_keys.clear()
	if _tile_scale_tween != null and _tile_scale_tween.is_valid():
		_tile_scale_tween.kill()
	if not animate or tile_index < 0 or sim_fast:
		_tile_expand_amounts.clear()
		if tile_index >= 0:
			_tile_expand_amounts[tile_index] = 1.0
		_layout_board_tiles()
		return null
	_tile_scale_tween = create_tween().set_parallel(true)
	if previous >= 0 and previous != tile_index:
		var shrink := _tile_scale_tween.tween_method(_set_tile_expand_amount.bind(previous), float(_tile_expand_amounts.get(previous, 1.0)), 0.0, 0.25)
		shrink.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	var expand := _tile_scale_tween.tween_method(_set_tile_expand_amount.bind(tile_index), float(_tile_expand_amounts.get(tile_index, 0.0)), 1.0, 0.25)
	expand.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)  # v4.6 spring
	return _tile_scale_tween

func _ensure_canvas_layers() -> void:
	# v4.5.4: поле и анимации клеток живут на layer=1, все модальные
	# окна — на отдельном CanvasLayer layer=10. Z-index внутри поля
	# (активная клетка 20, фишки 30, zoom 40) физически не может
	# перекрыть модальное окно.
	if board_layer == null or not is_instance_valid(board_layer):
		board_layer = CanvasLayer.new()
		board_layer.name = "BoardLayer"
		board_layer.layer = 1
		add_child(board_layer)
	if modal_layer == null or not is_instance_valid(modal_layer):
		modal_layer = CanvasLayer.new()
		modal_layer.name = "ModalLayer"
		modal_layer.layer = 10
		add_child(modal_layer)
	if developer_layer == null or not is_instance_valid(developer_layer):
		developer_layer = CanvasLayer.new()
		developer_layer.name = "DeveloperLayer"
		developer_layer.layer = 5
		add_child(developer_layer)


func _raise_overlay(overlay: Control) -> void:
	_ensure_canvas_layers()
	if overlay != null and overlay.get_parent() == modal_layer:
		modal_layer.move_child(overlay, modal_layer.get_child_count() - 1)


func _build_ui() -> void:
	_ensure_canvas_layers()
	touch_scrolls.clear()
	_drag_scroll = null
	_drag_log = false
	bg_rect = ColorRect.new()
	bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_rect.color = _theme_colour("bg")
	var bg_gradient := TextureRect.new()
	bg_gradient.name = "CalmBackgroundGradient"
	bg_gradient.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_gradient.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grad := Gradient.new()
	grad.set_color(0, _theme_colour("bg"))
	grad.set_color(1, _theme_colour("panel"))
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill_from = Vector2(0, 0)
	grad_tex.fill_to = Vector2(1, 1)
	bg_gradient.texture = grad_tex
	bg_gradient.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_gradient.stretch_mode = TextureRect.STRETCH_SCALE
	bg_rect.add_child(bg_gradient)
	board_layer.add_child(bg_rect)

	_build_lobby()
	_build_game()
	# Информационная карточка (п.18, макет Юрия): компактная по центру
	# (~50% ширины), цветная шапка с ×, разделы тёмными плашками с
	# золотыми заголовками, внизу [<] [Закрыть] [>], поле видно вокруг.
	popup_overlay = _build_overlay(Vector2(VIEW_W * 0.78, VIEW_H * 0.68), true)
	(popup_overlay.get_child(1) as Panel).set_meta("panel_fraction", Vector2(0.78, 0.68))
	var popup_vbox := _overlay_vbox(popup_overlay)
	popup_header_panel = PanelContainer.new()
	popup_vbox.add_child(popup_header_panel)
	var popup_header := HBoxContainer.new()
	popup_header.add_theme_constant_override("separation", 10)
	popup_header_panel.add_child(popup_header)
	popup_header_icon = _make_icon("angel", 40.0, _tr("tip_profile"))
	popup_header_icon.visible = false
	popup_header_icon.custom_minimum_size = Vector2.ZERO
	popup_header.add_child(popup_header_icon)
	popup_title = _make_label("", 30)
	popup_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	popup_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	popup_header.add_child(popup_title)
	var popup_close_x := _make_button("", 22, false, "close", _tr("tip_close"))
	popup_close_x.custom_minimum_size = Vector2(52, 48)
	popup_close_x.pressed.connect(func(): popup_overlay.visible = false)
	popup_header.add_child(popup_close_x)
	# П.30/32: тематические вкладки карточки (игрок: ресурсы/навыки/акции/
	# журнал; клетка: обзор/журнал).
	popup_tabs_row = _make_adaptive_tab_row(48)
	popup_tabs_box = popup_tabs_row.box
	popup_tabs_box.add_theme_constant_override("separation", 8)
	popup_tabs_row.visible = false
	popup_vbox.add_child(popup_tabs_row)
	var popup_scroll_box := _overlay_scroll(popup_vbox)
	popup_scroll = popup_scroll_box.get_parent() as ScrollContainer
	# п.28: диаграмма акционеров — первой, главные цифры сразу за ней.
	popup_pie_row = HBoxContainer.new()
	popup_pie_row.add_theme_constant_override("separation", 16)
	popup_pie_row.visible = false
	popup_scroll_box.add_child(popup_pie_row)
	popup_pie = OwnershipPie.new()
	popup_pie.custom_minimum_size = Vector2(210, 210)
	popup_pie.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	popup_pie_row.add_child(popup_pie)
	popup_legend_box = VBoxContainer.new()
	popup_legend_box.add_theme_constant_override("separation", 6)
	popup_legend_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	popup_pie_row.add_child(popup_legend_box)
	popup_sections_box = VBoxContainer.new()
	popup_sections_box.add_theme_constant_override("separation", 10)
	popup_scroll_box.add_child(popup_sections_box)
	popup_body = _make_rich_label(21)
	popup_body.visible = false
	popup_scroll_box.add_child(popup_body)
	popup_body_bottom = _make_rich_label(21)
	popup_body_bottom.visible = false
	popup_scroll_box.add_child(popup_body_bottom)
	# п.28: менее важное — таблица кубика за отдельной кнопкой.
	popup_dice_button = _make_button(_tr("short_table"), 19, false, "", _tr("tip_dice_table"))
	popup_dice_button.visible = false
	popup_dice_button.pressed.connect(func():
		popup_dice_label.visible = not popup_dice_label.visible)
	popup_vbox.add_child(popup_dice_button)
	popup_dice_label = _make_label("", 19)
	popup_dice_label.visible = false
	popup_vbox.add_child(popup_dice_label)
	var popup_nav := HBoxContainer.new()
	popup_nav.add_theme_constant_override("separation", 12)
	popup_vbox.add_child(popup_nav)
	popup_prev_button = _make_button("", 30, false, "prev", _tr("tip_back"))
	popup_prev_button.custom_minimum_size = Vector2(72, 56)
	popup_prev_button.visible = false
	popup_prev_button.pressed.connect(func(): _popup_page(-1))
	popup_nav.add_child(popup_prev_button)
	var popup_close := _make_button(_tr("short_close"), 22, true, "", _tr("tip_close"))
	popup_close.set_meta("primary_yellow", true)
	_style_button(popup_close)
	popup_close.custom_minimum_size = Vector2(0, 56)
	popup_close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	popup_close.pressed.connect(func(): popup_overlay.visible = false)
	popup_nav.add_child(popup_close)
	# п.9: push-кнопка «По типу» рядом с «Закрыть»: прижата — листание
	# только по клеткам аналогичного типа.
	popup_by_type_button = _make_button(_tr("short_by_type"), 19, false, "", _tr("tip_by_type"))
	popup_by_type_button.toggle_mode = true
	popup_by_type_button.custom_minimum_size = Vector2(0, 56)
	popup_by_type_button.visible = false
	popup_by_type_button.toggled.connect(func(_pressed: bool): _update_popup_nav_state())
	popup_nav.add_child(popup_by_type_button)
	popup_owner_option = _make_option([], 18)
	popup_owner_option.custom_minimum_size = Vector2(170, 56)
	popup_owner_option.tooltip_text = _tr("tip_owner_filter")
	popup_owner_option.visible = false
	popup_owner_option.item_selected.connect(_on_popup_owner_selected)
	popup_nav.add_child(popup_owner_option)
	popup_next_button = _make_button("", 30, false, "next", _tr("tip_back"))
	popup_next_button.custom_minimum_size = Vector2(72, 56)
	popup_next_button.visible = false
	popup_next_button.pressed.connect(func(): _popup_page(1))
	popup_nav.add_child(popup_next_button)

	_build_settings_overlay()
	_build_question_overlay()
	_build_lap_event_overlay()
	_build_trade_overlay()
	_build_donate_overlay()
	_build_consultation_overlay()
	_build_rules_overlay()
	_build_stats_overlay()
	_build_buy_overlay()
	_build_ability_overlay()
	_build_cards_overlay()
	_build_chart_overlay()
	_build_journal_overlay()
	_build_turn_card_overlay()
	_build_save_overlay()
	_build_tooltip_overlay()
	_energy_dim = ColorRect.new()
	_energy_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_energy_dim.color = Color(0, 0, 0, 0)
	_energy_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_energy_dim.z_index = 200
	_energy_dim.visible = false
	var energy_layer := CanvasLayer.new()
	energy_layer.name = "EnergyLayer"
	energy_layer.layer = 12
	add_child(energy_layer)
	energy_layer.add_child(_energy_dim)
	_apply_safe_area()


func _plate(parent: Control) -> VBoxContainer:
	var plate := PanelContainer.new()
	plate.add_to_group("themed_plates")
	plate.add_theme_stylebox_override("panel", _panel_style(_theme_colour("panel"), _theme_colour("border"), 1, _theme_radius(14)))
	plate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	plate.custom_minimum_size = Vector2(0, 0)
	parent.add_child(plate)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	plate.add_child(box)
	return box


func _stepper_row(caption: String, option: OptionButton, label_ref: String) -> HBoxContainer:
	# Компактный степпер [-] N [+], синхронизированный со скрытым
	# OptionButton (логика/тесты читают selected как раньше).
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var cap := _make_label(caption, 18)
	cap.custom_minimum_size = Vector2(0, 0)
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(cap)
	var minus := _make_button("", 22, false, "minus", _tr("tip_long_press"))
	minus.custom_minimum_size = Vector2(52, 48)
	row.add_child(minus)
	var value := _make_label("", 20)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.custom_minimum_size = Vector2(96, 0)
	row.add_child(value)
	var plus := _make_button("", 22, false, "plus", _tr("tip_long_press"))
	plus.custom_minimum_size = Vector2(52, 48)
	row.add_child(plus)
	if label_ref == "bot":
		bot_count_label = value
	else:
		lobby_bot_count_label = value
	var refresh := func():
		value.text = _bidi(option.get_item_text(option.selected)) if option.item_count > 0 else ""
	minus.pressed.connect(func():
		option.select(maxi(option.selected - 1, 0))
		option.item_selected.emit(option.selected)
		refresh.call())
	plus.pressed.connect(func():
		option.select(mini(option.selected + 1, option.item_count - 1))
		option.item_selected.emit(option.selected)
		refresh.call())
	option.item_selected.connect(func(_i): refresh.call())
	refresh.call()
	return row


func _select_role(index: int) -> void:
	if role_option != null:
		role_option.select(index)
	my_role = "businessman" if index == 1 else "sage"
	if role_righteous_button != null:
		role_righteous_button.set_pressed_no_signal(index == 0)
	if role_businessman_button != null:
		role_businessman_button.set_pressed_no_signal(index == 1)


func _fix_tab_container(tabs: TabContainer) -> void:
	# v4.3: «убегающие вкладки». TabContainer по умолчанию clip_tabs=true:
	# внутренний TabBar прокручивается, и при RTL-корне его внутренний
	# scroll offset накапливался за пределы содержимого — вкладки уезжали
	# за край и не возвращались. Отключаем прокрутку вкладок, центрируем,
	# сбрасываем offset через ensure_tab_visible при открытии/смене языка.
	if tabs == null:
		return
	tabs.clip_tabs = false
	tabs.tab_alignment = TabBar.ALIGNMENT_CENTER
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bar := tabs.get_tab_bar()
	if bar != null:
		bar.clip_tabs = false
		bar.scrolling_enabled = false
		bar.tab_alignment = TabBar.ALIGNMENT_CENTER
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.ensure_tab_visible(tabs.current_tab)


func _reset_all_tabs() -> void:
	_fix_tab_container(lobby_tabs)
	_sync_lobby_tab_row()


func _sync_lobby_tab_row() -> void:
	if lobby_tabs == null or lobby_tabs_row == null:
		return
	for i in lobby_tab_buttons.size():
		var b := lobby_tab_buttons[i] as Button
		if b != null and is_instance_valid(b):
			b.set_pressed_no_signal(i == lobby_tabs.current_tab)
			_style_button(b)
			if i == lobby_tabs.current_tab:
				lobby_tabs_row.refresh(b)


func _build_lobby() -> void:
	# П.18: две колонки без вертикального скролла при 1280x720.
	# Слева профиль, справа режимы; Safe Area — через lobby_margin.
	lobby_margin = MarginContainer.new()
	lobby_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	board_layer.add_child(lobby_margin)
	lobby_box = lobby_margin
	lobby_scroll = null
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	lobby_margin.add_child(root)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12)
	root.add_child(title_row)
	var title_label := _make_label(_tr("app_title"), 32)
	title_label.set_meta("on_bg", true)
	var title_font := _heading_font()
	if title_font != null:
		title_label.add_theme_font_override("font", title_font)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title_label)
	lobby_exit_button = _make_button(_tr("exit_app"), 18, false, "exit", _tr("exit_confirm_title"))
	lobby_exit_button.custom_minimum_size = Vector2(150, 48)
	lobby_exit_button.pressed.connect(_show_exit_confirm)
	title_row.add_child(lobby_exit_button)
	# v2.1: лобби — пять полноценных вкладок, активная занимает почти весь экран.
	lobby_tabs = TabContainer.new()
	lobby_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lobby_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(lobby_tabs)
	_fix_tab_container(lobby_tabs)
	var profile_page := VBoxContainer.new()
	profile_page.name = _tr("lobby_profile")
	profile_page.add_theme_constant_override("separation", 8)
	lobby_tabs.add_child(profile_page)
	var connection_page := HBoxContainer.new()
	connection_page.name = _tr("tab_connection")
	connection_page.add_theme_constant_override("separation", 16)
	lobby_tabs.add_child(connection_page)
	var load_page := VBoxContainer.new()
	load_page.name = _tr("short_load")
	load_page.add_theme_constant_override("separation", 10)
	lobby_tabs.add_child(load_page)
	var load_plate := _plate(load_page)
	load_plate.add_child(_icon_caption("load", _tr("save_title"), _tr("tip_load"), 36.0, 24))
	var load_text := _make_label(_tr("tab_load_text"), 19)
	load_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	load_plate.add_child(load_text)
	var lobby_load_button := _make_button(_tr("short_load"), 22, true, "load", _tr("tip_load"))
	lobby_load_button.custom_minimum_size = Vector2(0, 64)
	lobby_load_button.pressed.connect(_open_save_overlay)
	load_plate.add_child(lobby_load_button)
	var rules_page := VBoxContainer.new()
	rules_page.name = _tr("short_rules")
	rules_page.add_theme_constant_override("separation", 10)
	lobby_tabs.add_child(rules_page)
	var rules_plate := _plate(rules_page)
	rules_plate.add_child(_icon_caption("bookshop", _tr("short_rules"), _tr("tip_rules"), 36.0, 24))
	var rules_text := _make_label(_tr("lobby_subtitle"), 19)
	rules_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_plate.add_child(rules_text)
	var rules_button := _make_button(_tr("short_rules"), 22, true, "bookshop", _tr("tip_rules"))
	rules_button.custom_minimum_size = Vector2(0, 64)
	_register_top_tab(rules_button)
	rules_button.pressed.connect(_open_rules_overlay)
	rules_plate.add_child(rules_button)
	var settings_page := VBoxContainer.new()
	settings_page.name = _tr("settings_button")
	settings_page.add_theme_constant_override("separation", 10)
	lobby_tabs.add_child(settings_page)
	var settings_plate := _plate(settings_page)
	settings_plate.add_child(_icon_caption("gear", _tr("settings_button"), _tr("tip_settings"), 36.0, 24))
	var settings_text := _make_label(_tr("tab_settings_text"), 19)
	settings_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	settings_plate.add_child(settings_text)
	var settings_button := _make_button(_tr("settings_button"), 22, true, "gear", _tr("tip_settings"))
	settings_button.custom_minimum_size = Vector2(0, 64)
	_register_top_tab(settings_button)
	settings_button.pressed.connect(_open_settings_overlay)
	settings_plate.add_child(settings_button)
	# Глобальное правило вкладок: встроенный TabBar скрыт, сверху тот же
	# AdaptiveTabRow (прокрутка без скроллбара + стрелки по необходимости).
	lobby_tabs.tabs_visible = false
	lobby_tabs_row = _make_adaptive_tab_row(52)
	lobby_tab_buttons.clear()
	var lobby_icons := ["person", "wifi", "load", "bookshop", "gear"]
	for i in lobby_tabs.get_tab_count():
		var tab_button := _make_button(lobby_tabs.get_tab_title(i), 18, i == 1, str(lobby_icons[i]), lobby_tabs.get_tab_title(i))
		tab_button.toggle_mode = true
		tab_button.set_pressed_no_signal(i == 1)
		tab_button.custom_minimum_size = Vector2(176, 52)  # читаемый минимум, дальше прокрутка
		tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var chosen_tab := i
		tab_button.pressed.connect(func() -> void: lobby_tabs.current_tab = chosen_tab)
		lobby_tabs_row.box.add_child(tab_button)
		lobby_tab_buttons.append(tab_button)
	root.add_child(lobby_tabs_row)
	root.move_child(lobby_tabs_row, 1)
	lobby_tabs.current_tab = 1
	# v4.1 п.7: содержание вкладки сразу при выборе, без кнопки внутри.
	lobby_tabs.tab_changed.connect(func(tab: int):
		call_deferred("_reset_all_tabs")
		call_deferred("_sync_lobby_tab_row")
		if test_mode == "screenshot":
			return
		if tab == 2:
			_open_save_overlay()
		elif tab == 3:
			_open_rules_overlay()
		elif tab == 4 and settings_overlay != null:
			_open_settings_overlay()
			_raise_overlay(settings_overlay))
	lobby_tabs.add_theme_font_size_override("font_size", 20)
	lobby_tabs.add_theme_color_override("font_selected_color", _readable_on(_theme_colour("accent")))
	lobby_tabs.add_theme_color_override("font_unselected_color", _theme_colour("text"))
	lobby_tabs.add_theme_stylebox_override("panel", _panel_style(_theme_colour("bg"), _theme_colour("accent"), 1, 12))
	lobby_tabs.add_theme_stylebox_override("tab_selected", _panel_style(_theme_colour("accent"), _theme_colour("accent"), 2, 10))
	lobby_tabs.add_theme_stylebox_override("tab_unselected", _panel_style(_theme_colour("panel"), _theme_colour("accent"), 1, 10))
	for plate_box in [load_plate, rules_plate, settings_plate]:
		(plate_box.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL

	# --- левая колонка: профиль ---
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.custom_minimum_size = Vector2(0, 0)
	left.size_flags_stretch_ratio = 1.0
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	profile_page.add_child(left)
	var profile := _plate(left)
	(profile.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	profile.add_child(_icon_caption("person", _tr("lobby_profile"), _tr("tip_long_press"), 32.0, 22))
	name_edit = _make_line_edit(_tr("your_name"))
	name_edit.max_length = 16
	if saved_name != "":
		name_edit.text = saved_name  # п.7: подставляем запомненное имя
	name_edit.text_changed.connect(func(_t): _remember_name(name_edit.text); _refresh_developer_tools())
	profile.add_child(name_edit)
	profile.add_child(_make_label(_tr("name_note"), 14))
	profile.add_child(_make_label(_tr("your_role"), 18))
	role_option = _make_option([[_tr("role_righteous_desc"), 0], [_tr("role_businessman_desc"), 1], [_tr("archetype_ordinary"), 2]])
	role_option.visible = false
	profile.add_child(role_option)
	var role_cards := HBoxContainer.new()
	role_cards.add_theme_constant_override("separation", 10)
	profile.add_child(role_cards)
	role_righteous_button = _make_button(_tr("role_righteous_short"), 19, false, "mitzvah", _tr("role_righteous_desc"))
	role_righteous_button.toggle_mode = true
	role_righteous_button.custom_minimum_size = Vector2(0, 84)
	role_righteous_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	role_righteous_button.pressed.connect(func(): _select_role(0); _on_character_changed_in_lobby())
	role_cards.add_child(role_righteous_button)
	role_businessman_button = _make_button(_tr("role_businessman_short"), 19, false, "briefcase", _tr("role_businessman_desc"))
	role_businessman_button.toggle_mode = true
	role_businessman_button.custom_minimum_size = Vector2(0, 84)
	role_businessman_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	role_businessman_button.pressed.connect(func(): _select_role(1); _on_character_changed_in_lobby())
	role_cards.add_child(role_businessman_button)
	_select_role(1 if my_role == "businessman" else (2 if my_role == "ordinary" else 0))
	var confession_row := HBoxContainer.new()
	confession_row.add_theme_constant_override("separation", 10)
	profile.add_child(confession_row)
	var confession_label := _make_label(_tr("your_confession"), 18)
	confession_label.custom_minimum_size = Vector2(150, 0)
	confession_row.add_child(confession_label)
	confession_option = _make_option([[_tr("confession_judaism_desc"), 0], [_tr("confession_islam_desc"), 1], [_tr("confession_christianity_desc"), 2], [_tr("confession_atheism_desc"), 3]], 18, "mitzvah")
	confession_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confession_option.custom_minimum_size = Vector2(0, 52)
	confession_option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	confession_option.select(maxi(CONFESSIONS.find(my_confession), 0))
	confession_option.item_selected.connect(func(i): _select_confession(i))
	confession_row.add_child(confession_option)
	# П.34: сегментный переключатель сохранения персонажа.
	var character_row := HBoxContainer.new()
	character_row.add_theme_constant_override("separation", 10)
	profile.add_child(character_row)
	character_random_button = _make_button(_tr("character_random"), 17, false, "dice", _tr("tip_character_random"))
	character_random_button.toggle_mode = true
	character_random_button.custom_minimum_size = Vector2(0, 52)
	character_random_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	character_random_button.pressed.connect(func(): _set_character_save_mode(false))
	character_row.add_child(character_random_button)
	character_save_button = _make_button(_tr("character_save"), 17, false, "lock", _tr("tip_character_save"))
	character_save_button.toggle_mode = true
	character_save_button.custom_minimum_size = Vector2(0, 52)
	character_save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	character_save_button.pressed.connect(func(): _set_character_save_mode(true))
	character_row.add_child(character_save_button)
	_refresh_character_mode_buttons()
	var subtitle := _make_label(_tr("lobby_subtitle"), 15)
	left.add_child(subtitle)
	lobby_players_label = _make_label(_tr("players_none"), 18)
	lobby_players_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(lobby_players_label)

	# --- правая колонка: режимы ---
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 12)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.custom_minimum_size = Vector2(0, 0)
	right.size_flags_stretch_ratio = 1.0
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	connection_page.add_child(right)
	var modes := _plate(right)
	(modes.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	modes.add_child(_icon_caption("play", _tr("lobby_modes"), _tr("tip_long_press"), 32.0, 22))
	bot_count_option = _make_option([[_tr("bot_count") % 1, 1], [_tr("bot_count") % 2, 2], [_tr("bot_count") % 3, 3], [_tr("bot_count") % 4, 4], [_tr("bot_count") % 5, 5], [_tr("bot_count") % 6, 6], [_tr("bot_count") % 7, 7]])
	bot_count_option.visible = false
	modes.add_child(bot_count_option)
	bot_button = _make_button(_tr("short_play"), 20, true, "bot", _tr("tip_play_bot"))
	_set_tooltip(bot_button, _tr("tip_long_press"))
	bot_button.pressed.connect(_on_bot_pressed)
	modes.add_child(bot_button)
	modes.add_child(_stepper_row(_tr("bots_caption"), bot_count_option, "bot"))
	host_button = _make_button(_tr("short_host"), 20, true, "wifi", _tr("tip_host"))
	_set_tooltip(host_button, _tr("tip_long_press"))
	host_button.pressed.connect(_on_host_pressed)
	modes.add_child(host_button)
	relay_host_button = _make_button(_tr("relay_host"), 20, true, "globe", _tr("tip_relay_host"))
	_set_tooltip(relay_host_button, _tr("tip_relay_host"))
	relay_host_button.pressed.connect(_on_relay_host_pressed)
	modes.add_child(relay_host_button)
	# п.40: отмена хоста сразу под кнопкой хоста и всегда на экране
	# (раньше стояла в самом низу колонки и уходила за экран).
	cancel_network_button = _make_button(_tr("cancel_host"), 19, false, "close", _tr("tip_cancel_host"))
	cancel_network_button.custom_minimum_size = Vector2(0, 54)
	cancel_network_button.visible = false
	cancel_network_button.pressed.connect(_on_cancel_network_pressed)
	modes.add_child(cancel_network_button)
	local_ip_label = _make_label("", 16)
	local_ip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modes.add_child(local_ip_label)
	invite_button = _make_button(_tr("invite_whatsapp"), 19, false, "wifi", _tr("invite_whatsapp"))
	invite_button.custom_minimum_size = Vector2(0, 54)
	invite_button.visible = false
	invite_button.pressed.connect(_on_invite_whatsapp_pressed)
	modes.add_child(invite_button)
	var join_column := VBoxContainer.new()
	join_column.add_theme_constant_override("separation", 8)
	join_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_column.size_flags_stretch_ratio = 1.15
	connection_page.add_child(join_column)
	var join_modes := _plate(join_column)
	(join_modes.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	join_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	join_modes.add_child(_icon_caption("wifi", _tr("join"), _tr("tip_join"), 32.0, 22))
	join_modes.add_child(_make_label(_tr("discovered"), 16))
	var discovered_scroll := ScrollContainer.new()
	discovered_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	discovered_scroll.custom_minimum_size = Vector2(0, 150)
	discovered_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_register_touch_scroll(discovered_scroll)
	join_modes.add_child(discovered_scroll)
	discovered_box = VBoxContainer.new()
	discovered_box.add_theme_constant_override("separation", 6)
	discovered_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	discovered_scroll.add_child(discovered_box)
	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 8)
	join_modes.add_child(join_row)
	manual_ip_button = _make_button(_tr("short_ip"), 18, false, "wifi", _tr("manual_ip"))
	manual_ip_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	manual_ip_button.pressed.connect(func(): join_ip_edit.grab_focus())
	join_row.add_child(manual_ip_button)
	internet_button = _make_button(_tr("internet_join"), 18, false, "globe", _tr("tip_internet"))
	internet_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	internet_button.pressed.connect(func():
		if internet_help_label != null:
			internet_help_label.text = _bidi(_tr("internet_join_help"))
		join_overlay.visible = true)
	join_row.add_child(internet_button)
	join_ip_edit = _make_line_edit(_tr("host_code_placeholder"))
	join_ip_edit.custom_minimum_size = Vector2(0, 54)
	join_modes.add_child(join_ip_edit)
	lobby_join_button = _make_button(_tr("join"), 22, true, "wifi", _tr("tip_join"))
	lobby_join_button.custom_minimum_size = Vector2(0, 60)
	lobby_join_button.pressed.connect(_on_join_pressed)
	join_modes.add_child(lobby_join_button)
	var laps_row := HBoxContainer.new()
	laps_row.add_theme_constant_override("separation", 10)
	modes.add_child(laps_row)
	var laps_label := _make_label(_tr("game_length"), 17)
	laps_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	laps_row.add_child(laps_label)
	laps_option = _make_option([[_tr("laps_fast"), 3], [_tr("laps_5"), 5], [_tr("laps_full"), 10]], 18, "refresh")
	laps_option.select(2)
	laps_row.add_child(laps_option)
	lobby_bot_option = _make_option([[_tr("bot_count") % 0, 0], [_tr("bot_count") % 1, 1], [_tr("bot_count") % 2, 2], [_tr("bot_count") % 3, 3], [_tr("bot_count") % 4, 4], [_tr("bot_count") % 5, 5], [_tr("bot_count") % 6, 6]])
	lobby_bot_option.visible = false
	lobby_bot_option.item_selected.connect(_on_lobby_bot_count_selected)
	modes.add_child(lobby_bot_option)
	modes.add_child(_stepper_row(_tr("lobby_bots"), lobby_bot_option, "lobby"))
	start_button = _make_button(_tr("short_start"), 20, true, "play", _tr("tip_start"))
	start_button.visible = false
	start_button.pressed.connect(_on_start_pressed)
	modes.add_child(start_button)

	status_label = _make_label("", 16)
	status_label.set_meta("on_bg", true)
	status_label.custom_minimum_size = Vector2(0, 28)
	root.add_child(status_label)

	# Ручной IP — маленькое всплывающее окно, поле не занимает лобби.
	join_overlay = _build_overlay(Vector2(620, 420), true)
	var join_vbox := _overlay_vbox(join_overlay)
	_overlay_header(join_overlay, join_vbox, _tr("internet_title"), 26, "globe")
	internet_help_label = _make_label(_tr("internet_join_help"), 16)
	internet_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	join_vbox.add_child(internet_help_label)
	var join_hint := _make_label(_tr("host_code_placeholder"), 16)
	join_vbox.add_child(join_hint)
	join_button = _make_button(_tr("short_join"), 20, true, "wifi", _tr("tip_join"))
	join_button.pressed.connect(func():
		join_overlay.visible = false
		_on_join_pressed())
	join_vbox.add_child(join_button)
	_apply_safe_area()

	# Lobby redesign: Cards + Hub presentation over legacy controls.
	lobby_hub = LobbyHubScript.new()
	board_layer.add_child(lobby_hub)
	lobby_hub.setup(self)
	_apply_safe_area()
	lobby_margin.visible = false


func _build_game() -> void:
	game_box = Control.new()
	game_box.name = "GameRoot"
	game_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	game_box.offset_left = 0.0
	game_box.offset_top = 0.0
	game_box.offset_right = 0.0
	game_box.offset_bottom = 0.0
	board_layer.add_child(game_box)

	# v4.3 п.4: MarginContainer -> MainLayout (HBox, всегда LTR) ->
	# PlayerInfoPanel / BoardPanel / ActionAndLogPanel. Порядок и доли
	# меняет apply_board_layout() через move_child; панелей ровно три,
	# сцены не дублируются. Текст внутри панелей сохраняет RTL иврита.
	game_margin = MarginContainer.new()
	game_margin.name = "GameMargin"
	game_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	game_margin.offset_left = 0.0
	game_margin.offset_top = 0.0
	game_margin.offset_right = 0.0
	game_margin.offset_bottom = 0.0
	game_box.add_child(game_margin)
	var root_vbox := VBoxContainer.new()
	root_vbox.name = "GameRootVBox"
	root_vbox.add_theme_constant_override("separation", 10)
	game_margin.add_child(root_vbox)
	top_hud = PanelContainer.new()
	top_hud.name = "TopHUDBar"
	top_hud.custom_minimum_size = Vector2(0, 52)
	top_hud.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_hud.size_flags_stretch_ratio = 0.08
	top_hud.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(top_hud)
	main_layout = HBoxContainer.new()
	main_layout.name = "MainLayout"
	main_layout.layout_direction = Control.LAYOUT_DIRECTION_LTR
	main_layout.add_theme_constant_override("separation", 10)
	main_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_layout.size_flags_stretch_ratio = 0.92
	root_vbox.add_child(main_layout)
	right_sidebar = VBoxContainer.new()
	right_sidebar.name = "RightSidebar"
	right_sidebar.add_theme_constant_override("separation", 6)
	player_info_panel = PanelContainer.new()
	player_info_panel.name = "PlayerInfoPanel"
	player_info_panel.clip_contents = true
	board_panel = PanelContainer.new()
	board_panel.name = "BoardPanel"
	board_panel.clip_contents = true
	board_panel.custom_minimum_size = Vector2.ZERO
	board_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	action_log_panel = PanelContainer.new()
	action_log_panel.name = "ActionAndLogPanel"
	action_log_panel.clip_contents = true
	centre_panel = action_log_panel  # совместимость тем/тестов
	board_container = Control.new()
	board_container.name = "BoardContainer"
	board_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	board_container.offset_left = 0.0
	board_container.offset_top = 0.0
	board_container.offset_right = 0.0
	board_container.offset_bottom = 0.0
	board_panel.add_child(board_container)
	_build_board()
	board_panel.resized.connect(_on_board_panel_resized)
	board_container.resized.connect(_on_board_panel_resized)
	centre_board_hub = PanelContainer.new()
	centre_board_hub.name = "CenterBoardHub"
	centre_board_hub.clip_contents = true
	centre_board_hub.add_theme_stylebox_override("panel", _panel_style(_theme_colour("centre"), _theme_colour("border"), 2, 14, 0.0, 0.0, 0.0, 0.0))
	centre_board_hub.z_index = 35  # хаб/журнал/предложение выше клеток периметра (z<=25)
	board_container.add_child(centre_board_hub)  # Control parent: PanelContainer would stretch hub full-board
	# Centre panels block: 20px outer margins inside the tile perimeter,
	# then a CenterContainer so the block (info card, quick row, mini-log)
	# sits strictly in the middle at max 72% of the inner area / 600px
	# instead of stretching wall to wall like a sheet.
	var centre_margin := MarginContainer.new()
	centre_margin.name = "CentrePanelsMargin"
	centre_margin.add_theme_constant_override("margin_left", 20)
	centre_margin.add_theme_constant_override("margin_right", 20)
	centre_margin.add_theme_constant_override("margin_top", 20)
	centre_margin.add_theme_constant_override("margin_bottom", 20)
	centre_margin.clip_contents = true
	centre_board_hub.add_child(centre_margin)
	var centre_centre := CenterContainer.new()
	centre_centre.name = "CentrePanelsCenter"
	centre_centre.clip_contents = true
	centre_margin.add_child(centre_centre)
	var centre_box := VBoxContainer.new()
	centre_box.name = "CenterBoardHubBox"
	centre_content_box = centre_box
	centre_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	centre_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	centre_box.add_theme_constant_override("separation", 11)
	centre_box.alignment = BoxContainer.ALIGNMENT_CENTER
	centre_centre.add_child(centre_box)
	var sidebar_box := VBoxContainer.new()
	sidebar_box.name = "ActionAndLogBox"
	sidebar_box.add_theme_constant_override("separation", 5)
	action_log_panel.add_child(sidebar_box)
	sidebar_journal_label = _make_label(_tr("tab_log"), 17)
	sidebar_box.add_child(sidebar_journal_label)
	var player_box := VBoxContainer.new()
	player_box.add_theme_constant_override("separation", 5)
	player_info_panel.add_child(player_box)

	# v4.1 п.3: верхняя строка жёстко в одну линию: подписи обрезаются,
	# кнопки фиксированной ширины и не уезжают за край/не раздувают центр.
	var top_row := HBoxContainer.new()
	top_row.name = "TopHUDRow"
	top_row.add_theme_constant_override("separation", 10)
	top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.layout_direction = Control.LAYOUT_DIRECTION_LTR
	top_row.mouse_filter = Control.MOUSE_FILTER_PASS  # контейнер не перехватывает клики по именам игроков
	top_hud.add_child(top_row)
	players_tabs_row = _make_adaptive_tab_row(48)
	players_tabs_row.custom_minimum_size = Vector2(340, 40)  # v4.5.1: табы не сжимаются в ноль
	players_tabs_row.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	players_tabs_row.layout_direction = Control.LAYOUT_DIRECTION_LTR
	players_tabs_row.mouse_filter = Control.MOUSE_FILTER_PASS
	players_tabs = players_tabs_row.box
	players_tabs.name = "PlayerTabs"
	players_tabs.mouse_filter = Control.MOUSE_FILTER_PASS
	players_tabs.add_theme_constant_override("separation", 8)
	top_row.add_child(players_tabs_row)
	hud_resources_label = _make_label("", 13)
	hud_resources_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hud_resources_label.name = "HUDResources"
	hud_resources_label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # подпись ресурсов не блокирует соседние кнопки
	hud_resources_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hud_resources_label.custom_minimum_size = Vector2(180, 44)
	hud_resources_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_resources_label.visible = false  # replaced by 4 stat pills; kept for compat/tests
	top_row.add_child(hud_resources_label)
	var hud_centre := VBoxContainer.new()
	hud_centre.name = "HUDCentreStats"
	hud_centre.add_theme_constant_override("separation", 2)
	hud_centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_centre.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(hud_centre)
	var hud_pills := HBoxContainer.new()
	hud_pills.name = "HUDStatPills"
	hud_pills.add_theme_constant_override("separation", 8)
	hud_pills.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_pills.alignment = BoxContainer.ALIGNMENT_CENTER
	hud_centre.add_child(hud_pills)
	hud_stat_labels.clear()
	for pill_i in range(4):
		var pill := PanelContainer.new()
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pill.add_theme_stylebox_override("panel", _panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 8, 8.0, 8.0, 2.0, 2.0))
		var pill_label := _make_label("", 13)
		pill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pill_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		pill_label.clip_text = false
		pill_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		pill_label.custom_minimum_size = Vector2(86, 24)
		pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pill_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pill_label.add_theme_color_override("font_color", _contrast_safe(Color.html([LogHighlight.COLOUR_NEUTRAL, LogHighlight.COLOUR_ENTERPRISE, LogHighlight.COLOUR_SPIRITUAL, LogHighlight.COLOUR_GAIN][pill_i]), _theme_colour("panel")))
		themed_labels.erase(pill_label)
		pill.add_child(pill_label)
		hud_pills.add_child(pill)
		hud_stat_labels.append(pill_label)
	hud_capital_label = _make_label("", 12)
	hud_capital_label.name = "HUDCapitalLap"
	hud_capital_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_capital_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_capital_label.clip_text = false
	hud_capital_label.add_theme_color_override("font_color", _contrast_safe(Color.html(LogHighlight.COLOUR_NEUTRAL), _theme_colour("panel")))
	themed_labels.erase(hud_capital_label)
	hud_centre.add_child(hud_capital_label)
	var hud_right_stats := HBoxContainer.new()
	hud_right_stats.name = "HUDRightStatsGroup"
	hud_right_stats.add_theme_constant_override("separation", 8)
	hud_right_stats.size_flags_horizontal = Control.SIZE_SHRINK_END
	top_row.add_child(hud_right_stats)
	var hud_right_menu := HBoxContainer.new()
	hud_right_menu.name = "HUDRightMenuGroup"
	hud_right_menu.add_theme_constant_override("separation", 8)
	hud_right_menu.size_flags_horizontal = Control.SIZE_SHRINK_END
	top_row.add_child(hud_right_menu)
	var dice_row := HBoxContainer.new()
	dice_row.name = "DiceRow"
	dice_row.add_theme_constant_override("separation", 8)
	dice_row.alignment = BoxContainer.ALIGNMENT_CENTER
	centre_box.add_child(dice_row)
	var turn_scroll := PanelContainer.new()
	turn_scroll.name = "TurnManuscriptScroll"
	turn_scroll.add_theme_stylebox_override("panel", _plaque_style())
	turn_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	turn_scroll.visible = false  # redesign: no turn banner, HUD highlight + dice show it
	dice_row.add_child(turn_scroll)
	var turn_scroll_row := HBoxContainer.new()
	turn_scroll_row.add_theme_constant_override("separation", 6)
	turn_scroll.add_child(turn_scroll_row)
	turn_scroll_row.add_child(_manuscript_ornament())
	turn_label = _make_label("", 21)
	turn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	turn_label.clip_text = false
	turn_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	turn_label.custom_minimum_size = Vector2(150, 32)
	turn_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_manuscript_label(turn_label)
	turn_scroll_row.add_child(turn_label)
	turn_scroll_row.add_child(_manuscript_ornament())
	dice_label = _make_label("", 18)
	dice_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	dice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	dice_label.clip_text = true
	dice_label.custom_minimum_size = Vector2(58, 40)
	dice_label.visible = false  # результат броска только в центральной кнопке кубиков
	# п.25: результат — нарисованные кубики с точками значений.
	for face_ref in ["a", "b"]:
		var face := DiceFace.new()
		face.custom_minimum_size = Vector2(32, 32)
		face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		face.visible = false  # грани результата рисует центральная кнопка
		if face_ref == "a":
			dice_face_a = face
		else:
			dice_face_b = face
	# п.37: бизнес — нарисованный процент −100…+100 вместо кубика.
	business_pct_label = _make_label("", 22)
	business_pct_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	business_pct_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	business_pct_label.custom_minimum_size = Vector2(54, 40)
	business_pct_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	business_pct_label.visible = false
	dice_row.add_child(business_pct_label)
	var journal_button := _make_button("", 16, false, "journal", _tr("tip_open_journal"))
	journal_button.custom_minimum_size = Vector2(44, 44)
	_register_top_tab(journal_button)
	journal_button.pressed.connect(_open_journal_overlay)
	hud_right_stats.add_child(journal_button)
	var professions_button := _make_button("", 16, false, "professions", _tr("professions_word"))
	professions_button.custom_minimum_size = Vector2(44, 44)
	_register_top_tab(professions_button)
	professions_button.pressed.connect(_open_ability_overlay)
	hud_counter_buttons = [journal_button, professions_button]
	hud_right_stats.add_child(professions_button)
	var rules_button := _make_button(_tr("short_rules"), 16, false, "bookshop", _tr("tip_rules"))
	rules_button.custom_minimum_size = Vector2(44, 44)
	rules_button.clip_text = true
	_set_tooltip(rules_button, _tr("tip_rules"))
	rules_button.pressed.connect(_open_rules_overlay)
	hud_right_menu.add_child(rules_button)
	var stats_button := _make_button(_tr("short_stats"), 16, false, "stats", _tr("tip_stats"))
	stats_button.set_meta("compact_top", true)
	_style_button(stats_button)
	stats_button.custom_minimum_size = Vector2(44, 44)
	stats_button.clip_text = true
	_set_tooltip(stats_button, _tr("tip_stats"))
	_register_top_tab(stats_button)
	stats_button.pressed.connect(_open_stats_overlay)
	hud_right_stats.add_child(stats_button)
	var chart_button := _make_button(_tr("short_standings"), 16, false, "trophy", _tr("tip_standings"))
	chart_button.set_meta("compact_top", true)
	_style_button(chart_button)
	chart_button.custom_minimum_size = Vector2(44, 44)
	chart_button.clip_text = true
	_set_tooltip(chart_button, _tr("tip_standings"))
	_register_top_tab(chart_button)
	chart_button.pressed.connect(_open_chart_overlay)
	hud_right_stats.add_child(chart_button)
	var settings_button := _make_button(_tr("short_settings"), 15, false, "gear", _tr("tip_settings"))
	settings_button.custom_minimum_size = Vector2(44, 44)
	settings_button.clip_text = true
	_set_tooltip(settings_button, _tr("tip_settings"))
	settings_button.pressed.connect(_open_settings_overlay)
	hud_right_menu.add_child(settings_button)
	# п.10: управление партией одной тематической группой:
	# сохранить / загрузить / выйти, иконки с тултипами.
	var controls_group := PanelContainer.new()
	controls_group.tooltip_text = _tr("controls_group")
	controls_group.add_theme_stylebox_override("panel", _panel_style(_theme_colour("panel"), _theme_colour("accent"), 2, 12))
	hud_right_menu.add_child(controls_group)
	var controls_row := HBoxContainer.new()
	controls_row.add_theme_constant_override("separation", 8)
	controls_group.add_child(controls_row)
	controls_save_button = _make_button("", 18, false, "save", _tr("tip_save"))
	controls_save_button.set_meta("compact_top", true)
	_style_button(controls_save_button)
	controls_save_button.custom_minimum_size = Vector2(44, 44)
	_register_top_tab(controls_save_button)
	controls_save_button.pressed.connect(_open_save_overlay)
	controls_row.add_child(controls_save_button)
	controls_load_button = _make_button("", 18, false, "load", _tr("tip_load"))
	controls_load_button.set_meta("compact_top", true)
	_style_button(controls_load_button)
	controls_load_button.custom_minimum_size = Vector2(44, 44)
	_register_top_tab(controls_load_button)
	controls_load_button.pressed.connect(_open_save_overlay)
	controls_row.add_child(controls_load_button)
	logs_top_button = _make_button("", 18, false, "journal", _tr("tip_logs_category"))
	logs_top_button.name = "LogsCategoryButton"
	logs_top_button.set_meta("compact_top", true)
	_style_button(logs_top_button)
	logs_top_button.custom_minimum_size = Vector2(44, 44)
	logs_top_button.visible = is_developer_mode()
	_register_top_tab(logs_top_button)
	logs_top_button.pressed.connect(_open_logs_overlay)
	controls_row.add_child(logs_top_button)
	controls_leave_button = _make_button("", 18, false, "exit", _tr("tip_leave"))
	controls_leave_button.set_meta("compact_top", true)
	_style_button(controls_leave_button)
	controls_leave_button.custom_minimum_size = Vector2(44, 44)
	_register_top_tab(controls_leave_button)
	controls_leave_button.pressed.connect(_on_leave_pressed)
	controls_row.add_child(controls_leave_button)
	voice_mic_button = _make_button("", 16, false, "mic", _tr("voice_commands"))
	voice_mic_button.custom_minimum_size = Vector2(48, 48)
	voice_mic_button.visible = voice_commands_enabled and Engine.has_singleton("SpeechRecognizerPlugin")
	voice_mic_button.pressed.connect(_on_voice_command_pressed)
	hud_right_menu.add_child(voice_mic_button)
	voice_status_label = _make_label("", 13)
	voice_status_label.custom_minimum_size = Vector2(110, 44)
	voice_status_label.clip_text = true
	voice_status_label.visible = voice_commands_enabled and Engine.has_singleton("SpeechRecognizerPlugin")
	hud_right_menu.add_child(voice_status_label)
	_top_tabs_ready = true
	if not top_hud.resized.is_connected(_sync_top_tabs):
		top_hud.resized.connect(_sync_top_tabs)
	_sync_top_tabs()

	# п.9: центр — карточка клетки, на которой стоит текущий игрок:
	# цветная шапка с иконкой и названием клетки, все решения и диалоги
	# хода внутри этой карточки (action_title/action_box ниже), а не
	# отдельными кнопками по экрану.
	centre_card_header = PanelContainer.new()
	centre_box.add_child(centre_card_header)
	var centre_card_row := HBoxContainer.new()
	centre_card_row.add_theme_constant_override("separation", 10)
	centre_card_header.add_child(centre_card_row)
	centre_card_icon = _make_icon("mitzvah", 36.0, _tr("tip_long_press"))
	centre_card_row.add_child(centre_card_icon)
	centre_card_label = _make_label("", 20)
	centre_card_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	centre_card_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	centre_card_label.clip_text = false
	centre_card_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	centre_card_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_manuscript_label(centre_card_label)
	centre_card_row.add_child(centre_card_label)
	centre_box.move_child(centre_card_header, 0)

	var middle := HBoxContainer.new()
	middle.add_theme_constant_override("separation", 12)
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	player_box.add_child(middle)

	# п.6+11: игроки в центре — кнопки всегда сверху и видны: тени-имена
	# всех игроков одной строкой (перенос на следующую строку при нехватке
	# места), ниже информация только выбранного (по умолчанию текущего)
	# игрока; текст переносится, при переполнении — прокрутка.
	var players_column := VBoxContainer.new()
	players_column.add_theme_constant_override("separation", 6)
	players_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	players_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle.add_child(players_column)
	sidebar_professions_label = _make_label(_tr("professions_word"), 17)
	players_column.add_child(sidebar_professions_label)
	var players_scroll_row := HBoxContainer.new()
	players_scroll_row.add_theme_constant_override("separation", 6)
	players_scroll_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	players_column.add_child(players_scroll_row)
	players_scroll = ScrollContainer.new()
	players_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	players_scroll.clip_contents = true
	players_scroll.custom_minimum_size = Vector2(0, 64)  # п.6: прокрутка, центр не раздувается
	players_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	players_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	players_scroll.tooltip_text = _tr("players_scroll_hint")
	_register_touch_scroll(players_scroll)
	players_scroll_row.add_child(players_scroll)
	players_box = VBoxContainer.new()
	players_box.add_theme_constant_override("separation", 6)
	players_box.custom_minimum_size = Vector2(0, 0)
	players_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	players_scroll.add_child(players_box)
	# Большие стрелки рядом с информацией: прокрутка, если текст не влез.
	var players_arrows := VBoxContainer.new()
	players_arrows.add_theme_constant_override("separation", 8)
	players_scroll_row.add_child(players_arrows)
	players_up_button = _make_button("", 24, false, "up", _tr("players_scroll_hint"))
	players_up_button.custom_minimum_size = Vector2(40, 44)
	players_up_button.tooltip_text = _tr("players_scroll_hint")
	players_up_button.pressed.connect(_players_scroll_by.bind(-120))
	players_arrows.add_child(players_up_button)
	var players_arrow_spacer := Control.new()
	players_arrow_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	players_arrows.add_child(players_arrow_spacer)
	players_down_button = _make_button("", 24, false, "down", _tr("players_scroll_hint"))
	players_down_button.custom_minimum_size = Vector2(40, 44)
	players_down_button.tooltip_text = _tr("players_scroll_hint")
	players_down_button.pressed.connect(_players_scroll_by.bind(120))
	players_arrows.add_child(players_down_button)

	# п.38: журнал в центре — одна строка с содержанием последнего хода
	# (последние 2–3 операции); нажатие открывает журнал отдельным окном.
	log_line_button = _make_button("", 15, false, "table", _tr("tip_open_journal"))
	log_line_button.custom_minimum_size = Vector2(0, 30)
	log_line_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_line_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_line_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	log_line_button.clip_text = false
	log_line_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	log_line_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_line_button.pressed.connect(_open_journal_overlay)
	log_line_button.visible = false  # replaced by the 4-line mini-log card below
	log_line_button.size_flags_vertical = Control.SIZE_SHRINK_END
	# Mini-log panel: fixed height of exactly 4 text lines, internal
	# vertical scroll with autoscroll to the latest events; the panel
	# itself never stretches or shrinks with the text.
	centre_log_panel = PanelContainer.new()
	centre_log_panel.name = "CentreLogPanel"
	centre_log_panel.clip_contents = true
	centre_log_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre_log_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	centre_log_panel.custom_minimum_size = Vector2(0, _centre_four_line_height(15) + 20.0)
	var centre_log_bg := _theme_colour("centre")
	centre_log_bg.a = 0.85
	centre_log_panel.add_theme_stylebox_override("panel", _centre_panel_card_style(centre_log_bg, _theme_colour("border")))
	centre_log_panel.tooltip_text = _tr("tip_open_journal")
	centre_box.add_child(centre_log_panel)
	centre_log_view = RichTextLabel.new()
	centre_log_view.name = "CentreLogView"
	centre_log_view.bbcode_enabled = true
	centre_log_view.fit_content = false
	centre_log_view.scroll_active = true
	centre_log_view.scroll_following = true
	centre_log_view.selection_enabled = false
	centre_log_view.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	centre_log_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre_log_view.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	centre_log_view.custom_minimum_size = Vector2(0, _centre_four_line_height(15))
	centre_log_view.add_theme_font_size_override("normal_font_size", 15)
	centre_log_view.add_theme_font_size_override("bold_font_size", 15)
	centre_log_view.add_theme_color_override("default_color", _theme_colour("text"))
	centre_log_view.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	centre_log_view.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_style_wide_scrollbar(centre_log_view.get_v_scroll_bar())
	centre_log_view.gui_input.connect(_on_centre_log_gui_input)
	centre_log_panel.add_child(centre_log_view)

	var test_row := HBoxContainer.new()
	test_row_ref = test_row
	test_row.add_theme_constant_override("separation", 6)
	test_row.visible = false  # Тест скрыт по умолчанию: только YURA
	sidebar_quick_label = _make_label(_tr("short_actions") if _tr("short_actions") != "short_actions" else "Actions", 17)
	sidebar_quick_label.visible = true
	sidebar_quick_label.custom_minimum_size = Vector2.ZERO
	sidebar_quick_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	sidebar_quick_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	centre_box.add_child(sidebar_quick_label)
	# YURA test buttons live on their own CanvasLayer (5, below the
	# modal layer 10) anchored bottom-left, so action-panel rebuilds and
	# tile cards can never hide or cover them.
	_ensure_canvas_layers()
	test_row.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	test_row.offset_left = 12
	test_row.offset_top = -58
	test_row.offset_right = 620
	test_row.offset_bottom = -12
	developer_layer.add_child(test_row)
	var quick_row := HBoxContainer.new()
	quick_row.name = "QuickActionsRow"
	quick_row.add_theme_constant_override("separation", 10)
	quick_row.visible = true
	centre_box.add_child(quick_row)
	var quick_trade := _make_button(_tr("short_trade"), 13, false, "trade", _tr("tip_trade"))
	quick_trade.set_meta("accent_colour", "tile_business")
	_style_button(quick_trade)
	quick_trade.custom_minimum_size = Vector2(0, 44)
	quick_trade.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quick_trade.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	quick_trade.clip_text = true
	quick_trade.pressed.connect(_open_trade_overlay)
	quick_row.add_child(quick_trade)
	var quick_donate := _make_button(_tr("short_donate"), 13, false, "charity", _tr("tip_donate"))
	quick_donate.set_meta("accent_colour", "tile_penalty")
	_style_button(quick_donate)
	quick_donate.custom_minimum_size = Vector2(0, 44)
	quick_donate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quick_donate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	quick_donate.clip_text = true
	quick_donate.pressed.connect(_open_donate_overlay)
	quick_row.add_child(quick_donate)
	var quick_row2 := HBoxContainer.new()
	quick_row2.name = "QuickActionsRow2"
	quick_row2.add_theme_constant_override("separation", 6)
	quick_row2.visible = false
	centre_box.add_child(quick_row2)
	var quick_cards := _make_button(_tr("short_cards"), 12, false, "briefcase", _tr("tip_cards"))
	quick_cards.custom_minimum_size = Vector2(0, 44)
	quick_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quick_cards.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	quick_cards.clip_text = true
	quick_cards.pressed.connect(_open_cards_overlay)
	quick_row.add_child(quick_cards)
	var quick_profession := _make_button(_tr("professions_word"), 13, false, "professions", _tr("choose_profession"))
	quick_profession.set_meta("accent_colour", "accent")
	_style_button(quick_profession)
	quick_profession.custom_minimum_size = Vector2(0, 44)
	quick_profession.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quick_profession.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	quick_profession.clip_text = true
	quick_profession.pressed.connect(_open_ability_overlay)
	quick_row.add_child(quick_profession)
	consultation_button = _make_button(_tr("short_consult"), 12, false, "angel", _tr("tip_consult"))
	consultation_button.name = "ConsultationButton"
	consultation_button.set_meta("accent_colour", "accent2")
	_style_button(consultation_button)
	consultation_button.custom_minimum_size = Vector2(0, 44)
	consultation_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	consultation_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	consultation_button.clip_text = true
	consultation_button.pressed.connect(_open_consultation_overlay)
	quick_row.add_child(consultation_button)
	quick_row.move_child(quick_cards, 1)  # Обмен, Карточки, Дар, Профессия, Совет — один ряд
	quick_action_buttons = [quick_trade, quick_cards, quick_donate, quick_profession, consultation_button]
	# One Test button + lap-count selector (default 1) + visualization
	# toggle pushbutton. YURA only, DeveloperLayer below modal layer.
	test_button = _make_button(_tr("short_test"), 18, false, "refresh", _tr("tip_test"))
	test_button.name = "TestRunButton"
	test_button.custom_minimum_size = Vector2(96, 44)
	test_button.clip_text = true
	test_button.mouse_filter = Control.MOUSE_FILTER_STOP
	test_button.focus_mode = Control.FOCUS_ALL
	test_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	test_button.pressed.connect(_on_test_run_pressed)
	test_row.add_child(test_button)
	test_count_spin = SpinBox.new()
	test_count_spin.name = "TestLapCount"
	test_count_spin.min_value = 1
	test_count_spin.max_value = 100
	test_count_spin.step = 1
	test_count_spin.value = 1
	test_selected_laps = 1
	test_count_spin.custom_minimum_size = Vector2(84, 44)
	test_count_spin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	test_count_spin.tooltip_text = _tr("tip_test_count")
	test_count_spin.add_theme_font_size_override("font_size", 18)
	test_count_spin.value_changed.connect(func(value: float): test_selected_laps = clampi(int(value), 1, 100))
	test_row.add_child(test_count_spin)
	test_visual_toggle = _make_button(_tr("test_visual_on"), 16, false, "eye", _tr("tip_test_visual"))
	test_visual_toggle.name = "TestVisualizationToggle"
	test_visual_toggle.toggle_mode = true
	test_visual_toggle.button_pressed = test_visualization_enabled
	test_visual_toggle.custom_minimum_size = Vector2(168, 44)
	test_visual_toggle.clip_text = true
	test_visual_toggle.mouse_filter = Control.MOUSE_FILTER_STOP
	test_visual_toggle.focus_mode = Control.FOCUS_ALL
	test_visual_toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	test_visual_toggle.toggled.connect(func(enabled: bool):
		test_visualization_enabled = enabled
		_refresh_test_controls())
	test_row.add_child(test_visual_toggle)
	test_status_label = _make_label("", 16)
	test_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	test_status_label.custom_minimum_size = Vector2(0, 44)
	test_status_label.autowrap_mode = TextServer.AUTOWRAP_OFF  # v4.5.1: не по одной букве в столбик
	test_status_label.clip_text = true
	test_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	test_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	test_row.add_child(test_status_label)
	test_stop_button = _make_button(_tr("short_stop"), 18, false, "stop", _tr("tip_stop"))
	test_stop_button.custom_minimum_size = Vector2(0, 44)
	test_stop_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	test_stop_button.clip_text = true
	test_stop_button.visible = false
	test_stop_button.pressed.connect(_on_test_stop_pressed)
	test_row.add_child(test_stop_button)

	var action_plate := _plate(centre_box)  # single centre card (ivory)
	centre_card_plate = action_plate.get_parent() as PanelContainer
	if centre_card_plate != null:
		centre_card_plate.remove_from_group("themed_plates")
		centre_card_plate.add_theme_stylebox_override("panel", _centre_panel_card_style(_theme_colour("tile"), _theme_colour("accent2")))
		centre_card_plate.clip_contents = true
		centre_card_plate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	action_plate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var centre_card_row2 := HBoxContainer.new()
	centre_card_row2.name = "CentreCardRow"
	centre_card_row2.add_theme_constant_override("separation", 12)
	action_plate.add_child(centre_card_row2)
	# Turn/tile info: fixed height of exactly 4 text lines; longer text
	# scrolls inside instead of stretching the card and jumping the UI.
	centre_info_scroll = ScrollContainer.new()
	centre_info_scroll.name = "CentreInfoScroll"
	centre_info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	centre_info_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	centre_info_scroll.clip_contents = true
	centre_info_scroll.custom_minimum_size = Vector2(0, _centre_four_line_height(18))
	centre_info_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre_info_scroll.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_register_touch_scroll(centre_info_scroll)
	centre_card_row2.add_child(centre_info_scroll)
	var centre_info_box := VBoxContainer.new()
	centre_info_box.name = "CentreInfoBox"
	centre_info_box.add_theme_constant_override("separation", 8)
	centre_info_box.custom_minimum_size = Vector2(0, 0)
	centre_info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre_info_scroll.add_child(centre_info_box)
	centre_tile_info_label = _make_label("", 18)
	centre_tile_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	centre_tile_info_label.clip_text = false
	centre_tile_info_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	centre_tile_info_label.add_theme_color_override("font_color", _readable_on(_theme_colour("tile")))
	themed_labels.erase(centre_tile_info_label)
	centre_info_box.add_child(centre_tile_info_label)
	action_warning_label = _make_label("", 16)
	action_warning_label.add_theme_color_override("font_color", _contrast_safe(Color.html(LogHighlight.COLOUR_LOSS), _theme_colour("tile")))
	action_warning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	action_warning_label.clip_text = false
	action_warning_label.visible = false
	centre_info_box.add_child(action_warning_label)
	action_title = _make_label("", 16)
	action_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	action_title.clip_text = false
	action_title.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	action_title.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	action_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	centre_info_box.add_child(action_title)
	action_box = VBoxContainer.new()
	action_box.add_theme_constant_override("separation", 10)
	action_box.custom_minimum_size = Vector2(0, 48)
	action_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	action_box.alignment = BoxContainer.ALIGNMENT_CENTER
	centre_card_row2.add_child(action_box)
	_build_fixed_action_row(action_plate)
	# П.36: баннер асинхронного обмена — не блокирует ход, виден поверх
	# обычных действий; получатель отвечает, предлагающий может отозвать.
	trade_banner = PanelContainer.new()
	trade_banner.visible = false
	trade_banner.z_as_relative = false
	trade_banner.z_index = 60  # предложение обмена строго выше клеток поля
	centre_box.add_child(trade_banner)
	var trade_banner_box := VBoxContainer.new()
	trade_banner_box.add_theme_constant_override("separation", 6)
	trade_banner.add_child(trade_banner_box)
	trade_banner_label = _make_label("", 15)
	trade_banner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	trade_banner_box.add_child(trade_banner_label)
	trade_banner_buttons = HBoxContainer.new()
	trade_banner_buttons.add_theme_constant_override("separation", 10)
	trade_banner_box.add_child(trade_banner_buttons)

	stained_bridge = ColorRect.new()
	stained_bridge.name = "StainedBridge"
	stained_bridge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stained_bridge.z_index = 15
	stained_bridge.visible = false
	board_container.add_child(stained_bridge)
	stained_medallion = Panel.new()
	stained_medallion.name = "StainedMedallion"
	stained_medallion.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stained_medallion.z_index = 21
	stained_medallion.visible = false
	board_container.add_child(stained_medallion)
	stained_medallion_icon = TileIcon.new()
	stained_medallion_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stained_medallion.add_child(stained_medallion_icon)
	token_layer = Control.new()
	token_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	token_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	token_layer.z_index = 30  # фишки поверх разжатой клетки (z=20)
	board_container.add_child(token_layer)

	# п.39: слой увеличения клетки поверх поля и центра, но под окнами;
	# мышь/касания пропускает насквозь — ход не блокируется.
	zoom_layer = Control.new()
	zoom_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	zoom_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	zoom_layer.z_index = 40
	board_container.add_child(zoom_layer)
	zoom_panel = Panel.new()
	zoom_panel.visible = false
	zoom_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	zoom_panel.clip_contents = true
	zoom_layer.add_child(zoom_panel)
	zoom_strip = ColorRect.new()
	zoom_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	zoom_panel.add_child(zoom_strip)
	zoom_icon = TileIcon.new()
	zoom_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	zoom_panel.add_child(zoom_icon)
	zoom_label = _make_label("", 30)
	zoom_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	zoom_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	zoom_panel.add_child(zoom_label)
	skin_card = Panel.new()
	skin_card.name = "SkinActiveCard"
	skin_card.visible = false
	skin_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	skin_card.z_index = 25  # над периметром, под фишками и модалками layer=10
	board_container.add_child(skin_card)
	skin_card_icon = TileIcon.new()
	skin_card_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	skin_card.add_child(skin_card_icon)
	skin_card_label = _make_label("", 17)
	skin_card_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	skin_card_label.clip_text = true
	skin_card.add_child(skin_card_label)
	skin_card_detail = _make_label("", 14)
	skin_card_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	skin_card_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	skin_card_detail.clip_text = true
	skin_card.add_child(skin_card_detail)
	sidebar_quick_label.visible = false
	# Centre order: info card -> secondary row -> 4-line mini-log card.
	# The whole block is centred by CenterContainer; no spacers, so the
	# panels never jump when text or phases change.
	centre_box.move_child(quick_row, centre_box.get_child_count() - 1)
	centre_box.move_child(centre_log_panel, centre_box.get_child_count() - 1)
	apply_board_layout(board_layout_position)
	_apply_safe_area()


func _tile_grid_position(index: int) -> Vector2i:
	var g := _board_geometry()
	return BoardGeometry.grid_position(index, int(g["cols"]), int(g["rows"]))


func _tile_rect(index: int) -> Rect2:
	# All 40 tiles equal squares, corners included.
	var g := _board_geometry()
	var inset := 0.5 if board_skin == "stained_track" else 1.0
	return BoardGeometry.tile_rect(index, int(g["cols"]), int(g["rows"]), float(g["tile"]), board_origin, inset)

func _build_board() -> void:
	board_bg = Panel.new()
	board_bg.set_anchors_preset(Control.PRESET_TOP_LEFT)  # v4.5.1: full-rect anchors + manual size уводили доску за экран
	board_container.add_child(board_bg)

	for i in tiles.size():
		var tile: Dictionary = tiles[i]
		var rect := _tile_rect(i)
		var panel := Panel.new()
		panel.position = rect.position
		panel.size = rect.size
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		panel.gui_input.connect(_on_tile_gui_input.bind(i))
		board_container.add_child(panel)
		tile_panels.append(panel)

		var strip := ColorRect.new()
		strip.color = _tile_type_colour(tile)
		strip.position = Vector2.ZERO
		strip.size = Vector2(rect.size.x, 14.0)
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(strip)
		tile_strips.append(strip)

		# п.38: клетки крупнее — иконка и подпись больше. Широкие клетки
		# (бока и углы): иконка слева, текст справа. Верх/низ: иконка
		# сверху, текст на всю ширину под ней.
		var wide := rect.size.x >= rect.size.y * 1.35
		var icon := TileIcon.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.set_icon(str(tile.get("icon", "")), _tile_type_colour(tile).darkened(0.2))
		panel.add_child(icon)
		tile_icons.append(icon)
		var label := _make_label("", 13 if wide else 11)
		label.set_anchors_preset(Control.PRESET_FULL_RECT)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		label.add_theme_constant_override("line_spacing", -2)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(label)
		tile_labels.append(label)
		var detail_label := _make_label("", 11)
		detail_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
		detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		detail_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail_label.clip_text = true
		detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		detail_label.modulate.a = 0.0
		detail_label.visible = false
		panel.add_child(detail_label)
		tile_detail_labels.append(detail_label)
		if wide:
			icon.position = Vector2(4.0, 16.0)
			icon.size = Vector2(36.0, 40.0)
			label.offset_left = 44.0
			label.offset_right = -3.0
			label.offset_top = 15.0
			label.offset_bottom = -1.0
		else:
			icon.position = Vector2(3.0, 15.0)
			icon.size = Vector2(27.0, 27.0)
			label.offset_left = 33.0
			label.offset_right = -2.0
			label.offset_top = 15.0
			label.offset_bottom = -1.0

func _build_overlay(panel_size: Vector2, dismissible: bool = true) -> Control:
	# Окно всегда целиком внутри экрана (отступы >= 16 px), содержимое
	# прокручивается через _overlay_scroll, заголовок и кнопки закрытия
	# закреплены вне прокрутки. Информационные окна (dismissible) также
	# закрываются нажатием на затемнённую область вне окна; обязательные
	# решения (вопрос/десятина/испытание/навык/контракт) живут в центральной
	# панели и нажатием вне окна не отменяются.
	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.visible = false
	overlay.set_meta("exclusive", true)  # как Popup.exclusive: в тесте только ручное закрытие
	_ensure_canvas_layers()
	modal_layer.add_child(overlay)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)  # v4.2: модальное окно отделено от поля
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	if dismissible:
		dim.gui_input.connect(_on_overlay_dim_input.bind(overlay))
	overlay.add_child(dim)
	var rect := _safe_rect()
	var clamped := Vector2(minf(panel_size.x, rect.size.x - 24.0), minf(panel_size.y, rect.size.y - 24.0))
	var panel := Panel.new()
	panel.set_meta("panel_size", panel_size)
	panel.size = clamped
	# Содержимое не должно расширять окно за экран: размер фиксирован,
	# длинное содержимое прокручивается внутри (п.22).
	panel.custom_minimum_size = Vector2.ZERO
	panel.position = rect.position + (rect.size - clamped) * 0.5
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.clip_contents = true
	overlay.add_child(panel)
	return overlay


func _close_overlay(overlay: Control) -> void:
	_logger().debug("UI", "window manual close test=%s" % str(test_run_active))
	# п.6: единый путь закрытия. Карточка хода закрывается только через
	# очередь (_close_turn_card), иначе крестик/затемнение прятали окно
	# в обход очереди и карточка тут же открывалась снова.
	if overlay == null:
		return
	if overlay == turn_card_overlay:
		_dismiss_turn_cards()  # п.8: крестик/затемнение закрывают, а не листают
	else:
		overlay.visible = false


func _on_overlay_dim_input(event: InputEvent, overlay: Control) -> void:
	# Касание на телефоне приходит дважды: InputEventScreenTouch и
	# эмулированная мышь. Первое событие открывает карточку клетки,
	# второе попадает уже по затемнению вне окна и мгновенно закрывало
	# её — поэтому клетки по левому/правому краям (вне окна карточки)
	# «не открывались», а сверху/снизу окно перекрывало точку нажатия.
	# Игнорируем закрытие в первые 700 мс после открытия окна.
	if _manual_close_only():
		_logger().debug("UI", "window backdrop close blocked in test run (manual close only)")
		return
	if overlay == popup_overlay and Time.get_ticks_msec() - popup_opened_msec < 700:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_close_overlay(overlay)
	elif event is InputEventScreenTouch and event.pressed:
		_close_overlay(overlay)


func _overlay_header(overlay: Control, parent: VBoxContainer, title_text: String, font_size: int = 28, icon_kind: String = "points") -> Label:
	# П.22: цветная шапка окна как у карточки клетки: иконка, заголовок
	# по центру, закреплённая кнопка закрытия ✕.
	var header_panel := PanelContainer.new()
	header_panel.name = "ManuscriptHeaderScroll"
	header_panel.add_theme_stylebox_override("panel", _plaque_style())
	parent.add_child(header_panel)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	header_panel.add_child(header)
	var icon := _make_icon(icon_kind, 38.0)
	icon.visible = false
	icon.custom_minimum_size = Vector2.ZERO
	icon.set_icon(icon_kind, _board_palette("text"))
	header.add_child(icon)
	var title := _make_label(title_text, font_size)
	title.set_meta("header_icon", icon)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_manuscript_label(title)
	header.add_child(title)
	var close_x := _make_button("", 24, false, "close", _tr("tip_close"))
	close_x.custom_minimum_size = Vector2(60, 50)
	close_x.pressed.connect(func(): _close_overlay(overlay))  # п.6
	header.add_child(close_x)
	var divider := _make_label("─", 16)
	divider.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	divider.add_theme_color_override("font_color", _board_palette("trim_gold_color"))
	parent.add_child(divider)
	return title


func _overlay_scroll(parent: VBoxContainer, content_width: float = 0.0) -> VBoxContainer:
	# Прокручиваемая область содержимого окна (вертикально, пальцем).
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_register_touch_scroll(scroll)
	parent.add_child(scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if content_width > 0.0:
		box.custom_minimum_size = Vector2(content_width, 0)
	scroll.add_child(box)
	return box


func _overlay_vbox(overlay: Control) -> VBoxContainer:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	var panel := overlay.get_child(1) as Panel
	panel.add_child(vbox)
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 14
	vbox.offset_top = 12
	vbox.offset_right = -14
	vbox.offset_bottom = -12
	return vbox


func _refresh_match_logs_list() -> void:
	if match_logs_box == null:
		return
	for child in match_logs_box.get_children():
		match_logs_box.remove_child(child)
		child.queue_free()
	match_log_checks.clear()
	var logs: Array = _logger().list_match_logs()
	if logs.is_empty():
		match_logs_box.add_child(_make_label(_tr("match_logs_empty"), 16))
		return
	for item in logs:
		var check := CheckBox.new()
		check.text = _bidi("%s · %d B" % [_mask_codes_in_text(str(_logger().mask_sensitive(str(item["name"])))), int(item["size"])])
		check.add_theme_font_size_override("font_size", 15)
		check.add_theme_color_override("font_color", _theme_colour("text"))
		check.set_meta("path", str(item["path"]))
		match_logs_box.add_child(check)
		match_log_checks.append(check)


func _selected_match_log_paths() -> Array:
	var paths: Array = []
	for check in match_log_checks:
		if is_instance_valid(check) and check.button_pressed:
			paths.append(str(check.get_meta("path")))
	return paths


func _set_match_log_selection(selected: bool) -> void:
	if not is_developer_mode():
		return
	for check in match_log_checks:
		if is_instance_valid(check):
			check.button_pressed = selected


func _on_delete_match_logs_pressed() -> void:
	if not is_developer_mode():
		return
	_logger().delete_match_logs(_selected_match_log_paths())
	_refresh_match_logs_list()


func _on_send_match_logs_pressed() -> void:
	if not is_developer_mode():
		return
	var level := log_level_option.selected if log_level_option != null else int(_logger().min_level)
	var paths := _selected_match_log_paths()
	if paths.is_empty():
		var logs: Array = _logger().list_match_logs()  # newest first
		if not logs.is_empty():
			paths = [str(logs[0]["path"])]
	var payload := str(_logger().compile_match_report(paths, level, 500000))
	var path := _write_log_file("match-logs.txt", payload)
	if path == "":
		_set_status(_tr("log_package_failed"))
		return
	_share_log_file(path)


func _on_clear_old_logs_pressed() -> void:
	if not is_developer_mode():
		return
	# Keep the newest match log; delete the rest plus old exports.
	var logs: Array = _logger().list_match_logs()  # newest first
	var old_paths: Array = []
	for i in range(1, logs.size()):
		old_paths.append(str(logs[i]["path"]))
	var removed := int(_logger().delete_match_logs(old_paths))
	_prune_log_exports("")
	_set_status(_tr("logs_cleared") % removed)
	_refresh_match_logs_list()
	_refresh_current_log_view()


func _on_copy_current_log_pressed() -> void:
	_refresh_current_log_view()
	DisplayServer.clipboard_set(current_log_label.text if current_log_label != null else "")
	_set_status(_tr("logs_copy_report"))


func _refresh_current_log_view() -> void:
	if current_log_label == null:
		return
	var text := str(_logger().get_filtered_logs(0, 4000))
	var lines := text.split("\n")
	if lines.size() > 14:
		lines = lines.slice(0, 14)
	current_log_label.text = _bidi("\n".join(lines))
	current_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	current_log_label.clip_text = true


func _open_settings_overlay() -> void:
	_logger().info("UI", "open _open_settings_overlay")
	_refresh_developer_tools()
	if is_developer_mode():
		_refresh_match_logs_list()
	if network_diag_label != null and is_developer_mode():
		network_diag_label.text = _bidi(_network_diag_text())
	settings_overlay.visible = true


func _build_settings_overlay() -> void:
	settings_overlay = _build_overlay(Vector2(680, 640), true)
	var outer := _overlay_vbox(settings_overlay)
	_overlay_header(settings_overlay, outer, _tr("settings_title"), 30, "gear")
	var vbox := _overlay_scroll(outer, 600.0)
	settings_scroll = vbox.get_parent() as ScrollContainer
	vbox.add_child(_icon_caption("globe", _tr("language"), _tr("tip_settings"), 30.0, 20))
	language_option = _make_option([["Русский", 0], ["עברית", 1], ["English", 2]], 21, "globe")
	language_option.select(maxi(I18n.LANGS.find(language), 0))
	language_option.item_selected.connect(_on_language_selected)
	vbox.add_child(language_option)
	vbox.add_child(_icon_caption("palette", _tr("theme"), _tr("tip_settings"), 30.0, 20))
	theme_option = _make_option([], 21, "palette")
	_refresh_theme_option()
	theme_option.item_selected.connect(_on_theme_selected)
	vbox.add_child(theme_option)
	# v4.3 п.4: положение доски слева/по центру/справа.
	vbox.add_child(_icon_caption("table", _tr("board_layout_title"), _tr("board_layout_title"), 30.0, 20))
	board_layout_option = _make_option([[_tr("board_layout_left"), 0], [_tr("board_layout_center"), 1], [_tr("board_layout_right"), 2]], 21, "table")
	board_layout_option.select(board_layout_position)
	board_layout_option.item_selected.connect(func(index: int):
		apply_board_layout(index)
		_save_settings())
	vbox.add_child(board_layout_option)
	vbox.add_child(_icon_caption("palette", _tr("board_skin_title"), _tr("board_skin_title"), 30.0, 20))
	board_skin_option = _make_option([[_tr("board_skin_accordion"), 0], [_tr("board_skin_floating_cards"), 1], [_tr("board_skin_stained_track"), 2], [_tr("board_skin_focus_lens"), 3]], 21, "palette")
	board_skin_option.select(maxi(["accordion", "floating_cards", "stained_track", "focus_lens"].find(board_skin), 0))
	board_skin_option.item_selected.connect(func(index: int):
		_apply_board_skin(["accordion", "floating_cards", "stained_track", "focus_lens"][clampi(index, 0, 3)])
		_save_settings())
	vbox.add_child(board_skin_option)
	vbox.add_child(_icon_caption("palette", _tr("board_theme_title"), _tr("board_theme_title"), 30.0, 20))
	board_theme_option = _make_option([[_tr("board_theme_classic_parchment"), 0], [_tr("board_theme_emerald_manuscript"), 1], [_tr("board_theme_night_sapphire"), 2], [_tr("board_theme_ruby_velvet"), 3]], 21, "palette")
	board_theme_option.select(maxi(BOARD_THEME_ORDER.find(board_theme), 0))
	board_theme_option.item_selected.connect(func(index: int):
		_apply_board_theme(BOARD_THEME_ORDER[clampi(index, 0, BOARD_THEME_ORDER.size() - 1)])
		_save_settings())
	vbox.add_child(board_theme_option)
	custom_theme_name_edit = LineEdit.new()
	custom_theme_name_edit.placeholder_text = _tr("custom_design_name_hint")
	custom_theme_name_edit.custom_minimum_size = Vector2(0, 48)
	custom_theme_name_edit.add_theme_font_size_override("font_size", 18)
	themed_edits.append(custom_theme_name_edit)
	vbox.add_child(custom_theme_name_edit)
	var generate_design_button := _make_button(_tr("generate_design"), 19, false, "dice", _tr("generate_design_tip"))
	generate_design_button.pressed.connect(_preview_random_theme)
	vbox.add_child(generate_design_button)
	var save_design_button := _make_button(_tr("save_design"), 19, true, "palette", _tr("save_design_tip"))
	save_design_button.pressed.connect(func():
		_save_custom_theme(custom_theme_name_edit.text)
		if design_status_label != null:
			design_status_label.text = _bidi(_tr("design_saved") % _theme_label(theme_name)))
	vbox.add_child(save_design_button)
	var export_json_button := _make_button(_tr("export_settings_json"), 19, false, "save", _tr("export_settings_json_tip"))
	export_json_button.pressed.connect(func():
		var exported_path := _export_settings_json()
		if design_status_label != null:
			design_status_label.text = _bidi(_tr("settings_json_saved") % exported_path))
	vbox.add_child(export_json_button)
	design_status_label = _make_label("", 15)
	vbox.add_child(design_status_label)

	var contrast_row := HBoxContainer.new()
	contrast_row.add_theme_constant_override("separation", 12)
	vbox.add_child(contrast_row)
	contrast_row.add_child(_make_icon("palette", 28.0, _tr("tip_settings")))
	var contrast_label := _make_label(_tr("contrast"), 20)
	contrast_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	contrast_row.add_child(contrast_label)
	contrast_slider = HSlider.new()
	contrast_slider.min_value = 0.7
	contrast_slider.max_value = 1.4
	contrast_slider.step = 0.05
	contrast_slider.value = contrast
	contrast_slider.custom_minimum_size = Vector2(0, 50)
	contrast_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	contrast_slider.value_changed.connect(_on_contrast_changed)
	contrast_row.add_child(contrast_slider)
	contrast_value = _make_label("%.2f" % contrast, 20)
	contrast_row.add_child(contrast_value)

	var brightness_row := HBoxContainer.new()
	brightness_row.add_theme_constant_override("separation", 12)
	vbox.add_child(brightness_row)
	brightness_row.add_child(_make_icon("kindergarten", 28.0, _tr("tip_settings")))
	var brightness_label := _make_label(_tr("brightness"), 20)
	brightness_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	brightness_row.add_child(brightness_label)
	brightness_slider = HSlider.new()
	brightness_slider.min_value = 0.8
	brightness_slider.max_value = 1.2
	brightness_slider.step = 0.05
	brightness_slider.value = brightness
	brightness_slider.custom_minimum_size = Vector2(0, 50)
	brightness_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brightness_slider.value_changed.connect(_on_brightness_changed)
	brightness_row.add_child(brightness_slider)
	brightness_value = _make_label("%.2f" % brightness, 20)
	brightness_row.add_child(brightness_value)

	narration_check = CheckBox.new()
	narration_check.text = _bidi(_tr("narration"))
	narration_check.button_pressed = narration_enabled
	narration_check.custom_minimum_size = Vector2(0, 50)
	narration_check.add_theme_font_size_override("font_size", 20)
	narration_check.add_theme_color_override("font_color", _theme_colour("text"))
	narration_check.toggled.connect(_on_narration_toggled)
	themed_buttons.append(narration_check)
	vbox.add_child(narration_check)
	voice_commands_check = CheckBox.new()
	voice_commands_check.text = _bidi(_tr("voice_commands"))
	voice_commands_check.button_pressed = voice_commands_enabled
	voice_commands_check.custom_minimum_size = Vector2(0, 50)
	voice_commands_check.add_theme_font_size_override("font_size", 20)
	voice_commands_check.add_theme_color_override("font_color", _theme_colour("text"))
	voice_commands_check.toggled.connect(func(enabled: bool):
		voice_commands_enabled = enabled
		_save_settings()
		if voice_mic_button != null: voice_mic_button.visible = enabled and Engine.has_singleton("SpeechRecognizerPlugin")
		if voice_status_label != null: voice_status_label.visible = enabled and Engine.has_singleton("SpeechRecognizerPlugin"))
	themed_buttons.append(voice_commands_check)
	vbox.add_child(voice_commands_check)
	var narration_rate_row := HBoxContainer.new()
	narration_rate_row.add_theme_constant_override("separation", 12)
	vbox.add_child(narration_rate_row)
	narration_rate_row.add_child(_make_icon("sound", 28.0, _tr("tip_settings")))
	var narration_rate_label := _make_label(_tr("narration_rate"), 20)
	narration_rate_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	narration_rate_row.add_child(narration_rate_label)
	narration_rate_slider = HSlider.new()
	narration_rate_slider.min_value = 0.7
	narration_rate_slider.max_value = 1.4
	narration_rate_slider.step = 0.05
	narration_rate_slider.value = narration_rate
	narration_rate_slider.custom_minimum_size = Vector2(0, 50)
	narration_rate_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	narration_rate_slider.value_changed.connect(_on_narration_rate_changed)
	narration_rate_row.add_child(narration_rate_slider)
	narration_rate_value = _make_label("%.2f" % narration_rate, 20)
	narration_rate_row.add_child(narration_rate_value)
	vbox.add_child(_make_label(_tr("narration_note"), 17))
	vbox.add_child(_make_label(_tr("narration_interrupt_note"), 17))
	token_animation_check = CheckBox.new()
	token_animation_check.text = _bidi(_tr("token_animation"))
	token_animation_check.button_pressed = token_animation_enabled
	token_animation_check.custom_minimum_size = Vector2(0, 50)
	token_animation_check.add_theme_font_size_override("font_size", 20)
	token_animation_check.add_theme_color_override("font_color", _theme_colour("text"))
	token_animation_check.toggled.connect(_on_token_animation_toggled)
	themed_buttons.append(token_animation_check)
	vbox.add_child(token_animation_check)
	animate_bot_turns_check = CheckBox.new()
	animate_bot_turns_check.text = _bidi(_tr("animate_bot_turns"))
	animate_bot_turns_check.button_pressed = animate_bot_turns
	animate_bot_turns_check.custom_minimum_size = Vector2(0, 50)
	animate_bot_turns_check.add_theme_font_size_override("font_size", 20)
	animate_bot_turns_check.add_theme_color_override("font_color", _theme_colour("text"))
	animate_bot_turns_check.toggled.connect(func(enabled: bool):
		animate_bot_turns = enabled
		_save_settings())
	themed_buttons.append(animate_bot_turns_check)
	vbox.add_child(animate_bot_turns_check)
	vbox.add_child(_make_label(_tr("animate_bot_turns_note"), 17))
	var sfx_row := HBoxContainer.new()
	sfx_row.add_theme_constant_override("separation", 12)
	vbox.add_child(sfx_row)
	sfx_row.add_child(_make_icon("sound", 28.0, _tr("sfx_volume")))
	var sfx_label := _make_label(_tr("sfx_volume"), 20)
	sfx_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	sfx_row.add_child(sfx_label)
	sfx_volume_slider = HSlider.new()
	sfx_volume_slider.min_value = 0.0
	sfx_volume_slider.max_value = 1.0
	sfx_volume_slider.step = 0.05
	sfx_volume_slider.value = sfx_volume
	sfx_volume_slider.custom_minimum_size = Vector2(0, 50)
	sfx_volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sfx_volume_slider.value_changed.connect(func(value: float):
		sfx_volume = value
		_save_settings()
		_play_sfx("event"))
	sfx_row.add_child(sfx_volume_slider)
	auto_end_check = CheckBox.new()
	auto_end_check.text = _bidi(_tr("auto_end_turn"))
	auto_end_check.button_pressed = auto_end_turn
	auto_end_check.custom_minimum_size = Vector2(0, 50)
	auto_end_check.add_theme_font_size_override("font_size", 20)
	auto_end_check.add_theme_color_override("font_color", _theme_colour("text"))
	auto_end_check.toggled.connect(_on_auto_end_toggled)
	themed_buttons.append(auto_end_check)
	vbox.add_child(auto_end_check)
	satirical_check = CheckBox.new()
	satirical_check.text = _bidi(_tr("satirical_mode"))
	satirical_check.button_pressed = satirical_mode
	satirical_check.custom_minimum_size = Vector2(0, 50)
	satirical_check.add_theme_font_size_override("font_size", 20)
	satirical_check.add_theme_color_override("font_color", _theme_colour("text"))
	satirical_check.toggled.connect(_on_satirical_toggled)
	themed_buttons.append(satirical_check)
	vbox.add_child(satirical_check)
	vbox.add_child(_make_label(_tr("satirical_note"), 17))
	vbox.add_child(_make_label(_tr("settings_note"), 17))
	# v4.1 п.4: пресеты модели + свой JSON; п.8: ссылки приглашения.
	vbox.add_child(_icon_caption("table", _tr("preset_title"), _tr("preset_note"), 30.0, 20))
	preset_option = _make_option([], 20, "table")
	for preset_id in ["classic", "optimistic", "random", "apocalypse", "custom"]:
		preset_option.add_item(_bidi(_tr("preset_" + preset_id)))
	preset_option.select(maxi(["classic", "optimistic", "random", "apocalypse", "custom"].find(model_preset), 0))
	preset_option.item_selected.connect(_on_preset_selected)
	vbox.add_child(preset_option)
	vbox.add_child(_make_label(_tr("preset_note"), 16))
	preset_path_edit = LineEdit.new()
	preset_path_edit.placeholder_text = _tr("preset_path_hint")
	preset_path_edit.custom_minimum_size = Vector2(0, 48)
	preset_path_edit.add_theme_font_size_override("font_size", 18)
	themed_edits.append(preset_path_edit)
	vbox.add_child(preset_path_edit)
	var load_model_button := _make_button(_tr("preset_load_own"), 19, false, "load", _tr("preset_note"))
	load_model_button.pressed.connect(_on_load_custom_model_pressed)
	vbox.add_child(load_model_button)
	var unpack_config_button := _make_button(_tr("config_unpack_button"), 19, false, "save", _tr("config_unpack_button"))
	unpack_config_button.pressed.connect(_on_unpack_config_pressed)
	vbox.add_child(unpack_config_button)
	vbox.add_child(_make_label(_tr("config_package_note") % _config_package_dir(), 15))
	preset_status_label = _make_label(_tr("preset_loaded") % balance_config_source, 15)
	vbox.add_child(preset_status_label)
	vbox.add_child(_icon_caption("wifi", _tr("invite_links_title"), _tr("invite_whatsapp"), 30.0, 20))
	for link_spec in [["invite_link_android", invite_link_android], ["invite_link_windows", invite_link_windows], ["invite_link_macos", invite_link_macos]]:
		var link_edit := LineEdit.new()
		link_edit.placeholder_text = _tr(str(link_spec[0]))
		link_edit.text = str(link_spec[1])
		link_edit.custom_minimum_size = Vector2(0, 48)
		link_edit.add_theme_font_size_override("font_size", 17)
		themed_edits.append(link_edit)
		var link_key := str(link_spec[0])
		link_edit.text_changed.connect(func(new_text: String):
			if link_key == "invite_link_android":
				invite_link_android = new_text.strip_edges()
			elif link_key == "invite_link_windows":
				invite_link_windows = new_text.strip_edges()
			else:
				invite_link_macos = new_text.strip_edges()
			_save_settings())
		vbox.add_child(link_edit)
	# v4.3 п.6-7: журнал/диагностика — только DeveloperToolsContainer (YURA).
	developer_tools_container = VBoxContainer.new()
	developer_tools_container.name = "DeveloperToolsContainer"
	developer_tools_container.add_theme_constant_override("separation", 14)
	developer_tools_container.visible = is_developer_mode()
	developer_tools_container.add_child(_icon_caption("gear", _tr("developer_tools"), _tr("developer_tools"), 30.0, 20))
	# Group 1 (top): local files and export - the main workflow.
	logs_local_group = VBoxContainer.new()
	logs_local_group.name = "LogsLocalGroup"
	logs_local_group.add_theme_constant_override("separation", 8)
	developer_tools_container.add_child(logs_local_group)
	logs_local_group.add_child(_icon_caption("save", _tr("logs_group_local"), _tr("logs_group_local"), 30.0, 20))
	var local_path_label := _make_label(_tr("logs_local_path") % [ProjectSettings.globalize_path("user://exports"), OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)], 14)
	local_path_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	local_path_label.clip_text = true
	logs_local_group.add_child(local_path_label)
	logs_local_group.add_child(_make_label(_tr("current_log_title"), 19))
	current_log_label = _make_label("", 14)
	current_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	current_log_label.clip_text = true
	current_log_label.custom_minimum_size = Vector2(0, 120)
	logs_local_group.add_child(current_log_label)
	var copy_report_button := _make_button(_tr("logs_copy_report"), 17, false, "table", _tr("logs_copy_report"))
	copy_report_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy_report_button.custom_minimum_size = Vector2(0, 48)
	copy_report_button.pressed.connect(_on_copy_current_log_pressed)
	logs_local_group.add_child(copy_report_button)
	var open_saves_button := _make_button(_tr("logs_open_saves"), 17, false, "save", _tr("logs_open_saves"))
	open_saves_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open_saves_button.custom_minimum_size = Vector2(0, 48)
	open_saves_button.pressed.connect(_open_save_overlay)
	logs_local_group.add_child(open_saves_button)
	var clear_old_button := _make_button(_tr("logs_clear_old"), 17, false, "close", _tr("logs_clear_old"))
	clear_old_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clear_old_button.custom_minimum_size = Vector2(0, 48)
	clear_old_button.pressed.connect(_on_clear_old_logs_pressed)
	logs_local_group.add_child(clear_old_button)
	logs_local_group.add_child(_make_label(_tr("match_logs_title"), 19))
	match_logs_box = VBoxContainer.new()
	match_logs_box.add_theme_constant_override("separation", 4)
	logs_local_group.add_child(match_logs_box)
	var match_buttons := HFlowContainer.new()
	match_buttons.add_theme_constant_override("h_separation", 6)
	match_buttons.add_theme_constant_override("v_separation", 4)
	logs_local_group.add_child(match_buttons)
	var select_all_button := _make_button(_tr("match_logs_select_all"), 17, false, "table", _tr("match_logs_title"))
	select_all_button.pressed.connect(func(): _set_match_log_selection(true))
	match_buttons.add_child(select_all_button)
	var select_none_button := _make_button(_tr("match_logs_select_none"), 17, false, "close", _tr("match_logs_title"))
	select_none_button.pressed.connect(func(): _set_match_log_selection(false))
	match_buttons.add_child(select_none_button)
	var delete_logs_button := _make_button(_tr("match_logs_delete"), 17, false, "close", _tr("match_logs_title"))
	delete_logs_button.pressed.connect(_on_delete_match_logs_pressed)
	match_buttons.add_child(delete_logs_button)
	# Group 2 (middle): debug/test parameters; test runs slot is
	# inserted here by _build_logs_overlay.
	logs_debug_group = VBoxContainer.new()
	logs_debug_group.name = "LogsDebugGroup"
	logs_debug_group.add_theme_constant_override("separation", 8)
	developer_tools_container.add_child(logs_debug_group)
	logs_debug_group.add_child(_icon_caption("gear", _tr("logs_group_debug"), _tr("logs_group_debug"), 30.0, 20))
	logs_debug_group.add_child(_make_label(_tr("log_level_title"), 19))
	log_level_option = _make_option([["DEBUG", 0], ["INFO", 1], ["WARNING", 2], ["ERROR", 3]], 20, "table")
	log_level_option.select(int(_logger().min_level))
	log_level_option.item_selected.connect(func(index: int): _logger().set_min_level(index))
	logs_debug_group.add_child(log_level_option)
	logs_debug_group.add_child(_make_label(_tr("network_diag_title"), 19))
	network_diag_label = _make_label(_network_diag_text(), 15)
	network_diag_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	network_diag_label.clip_text = true
	logs_debug_group.add_child(network_diag_label)
	var diag_button := _make_button(_tr("network_diag_copy"), 19, false, "wifi", _tr("network_diag_title"))
	diag_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diag_button.pressed.connect(_on_network_diag_copy_pressed)
	logs_debug_group.add_child(diag_button)
	# Group 3 (bottom): WhatsApp/external sending, auxiliary only.
	logs_whatsapp_group = VBoxContainer.new()
	logs_whatsapp_group.name = "LogsWhatsAppGroup"
	logs_whatsapp_group.add_theme_constant_override("separation", 8)
	developer_tools_container.add_child(logs_whatsapp_group)
	logs_whatsapp_group.add_child(_icon_caption("share", _tr("logs_group_whatsapp"), _tr("logs_group_whatsapp"), 30.0, 20))
	logs_whatsapp_group.add_child(_make_label(_tr("log_recipient_title"), 19))
	log_recipient_option = _make_option([], 19, "person")
	log_recipient_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_recipient_option.custom_minimum_size = Vector2(0, 48)
	log_recipient_option.item_selected.connect(_on_recipient_selected)
	logs_whatsapp_group.add_child(log_recipient_option)
	var developer_edit_row := HBoxContainer.new()
	developer_edit_row.add_theme_constant_override("separation", 8)
	logs_whatsapp_group.add_child(developer_edit_row)
	developer_name_edit = _make_line_edit(_tr("log_recipient_name"))
	developer_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	developer_name_edit.custom_minimum_size = Vector2(0, 48)
	developer_edit_row.add_child(developer_name_edit)
	developer_phone_edit = _make_line_edit(_tr("log_recipient_phone"))
	developer_phone_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	developer_phone_edit.custom_minimum_size = Vector2(0, 48)
	developer_edit_row.add_child(developer_phone_edit)
	var developer_button_row := HBoxContainer.new()
	developer_button_row.add_theme_constant_override("separation", 8)
	logs_whatsapp_group.add_child(developer_button_row)
	var developer_save_button := _make_button(_tr("short_save"), 17, false, "save", _tr("log_recipient_title"))
	developer_save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	developer_save_button.custom_minimum_size = Vector2(0, 48)
	developer_save_button.pressed.connect(_on_developer_save_pressed)
	developer_button_row.add_child(developer_save_button)
	var developer_add_button := _make_button(_tr("log_recipient_add"), 17, false, "plus", _tr("log_recipient_title"))
	developer_add_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	developer_add_button.custom_minimum_size = Vector2(0, 48)
	developer_add_button.pressed.connect(_on_developer_add_pressed)
	developer_button_row.add_child(developer_add_button)
	_refresh_recipient_option()
	var send_telemetry_button := _make_button(_tr("log_send_telemetry"), 18, true, "share", _tr("log_send_telemetry"))
	send_telemetry_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	send_telemetry_button.custom_minimum_size = Vector2(0, 56)
	send_telemetry_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	send_telemetry_button.pressed.connect(_on_send_telemetry_pressed)
	logs_whatsapp_group.add_child(send_telemetry_button)
	var send_full_button := _make_button(_tr("log_send_full_package"), 18, true, "share", _tr("log_send_full_package"))
	send_full_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	send_full_button.custom_minimum_size = Vector2(0, 56)
	send_full_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	send_full_button.pressed.connect(_on_send_full_package_pressed)
	logs_whatsapp_group.add_child(send_full_button)
	var send_logs_button := _make_button(_tr("match_logs_send"), 17, true, "share", _tr("match_logs_title"))
	send_logs_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	send_logs_button.custom_minimum_size = Vector2(0, 48)
	send_logs_button.pressed.connect(_on_send_match_logs_pressed)
	logs_whatsapp_group.add_child(send_logs_button)
	# п.48: текущая версия в настройках.
	vbox.add_child(_icon_caption("info", _tr("version_label") % [GAME_VERSION, GAME_VERSION_CODE], _tr("tip_version"), 28.0, 19))
	var update_button := _make_button(_tr("short_check_update"), 19, false, "refresh", _tr("tip_check_update"))
	update_button.pressed.connect(func(): _check_for_update(true))
	vbox.add_child(update_button)
	breadcrumb_label = _make_label(_tr("breadcrumb_label") % (_startup_breadcrumb_prev if _startup_breadcrumb_prev != "" else "—"), 13)
	vbox.add_child(breadcrumb_label)
	var close_button := _make_button(_tr("short_close"), 20, true, "close", _tr("tip_close"))
	close_button.pressed.connect(func(): settings_overlay.visible = false)
	outer.add_child(close_button)
	_build_logs_overlay()



func _build_logs_overlay() -> void:
	# Top-panel Logs category (next to Save/Load): log sending,
	# match-log history, network diagnostics and test runs in one
	# safe-area modal. Developer-only (YURA).
	logs_overlay = _build_overlay(Vector2(680, 640), true)
	var outer := _overlay_vbox(logs_overlay)
	_overlay_header(logs_overlay, outer, _tr("logs_category"), 30, "journal")
	var vbox := _overlay_scroll(outer, 600.0)
	logs_test_slot = VBoxContainer.new()
	logs_test_slot.name = "LogsTestRunsSlot"
	logs_test_slot.add_theme_constant_override("separation", 8)
	logs_test_slot.add_child(_icon_caption("refresh", _tr("test_runs_title"), _tr("tip_test"), 30.0, 20))
	if developer_tools_container != null:
		vbox.add_child(developer_tools_container)
	if logs_debug_group != null:
		logs_debug_group.add_child(logs_test_slot)
	var close_button := _make_button(_tr("short_close"), 20, true, "close", _tr("tip_close"))
	close_button.pressed.connect(func(): logs_overlay.visible = false)
	outer.add_child(close_button)


func _move_test_row_to_logs() -> void:
	if test_row_ref == null or logs_test_slot == null:
		return
	if test_row_ref.get_parent() != logs_test_slot:
		if test_row_ref.get_parent() != null:
			test_row_ref.get_parent().remove_child(test_row_ref)
		logs_test_slot.add_child(test_row_ref)
	test_row_ref.set_anchors_preset(Control.PRESET_TOP_LEFT)
	test_row_ref.offset_left = 0
	test_row_ref.offset_top = 0
	test_row_ref.offset_right = 0
	test_row_ref.offset_bottom = 0
	test_row_ref.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	test_row_ref.visible = is_developer_mode()


func _move_test_row_to_board() -> void:
	# During a run the controls return to the board (DeveloperLayer,
	# bottom-left) so status and Stop stay reachable while it plays.
	if test_row_ref == null:
		return
	_ensure_canvas_layers()
	if test_row_ref.get_parent() != developer_layer:
		if test_row_ref.get_parent() != null:
			test_row_ref.get_parent().remove_child(test_row_ref)
		developer_layer.add_child(test_row_ref)
	test_row_ref.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	test_row_ref.offset_left = 12
	test_row_ref.offset_top = -58
	test_row_ref.offset_right = 620
	test_row_ref.offset_bottom = -12
	test_row_ref.visible = is_developer_mode()


func _open_logs_overlay() -> void:
	if not is_developer_mode():
		return
	_refresh_developer_tools()
	_refresh_match_logs_list()
	_refresh_recipient_option()
	_refresh_current_log_view()
	if network_diag_label != null:
		network_diag_label.text = _bidi(_network_diag_text())
	if not test_run_active:
		_move_test_row_to_logs()
	_apply_theme()
	_apply_safe_area()
	logs_overlay.visible = true
	logs_overlay.move_to_front()
	_refresh_test_controls()


func _build_question_overlay() -> void:
	# Нажатие вне окна только сворачивает вопрос: решение остаётся
	# обязательным и вопрос открывается снова кнопкой в центре поля.
	question_overlay = _build_overlay(Vector2(760, 620), true)
	var outer := _overlay_vbox(question_overlay)
	_overlay_header(question_overlay, outer, _tr("question_title"), 30, "question")
	var vbox := _overlay_scroll(outer)
	var question_plate := _plate(vbox)
	question_plate.add_child(_icon_caption("question", _tr("question_title"), _tr("tip_rules"), 30.0, 19))
	question_label = _make_label("", 27)
	question_plate.add_child(question_label)
	question_options_box = VBoxContainer.new()
	question_options_box.add_theme_constant_override("separation", 10)
	vbox.add_child(question_options_box)
	# v4.1 п.9: ответ и объяснение остаются на экране до явного «дальше».
	question_result_label = _make_label("", 21)
	question_result_label.visible = false
	vbox.add_child(question_result_label)
	question_continue_button = _make_button(_tr("question_continue"), 21, true, "next", _tr("question_continue"))
	question_continue_button.visible = false
	question_continue_button.pressed.connect(_on_question_continue_pressed)
	vbox.add_child(question_continue_button)
	var hide_button := _make_button(_tr("short_hide"), 20, false, "hide", _tr("question_hide"))
	hide_button.pressed.connect(func(): question_overlay.visible = false)
	outer.add_child(hide_button)


func _build_lap_event_overlay() -> void:
	# ModalLayer (layer=10): above board/active cards.
	lap_event_overlay = _build_overlay(Vector2(680, 440), false)
	var outer := _overlay_vbox(lap_event_overlay)
	_overlay_header(lap_event_overlay, outer, _tr("lap_event_title"), 30, "event")
	lap_event_label = _make_label("", 24)
	outer.add_child(lap_event_label)
	lap_event_buttons = HBoxContainer.new()
	lap_event_buttons.add_theme_constant_override("separation", 12)
	outer.add_child(lap_event_buttons)


func _lap_event_text(event: Dictionary, field: String) -> String:
	var values: Dictionary = event.get(field, {})
	return str(values.get(language, values.get("en", values.get("ru", ""))))


func _show_lap_event() -> void:
	if str(pending.get("kind", "")) != "lap_event" or lap_event_overlay == null:
		return
	var event: Dictionary = pending.get("event", {})
	lap_event_label.text = _bidi(_tr(str(event.get("text_key", "lap_event_title"))))
	for child in lap_event_buttons.get_children():
		child.queue_free()
	var choice: Dictionary = event.get("choice", {})
	for accept in [true, false]:
		var side: Dictionary = choice.get("accept" if accept else "decline", {})
		var effects: Dictionary = side.get("effects", {})
		var b := _make_button(_tr(str(side.get("accept_key" if accept else "decline_key", "short_ok"))) + "  " + _effects_text(effects), 20, accept, "check" if accept else "close", _tr("tip_long_press"))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_on_lap_event_pressed.bind(accept))
		lap_event_buttons.add_child(b)
	lap_event_overlay.visible = true


func _effects_text(effects: Dictionary) -> String:
	var parts: Array = []
	if int(effects.get("money", 0)) != 0:
		parts.append("%+d ₪" % int(effects["money"]))
	if int(effects.get("morality", 0)) != 0:
		parts.append("%+d %s" % [int(effects["morality"]), _tr("points_short")])
	if int(effects.get("joy", 0)) != 0:
		parts.append("%+d %s" % [int(effects["joy"]), _tr("joy_short")])
	return " · ".join(parts)


func _trade_stepper_row(caption: String) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label := _make_label(caption, 19)
	label.custom_minimum_size = Vector2(330, 0)
	row.add_child(label)
	var minus := _make_button("−50", 19, false, "minus", _tr("tip_long_press"))
	minus.custom_minimum_size = Vector2(90, 42)
	row.add_child(minus)
	var value := _make_label("0", 20)
	value.custom_minimum_size = Vector2(130, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(value)
	var plus := _make_button("+50", 19, false, "plus", _tr("tip_long_press"))
	plus.custom_minimum_size = Vector2(90, 42)
	row.add_child(plus)
	return [row, minus, value, plus]


func _build_trade_overlay() -> void:
	trade_overlay = _build_overlay(Vector2(860, 660), true)
	var outer := _overlay_vbox(trade_overlay)
	_overlay_header(trade_overlay, outer, _tr("trade_title"), 28, "trade")
	var vbox := _overlay_scroll(outer)
	vbox.add_theme_constant_override("separation", 7)
	vbox.add_child(_icon_caption("person", _tr("trade_with"), _tr("tip_trade"), 28.0, 19))
	trade_recipient_option = _make_option([], 20, "person")
	trade_recipient_option.custom_minimum_size = Vector2(0, 42)
	trade_recipient_option.item_selected.connect(func(_i): _refresh_trade_options())
	vbox.add_child(trade_recipient_option)
	vbox.add_child(_icon_caption("shares", _tr("trade_give_ent"), _tr("tip_shares"), 28.0, 19))
	trade_give_option = _make_option([], 20, "shares")
	trade_give_option.custom_minimum_size = Vector2(0, 42)
	trade_give_option.item_selected.connect(func(_i): trade_give_amount = 0; _refresh_trade_summary())
	vbox.add_child(trade_give_option)
	var give_row := _trade_stepper_row(_tr("trade_give_amount"))
	trade_give_label = give_row[2]
	(give_row[1] as Button).pressed.connect(func(): _trade_adjust("give", -50))
	(give_row[3] as Button).pressed.connect(func(): _trade_adjust("give", 50))
	vbox.add_child(give_row[0])
	vbox.add_child(_icon_caption("shares", _tr("trade_get_ent"), _tr("tip_shares"), 28.0, 19))
	trade_get_option = _make_option([], 20, "shares")
	trade_get_option.custom_minimum_size = Vector2(0, 42)
	trade_get_option.item_selected.connect(func(_i): trade_get_amount = 0; _refresh_trade_summary())
	vbox.add_child(trade_get_option)
	var get_row := _trade_stepper_row(_tr("trade_get_amount"))
	trade_get_label = get_row[2]
	(get_row[1] as Button).pressed.connect(func(): _trade_adjust("get", -50))
	(get_row[3] as Button).pressed.connect(func(): _trade_adjust("get", 50))
	vbox.add_child(get_row[0])
	var cash_row := _trade_stepper_row(_tr("trade_cash"))
	trade_cash_label = cash_row[2]
	(cash_row[1] as Button).pressed.connect(func(): _trade_adjust("cash", -50))
	(cash_row[3] as Button).pressed.connect(func(): _trade_adjust("cash", 50))
	vbox.add_child(cash_row[0])
	trade_summary_label = _make_rich_label(20)
	vbox.add_child(trade_summary_label)
	var buttons := HBoxContainer.new()
	outer.add_child(buttons)
	buttons.add_theme_constant_override("separation", 10)
	var send := _make_button(_tr("short_send"), 21, true, "send", _tr("trade_send"))
	send.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	send.pressed.connect(_on_trade_send_pressed)
	buttons.add_child(send)
	var cancel := _make_button(_tr("short_cancel"), 21, false, "close", _tr("tip_cancel"))
	cancel.pressed.connect(func(): trade_overlay.visible = false)
	buttons.add_child(cancel)


func _build_donate_overlay() -> void:
	donate_overlay = _build_overlay(Vector2(800, 640), true)
	var outer := _overlay_vbox(donate_overlay)
	_overlay_header(donate_overlay, outer, _tr("donate_title"), 28, "charity")
	var vbox := _overlay_scroll(outer)
	vbox.add_theme_constant_override("separation", 8)
	var rate_text := str(int(DONATE_POINTS_PER_100)) if is_equal_approx(DONATE_POINTS_PER_100, roundf(DONATE_POINTS_PER_100)) else "%.1f" % DONATE_POINTS_PER_100
	vbox.add_child(_make_label(_tr("donate_note") % rate_text, 19))
	donate_cash_caption = _make_label("", 19)
	vbox.add_child(donate_cash_caption)
	var cash_row := _trade_stepper_row(_tr("donate_amount"))
	donate_cash_label = cash_row[2]
	(cash_row[1] as Button).pressed.connect(func(): _donate_adjust("cash", -1000))
	(cash_row[3] as Button).pressed.connect(func(): _donate_adjust("cash", 1000))
	vbox.add_child(cash_row[0])
	vbox.add_child(_icon_caption("shares", _tr("donate_ent"), _tr("tip_shares"), 28.0, 19))
	donate_ent_option = _make_option([], 20, "shares")
	donate_ent_option.custom_minimum_size = Vector2(0, 42)
	donate_ent_option.item_selected.connect(func(_i): donate_share_amount = 0; _refresh_donate_summary())
	vbox.add_child(donate_ent_option)
	var share_row := _trade_stepper_row(_tr("donate_share_amount"))
	donate_share_label = share_row[2]
	(share_row[1] as Button).pressed.connect(func(): _donate_adjust("shares", -1000))
	(share_row[3] as Button).pressed.connect(func(): _donate_adjust("shares", 1000))
	vbox.add_child(share_row[0])
	donate_preview_label = _make_rich_label(21)
	vbox.add_child(donate_preview_label)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	outer.add_child(buttons)
	donate_confirm_button = _make_button(_tr("short_donate"), 21, true, "charity", _tr("tip_donate"))
	donate_confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	donate_confirm_button.custom_minimum_size = Vector2(0, 56)
	donate_confirm_button.pressed.connect(_on_donate_confirm_pressed)
	buttons.add_child(donate_confirm_button)
	var cancel := _make_button(_tr("short_cancel"), 21, false, "close", _tr("tip_cancel"))
	cancel.pressed.connect(func(): donate_overlay.visible = false)
	buttons.add_child(cancel)


func _donate_points_for_value(value: int, rolled: bool = false, peer_id: int = -1) -> int:
	# v4.0: прогрессивная шкала за круг: первые 300 по 3–5/100,
	# следующие до 700 по 2–3/100, дальше 1/100.
	var already := int(players[peer_id].get("donation_lap_value", 0)) if peer_id > 0 and players.has(peer_id) else 0
	var remaining := maxi(value, 0)
	var points := 0.0
	var tiers := [[300, 3.0, 5.0, 4.0], [700, 2.0, 3.0, 2.0], [999999, 1.0, 1.0, 1.0]]
	for tier in tiers:
		if remaining <= 0:
			break
		var cap := int(tier[0])
		var segment := mini(remaining, maxi(cap - already, 0)) if cap < 999999 else remaining
		if segment > 0:
			var rate := randf_range(float(tier[1]), float(tier[2])) if (rolled and weights_random_enabled) else float(tier[3])
			points += float(segment) * rate * _cfg_float("donation_rate_scale", 1.0) / 100.0
			remaining -= segment
			already += segment
	return int(floor(points))


func _donate_unavailable_key() -> String:
	if phase != "playing" or test_run_active:
		return "donate_unavailable_pending"
	if _current_player_id() != _my_id():
		return "donate_unavailable_turn"
	if not pending.is_empty() and not (str(pending.get("kind", "")) == "action" and int(pending.get("actor", -1)) == _my_id()):
		return "donate_unavailable_pending"
	if players.has(_my_id()) and int(players[_my_id()].get("laps", 0)) >= maxi(total_laps - 1, 0):
		return "donate_unavailable_final"
	if players.has(_my_id()) and int(players[_my_id()].get("donation_lap_value", 0)) >= 2000:
		return "donate_unavailable_limit"
	return ""


func _open_donate_overlay() -> void:
	_logger().info("UI", "open _open_donate_overlay")
	# Дар не должен выглядеть мёртвой кнопкой: окно открывается и в фазе
	# выбора действия, а если сейчас нельзя — внутри явно написана причина.
	donate_cash_amount = 0
	donate_share_amount = 0
	_fill_share_option(donate_ent_option, _my_id())
	_refresh_donate_summary()
	donate_overlay.visible = true
	_raise_overlay(donate_overlay)


func _donate_adjust(which: String, delta: int) -> void:
	if which == "cash":
		var my_money := int(players[_my_id()].get("money", 0)) if players.has(_my_id()) else 0
		donate_cash_amount = clampi(donate_cash_amount + delta, 0, maxi(my_money, 0))
	else:
		var tile := donate_ent_option.get_item_id(donate_ent_option.selected)
		var owned := _shares_of(_my_id(), tile) if tile >= 0 else 0
		donate_share_amount = clampi(donate_share_amount + delta, 0, owned)
	_refresh_donate_summary()


func _refresh_donate_summary() -> void:
	if donate_preview_label == null:
		return
	var my_money := int(players[_my_id()].get("money", 0)) if players.has(_my_id()) else 0
	donate_cash_caption.text = _bidi(_tr("donate_cash") % my_money)
	donate_cash_label.text = _bidi(str(donate_cash_amount))
	donate_share_label.text = _bidi(str(donate_share_amount))
	var tile := donate_ent_option.get_item_id(donate_ent_option.selected)
	var share_value := _share_money_value(tile, donate_share_amount) if tile >= 0 else 0
	var total_value := donate_cash_amount + share_value
	var unavailable := _donate_unavailable_key()
	if unavailable != "":
		_set_parameter_text(donate_preview_label, _tr(unavailable))
	elif total_value <= 0:
		_set_parameter_text(donate_preview_label, _tr("donate_preview_none"))
	elif total_value < 2000:
		_set_parameter_text(donate_preview_label, _tr("donate_preview_min") % [total_value, 2000])
	else:
		_set_parameter_text(donate_preview_label, _tr("donate_preview") % [total_value, 2 + (2 if _card_active(_my_id(), "generous_hand") else 0)])
	if donate_confirm_button != null:
		donate_confirm_button.disabled = unavailable != "" or total_value < 2000


func _on_donate_confirm_pressed() -> void:
	if _donate_unavailable_key() != "":
		_refresh_donate_summary()
		return
	_interrupt_narration_for_local_action()
	var tile := donate_ent_option.get_item_id(donate_ent_option.selected)
	donate_overlay.visible = false
	if is_host:
		_host_donate(1, donate_cash_amount, tile, donate_share_amount)
	else:
		request_donate.rpc_id(1, donate_cash_amount, tile, donate_share_amount)



func _build_consultation_overlay() -> void:
	consultation_overlay = _build_overlay(Vector2(860, 680), true)
	var outer := _overlay_vbox(consultation_overlay)
	_overlay_header(consultation_overlay, outer, _tr("consult_title"), 28, "angel")
	var vbox := _overlay_scroll(outer)
	consultation_body = _make_rich_label(19)
	vbox.add_child(consultation_body)
	consultation_export_status = _make_label("", 15)
	outer.add_child(consultation_export_status)
	var export_row := HBoxContainer.new()
	export_row.add_theme_constant_override("separation", 10)
	outer.add_child(export_row)
	consultation_copy_button = _make_button(_tr("consult_copy"), 18, false, "save", _tr("tip_consult_export"))
	consultation_copy_button.name = "AdvisorCopyButton"
	consultation_copy_button.custom_minimum_size = Vector2(0, 52)
	consultation_copy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	consultation_copy_button.clip_text = true
	consultation_copy_button.pressed.connect(_on_consultation_copy_pressed)
	export_row.add_child(consultation_copy_button)
	consultation_share_button = _make_button(_tr("consult_share"), 18, false, "trade", _tr("tip_consult_export"))
	consultation_share_button.name = "AdvisorShareButton"
	consultation_share_button.custom_minimum_size = Vector2(0, 52)
	consultation_share_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	consultation_share_button.clip_text = true
	consultation_share_button.pressed.connect(_on_consultation_share_pressed)
	export_row.add_child(consultation_share_button)
	var close := _make_button(_tr("short_close"), 21, true, "close", _tr("tip_close"))
	close.custom_minimum_size = Vector2(0, 56)
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(func(): consultation_overlay.visible = false)
	outer.add_child(close)



func _consultation_export_text() -> String:
	var peer_id := _my_id()
	if not players.has(peer_id) or consultation_cache_text == "":
		return ""
	if consultation_cache_lap != int(players[peer_id].get("laps", 0)):
		return ""
	var title := "%s · %s · %s" % [_tr("consult_title"), _player_name(peer_id), GAME_VERSION]
	return AdvisorExporter.format_export(title, consultation_cache_text, AdvisorExporter.MAX_CHARS)


func _on_consultation_copy_pressed() -> void:
	var text := _consultation_export_text()
	if text == "":
		consultation_export_status.text = _bidi(_tr("consult_export_none"))
		return
	AdvisorExporter.copy_to_clipboard(text)
	consultation_export_status.text = _bidi(_tr("consult_export_copied") % text.length())
	_set_status(_tr("consult_export_copied") % text.length())


func _on_consultation_share_pressed() -> void:
	var text := _consultation_export_text()
	if text == "":
		consultation_export_status.text = _bidi(_tr("consult_export_none"))
		return
	# Clipboard first on every platform (Android/iOS/desktop), then
	# the best share route this platform offers. Exporting never
	# consumes a new consultation: it reuses this lap's cached text.
	AdvisorExporter.copy_to_clipboard(text)
	var shared := false
	if OS.get_name() == "Android" and Engine.has_singleton("SpeechRecognizerPlugin"):
		var plugin: Object = Engine.get_singleton("SpeechRecognizerPlugin")
		if plugin != null and plugin.has_method("shareText"):
			shared = bool(plugin.call("shareText", _tr("consult_title"), text))
	if not shared and OS.get_name() in ["iOS", "Android"]:
		# No native share sheet binding on iOS in Godot 4.3: open
		# WhatsApp with the text; clipboard already holds a copy.
		shared = OS.shell_open("https://wa.me/?text=" + text.uri_encode()) == OK
	if shared:
		consultation_export_status.text = _bidi(_tr("consult_export_shared") % text.length())
	else:
		consultation_export_status.text = _bidi(_tr("consult_export_fallback") % text.length())
	_logger().info("UI", "advisor export share platform=%s chars=%d shared=%s" % [OS.get_name(), text.length(), str(shared)])


func _consultation_score(peer_id: int) -> float:
	if not players.has(peer_id):
		return 0.0
	return float(_tiebreak_value(peer_id)) / 1000.0 + float(int(players[peer_id].get("points", 0))) * 2.2 + float(int(players[peer_id].get("joy", 0))) * 1.2


func _consultation_available(peer_id: int) -> bool:
	return phase == "playing" and players.has(peer_id) and not bool(players[peer_id].get("is_bot", false)) and int(players[peer_id].get("consultation_lap", -1)) != int(players[peer_id].get("laps", 0))


func _host_use_consultation(peer_id: int) -> bool:
	# Host only marks usage once per lap; the private text is generated
	# and shown only on the requesting device, never journalled/synced.
	if not _consultation_available(peer_id):
		return false
	players[peer_id]["consultation_lap"] = int(players[peer_id].get("laps", 0))
	if not sim_fast:
		_logger().info("DECISION", "player=%d action=private_consultation lap=%d" % [peer_id, int(players[peer_id].get("laps", 0)) + 1])
	_broadcast_state()
	return true


func _consultation_text(peer_id: int) -> String:
	var player: Dictionary = players[peer_id]
	var laps_done := int(player.get("laps", 0))
	var money := int(player.get("money", 0))
	var wisdom := int(player.get("points", 0))
	var joy := int(player.get("joy", 0))
	var cap := _wisdom_cap(peer_id)
	var my_score := _consultation_score(peer_id)
	var leader_score := my_score
	var place := 1
	for other_variant in player_order:
		var other := int(other_variant)
		var other_score := _consultation_score(other)
		leader_score = maxf(leader_score, other_score)
		if other != peer_id and other_score > my_score:
			place += 1
	var gap := maxf(leader_score - my_score, 0.0)
	var asset_income := _asset_income_of(peer_id)
	var expected_start := ConceptRules.BASE_SALARY + asset_income + _npc_demand_bonus_for(asset_income)
	var abilities := _skills_text(peer_id)
	if abilities == "":
		abilities = _tr("consult_none")
	var inclination_names: Array[String] = []
	for ability in _inclinations_of(peer_id):
		inclination_names.append(I18n.skill_name(str(ability), language, _confession_of(peer_id)))
	var lines: Array[String] = []
	lines.append(_tr("consult_private_note"))
	lines.append(_tr("consult_situation") % [laps_done + 1, maxi(total_laps, 1), place, maxi(player_order.size(), 1), my_score, gap, money, _tiebreak_value(peer_id), _share_value(peer_id), _assets_of(peer_id).size(), asset_income, wisdom, cap, joy, expected_start, abilities, ", ".join(inclination_names)])
	var risks: Array[String] = []
	if money < 0:
		risks.append(_tr("consult_risk_debt"))
	if joy <= 5:
		risks.append(_tr("consult_risk_burnout") % joy)
	if money >= 0 and money < 3000:
		risks.append(_tr("consult_risk_cash"))
	if wisdom < mini(cap, 6 * (laps_done + 1)):
		risks.append(_tr("consult_risk_wisdom"))
	if risks.is_empty():
		risks.append(_tr("consult_risk_none"))
	lines.append(_tr("consult_risks") + "\n• " + "\n• ".join(risks))
	lines.append(_tr("consult_next"))
	if joy <= 0:
		lines.append(_tr("consult_step_relax"))
	elif money < 3000:
		lines.append(_tr("consult_step_money"))
	elif wisdom < mini(cap, 6 * (laps_done + 1)) or str(player.get("role", "")) == "sage":
		lines.append(_tr("consult_step_study"))
	else:
		lines.append(_tr("consult_step_business"))
	var nearest_tile := -1
	var nearest_owned := 0
	var nearest_value := 0
	var nearest_gap := 999999999
	for tile_index in tiles.size():
		if str(tiles[tile_index].get("type", "")) != "enterprise":
			continue
		var owned := _shares_of(peer_id, tile_index)
		var value := int(tiles[tile_index].get("value", 0))
		if owned > 0 and owned * 2 <= value and value / 2 - owned < nearest_gap:
			nearest_gap = value / 2 - owned
			nearest_tile = tile_index
			nearest_owned = owned
			nearest_value = value
	if nearest_tile >= 0 and money >= 3000:
		lines.append(_tr("consult_step_majority") % [nearest_tile, nearest_owned, nearest_value])
	else:
		lines.append(_tr("consult_step_ability"))
	if laps_done >= maxi(total_laps - 2, 0):
		lines.append(_tr("consult_step_final"))
	var wisdom_goal := mini(6, maxi(cap - wisdom, 0))
	lines.append(_tr("consult_goals") % [wisdom_goal, gap, cap])
	lines.append(_tr("consult_tools") % _npc_count())
	return "\n\n".join(lines)


func _show_consultation_text(text: String) -> void:
	_set_parameter_text(consultation_body, text)
	consultation_overlay.visible = true
	_raise_overlay(consultation_overlay)


func _open_consultation_overlay() -> void:
	var peer_id := _my_id()
	if phase != "playing" or not players.has(peer_id):
		_show_consultation_text(_tr("consult_unavailable"))
		return
	var lap := int(players[peer_id].get("laps", 0))
	if consultation_cache_lap == lap and consultation_cache_text != "":
		_show_consultation_text(consultation_cache_text)
		return
	if not _consultation_available(peer_id):
		_show_consultation_text(_tr("consult_used"))
		return
	if is_host or is_bot_game:
		if _host_use_consultation(peer_id):
			consultation_cache_lap = lap
			consultation_cache_text = _consultation_text(peer_id)
			_show_consultation_text(consultation_cache_text)
		else:
			_show_consultation_text(_tr("consult_used"))
	else:
		request_consultation.rpc_id(1)


@rpc("authority", "reliable")
func consultation_result(approved: bool, lap: int) -> void:
	var peer_id := _my_id()
	if approved and players.has(peer_id):
		consultation_cache_lap = lap
		consultation_cache_text = _consultation_text(peer_id)
		_show_consultation_text(consultation_cache_text)
	else:
		_show_consultation_text(_tr("consult_used"))


# ------------------------------------------------------------------ правила / статистика / покупка акций (v1.11)

func _build_rules_overlay() -> void:
	rules_overlay = _build_overlay(Vector2(900, 660), true)
	var outer := _overlay_vbox(rules_overlay)
	_overlay_header(rules_overlay, outer, _tr("rules_button"), 30, "bookshop")
	# Голосовой вопрос по правилам (v1.15): кнопка распознавания речи
	# Android + текстовый запасной вариант; ответ ищется офлайн по
	# тексту правил, показывается и зачитывается голосом телефона.
	var ask_row := HBoxContainer.new()
	ask_row.add_theme_constant_override("separation", 10)
	outer.add_child(ask_row)
	rules_voice_button = _make_button(_tr("short_voice"), 20, false, "mic", _tr("voice_ask"))
	rules_voice_button.custom_minimum_size = Vector2(250, 54)
	rules_voice_button.pressed.connect(_on_voice_ask_pressed)
	ask_row.add_child(rules_voice_button)
	rules_question_edit = _make_line_edit(_tr("voice_question_placeholder"))
	rules_question_edit.custom_minimum_size = Vector2(0, 54)
	rules_question_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rules_question_edit.text_submitted.connect(func(_text: String): _on_typed_question_pressed())
	ask_row.add_child(rules_question_edit)
	var typed_button := _make_button(_tr("short_ask"), 20, false, "question", _tr("voice_ask_typed"))
	typed_button.custom_minimum_size = Vector2(130, 54)
	typed_button.pressed.connect(_on_typed_question_pressed)
	ask_row.add_child(typed_button)
	var answer_scroll := ScrollContainer.new()
	answer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	answer_scroll.custom_minimum_size = Vector2(0, 150)
	answer_scroll.visible = false
	_register_touch_scroll(answer_scroll)
	outer.add_child(answer_scroll)
	rules_answer_label = _make_label("", 19)
	rules_answer_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	answer_scroll.add_child(rules_answer_label)
	rules_answer_label.set_meta("scroll_parent", answer_scroll)
	var rules_row := HBoxContainer.new()
	rules_row.add_theme_constant_override("separation", 12)
	rules_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(rules_row)
	var sections_scroll := ScrollContainer.new()
	sections_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sections_scroll.custom_minimum_size = Vector2(340, 0)
	sections_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_register_touch_scroll(sections_scroll)
	rules_row.add_child(sections_scroll)
	rules_section_box = VBoxContainer.new()
	rules_section_box.add_theme_constant_override("separation", 6)
	rules_section_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sections_scroll.add_child(rules_section_box)
	rules_scroll = ScrollContainer.new()
	rules_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rules_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rules_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_register_touch_scroll(rules_scroll)
	rules_row.add_child(rules_scroll)
	var rules_plate := _plate(rules_scroll)
	rules_body = _make_label("", 20)
	rules_body.custom_minimum_size = Vector2(0, 0)
	rules_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rules_plate.add_child(rules_body)
	var close_button := _make_button(_tr("short_close"), 21, true, "close", _tr("tip_close"))
	close_button.pressed.connect(func(): rules_overlay.visible = false)
	outer.add_child(close_button)


func _show_rules_section(index: int) -> void:
	var sections := _rules_sections(language)
	if sections.is_empty():
		return
	rules_section_index = clampi(index, 0, sections.size() - 1)
	if rules_body != null:
		rules_body.text = _bidi(str(sections[rules_section_index]))
		rules_body.layout_direction = Control.LAYOUT_DIRECTION_RTL if language == "he" else Control.LAYOUT_DIRECTION_LTR
	if rules_scroll != null:
		rules_scroll.scroll_vertical = 0
	if rules_section_box != null:
		for i in rules_section_box.get_child_count():
			var b := rules_section_box.get_child(i) as Button
			if b != null:
				b.set_pressed_no_signal(i == rules_section_index)


func _rebuild_rules_sections() -> void:
	if rules_section_box == null:
		return
	for child in rules_section_box.get_children():
		rules_section_box.remove_child(child)
		child.free()
	var sections := _rules_sections(language)
	for i in sections.size():
		var heading := str(sections[i]).split("\n")[0].strip_edges()
		var description := RulesText.description_for(language, i)
		var button := _make_button("%d. %s\n%s" % [i + 1, heading, description], 15, false, "bookshop", description)
		button.toggle_mode = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = false
		button.custom_minimum_size = Vector2(0, 72)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_show_rules_section.bind(i))
		rules_section_box.add_child(button)
	_show_rules_section(mini(rules_section_index, maxi(sections.size() - 1, 0)))


func _open_rules_overlay() -> void:
	_logger().info("UI", "open _open_rules_overlay")
	_write_breadcrumb("open_rules")
	_rebuild_rules_sections()
	if rules_answer_label != null:
		rules_answer_label.layout_direction = Control.LAYOUT_DIRECTION_RTL if language == "he" else Control.LAYOUT_DIRECTION_LTR
	rules_overlay.visible = true
	_raise_overlay(rules_overlay)


func _show_exit_confirm() -> void:
	if exit_overlay == null:
		exit_overlay = _build_overlay(Vector2(520, 320), true)
		var outer := _overlay_vbox(exit_overlay)
		_overlay_header(exit_overlay, outer, _tr("exit_confirm_title"), 26, "exit")
		var label := _make_label(_tr("exit_confirm_text"), 19)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		outer.add_child(label)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		outer.add_child(row)
		var yes := _make_button(_tr("exit_save_quit"), 20, true, "exit", _tr("exit_confirm_title"))
		yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		yes.pressed.connect(_quit_game)
		row.add_child(yes)
		var no := _make_button(_tr("exit_no"), 20, false, "close", _tr("exit_no"))
		no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		no.pressed.connect(func(): exit_overlay.visible = false)
		row.add_child(no)
	exit_overlay.visible = true
	_raise_overlay(exit_overlay)

func _quit_game() -> void:
	_save_settings()
	_logger().info("SYS", "exit confirmed; settings/logs saved")
	get_tree().quit()

func _connect_speech_plugin() -> bool:
	# Lazy + safe on PC/missing plugin: only on mic/rules voice tap.
	if speech_plugin != null:
		return true
	if not Engine.has_singleton("SpeechRecognizerPlugin"):
		return false
	speech_plugin = Engine.get_singleton("SpeechRecognizerPlugin")
	if speech_plugin == null:
		return false
	if speech_plugin.has_signal("speech_result") and not speech_plugin.speech_result.is_connected(_on_speech_result):
		speech_plugin.speech_result.connect(_on_speech_result)
	if speech_plugin.has_signal("speech_error") and not speech_plugin.speech_error.is_connected(_on_speech_error):
		speech_plugin.speech_error.connect(_on_speech_error)
	return true

func _speech_available() -> bool:
	return _connect_speech_plugin() and speech_plugin.has_method("isAvailable") and bool(speech_plugin.call("isAvailable"))

func _ensure_voice_controller() -> Node:
	if voice_controller == null:
		voice_controller = VoiceCommandControllerScript.new()
		add_child(voice_controller)
		voice_controller.status_changed.connect(func(text: String):
			if voice_status_label != null: voice_status_label.text = _bidi(text))
	voice_controller.setup(self, modal_layer, language)
	return voice_controller

func _start_speech(mode: String) -> void:
	_speech_mode = mode
	if not _speech_available():
		if voice_mic_button != null:
			voice_mic_button.visible = false
		if mode == "rules":
			_show_rules_answer(_tr("voice_unavailable"), false)
		elif voice_status_label != null:
			voice_status_label.text = _bidi(_tr("voice_command_unavailable"))
		return
	var lang_code: String = _ensure_voice_controller().language_tag()
	if mode == "rules":
		_show_rules_answer(_tr("voice_listening"), false)
	elif voice_status_label != null:
		voice_status_label.text = _bidi(_tr("voice_command_listening"))
	speech_plugin.call("startListening", lang_code)

func _on_voice_command_pressed() -> void:
	if voice_commands_enabled:
		_start_speech("command")

func _on_voice_ask_pressed() -> void:
	_start_speech("rules")

func _on_speech_result(text: String) -> void:
	if _speech_mode == "command":
		if voice_status_label != null:
			voice_status_label.text = _bidi(text)
		_ensure_voice_controller().handle_text(text)
		return
	if text.strip_edges() == "":
		_show_rules_answer(_tr("voice_error"), false)
		return
	_answer_rules_question(text)

func _on_speech_error(code: int, _message: String) -> void:
	if _speech_mode == "command":
		if voice_status_label != null:
			voice_status_label.text = _bidi(_tr("voice_no_permission") if code == 9 else _tr("voice_command_unavailable"))
		return
	_show_rules_answer(_tr("voice_no_permission") if code == 9 else _tr("voice_error"), false)

func _on_typed_question_pressed() -> void:
	var question := rules_question_edit.text.strip_edges() if rules_question_edit != null else ""
	if question != "":
		_answer_rules_question(question)


func _show_rules_answer(text: String, speak: bool) -> void:
	if rules_answer_label != null:
		rules_answer_label.text = _bidi(text)
		rules_answer_label.visible = true
		(rules_answer_label.get_meta("scroll_parent") as Control).visible = true
		rules_answer_label.layout_direction = Control.LAYOUT_DIRECTION_RTL if language == "he" else Control.LAYOUT_DIRECTION_LTR
	if speak:
		_speak_text(text)


func _speak_text(text: String) -> void:
	# Зачитывание ответа тем же TTS телефона, что и озвучка событий.
	if test_mode != "":
		return
	var voices := DisplayServer.tts_get_voices_for_language(language)
	if language == "he" and voices.is_empty():
		voices = DisplayServer.tts_get_voices_for_language("iw")
	if voices.is_empty():
		return
	_tts_stop_safe()
	DisplayServer.tts_speak(_tts_clean(text), voices[0], 50, 1.0, narration_rate)


func _rules_sections(lang: String) -> Array:
	# Правила делятся на разделы по пустым строкам; первая строка
	# раздела — заголовок.
	var sections: Array = []
	for block in RulesText.rules_for(lang, satirical_mode).split("\n\n"):
		var text := str(block).strip_edges()
		if text != "":
			sections.append(text)
	return sections


func _question_tokens(text: String) -> Array:
	var cleaned := text.to_lower()
	for ch in ["?", "!", ".", ",", ":", ";", "«", "»", "\"", "'", "(", ")", "-", "—", "/"]:
		cleaned = cleaned.replace(ch, " ")
	var stopwords := ["как", "что", "когда", "где", "кто", "это", "или", "для", "при", "если", "можно", "нужно", "сколько", "почему", "the", "how", "what", "when", "where", "who", "can", "does", "איך", "מה", "מתי", "איפה", "מי", "אפשר", "צריך"]
	var tokens: Array = []
	for token in cleaned.split(" ", false):
		var word := str(token).strip_edges()
		if word.length() >= 3 and word not in stopwords:
			tokens.append(word)
	return tokens


func _rules_answer_for(question: String, lang: String) -> String:
	# Офлайн-поиск ответа по разделам правил: совпадение слов вопроса
	# со словами раздела (префиксное, для словоформ) + синонимы понятий.
	var synonyms := {
		"десятина": ["десятина", "маасер", "прибыль"], "маасер": ["десятина", "маасер"],
		"tithe": ["tithe", "maaser", "profit"], "maaser": ["tithe", "maaser"],
		"מעשר": ["מעשר", "רווח"],
		"контракт": ["контракт", "работник", "работодатель"], "contract": ["contract", "worker", "employer"],
		"חוזה": ["חוזה", "עובד"],
		"акции": ["акции", "акций", "дивиденды"], "shares": ["shares", "dividends"], "מניות": ["מניות", "דיבידנדים"],
		"дивиденды": ["дивиденды"], "dividends": ["dividends"], "דיבידנדים": ["דיבידנדים"],
		"банкир": ["банкир", "комиссия"], "banker": ["banker", "commission"], "בנקאי": ["בנקאי", "עמלה"],
		"пожертвование": ["пожертвование", "жертвовать"], "donation": ["donation", "donate"], "תרומה": ["תרומה"],
		"профессия": ["профессия", "профессии", "уровень"], "profession": ["profession", "level"], "מקצוע": ["מקצוע", "רמה"],
		"навык": ["навык", "навыки", "уровень"], "skill": ["skill", "level"], "מיומנות": ["מיומנות", "רמה"],
		"хозяин": ["хозяин", "контрольный", "50"], "owner": ["owner", "majority", "50"], "בעלים": ["בעלים", "50"],
		"победа": ["побеждает", "очки"], "win": ["winner", "points"], "ניצחון": ["מנצח", "נקודות"],
		"испытание": ["испытание", "устоять", "схитрить"], "trial": ["trial", "withstand", "cheat"],
		"голос": ["голосом", "спросить"], "voice": ["voice", "ask"], "קול": ["בקול", "שאלה"],
	}
	var tokens := _question_tokens(question)
	if tokens.is_empty():
		return ""
	var expanded: Array = tokens.duplicate()
	for token in tokens:
		for key in synonyms.keys():
			if str(token).begins_with(str(key).substr(0, mini(5, str(key).length()))) or str(key).begins_with(str(token).substr(0, mini(5, str(token).length()))):
				for word in synonyms[key]:
					if word not in expanded:
						expanded.append(word)
	var best := ""
	var best_score := 0
	for section_variant in _rules_sections(lang):
		var section := str(section_variant)
		var words := _question_tokens(section)
		var heading := section.split("\n")[0].to_lower()
		var score := 0
		for token in expanded:
			var word := str(token)
			if heading.contains(word):
				score += 6
			for candidate in words:
				var other := str(candidate)
				var common := 0
				while common < mini(word.length(), other.length()) and word[common] == other[common]:
					common += 1
				if common >= 4 and common >= mini(word.length(), other.length()) - 2:
					score += 2
					break
		if score > best_score:
			best_score = score
			best = section
	return best if best_score >= 4 else ""


func _detect_question_language(question: String) -> String:
	var hebrew := 0
	var cyrillic := 0
	var latin := 0
	for ch in question:
		var code := ch.unicode_at(0)
		if code >= 0x0590 and code <= 0x05FF:
			hebrew += 1
		elif code >= 0x0400 and code <= 0x04FF:
			cyrillic += 1
		elif (code >= 65 and code <= 90) or (code >= 97 and code <= 122):
			latin += 1
	if hebrew > 0 and hebrew >= cyrillic and hebrew >= latin:
		return "he"
	if cyrillic > 0 and cyrillic >= latin:
		return "ru"
	return "en" if latin > 0 else language


func _translate_rules_question(question: String, target_language: String) -> String:
	# Offline concept translation for the local rules search. The app has
	# no LLM/translation API key, so known game concepts are mapped between
	# RU/HE/EN before searching the target-language rules text. Unknown
	# foreign words are not echoed back: the displayed question and answer
	# therefore stay strictly in the interface language.
	var source_language := _detect_question_language(question)
	if source_language == target_language:
		return question.strip_edges()
	var concepts := [
		["десятина прибыль", "מעשר רווח", "tithe profit"],
		["контракт работник работодатель", "חוזה עובד מעסיק", "contract worker employer"],
		["акции дивиденды предприятие", "מניות דיבידנדים עסק", "shares dividends enterprise"],
		["банкир комиссия банк", "בנקאי עמלה בנק", "banker commission bank"],
		["пожертвование благотворительность", "תרומה צדקה", "donation charity"],
		["профессия уровень", "מקצוע רמה", "profession level"],
		["навык умение уровень", "מיומנות רמה", "skill ability level"],
		["хозяин владелец контрольный пакет", "בעלים שליטה", "owner majority control"],
		["победа победитель очки мораль", "ניצחון מנצח מוסר", "win winner morality points"],
		["испытание устоять схитрить", "ניסיון לעמוד לרמות", "trial withstand cheat"],
		["кубик бросок движение", "קובייה גלגול תנועה", "dice roll movement"],
		["бизнес прибыль убыток", "עסקים רווח הפסד", "business profit loss"],
		["учёба обучение мораль", "לימוד מוסר", "study learning morality"],
		["удовольствие отдых кайф радость", "הנאה מנוחה סיפוק", "pleasure relax joy happiness"],
		["выгорание кайф", "שחיקה סיפוק", "burnout joy"],
		["штраф клетка ремонт налог суд", "קנס משבצת תיקון מס בית משפט", "penalty tile repair tax court"],
		["клетка поле", "משבצת לוח", "tile board"],
		["купить покупка цена стоимость", "לקנות קנייה מחיר עלות", "buy purchase price cost"],
		["продать обмен торговля", "למכור החלפה מסחר", "sell trade exchange"],
		["круг старт зарплата", "סיבוב התחלה משכורת", "lap start salary"],
		["тюрьма больница", "כלא בית חולים", "prison hospital"],
		["вопрос ответ", "שאלה תשובה", "question answer"],
		["конфессия путь религия наука", "דת דרך מדע", "confession path religion science"],
		["роль праведник мудрец бизнесмен", "תפקיד צדיק חכם איש עסקים", "role righteous sage businessman"],
		["бот сеть хост подключение комната", "בוט רשת מארח חיבור חדר", "bot network host join room"],
		["сохранить загрузить партия", "לשמור לטעון משחק", "save load game"],
		["карточка благословение", "קלף ברכה", "card blessing"],
		["муниципалитет банкротство деньги", "עירייה פשיטת רגל כסף", "municipality bankruptcy money"],
		["щит защита мораль штраф", "מגן הגנה מוסר קנס", "shield protection morality penalty"],
		["правила игра игрок ход", "חוקים משחק שחקן תור", "rules game player turn"],
		["голос микрофон спросить", "קול מיקרופון לשאול", "voice microphone ask"],
	]
	var lang_index := {"ru": 0, "he": 1, "en": 2}
	var source_index := int(lang_index.get(source_language, 2))
	var target_index := int(lang_index.get(target_language, 0))
	var tokens := _question_tokens(question)
	var translated: Array[String] = []
	for concept_variant in concepts:
		var concept: Array = concept_variant
		var source_terms := str(concept[source_index]).split(" ", false)
		var matched := false
		for token_variant in tokens:
			var token := str(token_variant)
			for term_variant in source_terms:
				var term := str(term_variant)
				var common := 0
				while common < mini(token.length(), term.length()) and token[common] == term[common]:
					common += 1
				if common >= 4 and common >= mini(token.length(), term.length()) - 2:
					matched = true
					break
			if matched:
				break
		if matched:
			for word in str(concept[target_index]).split(" ", false):
				if str(word) not in translated:
					translated.append(str(word))
	if translated.is_empty():
		return {"ru": "правила игры", "he": "חוקי המשחק", "en": "game rules"}.get(target_language, "game rules")
	return " ".join(translated)


func _answer_rules_question(question: String) -> void:
	var detected := _detect_question_language(question)
	var translated_question := _translate_rules_question(question, language)
	_logger().log_info("rules question detected=%s interface=%s translated_for_search=%s" % [detected, language, translated_question], "I18N")
	var answer := _rules_answer_for(translated_question, language)
	if answer == "":
		_show_rules_answer(_tr("voice_answer_none") % translated_question, true)
	else:
		_show_rules_answer(_tr("voice_answer_found") % [translated_question, answer], true)


func _layout_stats_overlay(rect_override: Rect2 = Rect2()) -> void:
	if stats_overlay == null or stats_overlay.get_child_count() < 2:
		return
	var rect := rect_override if rect_override.size.x > 0.0 else _safe_rect()
	var panel := stats_overlay.get_child(1) as Panel
	# Относительно safe area: 84% x 86%, anchors .08/.92 и .07/.93.
	panel.anchor_left = 0.08
	panel.anchor_right = 0.92
	panel.anchor_top = 0.07
	panel.anchor_bottom = 0.93
	panel.offset_left = rect.position.x + rect.size.x * 0.0
	panel.offset_right = rect.position.x - (VIEW_W - rect.size.x - rect.position.x)
	panel.offset_top = rect.position.y
	panel.offset_bottom = rect.position.y - (VIEW_H - rect.size.y - rect.position.y)
	# Точная геометрия по safe-rect (anchors выше задают пропорцию).
	panel.position = rect.position + Vector2(rect.size.x * 0.08, rect.size.y * 0.07)
	panel.size = Vector2(rect.size.x * 0.84, rect.size.y * 0.86)
	panel.custom_minimum_size = Vector2.ZERO
	if stats_outer != null:
		stats_outer.offset_left = panel.size.x * 0.03
		stats_outer.offset_right = -panel.size.x * 0.03
		stats_outer.offset_top = panel.size.y * 0.025
		stats_outer.offset_bottom = -panel.size.y * 0.025
		stats_outer.add_theme_constant_override("separation", int(panel.size.y * 0.01))
	var inner_h := panel.size.y * 0.95
	var header_h := inner_h * 0.10
	if stats_title_label != null:
		stats_title_label.add_theme_font_size_override("font_size", maxi(12, int(header_h * 0.45)))
	if stats_close_x != null:
		var side := header_h * 0.70
		stats_close_x.custom_minimum_size = Vector2(side, side)
	if stats_tabs_box != null:
		stats_tabs_box.add_theme_constant_override("separation", int(panel.size.x * 0.008))
	stats_row_height = inner_h * 0.68 * 0.13
	if stats_close_button != null:
		stats_close_button.custom_minimum_size = Vector2(0, inner_h * 0.11 * 0.75)


func _build_stats_overlay() -> void:
	stats_overlay = _build_overlay(Vector2(940, 660), true)
	var panel := stats_overlay.get_child(1) as Panel
	panel.set_meta("relative_stats", true)
	stats_outer = _overlay_vbox(stats_overlay)
	var outer := stats_outer
	outer.add_theme_constant_override("separation", 6)
	# Header без дублирующей иконки: центрированный заголовок,
	# ромб-разделитель и квадратный close справа.
	stats_header_box = VBoxContainer.new()
	stats_header_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stats_header_box.size_flags_stretch_ratio = 0.10
	outer.add_child(stats_header_box)
	var header_row := HBoxContainer.new()
	header_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stats_header_box.add_child(header_row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.size_flags_stretch_ratio = 0.15
	header_row.add_child(spacer)
	stats_title_label = _make_label(_tr("stats_title"), 30)
	stats_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stats_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stats_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_title_label.size_flags_stretch_ratio = 0.70
	header_row.add_child(stats_title_label)
	var close_wrap := CenterContainer.new()
	close_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_wrap.size_flags_stretch_ratio = 0.15
	header_row.add_child(close_wrap)
	stats_close_x = _make_button("", 22, false, "close", _tr("tip_close"))
	stats_close_x.pressed.connect(func(): stats_overlay.visible = false)
	close_wrap.add_child(stats_close_x)
	var divider := _make_label("◆", 14)
	divider.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stats_header_box.add_child(divider)
	stats_tabs_row = _make_adaptive_tab_row(48)
	stats_tabs_box = stats_tabs_row.box
	stats_tabs_box.add_theme_constant_override("separation", 4)
	stats_tabs_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stats_tabs_row.size_flags_stretch_ratio = 0.11
	outer.add_child(stats_tabs_row)
	var vbox := _overlay_scroll(outer)
	stats_content_scroll = vbox.get_parent() as ScrollContainer
	stats_content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stats_content_scroll.size_flags_stretch_ratio = 0.68
	vbox.custom_minimum_size = Vector2(0, 0)
	stats_chart_box = VBoxContainer.new()
	stats_chart_box.add_theme_constant_override("separation", 6)
	stats_chart_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(stats_chart_box)
	stats_body = _make_rich_label(18)
	stats_body.custom_minimum_size = Vector2(0, 0)
	stats_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(stats_body)
	stats_bottom_box = HBoxContainer.new()
	stats_bottom_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stats_bottom_box.size_flags_stretch_ratio = 0.11
	outer.add_child(stats_bottom_box)
	for ratio in [0.325, 0.35, 0.325]:
		if ratio == 0.35:
			stats_close_button = _make_button(_tr("short_close"), 21, true, "close", _tr("tip_close"))
			stats_close_button.set_meta("accent_colour", "accent")
			_style_button(stats_close_button)
			stats_close_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			stats_close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			stats_close_button.size_flags_stretch_ratio = ratio
			stats_close_button.pressed.connect(func(): stats_overlay.visible = false)
			stats_bottom_box.add_child(stats_close_button)
		else:
			var bottom_spacer := Control.new()
			bottom_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bottom_spacer.size_flags_stretch_ratio = ratio
			stats_bottom_box.add_child(bottom_spacer)
	_layout_stats_overlay()
	if not get_viewport().size_changed.is_connected(_layout_stats_overlay):
		get_viewport().size_changed.connect(_layout_stats_overlay)

func _rebuild_stats_chart() -> void:
	# п.7: имена/звания сверху, ресурсы строками баров: монеты, очки
	# праведности, акции; значение у каждого бара, цвет игрока.
	if stats_chart_box == null:
		return
	for child in stats_chart_box.get_children():
		child.queue_free()
	var data := _standings_chart_data()
	if data.is_empty():
		return
	var plate_box := _plate(stats_chart_box)
	plate_box.add_child(_icon_caption("stats", _tr("stats_chart_title"), _tr("tip_stats"), 28.0, 20))
	var grid := GridContainer.new()
	grid.columns = data.size() + 1
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	plate_box.add_child(grid)
	grid.add_child(_make_label("", 16))
	for i in data.size():
		var entry: Dictionary = data[i]
		var pid := int(entry["id"])
		var title := _make_label("%d. %s\n%s" % [i + 1, str(entry["name"]), _role_name(str(players[pid].get("role", "sage"))) if players.has(pid) else ""], 16)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(title)
	var metrics := [["coin", "money", _tr("coins")], ["points", "points", _tr("points_short")], ["shares", "shares", _tr("shares_word")]]
	for metric in metrics:
		var row_label := _make_label(str(metric[2]), 16)
		row_label.custom_minimum_size = Vector2(86, 0)
		row_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		grid.add_child(row_label)
		var max_value := 1
		for entry in data:
			max_value = maxi(max_value, absi(int(entry[str(metric[1])])))
		for entry in data:
			var value := int(entry[str(metric[1])])
			var cell := VBoxContainer.new()
			cell.add_theme_constant_override("separation", 2)
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var colour := _player_colour(int(entry["colour_index"]))
			if value < 0:
				colour = _adjust(Color.html("#b91c1c"))
			var bar := _chart_bar(absi(value), max_value, colour, true)
			bar.custom_minimum_size = Vector2(80, stats_row_height * 0.45)
			cell.add_child(bar)
			var value_label := _make_label(str(value), 16)
			value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			value_label.add_theme_color_override("font_color", _contrast_safe(colour, _theme_colour("panel")))
			cell.add_child(value_label)
			grid.add_child(cell)



func _stats_bar_group(title_key: String, icon: String, rows: Array) -> void:
	# п.9 v2.0: однородная статистика — отдельным визуальным блоком:
	# подпись, бар и число в одной строке, без сплошного текста.
	# v4.1 п.10: блок показывается только в своём саб-табе.
	var tab_of := {"stats_group_points": "points", "stats_group_money": "money", "stats_group_ownership": "enterprises", "stats_group_activity": "enterprises", "stats_group_penalties": "penalties"}
	if str(tab_of.get(title_key, "")) != stats_tab:
		return
	if rows.is_empty():
		return
	var box := _plate(stats_chart_box)
	box.add_child(_icon_caption(icon, _tr(title_key), _tr("tip_stats"), 26.0, 19))
	var max_value := 1
	var total_value := 0
	for row in rows:
		max_value = maxi(max_value, absi(int(row[1])))
		total_value += int(row[1])
	var unit := str({"stats_group_points": _tr("points_short"), "stats_group_money": _tr("coins"), "stats_group_ownership": "%", "stats_group_activity": "", "stats_group_penalties": _tr("coins")}.get(title_key, ""))
	for row_index in rows.size():
		var row: Array = rows[row_index]
		var row_panel := PanelContainer.new()
		var zebra := StyleBoxFlat.new()
		zebra.bg_color = Color(0, 0, 0, 0.04) if row_index % 2 == 1 else Color(0, 0, 0, 0)
		zebra.set_corner_radius_all(8)
		row_panel.add_theme_stylebox_override("panel", zebra)
		row_panel.custom_minimum_size = Vector2(0, stats_row_height)
		row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(row_panel)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		row_panel.add_child(line)
		var name_box := HBoxContainer.new()
		name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_box.size_flags_stretch_ratio = 0.35
		line.add_child(name_box)
		var badge := _make_label("◆", 14)
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_box.add_child(badge)
		var caption := _make_label(str(row[0]), 16)
		caption.autowrap_mode = TextServer.AUTOWRAP_OFF
		caption.clip_text = true
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_box.add_child(caption)
		var bar_wrap := CenterContainer.new()
		bar_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar_wrap.size_flags_stretch_ratio = 0.50
		line.add_child(bar_wrap)
		var colour: Color = row[2] if row.size() > 2 else _theme_colour("accent")
		var bar := _chart_bar(absi(int(row[1])), max_value, colour, true)
		bar.custom_minimum_size = Vector2(0, stats_row_height * 0.45)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar_wrap.add_child(bar)
		var value_label := _make_label("%d %s" % [int(row[1]), unit], 16)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value_label.size_flags_stretch_ratio = 0.15
		value_label.add_theme_color_override("font_color", _contrast_safe(Color.html(LogHighlight.COLOUR_LOSS) if int(row[1]) < 0 else colour, _theme_colour("panel")))
		line.add_child(value_label)
	var footer := _make_label("Σ %d %s" % [total_value, unit], 16)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	footer.add_theme_color_override("font_color", _contrast_safe(Color.html(LogHighlight.COLOUR_LOSS if total_value < 0 else LogHighlight.COLOUR_NEUTRAL), _theme_colour("panel")))
	box.add_child(footer)

func _stats_grouped_charts() -> void:
	var totals := {}
	for peer_id_variant in player_order:
		var p := _stat_player(int(peer_id_variant))
		for key in p.keys():
			totals[key] = int(totals.get(key, 0)) + int(p[key])
	var gold := Color(0.85, 0.62, 0.08)
	var teal := Color(0.05, 0.55, 0.50)
	var red := Color(0.72, 0.16, 0.16)
	var blue := Color(0.20, 0.42, 0.78)
	_stats_bar_group("stats_group_points", "points", [
		[_tr("stats_cat_questions"), int(totals.get("points_questions", 0)), teal],
		[_tr("stats_cat_events"), int(totals.get("points_good_deeds_events", 0)), gold],
		[_tr("stats_cat_services"), int(totals.get("points_service_events", 0)), blue],
		[_tr("stats_cat_tithe"), int(totals.get("points_tithe", 0)), teal],
		[_tr("stats_cat_donations"), int(totals.get("points_donations", 0)), gold],
		[_tr("stats_cat_trials"), int(totals.get("points_trials", 0)), red],
		[_tr("stats_cat_performer"), int(totals.get("points_performer", 0)), blue],
	])
	_stats_bar_group("stats_group_money", "coin", [
		[_tr("stats_cat_business") + " +", int(totals.get("money_business_in", 0)), teal],
		[_tr("stats_cat_dividends"), int(totals.get("money_dividends_in", 0)), gold],
		[_tr("stats_cat_events") + " +", int(totals.get("money_events_in", 0)), blue],
		[_tr("stats_cat_start"), int(totals.get("money_start_in", 0)), teal],
		[_tr("stats_cat_business") + " −", absi(int(totals.get("money_business_out", 0))), red],
		[_tr("stats_cat_events") + " −", absi(int(totals.get("money_events_out", 0))), red],
		[_tr("stats_cat_tithe"), absi(int(totals.get("money_tithe_out", 0))), gold],
		[_tr("stats_cat_donations"), absi(int(totals.get("money_donations_out", 0))), gold],
		[_tr("stats_cat_shares_buy"), absi(int(totals.get("money_share_purchases_out", 0))), blue],
		[_tr("stats_cat_penalties"), absi(int(totals.get("money_losses_out", 0))), red],
		[_tr("stats_cat_relax"), absi(int(totals.get("money_relax_out", 0))), blue],
	])
	var ownership_rows: Array = []
	var activity_rows: Array = []
	for i in tiles.size():
		if str(tiles[i].get("type", "")) != "enterprise":
			continue
		var base := maxi(_enterprise_base_value(i), 1)
		var owned_pct := int(round(100.0 * float(_enterprise_owned_total(i)) / float(base)))
		ownership_rows.append(["%s · %s %d%%" % [_tile_name(i), _tr("stats_label_free"), 100 - owned_pct], owned_pct, gold])
		var e := _stat_enterprise(i)
		activity_rows.append([_tile_name(i), int(e.get("landings", 0)), blue])
	_stats_bar_group("stats_group_ownership", "briefcase", ownership_rows)
	_stats_bar_group("stats_group_activity", "stats", activity_rows)
	var penalty_rows: Array = []
	for i in tiles.size():
		if str(tiles[i].get("type", "")) != "loss":
			continue
		var t := _stat_tile(i)
		penalty_rows.append(["%s · %s %d" % [_tile_name(i), _tr("stats_cat_landings"), int(t.get("landings", 0))], int(t.get("paid_total", 0)), red])
	_stats_bar_group("stats_group_penalties", "shield", penalty_rows)


func _rebuild_stats_tabs() -> void:
	if stats_tabs_box == null:
		return
	suppress_themed_register = true
	for child in stats_tabs_box.get_children():
		stats_tabs_box.remove_child(child)
		child.free()
	stats_tab_buttons.clear()
	for tab_id in ["resources", "points", "money", "enterprises", "penalties", "details"]:
		var is_active: bool = tab_id == stats_tab
		# Без стрелки ▶: активная вкладка выделяется цветом/рамкой,
		# ширина кнопки от индикатора не меняется и ряд не сдвигается.
		var tab_icons := {"resources": "chart", "points": "angel", "money": "coin_stack", "enterprises": "business", "penalties": "shield", "details": "scroll"}
		var button := _make_button(_tr("stats_tab_" + tab_id), 15, is_active, str(tab_icons[tab_id]), _tr("tip_stats"))
		button.set_meta("stats_tab", true)
		button.toggle_mode = true
		button.set_pressed_no_signal(is_active)
		button.custom_minimum_size = Vector2(152, 44)  # читаемый шрифт/паддинг, на узком экране прокрутка
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_stretch_ratio = 1.0
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.visible = true
		button.modulate = Color(1, 1, 1, 1)
		var chosen: String = tab_id
		button.pressed.connect(func(): stats_tab = chosen; _open_stats_overlay())
		stats_tabs_box.add_child(button)
		stats_tab_buttons.append(button)
		_style_button(button)
	stats_tabs_box.visible = true
	stats_tabs_box.queue_sort()
	stats_tabs_box.queue_redraw()
	if stats_tabs_row != null:
		for b in stats_tab_buttons:
			if b.button_pressed:
				stats_tabs_row.refresh(b)
	suppress_themed_register = false


func _stats_enterprise_table() -> void:
	# v4.1 п.10: таблица предприятий — колонки параметров, бары в ячейках.
	if stats_tab != "enterprises":
		return
	var box := _plate(stats_chart_box)
	box.add_child(_icon_caption("briefcase", _tr("stats_tab_enterprises"), _tr("tip_stats"), 26.0, 19))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 5)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(grid)
	for head_key in ["stats_col_enterprise", "stats_col_owned", "stats_col_landings", "stats_col_dividends", "stats_col_profit"]:
		var head := _make_label(_tr(head_key), 15)
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(head)
	var max_landings := 1
	var max_dividends := 1
	var max_profit := 1
	for i in tiles.size():
		if str(tiles[i].get("type", "")) != "enterprise":
			continue
		var e0 := _stat_enterprise(i)
		max_landings = maxi(max_landings, int(e0.get("landings", 0)))
		max_dividends = maxi(max_dividends, int(e0.get("dividends_paid", 0)))
		max_profit = maxi(max_profit, absi(int(e0.get("business_profit", 0)) - int(e0.get("business_loss", 0))))
	for i in tiles.size():
		if str(tiles[i].get("type", "")) != "enterprise":
			continue
		var e := _stat_enterprise(i)
		var base := maxi(_enterprise_base_value(i), 1)
		var owned_pct := int(round(100.0 * float(_enterprise_owned_total(i)) / float(base)))
		var name_label := _make_label(_tile_name(i), 15)
		name_label.custom_minimum_size = Vector2(150, 0)
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		grid.add_child(name_label)
		for metric in [[owned_pct, 100, Color(0.85, 0.62, 0.08)], [int(e.get("landings", 0)), max_landings, Color(0.20, 0.42, 0.78)], [int(e.get("dividends_paid", 0)), max_dividends, Color(0.05, 0.55, 0.50)], [int(e.get("business_profit", 0)) - int(e.get("business_loss", 0)), max_profit, Color(0.72, 0.16, 0.16)]]:
			var cell := VBoxContainer.new()
			cell.add_theme_constant_override("separation", 1)
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var bar := _chart_bar(absi(int(metric[0])), int(metric[1]), metric[2])
			bar.custom_minimum_size = Vector2(90, 16)
			cell.add_child(bar)
			var value_label := _make_label(str(int(metric[0])) + ("%" if int(metric[1]) == 100 else ""), 14)
			value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			value_label.add_theme_color_override("font_color", _contrast_safe(Color.html(LogHighlight.COLOUR_LOSS) if int(metric[0]) < 0 else metric[2], _theme_colour("panel")))
			cell.add_child(value_label)
			grid.add_child(cell)


func _live_stats_signature_now() -> String:
	var sig := phase + "|" + str(current_index) + "|" + str(log_lines.size())
	for pid in player_order:
		if players.has(pid):
			var pp: Dictionary = players[pid]
			sig += "|%d:%d:%d:%d:%d:%s" % [int(pid), int(pp.get("money", 0)), int(pp.get("points", 0)), int(pp.get("laps", 0)), _share_value(int(pid)), str(pp.get("shares", {}))]
	sig += "|" + str(stats.get("questions", 0)) + ":" + str(stats.get("business", 0)) + ":" + str(stats.get("dividends", 0)) + ":" + str(stats.get("donations", 0))
	return sig


func _refresh_live_statistics() -> void:
	# v4.3: открытая статистика/таблица обновляется после значимого
	# события (деньги/мудрость/акции/круги/журнал изменились).
	var stats_open := stats_overlay != null and stats_overlay.visible
	var chart_open := chart_overlay != null and chart_overlay.visible
	if not stats_open and not chart_open:
		return
	var sig := _live_stats_signature_now()
	if sig == _live_stats_signature:
		return
	_live_stats_signature = sig
	if stats_open:
		_open_stats_overlay()
	if chart_open:
		_open_chart_overlay()


func _open_stats_overlay() -> void:
	_logger().info("UI", "open _open_stats_overlay")
	_write_breadcrumb("open_stats")
	_layout_stats_overlay()
	if stats_title_label != null:
		stats_title_label.text = _bidi(_tr("stats_title"))
	_rebuild_stats_tabs()
	if stats_tab == "resources":
		_rebuild_stats_chart()
	elif stats_chart_box != null:
		for child in stats_chart_box.get_children():
			child.queue_free()
	_stats_grouped_charts()
	_stats_enterprise_table()
	if stats_body != null:
		stats_body.visible = stats_tab == "details"
		_set_parameter_text(stats_body, _statistics_text(true) if stats_tab == "details" else "", true)
	stats_overlay.visible = true
	_live_stats_signature = _live_stats_signature_now()
	_raise_overlay(stats_overlay)
	if stats_tabs_box != null:
		stats_tabs_box.queue_sort()
		stats_tabs_box.queue_redraw()


func _bbcode_escape(text: String) -> String:
	return LogHighlight.bbcode_escape(text)


func _bbcode_bold_colour(text: String, colour: String) -> String:
	return LogHighlight.bbcode_bold_colour(text, colour)


func _player_link(peer_id: int, text: String) -> String:
	# Journal highlight only (no clickable [url], which stays deferred):
	# the player's own token colour, adjusted for theme contrast.
	var colour := _highlight_colour("neutral", _theme_colour("panel"))
	if players.has(peer_id):
		colour = "#" + _contrast_safe(_player_colour(int(players[peer_id].get("colour_index", 0))), _theme_colour("panel")).to_html(false)
	return _bbcode_bold_colour(text, colour)


func _tile_link(tile_index: int, text: String) -> String:
	var colour := _highlight_colour("spiritual", _theme_colour("panel"))
	if tile_index >= 0 and tile_index < tiles.size() and str(tiles[tile_index].get("type", "")) == "enterprise":
		colour = _highlight_colour("enterprise", _theme_colour("panel"))
	return _bbcode_bold_colour(text, colour)


func _highlight_log_numbers(text: String) -> String:
	return LogHighlight.highlight_log_numbers(text, _theme_colour("panel"))


func _on_link_meta(meta: Variant) -> void:
	# Кликабельные имена игроков и предприятий (v1.15) в журнале и
	# статистике открывают карточку игрока/клетки.
	var parts := str(meta).split(":")
	if parts.size() != 2:
		return
	if parts[0] == "player" and players.has(int(parts[1])):
		_show_player_popup(int(parts[1]))
	elif parts[0] == "tile" and int(parts[1]) >= 0 and int(parts[1]) < tiles.size():
		_show_tile_popup(int(parts[1]))


func _collect_link_refs(value: Variant, refs: Dictionary) -> void:
	if value is Dictionary:
		if value.has("player"):
			refs["player:%d" % int(value["player"])] = true
		if value.has("tile"):
			refs["tile:%d" % int(value["tile"])] = true
		for v in value.values():
			_collect_link_refs(v, refs)
	elif value is Array:
		for v in value:
			_collect_link_refs(v, refs)


func _rebuild_link_buttons(box: HFlowContainer, refs: Dictionary, cap: int) -> void:
	if box == null:
		return
	for child in box.get_children():
		child.queue_free()
	var keys: Array = refs.keys()
	keys.sort()
	var shown := 0
	for key in keys:
		if shown >= cap:
			break
		var parts := str(key).split(":")
		if parts.size() != 2:
			continue
		var label := ""
		if parts[0] == "player" and players.has(int(parts[1])):
			label = _display_name(int(parts[1]))
		elif parts[0] == "tile" and int(parts[1]) >= 0 and int(parts[1]) < tiles.size():
			label = _tile_name(int(parts[1]))
		else:
			continue
		var b := _make_button(label, 15, false, "info", _tr("tip_long_press"))
		b.custom_minimum_size = Vector2(0, 38)
		var meta := str(key)
		b.pressed.connect(func(): _on_link_meta(meta))
		box.add_child(b)
		shown += 1


func _build_turn_card_overlay() -> void:
	# п.42: карточка итога хода — всё, что произошло за ход бота/
	# противника (и свой), листание между ходами, «Дальше» закрывает.
	turn_card_overlay = _build_overlay(Vector2(760, 600), true)
	var outer := _overlay_vbox(turn_card_overlay)
	turn_card_title = _overlay_header(turn_card_overlay, outer, "", 28, "table")
	turn_card_icon = turn_card_title.get_meta("header_icon") as TileIcon
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	outer.add_child(header)
	turn_card_prev_button = _make_button("", 26, false, "prev", _tr("tip_turn_card"))
	turn_card_prev_button.custom_minimum_size = Vector2(64, 48)
	turn_card_prev_button.pressed.connect(func(): _turn_card_page(-1))
	header.add_child(turn_card_prev_button)
	turn_card_counter_label = _make_label("", 19)
	turn_card_counter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	turn_card_counter_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(turn_card_counter_label)
	turn_card_next_button = _make_button("", 26, false, "next", _tr("tip_turn_card"))
	turn_card_next_button.custom_minimum_size = Vector2(64, 48)
	turn_card_next_button.pressed.connect(func(): _turn_card_page(1))
	header.add_child(turn_card_next_button)
	var scroll_box := _overlay_scroll(outer)
	turn_card_body = _make_label("", 20)
	scroll_box.add_child(turn_card_body)
	var next_button := _make_button(_tr("short_next"), 22, true, "next", _tr("tip_turn_card"))
	next_button.custom_minimum_size = Vector2(0, 56)
	next_button.pressed.connect(_close_turn_card)
	outer.add_child(next_button)


func _turn_card_page(delta: int) -> void:
	if turn_cards.is_empty():
		return
	_turn_card_index = clampi(_turn_card_index + delta, 0, turn_cards.size() - 1)
	_refresh_turn_card()


func _refresh_turn_card() -> void:
	if turn_card_overlay == null or turn_cards.is_empty():
		return
	_turn_card_index = clampi(_turn_card_index, 0, turn_cards.size() - 1)
	var card: Dictionary = turn_cards[_turn_card_index]
	turn_card_title.text = _bidi(_tr("turn_card_title") % _display_name(int(card.get("player", -1))))
	turn_card_counter_label.text = _bidi(_tr("turn_card_counter") % [_turn_card_index + 1, turn_cards.size(), int(card.get("lap", 1))])
	# п.45: карточка хода — последнее событие сверху.
	# п.46: шапка-пиктограмма: обман — чёрт, доброе дело — ангел.
	var card_entries: Array = card.get("entries", [])
	var lines: Array[String] = []
	for i in range(card_entries.size() - 1, -1, -1):
		lines.append("• " + _render_log_entry(card_entries[i], language, false))
	if turn_card_icon != null:
		var mood := "table"
		for entry in card_entries:
			var ekey := str(entry.get("key", "")) if entry is Dictionary else ""
			if ekey == "trial_cheat":
				mood = "devil"
			elif mood == "table" and ekey in ["trial_withstand", "answer_correct", "tithe_paid", "donation"] or ekey.begins_with("event_"):
				mood = "angel"
		turn_card_icon.set_icon(mood, _theme_colour("accent"))
	turn_card_body.text = _bidi("\n".join(lines) if not lines.is_empty() else _tr("turn_card_empty"))
	turn_card_prev_button.disabled = _turn_card_index <= 0
	turn_card_next_button.disabled = _turn_card_index >= turn_cards.size() - 1


func _open_turn_card(card_id: int) -> void:
	for i in turn_cards.size():
		if int(turn_cards[i].get("id", -1)) == card_id:
			_turn_card_index = i
			break
	_hide_tooltip()
	_refresh_turn_card()
	turn_card_overlay.visible = true
	_raise_overlay(turn_card_overlay)
	_turn_card_seen_id = maxi(_turn_card_seen_id, card_id)
	if not auto_end_turn or _manual_close_only():
		return  # ручной режим/тест: только явная кнопка закрывает карточку
	# Авторежим: карточка сама закрывается, если игрок её не листает.
	var generation := card_id
	get_tree().create_timer(3.5).timeout.connect(func():
		if not test_run_active and turn_card_overlay != null and turn_card_overlay.visible and _turn_card_index >= 0 and _turn_card_index < turn_cards.size() and int(turn_cards[_turn_card_index].get("id", -1)) == generation:
			_close_turn_card())


func _close_turn_card() -> void:
	# «Дальше»: закрыть эту карточку и показать следующую из очереди.
	if turn_card_overlay != null:
		turn_card_overlay.visible = false
	_maybe_show_queued_turn_card()


func _dismiss_turn_cards() -> void:
	# п.8: кнопка «Закрыть» (крестик/затемнение) закрывает карточки
	# совсем: очередь сбрасывается, все карточки помечены виденными.
	# В тестовом прогоне карточки больше не всплывают до конца прогона
	# (раньше крестик открывал следующую карточку и выглядел сломанным).
	if turn_card_overlay != null:
		turn_card_overlay.visible = false
	_turn_card_queue.clear()
	for card in turn_cards:
		_turn_card_seen_id = maxi(_turn_card_seen_id, int(card.get("id", -1)))
	if test_run_active:
		_turn_card_muted_test = true


func _queue_new_turn_cards() -> void:
	# Локально: новые завершённые ходы встают в очередь показа.
	if _turn_card_muted_test and test_run_active:
		for card in turn_cards:
			_turn_card_seen_id = maxi(_turn_card_seen_id, int(card.get("id", -1)))
		return
	for card in turn_cards:
		var card_id := int(card.get("id", -1))
		if card_id > _turn_card_seen_id and card_id not in _turn_card_queue:
			_turn_card_queue.append(card_id)


func _maybe_show_queued_turn_card() -> void:
	if turn_card_overlay == null or turn_card_overlay.visible or _turn_card_queue.is_empty():
		return
	if not test_run_active:
		_turn_card_muted_test = false
	if phase not in ["playing", "finished"] or test_run_active or sim_fast or test_mode != "":
		return
	# Не перекрываем собственное обязательное решение игрока.
	if _pending_actor() == _my_id() and str(pending.get("kind", "")) != "":
		return
	for overlay in [popup_overlay, question_overlay, buy_overlay, settings_overlay, rules_overlay, trade_overlay, donate_overlay, ability_overlay, chart_overlay, journal_overlay, stats_overlay]:
		if overlay != null and overlay.visible:
			return
	var card_id := int(_turn_card_queue.pop_front())
	_open_turn_card(card_id)



# ------------------------------------------------------------------ п.8/10: сохранение и загрузка партии

func _save_slot_path(slot: int) -> String:
	# slot 0 = автосохранение, 1..3 = ручные слоты.
	return "user://save_autosave.json" if slot <= 0 else "user://save_slot_%d.json" % slot


func _save_game_data() -> Dictionary:
	# Полное хост-авторитетное состояние + хост-поля, которых нет в
	# sync_state (колоды вопросов, счётчики, собираемая карточка хода).
	return {
		"save_version": 1,
		"game_version": GAME_VERSION,
		"saved_at": int(Time.get_unix_time_from_system()),
		"local_id": _my_id(),
		"is_bot_game": is_bot_game,
		"state": _make_state(),
		"host": {
			"question_decks": question_decks.duplicate(true),
			"question_counter": question_counter,
			"turn_card_counter": turn_card_counter,
			"trade_offer_counter": trade_offer_counter,
			"narration_counter": narration_counter,
			"current_turn_card": _current_turn_card.duplicate(true),
		},
	}


func _save_game_to_slot(slot: int) -> bool:
	if phase not in ["playing", "finished"] or player_order.is_empty():
		return false
	if not is_host and not is_bot_game:
		return false  # сохраняет только хост (состояние авторитетно у него)
	var f := FileAccess.open(_save_slot_path(slot), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(_save_game_data()))
	f.close()
	return true


func _autosave_game() -> void:
	if sim_fast or test_mode != "" or test_run_active:
		return
	if phase == "playing" and (is_host or is_bot_game):
		_save_game_to_slot(0)


func _read_save_slot(slot: int) -> Dictionary:
	var path := _save_slot_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {}


func _remap_refs_in_value(value: Variant, id_map: Dictionary) -> Variant:
	return SaveRefs.remap_refs_in_value(value, id_map)


func _load_game_from_slot(slot: int) -> bool:
	var data := _read_save_slot(slot)
	if data.is_empty() or not (data.get("state", {}) is Dictionary):
		return false
	var state: Dictionary = (data["state"] as Dictionary).duplicate(true)
	var saved_players: Array = state.get("players", [])
	if saved_players.is_empty():
		return false
	# Локальный игрок сохранённой партии становится игроком 1; все
	# остальные люди недоступны при загрузке — их заменяют боты (п.8),
	# имена/роли/состояние сохраняются.
	var saved_local := int(data.get("local_id", 1))
	var id_map := {}
	var next_bot_id := 1001
	var used_ids := {}
	for entry_variant in saved_players:
		var entry: Dictionary = entry_variant
		var old_id := int(entry.get("id", 0))
		if old_id == saved_local and not bool(entry.get("is_bot", false)):
			id_map[old_id] = 1
		elif bool(entry.get("is_bot", false)) and old_id != 1:
			id_map[old_id] = old_id
		else:
			while used_ids.has(next_bot_id) or next_bot_id == 1:
				next_bot_id += 1
			id_map[old_id] = next_bot_id
			next_bot_id += 1
		used_ids[int(id_map[old_id])] = true
	if not id_map.values().has(1):
		# Локальный игрок не нашёлся (чужой сейв): первый человек — мы.
		for entry_variant in saved_players:
			var entry: Dictionary = entry_variant
			if not bool(entry.get("is_bot", false)):
				id_map[int(entry.get("id", 0))] = 1
				break
	for entry_variant in saved_players:
		var entry: Dictionary = entry_variant
		var old_id := int(entry.get("id", 0))
		var new_id := int(id_map.get(old_id, old_id))
		entry["id"] = new_id
		entry["is_bot"] = new_id != 1
		entry["left"] = false
		var employer := int(entry.get("employer", 0))
		if employer > 0 and id_map.has(employer):
			entry["employer"] = int(id_map[employer])
	state["players"] = saved_players
	var pending_state: Dictionary = state.get("pending", {})
	for key in ["actor", "proposer", "recipient", "worker", "employer"]:
		if pending_state.has(key) and id_map.has(int(pending_state[key])):
			pending_state[key] = int(id_map[int(pending_state[key])])
	state["pending"] = pending_state
	for offer_variant in state.get("trade_offers", []):
		var offer: Dictionary = offer_variant
		for key in ["proposer", "recipient"]:
			if offer.has(key) and id_map.has(int(offer[key])):
				offer[key] = int(id_map[int(offer[key])])
	for card_variant in state.get("turn_cards", []):
		var card: Dictionary = card_variant
		if id_map.has(int(card.get("player", -1))):
			card["player"] = int(id_map[int(card["player"])])
		card["entries"] = _remap_refs_in_value(card.get("entries", []), id_map)
	state["log"] = _remap_refs_in_value(state.get("log", []), id_map)
	state["narration_events"] = _remap_refs_in_value(state.get("narration_events", []), id_map)
	for entry_variant in state.get("standings", []):
		var entry: Dictionary = entry_variant
		if id_map.has(int(entry.get("id", -1))):
			entry["id"] = int(id_map[int(entry["id"])])
			entry["is_bot"] = int(entry["id"]) != 1
	var stats_players: Dictionary = (state.get("game_stats", {}) as Dictionary).get("players", {})
	var remapped_stats := {}
	for key in stats_players.keys():
		remapped_stats[str(int(id_map.get(int(key), int(key))))] = stats_players[key]
	if state.has("game_stats"):
		(state["game_stats"] as Dictionary)["players"] = remapped_stats
	# Загрузка — локальная партия против ботов: сеть закрываем.
	bot_generation += 1
	bot_turn_running = false
	test_run_generation += 1
	test_run_active = false
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	is_host = true
	is_connected = false
	is_connecting = false
	is_bot_game = true
	host_identity_tokens.clear()
	disconnected_identities.clear()
	standings_shown = false
	shown_question_key = ""
	_turn_card_queue.clear()
	_turn_card_seen_id = 0
	_turn_card_index = -1
	displayed_pos.clear()
	anim_queues.clear()
	sync_state(state)
	# JSON превращает числа в float: приводим ключевые поля игроков к int.
	for peer_id in player_order:
		for field in ["money", "points", "position", "laps", "colour_index", "employer", "contract_laps_left", "skills_claimed", "skill_choices_queued", "professions_claimed", "profession_choices_queued", "lap_net_profit", "peak_points", "peak_shares"]:
			if players[peer_id].has(field):
				players[peer_id][field] = int(players[peer_id][field])
		displayed_pos[peer_id] = int(players[peer_id].get("position", 0))
	var host_data: Dictionary = data.get("host", {})
	question_decks = (host_data.get("question_decks", {}) as Dictionary).duplicate(true)
	for confession in question_decks.keys():
		var deck: Array = []
		for q in question_decks[confession]:
			deck.append(int(q))
		question_decks[confession] = deck
	question_counter = int(host_data.get("question_counter", 0))
	turn_card_counter = int(host_data.get("turn_card_counter", turn_cards.size()))
	trade_offer_counter = int(host_data.get("trade_offer_counter", 0))
	narration_counter = int(host_data.get("narration_counter", 0))
	_current_turn_card = _remap_refs_in_value(host_data.get("current_turn_card", {}), id_map)
	if _current_turn_card.has("player") and id_map.has(int(_current_turn_card["player"])):
		_current_turn_card["player"] = int(id_map[int(_current_turn_card["player"])])
	_turn_card_seen_id = turn_card_counter
	_hide_blocking_overlays()
	_log_key("game_loaded", [])
	_refresh_ui()
	_maybe_run_bot_turn()
	return true


func _build_save_overlay() -> void:
	# п.8/10: слоты сохранения/загрузки одной тематической группой.
	save_overlay = _build_overlay(Vector2(760, 560), true)
	var outer := _overlay_vbox(save_overlay)
	_overlay_header(save_overlay, outer, _tr("save_title"), 28, "save")
	save_box = _overlay_scroll(outer)
	var close_button := _make_button(_tr("short_close"), 20, true, "close", _tr("tip_close"))
	close_button.pressed.connect(func(): _close_overlay(save_overlay))
	outer.add_child(close_button)


func _open_save_overlay() -> void:
	_logger().info("UI", "open _open_save_overlay")
	_refresh_save_overlay()
	save_overlay.visible = true
	_raise_overlay(save_overlay)


func _refresh_save_overlay() -> void:
	if save_box == null:
		return
	suppress_themed_register = true
	for child in save_box.get_children():
		child.queue_free()
	var can_save := phase in ["playing", "finished"] and (is_host or is_bot_game)
	for slot in [0, 1, 2, 3]:
		var data := _read_save_slot(slot)
		var plate_box := _plate(save_box)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		plate_box.add_child(row)
		row.add_child(_make_icon("save" if slot > 0 else "refresh", 36.0, _tr("tip_save")))
		var title := _tr("save_autosave") if slot == 0 else _tr("save_slot") % slot
		var info := _tr("save_empty")
		if not data.is_empty():
			var state: Dictionary = data.get("state", {})
			var saved_players: Array = state.get("players", [])
			var lap_now := 1
			if not saved_players.is_empty():
				lap_now = int((saved_players[0] as Dictionary).get("laps", 0)) + 1
			var when := Time.get_datetime_string_from_unix_time(int(data.get("saved_at", 0)), true).replace("T", " ").substr(0, 16)
			info = _tr("save_info") % [when, lap_now, int(state.get("total_laps", 10)), saved_players.size()]
		var label := _make_label(_bidi("%s\n%s" % [title, info]), 19)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		if slot > 0:
			var save_button := _make_button(_tr("short_save"), 19, false, "save", _tr("tip_save"))
			save_button.custom_minimum_size = Vector2(200, 56)
			save_button.disabled = not can_save
			save_button.pressed.connect(_on_save_slot_pressed.bind(slot))
			row.add_child(save_button)
		var load_button := _make_button(_tr("short_load"), 19, true, "load", _tr("tip_load"))
		load_button.custom_minimum_size = Vector2(200, 56)
		load_button.disabled = data.is_empty()
		load_button.pressed.connect(_on_load_slot_pressed.bind(slot))
		row.add_child(load_button)
	suppress_themed_register = false


func _on_save_slot_pressed(slot: int) -> void:
	_set_status(_tr("save_done") if _save_game_to_slot(slot) else _tr("save_failed"))
	_refresh_save_overlay()


func _on_load_slot_pressed(slot: int) -> void:
	if _load_game_from_slot(slot):
		save_overlay.visible = false
		_set_status(_tr("load_done"))
	else:
		_set_status(_tr("save_failed"))
		_refresh_save_overlay()


func _refresh_centre_card(current_id: int) -> void:
	# п.9: шапка центральной карточки — клетка текущего игрока (или
	# клетка ожидаемого решения), цвет по типу клетки.
	if centre_card_header == null or centre_card_label == null:
		return
	var tile_index := -1
	if pending.has("tile"):
		tile_index = int(pending.get("tile", -1))
	elif current_id > 0 and players.has(current_id):
		tile_index = int(players[current_id].get("position", 0))
	if tile_index < 0 or tile_index >= tiles.size():
		centre_card_header.visible = false
		centre_card_label.text = ""
		return
	centre_card_header.visible = false  # tile info lives on the single centre card
	var tile: Dictionary = tiles[tile_index]
	var header_colour := _tile_type_colour(tile)
	centre_card_header.add_theme_stylebox_override("panel", _plaque_style())
	if centre_card_icon != null:
		centre_card_icon.set_icon(str(tile.get("icon", "mitzvah")), _readable_on(header_colour))
	centre_card_label.text = _bidi(_tr("centre_card_tile") % _tile_name(tile_index))
	if centre_tile_info_label != null:
		var price_text := ""
		if str(tile.get("type", "")) == "enterprise":
			price_text = " · " + ConceptRules.format_money(_enterprise_base_value(tile_index))
		centre_tile_info_label.add_theme_color_override("font_color", _readable_on(_theme_colour("tile")))
		centre_tile_info_label.text = _bidi(_tile_name(tile_index) + price_text)
	centre_card_label.add_theme_color_override("font_color", _readable_on(_theme_colour("tile")))
	if centre_card_plate != null:
		centre_card_plate.add_theme_stylebox_override("panel", _centre_panel_card_style(_theme_colour("tile"), _theme_colour("accent2")))
	if action_warning_label != null:
		action_warning_label.add_theme_color_override("font_color", _contrast_safe(Color.html(LogHighlight.COLOUR_LOSS), _theme_colour("tile")))
	if action_title != null and str(pending.get("kind", "")) not in ["action", "action_roll"]:
		var detail_text := _tile_detail_text(tile_index)
		action_title.text = _bidi(_tile_name(tile_index) + ("\n" + detail_text if detail_text != "" else ""))
		action_title.add_theme_color_override("font_color", _contrast_safe(_theme_colour("text"), _theme_colour("tile")))


func _build_journal_overlay() -> void:
	# п.38: полный журнал отдельным окном, страницы по кругам (стрелки и
	# свайп). BBCode is colour/bold highlighting only, without hyperlinks.
	journal_overlay = _build_overlay(Vector2(880, 620), true)
	var outer := _overlay_vbox(journal_overlay)
	_overlay_header(journal_overlay, outer, _tr("tab_log"), 30, "table")
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	outer.add_child(header)
	log_prev_button = _make_button("", 26, false, "prev", _tr("tip_back"))
	log_prev_button.custom_minimum_size = Vector2(64, 46)
	log_prev_button.pressed.connect(_on_log_page_pressed.bind(-1))
	header.add_child(log_prev_button)
	log_page_label = _make_label(_tr("log_lap") % [1, 1], 20)
	log_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	log_page_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	log_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(log_page_label)
	log_next_button = _make_button("", 26, false, "next", _tr("tip_back"))
	log_next_button.custom_minimum_size = Vector2(64, 46)
	log_next_button.pressed.connect(_on_log_page_pressed.bind(1))
	header.add_child(log_next_button)
	log_top_button = _make_button("", 22, false, "up", _tr("log_scroll_top"))
	log_top_button.custom_minimum_size = Vector2(44, 44)
	log_top_button.tooltip_text = _tr("log_scroll_top")
	log_top_button.pressed.connect(_on_log_scroll_top_pressed)
	header.add_child(log_top_button)
	log_bottom_button = _make_button("", 22, false, "down", _tr("log_scroll_bottom"))
	log_bottom_button.custom_minimum_size = Vector2(44, 44)
	log_bottom_button.tooltip_text = _tr("log_scroll_bottom")
	log_bottom_button.pressed.connect(_on_log_scroll_bottom_pressed)
	header.add_child(log_bottom_button)
	var filters := HBoxContainer.new()
	filters.name = "JournalFilters"
	filters.add_theme_constant_override("separation", 8)
	outer.add_child(filters)
	log_player_filter = _make_option([], 17, "player")
	log_player_filter.name = "JournalPlayerFilter"
	log_player_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_player_filter.custom_minimum_size = Vector2(0, 44)
	log_player_filter.item_selected.connect(_on_log_player_filter_selected)
	filters.add_child(log_player_filter)
	log_tile_type_filter = _make_option([], 17, "table")
	log_tile_type_filter.name = "JournalTileTypeFilter"
	log_tile_type_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_tile_type_filter.custom_minimum_size = Vector2(0, 44)
	log_tile_type_filter.item_selected.connect(_on_log_tile_type_filter_selected)
	filters.add_child(log_tile_type_filter)
	log_view = RichTextLabel.new()
	log_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_view.scroll_following = true
	log_view.selection_enabled = false
	# Safe BBCode: [b]/[color] highlights only; no [url] links (v1.15 suspect).
	log_view.bbcode_enabled = true
	log_view.fit_content = false
	log_view.scroll_active = true
	log_view.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_view.add_theme_font_size_override("normal_font_size", 18)
	log_view.add_theme_font_size_override("bold_font_size", 18)
	log_view.gui_input.connect(_on_log_gui_input)
	log_view.get_v_scroll_bar().value_changed.connect(_on_log_scroll_value_changed)
	outer.add_child(log_view)
	var close_button := _make_button(_tr("short_close"), 21, true, "close", _tr("tip_close"))
	close_button.pressed.connect(func(): journal_overlay.visible = false)
	outer.add_child(close_button)


func _set_log_scroll(value: float) -> void:
	if log_view == null:
		return
	_log_programmatic_scroll = true
	log_view.get_v_scroll_bar().value = value
	_log_last_scroll_value = log_view.get_v_scroll_bar().value
	_log_programmatic_scroll = false


func _on_log_scroll_top_pressed() -> void:
	_log_bottom_follow = false
	log_follow_latest = false  # читаем с начала, автопрокрутка на паузе
	_set_log_scroll(0.0)
	_refresh_log()


func _on_log_scroll_bottom_pressed() -> void:
	_log_bottom_follow = true
	log_follow_latest = true  # снова следим за новыми записями
	_refresh_log()
	var bar := log_view.get_v_scroll_bar()
	_set_log_scroll(bar.max_value)


func _on_log_scroll_value_changed(value: float) -> void:
	if _log_programmatic_scroll or log_view == null:
		_log_last_scroll_value = value
		return
	var bar := log_view.get_v_scroll_bar()
	if value < _log_last_scroll_value - 1.0:
		_log_bottom_follow = false
		log_follow_latest = false  # ручная прокрутка вверх — пауза
	elif value >= bar.max_value - bar.page - 2.0 and bar.max_value > bar.page:
		log_follow_latest = true  # дошли до конца — снова следим
	_log_last_scroll_value = value


func _refresh_journal_filters() -> void:
	if log_player_filter == null or log_tile_type_filter == null:
		return
	log_player_filter.clear()
	log_player_filter.add_item(_bidi(_tr("filter_all_players")), -1)
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		if players.has(peer_id):
			log_player_filter.add_item(_bidi(_display_name(peer_id)), peer_id)
	for i in log_player_filter.item_count:
		if log_player_filter.get_item_id(i) == log_filter_player_id:
			log_player_filter.select(i)
			break
	log_tile_type_filter.clear()
	var type_ids := ["all", "enterprise", "loss", "spiritual"]
	for i in type_ids.size():
		log_tile_type_filter.add_item(_bidi(_tr("log_filter_tile_" + str(type_ids[i]))), i)
		if str(type_ids[i]) == log_filter_tile_type:
			log_tile_type_filter.select(i)


func _on_log_player_filter_selected(index: int) -> void:
	log_filter_player_id = log_player_filter.get_item_id(index)
	_log_signature = ""
	_refresh_log()


func _on_log_tile_type_filter_selected(index: int) -> void:
	log_filter_tile_type = ["all", "enterprise", "loss", "spiritual"][clampi(index, 0, 3)]
	_log_signature = ""
	_refresh_log()


func _log_entry_refs(value: Variant, player_ids: Dictionary, tile_ids: Dictionary) -> void:
	if value is Dictionary:
		if value.has("player"):
			player_ids[int(value["player"])] = true
		if value.has("employer") and int(value["employer"]) > 0:
			player_ids[int(value["employer"])] = true
		if value.has("tile"):
			tile_ids[int(value["tile"])] = true
		if value.has("service_event"):
			tile_ids[int(value["service_event"])] = true
		for nested in value.values():
			_log_entry_refs(nested, player_ids, tile_ids)
	elif value is Array:
		for nested in value:
			_log_entry_refs(nested, player_ids, tile_ids)


func _log_entry_matches_filters(entry: Dictionary) -> bool:
	if log_filter_player_id < 0 and log_filter_tile_type == "all":
		return true
	var player_ids := {}
	var tile_ids := {}
	_log_entry_refs(entry.get("args", []), player_ids, tile_ids)
	if log_filter_player_id >= 0 and not player_ids.has(log_filter_player_id):
		return false
	if log_filter_tile_type != "all":
		var matched := false
		for tile_id_variant in tile_ids.keys():
			var tile_id := int(tile_id_variant)
			if tile_id < 0 or tile_id >= tiles.size():
				continue
			var tile_type := str(tiles[tile_id].get("type", ""))
			if log_filter_tile_type == "spiritual":
				matched = matched or tile_type in ["mitzvah", "start"]
			else:
				matched = matched or tile_type == log_filter_tile_type
		if not matched:
			return false
	return true


func _open_journal_overlay() -> void:
	_logger().info("UI", "open _open_journal_overlay")
	_log_bottom_follow = false
	log_follow_latest = true
	_log_signature = ""
	_refresh_journal_filters()
	_refresh_log()
	journal_overlay.visible = true
	_raise_overlay(journal_overlay)
	call_deferred("_scroll_log_to_top")


func _build_chart_overlay() -> void:
	chart_overlay = _build_overlay(Vector2(920, 660), true)
	var outer := _overlay_vbox(chart_overlay)
	_overlay_header(chart_overlay, outer, _tr("chart_title"), 30, "trophy")
	var hint := _make_label(_tr("chart_hint"), 17)
	outer.add_child(hint)
	chart_box = _overlay_scroll(outer)
	chart_box.custom_minimum_size = Vector2(0, 0)
	var close_button := _make_button(_tr("short_close"), 21, true, "close", _tr("tip_close"))
	close_button.pressed.connect(func(): chart_overlay.visible = false)
	outer.add_child(close_button)


func _standings_chart_data() -> Array:
	# Данные рейтинга (v1.15): сортировка по очкам заповедей, при
	# равенстве — деньги + стоимость акций.
	var data: Array = []
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		if not players.has(peer_id):
			continue
		data.append({
			"id": peer_id,
			"name": _display_name(peer_id),
			"money": int(players[peer_id].get("money", 0)),
			"shares": _share_value(peer_id),
			"points": int(players[peer_id].get("points", 0)),
			"colour_index": int(players[peer_id].get("colour_index", 0)),
		})
	data.sort_custom(func(a, b):
		if int(a["points"]) != int(b["points"]):
			return int(a["points"]) > int(b["points"])
		return int(a["money"]) + int(a["shares"]) > int(b["money"]) + int(b["shares"]))
	return data


func _chart_bar(value: int, max_value: int, colour: Color, stats_style: bool = false) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = maxi(max_value, 1)
	bar.value = clampi(value, 0, maxi(max_value, 1))
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(300, 24)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bg := StyleBoxFlat.new()
	bg.bg_color = _theme_colour("secondary") if stats_style else _theme_colour("panel").darkened(0.15)
	bg.set_corner_radius_all(8 if stats_style else 6)
	var fill := StyleBoxFlat.new()
	fill.bg_color = _theme_colour("accent2") if stats_style else colour
	fill.set_corner_radius_all(8 if stats_style else 6)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _open_chart_overlay() -> void:
	_logger().info("UI", "open _open_chart_overlay")
	_write_breadcrumb("open_standings")
	if chart_box == null:
		return
	for child in chart_box.get_children():
		child.queue_free()
	var data := _standings_chart_data()
	var max_money := 1
	var max_shares := 1
	var max_points := 1
	for entry in data:
		max_money = maxi(max_money, int(entry["money"]))
		max_shares = maxi(max_shares, int(entry["shares"]))
		max_points = maxi(max_points, int(entry["points"]))
	for i in data.size():
		var entry: Dictionary = data[i]
		var colour := _player_colour(int(entry["colour_index"]))
		var plate_box := _plate(chart_box)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 10)
		plate_box.add_child(head)
		var chip := ColorRect.new()
		chip.color = colour
		chip.custom_minimum_size = Vector2(30, 34)
		head.add_child(chip)
		var name_button := _make_button("%d. %s" % [i + 1, str(entry["name"])], 21, false, "person", _tr("tip_long_press"))
		name_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var pid := int(entry["id"])
		name_button.pressed.connect(func(): _show_player_popup(pid))
		head.add_child(name_button)
		for metric in [["coin", int(entry["money"]), max_money, colour, "tip_money"], ["shares", int(entry["shares"]), max_shares, colour.lightened(0.25), "tip_shares"], ["points", int(entry["points"]), max_points, _theme_colour("accent"), "tip_points"]]:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			plate_box.add_child(row)
			row.add_child(_make_icon(str(metric[0]), 28.0, _tr(str(metric[4]))))
			var caption := _make_label(str(int(metric[1])), 18)
			caption.custom_minimum_size = Vector2(90, 0)
			caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(caption)
			row.add_child(_chart_bar(int(metric[1]), int(metric[2]), metric[3]))
	chart_overlay.visible = true
	_raise_overlay(chart_overlay)


func _buy_badge() -> Label:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _panel_style(_theme_colour("secondary"), _theme_colour("border"), 1, 8))
	var label := _make_label("", 16)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	panel.add_child(label)
	buy_badge_labels.append(label)
	return label


func _build_buy_overlay() -> void:
	# Переговоры: одна строка заголовка, бейджи, селектор процента,
	# сводка и крупная CTA. Окно на modal layer поверх карточки/HUD.
	buy_overlay = _build_overlay(Vector2(820, 620), false)
	var outer := _overlay_vbox(buy_overlay)
	buy_title = _overlay_header(buy_overlay, outer, "", 24, "shares")
	buy_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	buy_title.clip_text = true
	buy_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	buy_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vbox := _overlay_scroll(outer)
	vbox.add_theme_constant_override("separation", 10)
	var badges := HBoxContainer.new()
	badges.name = "NegotiationBadges"
	badges.add_theme_constant_override("separation", 8)
	vbox.add_child(badges)
	buy_badge_labels.clear()
	for badge_i in 4:
		var badge := _buy_badge()
		badges.add_child(badge.get_parent())
	buy_note = _make_label("", 17)
	buy_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(buy_note)
	var selector := _plate(vbox)
	selector.add_child(_icon_caption("shares", _tr("buy_percent_selector"), _tr("tip_shares"), 26.0, 18))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	selector.add_child(row)
	for delta in [-5, -1, 1, 5]:
		var step := _make_button(("%s%d%%" % ["+" if delta > 0 else "−", absi(delta)]), 20, false, "shares", _tr("tip_shares"))
		step.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		step.custom_minimum_size = Vector2(0, 52)
		step.pressed.connect(_buy_adjust.bind(delta))
		row.add_child(step)
		if delta == -1:
			buy_amount_label = _make_label("0%", 30)
			buy_amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			buy_amount_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			buy_amount_label.custom_minimum_size = Vector2(170, 54)
			buy_amount_label.add_theme_color_override("font_color", _contrast_safe(Color.html(LogHighlight.COLOUR_ENTERPRISE), _theme_colour("panel")))
			row.add_child(buy_amount_label)
	buy_percent_slider = HSlider.new()
	buy_percent_slider.name = "NegotiationPercentSlider"
	buy_percent_slider.min_value = 0
	buy_percent_slider.max_value = 33
	buy_percent_slider.step = 1
	buy_percent_slider.custom_minimum_size = Vector2(0, 44)
	buy_percent_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_percent_slider.value_changed.connect(_on_buy_slider_changed)
	selector.add_child(buy_percent_slider)
	buy_max_button = _make_button("", 20, false, "shares", _tr("tip_shares"))
	buy_max_button.custom_minimum_size = Vector2(0, 50)
	buy_max_button.pressed.connect(func(): buy_percent = _buy_max_percent(_my_id(), int(pending.get("tile", -1))); _refresh_buy_summary())
	selector.add_child(buy_max_button)
	var summary := _plate(vbox)
	summary.add_child(_icon_caption("stats", _tr("buy_summary"), _tr("tip_profile"), 26.0, 18))
	buy_cost_label = _make_rich_label(21)
	summary.add_child(buy_cost_label)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	outer.add_child(buttons)
	buy_confirm_button = _make_button(_tr("short_propose"), 23, true, "shares", _tr("tip_profile"))
	buy_confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_confirm_button.size_flags_stretch_ratio = 2.0
	buy_confirm_button.custom_minimum_size = Vector2(0, 64)
	buy_confirm_button.pressed.connect(func(): _on_buy_pressed(buy_percent))
	buttons.add_child(buy_confirm_button)
	var skip_button := _make_button(_tr("short_no"), 21, false, "close", _tr("buy_shares_skip"))
	skip_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skip_button.size_flags_stretch_ratio = 1.0
	skip_button.custom_minimum_size = Vector2(0, 64)
	skip_button.pressed.connect(func(): _on_buy_pressed(0))
	buttons.add_child(skip_button)


func _card_category(card_id: String, def: Dictionary) -> String:
	# Схематичные карточки: негатив красный, духовное зелёное, бизнес золото/сталь.
	if card_id in ["grey_scheme", "raider", "all_fixed"]:
		return "negative"
	if str(def.get("role", "")) == "sage":
		return "spiritual"
	if card_id in ["bank_friend", "accountant", "credit_line", "monopolist"]:
		return "business_steel"
	return "business_gold"


func _card_palette(category: String) -> Dictionary:
	# Три оттенка одного базового цвета: пастельный фон, насыщенная рамка, тёмная иконка/заголовок.
	var frame := _theme_colour("tile_penalty") if category == "negative" else (_theme_colour("tile_mitzvah") if category == "spiritual" else (_theme_colour("tile_business") if category == "business_steel" else _theme_colour("accent2")))
	var card_bg := _theme_colour("tile").lerp(frame, 0.18)
	return {"bg": card_bg, "frame": frame, "ink": _readable_on(card_bg)}


func _build_cards_overlay() -> void:
	# п.50/51: магазин одноразовых карточек на круг.
	cards_overlay = _build_overlay(Vector2(880, 660), true)
	var outer := _overlay_vbox(cards_overlay)
	cards_title_label = _overlay_header(cards_overlay, outer, "", 28, "briefcase")
	cards_box = _overlay_scroll(outer)
	var close_button := _make_button(_tr("short_close"), 20, false, "close", _tr("ability_close"))
	close_button.pressed.connect(func(): cards_overlay.visible = false)
	outer.add_child(close_button)


func _open_cards_overlay() -> void:
	_logger().info("UI", "open _open_cards_overlay")
	_refresh_cards_overlay()
	cards_overlay.visible = true


func _refresh_cards_overlay() -> void:
	if cards_box == null:
		return
	var my_id := _my_id()
	cards_title_label.text = _bidi(_tr("cards_title"))
	suppress_themed_register = true
	for child in cards_box.get_children():
		child.queue_free()
	var money := int(players[my_id].get("money", 0)) if players.has(my_id) else 0
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 22)
	cards_box.add_child(chips)
	chips.add_child(_icon_caption("coin", str(money), _tr("tip_money"), 30.0, 19))
	chips.add_child(_icon_caption("refresh", _tr("cards_lap_note"), _tr("tip_cards"), 30.0, 19))
	for card_id_variant in CARD_ORDER:
		var card_id := str(card_id_variant)
		var def: Dictionary = CARD_DEFS[card_id]
		if players.has(my_id) and str(players[my_id].get("role", "")) != "ordinary" and str(players[my_id].get("role", "")) != str(def.get("role", "")):
			continue
		var price := _card_price(my_id, card_id)
		var bought := _card_bought_this_lap(my_id, card_id)
		var active := _card_active(my_id, card_id)
		var palette := _card_palette(_card_category(card_id, def))
		var plate_box := _plate(cards_box)
		var plate := plate_box.get_parent() as PanelContainer
		plate.remove_from_group("themed_plates")
		plate.add_theme_stylebox_override("panel", _panel_style(palette["bg"], palette["frame"], 3, 12))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		plate_box.add_child(row)
		var card_icon := _make_icon(str(def.get("icon", "briefcase")), 42.0, _tr("card_tip_" + card_id))
		card_icon.set_icon(str(def.get("icon", "briefcase")), palette["ink"])
		row.add_child(card_icon)
		var state_text := ""
		if active:
			state_text = " · " + _tr("card_active")
		elif bought:
			state_text = " · " + _tr("card_used")
		var label := _make_label("%s%s\n%s" % [_tr("card_name_" + card_id), state_text, _tr("card_tip_" + card_id)], 17)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", palette["ink"])
		row.add_child(label)
		var buy_button := _make_button(_tr("ability_buy") % price, 18, not bought, "coin", _tr("card_tip_" + card_id))
		buy_button.set_meta("accent_colour", "#" + (palette["frame"] as Color).to_html(false))
		_style_button(buy_button)
		buy_button.disabled = bought or money <= price
		buy_button.pressed.connect(_on_card_pressed.bind(card_id))
		row.add_child(buy_button)
	suppress_themed_register = false


func _on_card_pressed(card_id: String) -> void:
	_interrupt_narration_for_local_action()
	if test_run_active:
		return
	if is_host:
		_host_buy_card(1, card_id)
	else:
		request_buy_card.rpc_id(1, card_id)
	_refresh_cards_overlay()


func _active_cards_text(peer_id: int) -> String:
	var names: Array = []
	for card_id_variant in CARD_ORDER:
		var card_id := str(card_id_variant)
		if _card_active(peer_id, card_id):
			names.append(_tr("card_name_" + card_id))
	return ", ".join(names)


func _build_ability_overlay() -> void:
	ability_overlay = _build_overlay(Vector2(860, 660), true)
	var outer := _overlay_vbox(ability_overlay)
	ability_title_label = _overlay_header(ability_overlay, outer, "", 28, "points")
	ability_box = _overlay_scroll(outer)
	ability_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ability_box.custom_minimum_size = Vector2(796, 0)
	var ability_scroll := ability_box.get_parent() as ScrollContainer
	if ability_scroll != null:
		ability_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		ability_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close_button := _make_button(_tr("short_close"), 20, false, "close", _tr("ability_close"))
	close_button.pressed.connect(func(): ability_overlay.visible = false; ability_replace_target = "")
	outer.add_child(close_button)


func _open_ability_overlay() -> void:
	_logger().info("UI", "open _open_ability_overlay")
	ability_replace_target = ""
	ability_view_index = maxi(player_order.find(_my_id()), 0)
	_refresh_ability_overlay()
	ability_overlay.visible = true


func _refresh_ability_overlay() -> void:
	# П.21/22: плашки с иконками и короткими подписями; допуск и причина
	# блокировки видны сразу (акции Бизнесмену, очки Праведнику).
	if ability_box == null:
		return
	var my_id := _my_id()
	var track := _ability_track(my_id)
	ability_title_label.text = _bidi(_tr("profession_choice_title") if track == "profession" else _tr("skill_choice_title"))
	suppress_themed_register = true
	for child in ability_box.get_children():
		child.queue_free()
	var money := int(players[my_id].get("money", 0)) if players.has(my_id) else 0
	var have := _choice_level(my_id, track)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 22)
	ability_box.add_child(chips)
	chips.add_child(_icon_caption("coin", str(money), _tr("tip_money"), 30.0, 19))
	if track == "profession":
		chips.add_child(_icon_caption("shares", str(have), _tr("tip_shares"), 30.0, 19))
	else:
		chips.add_child(_icon_caption("points", str(have), _tr("tip_points"), 30.0, 19))
	ability_box.add_child(_make_label(_tr("ability_note") % money, 16))
	# v4.1 п.5: пай акций + листание игроков (профессии/навыки и акции).
	if not player_order.is_empty():
		ability_view_index = clampi(ability_view_index, 0, player_order.size() - 1)
		var view_id := int(player_order[ability_view_index])
		var view_plate := _plate(ability_box)
		var nav := HBoxContainer.new()
		nav.add_theme_constant_override("separation", 10)
		view_plate.add_child(nav)
		var prev_player := _make_button("", 22, false, "prev", _tr("tip_back"))
		prev_player.custom_minimum_size = Vector2(56, 48)
		prev_player.pressed.connect(func(): ability_view_index = posmod(ability_view_index - 1, player_order.size()); _refresh_ability_overlay())
		nav.add_child(prev_player)
		var view_title := _make_label(_tr("ability_view_player") % _display_name(view_id), 21)
		view_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		view_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nav.add_child(view_title)
		var next_player := _make_button("", 22, false, "next", _tr("tip_back"))
		next_player.custom_minimum_size = Vector2(56, 48)
		next_player.pressed.connect(func(): ability_view_index = posmod(ability_view_index + 1, player_order.size()); _refresh_ability_overlay())
		nav.add_child(next_player)
		var owned_text := _skills_text(view_id)
		view_plate.add_child(_make_label("%s: %s" % [_tr("ability_owned"), owned_text if owned_text != "" else "—"], 18))
		view_plate.add_child(_icon_caption("shares", _tr("ability_shares_pie"), _tr("tip_shares"), 28.0, 19))
		var total_share_value := maxi(_share_value(view_id), 0)
		if total_share_value <= 0:
			view_plate.add_child(_make_label(_tr("ability_no_shares"), 17))
		else:
			var pie_row := HBoxContainer.new()
			pie_row.add_theme_constant_override("separation", 14)
			view_plate.add_child(pie_row)
			var pie := OwnershipPie.new()
			pie.custom_minimum_size = Vector2(170, 170)
			var slices: Array = []
			var legend := VBoxContainer.new()
			legend.add_theme_constant_override("separation", 4)
			legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var palette := [Color.html("#d97706"), Color.html("#0f766e"), Color.html("#1565c0"), Color.html("#b91c1c"), Color.html("#6a1b9a"), Color.html("#2e7d32"), Color.html("#ad1457"), Color.html("#00838f")]
			var colour_i := 0
			for tile_i in tiles.size():
				var amount := _shares_of(view_id, tile_i)
				if amount <= 0:
					continue
				var value := _share_money_value(tile_i, amount)
				var pct := 100.0 * float(value) / float(total_share_value)
				var colour: Color = palette[colour_i % palette.size()]
				colour_i += 1
				slices.append({"pct": pct, "colour": colour, "free": false})
				var legend_row := HBoxContainer.new()
				legend_row.add_theme_constant_override("separation", 8)
				var swatch := ColorRect.new()
				swatch.color = colour
				swatch.custom_minimum_size = Vector2(20, 20)
				legend_row.add_child(swatch)
				legend_row.add_child(_make_label("%s · %d%% · %d" % [_tile_name(tile_i), int(round(pct)), value], 16))
				legend.add_child(legend_row)
			pie.set_slices(slices)
			pie_row.add_child(pie)
			pie_row.add_child(legend)
	var owned: Array = _professions_of(my_id) if track == "profession" else _skills_of(my_id)
	var learning_now := _profession_learning(my_id) if track == "profession" else {}
	if not learning_now.is_empty():
		var learn_label := _make_label(_tr("profession_learning_now") % [I18n.skill_name(str(learning_now.get("ability", "")), language, my_confession), int(learning_now.get("laps_left", 1)), int(learning_now.get("total_laps", 1))], 19)
		learn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ability_box.add_child(learn_label)
	if ability_replace_target != "":
		ability_box.add_child(_icon_caption(_ability_icon_kind(ability_replace_target), _tr("ability_replace_title") % I18n.skill_name(ability_replace_target, language), _tr("tip_ability"), 34.0, 20))
		for old_ability in owned:
			var plate_box := _plate(ability_box)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			plate_box.add_child(row)
			row.add_child(_make_icon(_ability_icon_kind(str(old_ability)), 36.0, _tr("tip_ability")))
			var replace_button := _make_button(_tr("ability_replace_button") % [I18n.skill_name(str(old_ability), language), _ability_level(my_id, str(old_ability)), I18n.skill_name(ability_replace_target, language), _ability_price(ability_replace_target, 1, my_id)], 18, false, "trade", _tr("tip_ability"))
			replace_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			replace_button.pressed.connect(_on_ability_pressed.bind("acquire", ability_replace_target, str(old_ability)))
			row.add_child(replace_button)
		var cancel_button := _make_button(_tr("short_cancel"), 19, false, "close", _tr("tip_cancel"))
		cancel_button.pressed.connect(func(): ability_replace_target = ""; _refresh_ability_overlay())
		ability_box.add_child(cancel_button)
		suppress_themed_register = false
		return
	for ability_variant in owned:
		var ability := str(ability_variant)
		var level := _ability_level(my_id, ability)
		var plate_box := _plate(ability_box)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		plate_box.add_child(row)
		row.add_child(_make_icon(_ability_icon_kind(ability), 40.0, _tr("tip_ability")))
		var label := _make_label("%s · %s %s" % [I18n.skill_name(ability, language, my_confession), "●".repeat(level), "○".repeat(3 - level)], 20)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(label)
		var promote_blocked := level >= 3 or not learning_now.is_empty()
		if promote_blocked:
			label.text += " · " + _tr("ability_limit_reached" if level >= 3 else "ability_unavailable")
			plate_box.modulate = Color(0.55, 0.55, 0.58, 0.75)
		var promote_button := _make_button(_tr("ability_max") if level >= 3 else _tr("ability_promote") % [level + 1, _ability_price(ability, level + 1, my_id)], 18, level < 3 and not promote_blocked, "up", _tr("tip_ability"))
		promote_button.disabled = promote_blocked or money <= _ability_price(ability, mini(level + 1, 3), my_id)
		promote_button.pressed.connect(_on_ability_pressed.bind("promote", ability, ""))
		row.add_child(promote_button)
	for ability_variant in _all_choices(my_id, track):
		var ability := str(ability_variant)
		var threshold := _ability_threshold(ability, track)
		var reached := have >= threshold
		var price := _ability_price(ability, 1, my_id)
		var plate_box := _plate(ability_box)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		plate_box.add_child(row)
		row.add_child(_make_icon(_ability_icon_kind(ability), 40.0, _tr("tip_ability")))
		var lock_text := ""
		if not reached:
			lock_text = " · " + (_tr("ability_locked_shares") % [threshold, _share_value(my_id)] if track == "profession" else _tr("ability_locked_points") % [threshold, have])
		var learn_text := (" · " + (_tr("profession_learning_laps") % _profession_learning_laps(ability, my_id))) if track == "profession" else ""
		var label := _make_label("%s%s%s\n%d / %d / %d" % [I18n.skill_name(ability, language, my_confession), lock_text, learn_text, price, _ability_price(ability, 2, my_id), _ability_price(ability, 3, my_id)], 18)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(label)
		if not reached:
			row.add_child(_make_icon("lock", 30.0, lock_text))
		var limit_reached := track == "profession" and owned.size() >= ABILITY_CAP
		var choice_blocked := limit_reached or not learning_now.is_empty()
		if choice_blocked:
			label.text += "\n" + _tr("ability_limit_reached" if limit_reached else "ability_unavailable")
			plate_box.modulate = Color(0.55, 0.55, 0.58, 0.75)
		var buy_button := _make_button(_tr("ability_buy") % price, 18, reached and not choice_blocked, "coin", _tr("tip_ability"))
		buy_button.disabled = choice_blocked or not reached or money <= price
		if owned.size() >= ABILITY_CAP and track != "profession":
			buy_button.pressed.connect(func(a := ability): ability_replace_target = a; _refresh_ability_overlay())
		else:
			buy_button.pressed.connect(_on_ability_pressed.bind("acquire", ability, ""))
		row.add_child(buy_button)
	_expand_ability_cards(ability_box)
	suppress_themed_register = false

func _expand_ability_cards(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			var control := child as Control
			if control is PanelContainer or control is VBoxContainer or control is HBoxContainer or control is Button or control is Label:
				control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				control.custom_minimum_size.x = 0.0
			if control is Label:
				(control as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				(control as Label).clip_text = false
		_expand_ability_cards(child)

func _on_ability_pressed(action: String, ability: String, replace_ability: String) -> void:
	if test_run_active:
		return
	ability_replace_target = ""
	if is_host:
		_host_ability(1, action, ability, replace_ability)
	else:
		request_ability.rpc_id(1, action, ability, replace_ability)
	_refresh_ability_overlay()



func _buy_nominal(tile_index: int, percent: int) -> int:
	# Обычно предложение ограничено 33% в _host_buy_shares; «Рейдер»
	# (п.51) один раз позволяет больше — до контрольного пакета.
	return int(round(float(_enterprise_base_value(tile_index)) * float(clampi(percent, 0, 100)) / 100.0))


func _buy_percent_cap(peer_id: int, tile_index: int) -> int:
	if not _card_active(peer_id, "raider"):
		return 33
	var base := maxi(_enterprise_base_value(tile_index), 1)
	var owned := _shares_of(peer_id, tile_index)
	if owned * 2 > base:
		return 33
	for percent in range(34, 101):
		if (owned + _buy_nominal(tile_index, percent)) * 2 > base:
			return percent
	return 100


func _buy_cost(tile_index: int, percent: int) -> int:
	return _share_money_value(tile_index, _buy_nominal(tile_index, percent))


func _buy_max_percent(peer_id: int, tile_index: int) -> int:
	if not players.has(peer_id) or tile_index < 0 or tile_index >= tiles.size():
		return 0
	var base := _enterprise_base_value(tile_index)
	if base <= 0:
		return 0
	var free_pool := maxi(base - _enterprise_owned_total(tile_index), 0)
	var result := 0
	for percent in range(0, _buy_percent_cap(peer_id, tile_index) + 1):
		var nominal := _buy_nominal(tile_index, percent)
		if nominal <= free_pool and _buy_cost(tile_index, percent) <= maxi(int(players[peer_id].get("money", 0)), 0):
			result = percent
	return result


func _on_buy_slider_changed(value: float) -> void:
	var tile_index := int(pending.get("tile", -1))
	buy_percent = clampi(int(round(value)), 0, _buy_max_percent(_my_id(), tile_index))
	_refresh_buy_summary()


func _open_buy_overlay() -> void:
	_logger().info("UI", "open _open_buy_overlay")
	var tile_index := int(pending.get("tile", -1))
	if tile_index < 0:
		return
	buy_percent = mini(buy_percent, _buy_max_percent(_my_id(), tile_index))
	_refresh_buy_summary()
	buy_overlay.visible = true
	_raise_overlay(buy_overlay)


func _buy_adjust(delta: int) -> void:
	var tile_index := int(pending.get("tile", -1))
	buy_percent = clampi(buy_percent + delta, 0, _buy_max_percent(_my_id(), tile_index))
	_refresh_buy_summary()


func _refresh_buy_summary() -> void:
	var tile_index := int(pending.get("tile", -1))
	if tile_index < 0 or buy_title == null:
		return
	var base := maxi(_enterprise_base_value(tile_index), 1)
	var free_pct := int(round(100.0 * float(maxi(base - _enterprise_owned_total(tile_index), 0)) / float(base)))
	buy_title.text = _bidi(_tr("buy_shares_title") % _tile_name(tile_index))
	if buy_profile_icon != null:
		buy_profile_icon.set_icon(_moral_icon_kind(_enterprise_moral(tile_index)), _theme_colour("accent"))
	buy_note.text = _bidi(_tr("buy_shares_note_short"))
	var badge_texts := [
		_tr("buy_badge_profile") % [_tr(_profile_label_key(_enterprise_moral(tile_index))), _enterprise_moral(tile_index)],
		_tr("buy_badge_match") % [_player_moral_rating(_my_id()), _tr(_match_label_key(_negotiation_match(_my_id(), tile_index)))],
		_tr("buy_badge_free") % free_pct,
		_tr("buy_badge_money") % (int(players[_my_id()].get("money", 0)) if players.has(_my_id()) else 0),
	]
	for badge_i in mini(buy_badge_labels.size(), badge_texts.size()):
		(buy_badge_labels[badge_i] as Label).text = _bidi(str(badge_texts[badge_i]))
	buy_amount_label.text = _bidi(_tr("buy_shares_amount") % buy_percent)
	var owned_after := _shares_of(_my_id(), tile_index) + _buy_nominal(tile_index, buy_percent)
	var owned_pct := int(round(100.0 * float(owned_after) / float(base)))
	var majority_suffix := _tr("buy_shares_majority") if owned_after * 2 > base else ""
	var cost_text := _tr("buy_shares_cost") % [_buy_cost(tile_index, buy_percent), owned_pct, majority_suffix]
	if buy_max_button != null:
		buy_max_button.text = _bidi(_tr("buy_max") % _buy_max_percent(_my_id(), tile_index))
	if buy_percent_slider != null:
		buy_percent_slider.set_block_signals(true)
		buy_percent_slider.max_value = maxi(_buy_max_percent(_my_id(), tile_index), 1)
		buy_percent_slider.value = buy_percent
		buy_percent_slider.set_block_signals(false)
	if pending.has("insider_roll") and buy_percent > 0:
		var preview := _negotiation_outcome(_my_id(), tile_index, buy_percent, float(pending.get("insider_roll", -1.0)), float(pending.get("insider_price_roll", -1.0)), float(pending.get("insider_counter_roll", -1.0)))
		var preview_cost := int(round(float(_buy_cost(tile_index, int(preview.get("percent", buy_percent)))) * float(int(preview.get("price_pct", 100))) / 100.0))
		cost_text += "\n" + _tr("insider_preview_" + str(preview.get("outcome", "accept"))) % [int(preview.get("percent", buy_percent)), preview_cost, int(preview.get("price_pct", 100))]
	_set_parameter_text(buy_cost_label, cost_text)
	buy_confirm_button.text = _bidi(_tr("buy_cta") % [buy_percent, _buy_cost(tile_index, buy_percent)])
	buy_confirm_button.disabled = buy_percent <= 0


func _on_buy_counter_pressed(accept: bool) -> void:
	_interrupt_narration_for_local_action()
	if test_run_active:
		return
	if is_host:
		_host_buy_counter_response(1, accept)
	else:
		request_buy_counter.rpc_id(1, accept)


func _on_buy_pressed(percent: int) -> void:
	buy_overlay.visible = false
	_interrupt_narration_for_local_action()
	if test_run_active:
		return
	if is_host:
		_host_buy_shares(1, percent)
	else:
		request_buy_shares.rpc_id(1, percent)


func _reset_game_stats() -> void:
	game_stats = {"players": {}, "enterprises": {}, "tiles": {}}
	for peer_id_variant in player_order:
		_stat_player(int(peer_id_variant))
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise":
			var entry := _stat_enterprise(i)
			entry["price_history"] = [_enterprise_value(i)]
			(game_stats["enterprises"] as Dictionary)[str(i)] = entry
		elif str(tiles[i].get("type", "")) == "loss":
			_stat_tile(i)


func _stat_player(peer_id: int) -> Dictionary:
	if not game_stats.has("players"):
		game_stats["players"] = {}
	var all_players: Dictionary = game_stats["players"]
	if not all_players.has(str(peer_id)):
		all_players[str(peer_id)] = {}
		game_stats["players"] = all_players
	return all_players[str(peer_id)]


func _stat_enterprise(tile_index: int) -> Dictionary:
	if not game_stats.has("enterprises"):
		game_stats["enterprises"] = {}
	var all_enterprises: Dictionary = game_stats["enterprises"]
	if not all_enterprises.has(str(tile_index)):
		all_enterprises[str(tile_index)] = {"price_history": [_enterprise_value(tile_index)]}
		game_stats["enterprises"] = all_enterprises
	return all_enterprises[str(tile_index)]


func _stat_p(peer_id: int, key: String, delta: int) -> void:
	if peer_id <= 0 or delta == 0:
		return
	var entry := _stat_player(peer_id)
	entry[key] = int(entry.get(key, 0)) + delta
	(game_stats["players"] as Dictionary)[str(peer_id)] = entry


func _stat_e(tile_index: int, key: String, delta: int) -> void:
	if tile_index < 0 or delta == 0:
		return
	var entry := _stat_enterprise(tile_index)
	entry[key] = int(entry.get(key, 0)) + delta
	(game_stats["enterprises"] as Dictionary)[str(tile_index)] = entry


func _stat_tile(tile_index: int) -> Dictionary:
	if not game_stats.has("tiles"):
		game_stats["tiles"] = {}
	var all_tiles: Dictionary = game_stats["tiles"]
	if not all_tiles.has(str(tile_index)):
		all_tiles[str(tile_index)] = {}
		game_stats["tiles"] = all_tiles
	return all_tiles[str(tile_index)]


func _stat_t(tile_index: int, key: String, delta: int) -> void:
	if tile_index < 0 or delta == 0:
		return
	var entry := _stat_tile(tile_index)
	entry[key] = int(entry.get(key, 0)) + delta
	(game_stats["tiles"] as Dictionary)[str(tile_index)] = entry


func _add_money(peer_id: int, delta: int, category: String) -> void:
	if not players.has(peer_id) or delta == 0:
		return
	var before := int(players[peer_id].get("money", 0))
	players[peer_id]["money"] = before + delta
	# Прибыль круга для десятины (v1.15): доходы минус расходы круга.
	# Не прибыль: бонус СТАРТА, покупка акций/навыков (инвестиции),
	# обмены, пожертвования и сама десятина.
	if category in ["money_business_in", "money_business_out", "money_dividends_in", "money_events_in", "money_events_out", "money_losses_out", "money_penalty_in", "money_banker_commission_in", "passive_income_in"]:
		players[peer_id]["lap_net_profit"] = int(players[peer_id].get("lap_net_profit", 0)) + delta
	_stat_p(peer_id, category, delta)
	if category == "passive_income_in":
		_stat_p(peer_id, "money_events_in", delta)  # совместимость статистики событий
		_stat_p(peer_id, "money_penalty_in", delta)
	if not sim_fast:
		_logger().debug("ECONOMY", "player=%d money: %d -> %d (delta %+d, reason %s)" % [peer_id, before, before + delta, delta, category])
	if before > 0 and before + delta <= 0:
		stats["negative_occurrences"] = int(stats.get("negative_occurrences", 0)) + 1
		_stat_p(peer_id, "negative_count", 1)


func _banker_commission(source_peer: int, amount: int, operation: String) -> Dictionary:
	# Комиссия банкира (эксперимент после v1.12): банковские операции
	# проходят через банкира, он получает 5% суммы из банковской стороны;
	# суммы плательщика/получателя не меняются. Операции: дивиденды,
	# покупка акций, десятина, платежи в банк по событиям и штрафным
	# клеткам, убыток бизнеса (платёж в банк), неустойка при расторжении
	# контракта с банком. Собственная операция банкира комиссии ему не
	# даёт; если банкиров несколько, получателя выбирает розыгрыш среди
	# остальных. Банкира нет — как раньше, всё в банке.
	if amount <= 0:
		return {"recipient": BANK_EMPLOYER, "commission": 0}
	var commission := int(floor(float(amount) * (randf_range(_cfg_float("banker_commission_min", 0.008), _cfg_float("banker_commission_max", 0.012)) if weights_random_enabled else _cfg_float("banker_commission_rate", BANKER_COMMISSION_RATE))))
	if commission <= 0:
		return {"recipient": BANK_EMPLOYER, "commission": 0}
	var candidates: Array = []
	for other_variant in player_order:
		var other := int(other_variant)
		if other != source_peer and players.has(other) and not bool(players[other].get("left", false)) and "банкир" in _professions_of(other):
			candidates.append(other)
	if candidates.is_empty():
		return {"recipient": BANK_EMPLOYER, "commission": 0}
	var recipient := int(candidates[randi_range(0, candidates.size() - 1)])
	_add_money(recipient, commission, "passive_income_in")
	for other_variant in player_order:
		var friend := int(other_variant)
		if friend != source_peer and players.has(friend) and _card_active(friend, "bank_friend"):
			var friend_share := int(floor(float(commission) * 0.5))
			if friend_share > 0:
				_add_money(friend, friend_share, "passive_income_in")
				_log_key("card_bank_friend_income", [{"player": friend}, friend_share])
	_stat_p(recipient, "banker_commission_count", 1)
	stats["banker_commission_total"] = int(stats.get("banker_commission_total", 0)) + commission
	stats["banker_commission_count"] = int(stats.get("banker_commission_count", 0)) + 1
	_sim_ability_add("банкир", "commission_income", commission)
	_sim_ability_add("банкир", "commission_count", 1)
	_log_key("banker_commission", [{"player": recipient}, commission, {"operation": operation}, amount, {"template": "banker_commission_lottery" if candidates.size() > 1 else "", "args": []}])
	return {"recipient": recipient, "commission": commission}


func _statistics_text(bbcode: bool = false) -> String:
	var lines: Array[String] = []
	lines.append("■ " + _tr("stats_group_resources"))
	lines.append("■ " + _tr("stats_players"))
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		if not players.has(peer_id):
			continue
		var p := _stat_player(peer_id)
		lines.append("")
		lines.append("%s — %s, %s" % [_player_link(peer_id, _display_name(peer_id)) if bbcode else _display_name(peer_id), _role_name(str(players[peer_id].get("role", "sage"))), _confession_name(_confession_of(peer_id))])
		lines.append(_tr("stats_now") % [int(players[peer_id].get("money", 0)), _share_value(peer_id), int(players[peer_id].get("points", 0)), int(players[peer_id].get("laps", 0)), total_laps])
		var abilities := _skills_text(peer_id)
		if abilities != "":
			lines.append("%s: %s" % [_tr("professions_word") if str(players[peer_id].get("role", "")) == "businessman" else _tr("skills_word"), abilities])
		lines.append(_tr("stats_points_sources") % [int(p.get("points_questions", 0)), int(p.get("points_good_deeds_events", 0)), int(p.get("points_service_events", 0)), int(p.get("points_tithe", 0)), int(p.get("points_donations", 0)), int(p.get("points_trials", 0)), int(p.get("points_performer", 0))])
		lines.append(_tr("stats_money_sources") % [int(p.get("money_business_in", 0)), int(p.get("money_dividends_in", 0)), int(p.get("money_events_in", 0)), int(p.get("money_start_in", 0)), int(p.get("money_trades_in", 0)), int(p.get("money_penalty_in", 0))])
		lines.append(_tr("stats_penalty_player") % [int(p.get("money_penalty_in", 0)), int(p.get("penalty_income_count", 0))])
		lines.append(_tr("stats_banker_commission") % [int(p.get("money_banker_commission_in", 0)), int(p.get("banker_commission_count", 0))])
		lines.append(_tr("stats_money_spent") % [absi(int(p.get("money_business_out", 0))), absi(int(p.get("money_events_out", 0))), absi(int(p.get("money_tithe_out", 0))), absi(int(p.get("money_donations_out", 0))), absi(int(p.get("money_losses_out", 0))), absi(int(p.get("money_share_purchases_out", 0))), absi(int(p.get("money_trades_out", 0)))])
		lines.append(_tr("stats_player_counts") % [int(p.get("questions_correct", 0)), int(p.get("questions", 0)), int(p.get("business_profit_count", 0)), int(p.get("business_loss_count", 0)), int(p.get("trials_withstood", 0)), int(p.get("trials_cheated", 0)), int(p.get("tithe_paid_count", 0)), absi(int(p.get("money_tithe_out", 0))), int(p.get("tithe_skipped_count", 0)), int(p.get("donations_count", 0)), int(p.get("donations_value", 0)), int(p.get("points_donations", 0)), int(p.get("trades_count", 0)), int(p.get("contracts_count", 0)), int(p.get("share_purchases_count", 0)), absi(int(p.get("money_share_purchases_out", 0)))])
	lines.append("")
	lines.append("■ " + _tr("stats_group_actions"))
	lines.append("■ " + _tr("stats_game"))
	var questions_total := int(stats.get("questions", 0))
	var correct_total := 0
	for peer_id_variant in player_order:
		correct_total += int(_stat_player(int(peer_id_variant)).get("questions_correct", 0))
	lines.append(_tr("stats_totals") % [questions_total, correct_total, int(round(100.0 * float(correct_total) / float(maxi(questions_total, 1)))), int(stats.get("events", 0)), int(stats.get("profession_events", 0)), int(stats.get("trials", 0)), int(stats.get("trial_withstand", 0)), int(stats.get("trial_cheat", 0)), int(stats.get("tithe_paid", 0)), int(stats.get("tithe_skipped", 0)), int(stats.get("donations", 0)), int(stats.get("trades", 0)), int(stats.get("contracts", 0)), int(stats.get("revaluations", 0)), int(stats.get("share_purchases", 0)), int(stats.get("share_purchase_spend", 0)), int(stats.get("penalty_to_players", 0)), int(stats.get("negative_occurrences", 0))])
	lines.append("")
	lines.append("■ " + _tr("stats_group_ownership"))
	lines.append("■ " + _tr("stats_enterprises"))
	for i in tiles.size():
		if str(tiles[i].get("type", "")) != "enterprise":
			continue
		var e := _stat_enterprise(i)
		var base := maxi(_enterprise_base_value(i), 1)
		var price := _enterprise_value(i)
		var history: Array = e.get("price_history", [price])
		var history_text := " → ".join(history.map(func(v): return str(int(v))))
		var change_pct := int(round(100.0 * float(price - base) / float(base)))
		lines.append("")
		lines.append(_tile_link(i, _tile_name(i)) if bbcode else _tile_name(i))
		lines.append(_tr("stats_ent_line") % [price, base, "+" if change_pct >= 0 else "−", absi(change_pct), history_text, int(e.get("landings", 0)), int(e.get("business_profit", 0)), int(e.get("business_loss", 0)), int(e.get("good_deeds_events", 0)), int(e.get("service_events", 0)), int(e.get("dividends_paid", 0)), int(e.get("shares_bought", 0)), int(e.get("share_purchase_spend", 0))])
		var free_pct := int(round(100.0 * float(maxi(base - _enterprise_owned_total(i), 0)) / float(base)))
		var owner := _majority_owner(i)
		var owner_suffix := _tr("stats_owner_suffix") % (_player_link(owner, _display_name(owner)) if bbcode else _display_name(owner)) if owner > 0 else ""
		var holders := _shareholders_text(i, false, bbcode)
		lines.append(_tr("stats_ent_owners") % [holders if holders != "" else _tr("shareholders_none"), free_pct, owner_suffix])
	lines.append("")
	lines.append("■ " + _tr("stats_group_penalties"))
	lines.append("■ " + _tr("stats_loss_tiles"))
	for i in tiles.size():
		if str(tiles[i].get("type", "")) != "loss":
			continue
		var t := _stat_tile(i)
		lines.append("%s: %s" % [_tile_link(i, _tile_name(i)) if bbcode else _tile_name(i), _tr("stats_loss_tile_line") % [int(t.get("landings", 0)), int(t.get("paid_total", 0)), I18n.profession_name(str(tiles[i].get("loss_profession", "")), language), int(t.get("profession_income", 0))]])
	# Без _bidi при bbcode: изоляция чисел внутри тегов ломает разметку.
	return "\n".join(lines) if bbcode else _bidi("\n".join(lines))


func _trade_recipient_id() -> int:
	if trade_recipient_option == null or trade_recipient_option.item_count == 0:
		return -1
	return trade_recipient_option.get_item_id(trade_recipient_option.selected)


func _fill_share_option(option: OptionButton, owner_id: int) -> void:
	option.clear()
	option.add_item(_bidi(_tr("trade_nothing")), -1)
	for i in tiles.size():
		if str(tiles[i].get("type", "")) != "enterprise":
			continue
		var amount := _shares_of(owner_id, i)
		if amount > 0:
			option.add_item(_bidi(_tr("trade_owner_shares") % [_tile_name(i), amount]), i)
	option.select(0)


func _open_trade_overlay() -> void:
	_logger().info("UI", "open _open_trade_overlay")
	if phase != "playing" or test_run_active or not pending.is_empty():
		return
	var my_id := _my_id()
	if _current_player_id() != my_id:
		return
	trade_give_amount = 0
	trade_get_amount = 0
	trade_cash = 0
	trade_recipient_option.clear()
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		if peer_id == my_id or not players.has(peer_id) or bool(players[peer_id].get("left", false)):
			continue
		trade_recipient_option.add_item(_bidi(_display_name(peer_id)), peer_id)
	if trade_recipient_option.item_count == 0:
		return
	trade_recipient_option.select(0)
	_refresh_trade_options()
	trade_overlay.visible = true


func _refresh_trade_options() -> void:
	_fill_share_option(trade_give_option, _my_id())
	_fill_share_option(trade_get_option, _trade_recipient_id())
	trade_give_amount = 0
	trade_get_amount = 0
	_refresh_trade_summary()


func _trade_adjust(which: String, delta: int) -> void:
	if which == "give":
		var tile := trade_give_option.get_item_id(trade_give_option.selected)
		var owned := _shares_of(_my_id(), tile) if tile >= 0 else 0
		trade_give_amount = clampi(trade_give_amount + delta, 0, owned)
	elif which == "get":
		var tile := trade_get_option.get_item_id(trade_get_option.selected)
		var owned := _shares_of(_trade_recipient_id(), tile) if tile >= 0 else 0
		trade_get_amount = clampi(trade_get_amount + delta, 0, owned)
	else:
		trade_cash = clampi(trade_cash + delta, -1000, 1000)
	_refresh_trade_summary()


func _refresh_trade_summary() -> void:
	if trade_summary_label == null:
		return
	trade_give_label.text = _bidi(str(trade_give_amount))
	trade_get_label.text = _bidi(str(trade_get_amount))
	trade_cash_label.text = _bidi(str(trade_cash))
	var give_tile := trade_give_option.get_item_id(trade_give_option.selected)
	var get_tile := trade_get_option.get_item_id(trade_get_option.selected)
	var give_text := _tr("nothing") if give_tile < 0 or trade_give_amount <= 0 else _tr("trade_shares_of") % [trade_give_amount, _tile_name(give_tile)]
	var get_text := _tr("nothing") if get_tile < 0 or trade_get_amount <= 0 else _tr("trade_shares_of") % [trade_get_amount, _tile_name(get_tile)]
	var cash_text := ""
	if trade_cash > 0:
		cash_text = _tr("trade_cash_pay") % trade_cash
	elif trade_cash < 0:
		cash_text = _tr("trade_cash_receive") % absi(trade_cash)
	_set_parameter_text(trade_summary_label, _tr("trade_summary") % [give_text, cash_text, get_text])


func _on_trade_send_pressed() -> void:
	_interrupt_narration_for_local_action()
	var recipient := _trade_recipient_id()
	var give_tile := trade_give_option.get_item_id(trade_give_option.selected)
	var get_tile := trade_get_option.get_item_id(trade_get_option.selected)
	trade_overlay.visible = false
	if recipient <= 0:
		return
	if is_host:
		_host_propose_trade(1, recipient, give_tile, trade_give_amount, get_tile, trade_get_amount, trade_cash)
	else:
		request_trade.rpc_id(1, recipient, give_tile, trade_give_amount, get_tile, trade_get_amount, trade_cash)


func _on_trade_response_pressed(accept: bool, offer_id: int = -1) -> void:
	if test_run_active:
		return
	if is_host:
		_host_trade_response(1, accept, offer_id)
	else:
		request_trade_response.rpc_id(1, accept, offer_id)


func _on_trade_cancel_pressed(offer_id: int) -> void:
	if test_run_active:
		return
	if is_host:
		_host_cancel_trade(1, offer_id)
	else:
		request_trade_cancel.rpc_id(1, offer_id)


func _trade_offer_text(offer: Dictionary = {}) -> String:
	if offer.is_empty():
		for candidate in trade_offers:
			if int(candidate.get("recipient", -1)) == _my_id():
				offer = candidate
				break
	var proposer := int(offer.get("proposer", -1))
	var give_tile := int(offer.get("give_tile", -1))
	var give_amount := int(offer.get("give_amount", 0))
	var get_tile := int(offer.get("get_tile", -1))
	var get_amount := int(offer.get("get_amount", 0))
	var cash := int(offer.get("cash", 0))
	var give_text := _tr("nothing") if give_tile < 0 or give_amount <= 0 else _tr("trade_shares_of") % [give_amount, _tile_name(give_tile)]
	var get_text := _tr("nothing") if get_tile < 0 or get_amount <= 0 else _tr("trade_shares_of") % [get_amount, _tile_name(get_tile)]
	var cash_text := ""
	if cash > 0:
		cash_text = _tr("trade_offer_cash") % cash
	elif cash < 0:
		cash_text = _tr("trade_offer_cash_ask") % absi(cash)
	return _tr("trade_offer") % [_display_name(proposer), give_text, cash_text, get_text]


func _on_theme_selected(index: int) -> void:
	var order := _theme_order()
	theme_name = str(order[clampi(index, 0, order.size() - 1)])
	if custom_themes.has(theme_name):
		contrast = clampf(float((custom_themes[theme_name] as Dictionary).get("contrast", contrast)), 0.7, 1.4)
		brightness = clampf(float((custom_themes[theme_name] as Dictionary).get("brightness", brightness)), 0.8, 1.2)
	_save_settings()
	_apply_theme()


func _on_contrast_changed(value: float) -> void:
	contrast = value
	contrast_value.text = _bidi("%.2f" % value)
	_save_settings()
	_apply_theme()


func _on_brightness_changed(value: float) -> void:
	brightness = value
	brightness_value.text = _bidi("%.2f" % value)
	_save_settings()
	_apply_theme()


# ------------------------------------------------------------------ обновление UI

func _set_status(text: String) -> void:
	if status_label != null:
		status_label.text = _bidi(text)


func _player_name(peer_id: int) -> String:
	if players.has(peer_id):
		return str(players[peer_id].get("name", _tr("player_default")))
	return _tr("player_default")


func _short_name(peer_id: int) -> String:
	# Компактная подпись: у ботов «Б1»/«Б2»/«Б3», у людей — первая буква.
	var pname := _player_name(peer_id)
	if players.has(peer_id) and bool(players[peer_id].get("is_bot", false)):
		var digits := ""
		for ch in pname:
			if ch >= "0" and ch <= "9":
				digits += ch
		return "Б" + digits if digits != "" else "Б"
	return pname.substr(0, 1).to_upper() if pname != "" else "?"


func _skills_of(peer_id: int) -> Array:
	if not players.has(peer_id):
		return []
	return (players[peer_id].get("skills", []) as Array).duplicate()


func _professions_of(peer_id: int) -> Array:
	if not players.has(peer_id):
		return []
	return (players[peer_id].get("professions", []) as Array).duplicate()


func _abilities_of(peer_id: int) -> Array:
	# Духовные навыки Праведника + профессии Бизнесмена одним списком.
	var result := _skills_of(peer_id)
	result.append_array(_professions_of(peer_id))
	return result


func _has_ability(peer_id: int, ability: String) -> bool:
	return ability in _abilities_of(peer_id)


func _is_ceo(peer_id: int) -> bool:
	# п.4: профессия CEO — коэффициент 1.25 ко всему деловому.
	return _has_ability(peer_id, "CEO")


func _spiritual_coeff(peer_id: int) -> float:
	# п.5: единственное свойство Цадика (и наставников других
	# конфессий — имам/священник/учёный): всё духовное с коэффициентом
	# 8 вместо обычных 6, то есть ×1.333 к духовным очкам.
	if players.has(peer_id) and _leader_skill(_confession_of(peer_id)) in _skills_of(peer_id):
		return _cfg_float("spiritual_coeff", SPIRITUAL_COEFF)
	return 1.0


func _spiritual_gain(peer_id: int, gain: int) -> int:
	if gain <= 0:
		return gain
	return int(round(float(gain) * _spiritual_coeff(peer_id)))


func _ability_track(peer_id: int) -> String:
	return "profession" if players.has(peer_id) and str(players[peer_id].get("role", "")) == "businessman" else "spiritual"


func _ability_levels(peer_id: int) -> Dictionary:
	if not players.has(peer_id):
		return {}
	var key := "profession_levels" if _ability_track(peer_id) == "profession" else "skill_levels"
	return (players[peer_id].get(key, {}) as Dictionary).duplicate()


func _ability_level(peer_id: int, ability: String) -> int:
	if ability not in _abilities_of(peer_id):
		return 0
	return clampi(int(_ability_levels(peer_id).get(ability, 1)), 1, 3)


func _ability_price(ability: String, target_level: int, peer_id: int = 0) -> int:
	var prices: Array = ABILITY_PRICES.get(ability, [9999, 9999, 9999])
	var price := float(int(prices[clampi(target_level - 1, 0, 2)])) * _cfg_float("ability_price_scale", 1.0)
	if _has_inclination(peer_id, ability):
		price *= 0.7  # inclination: 30% learning discount
	return int(round(price))


func _ability_fee(base_pay: int, recipient: int, ability: String) -> int:
	var level := _ability_level(recipient, ability) if recipient > 0 else 1
	return int(round(float(base_pay) * float(ABILITY_LEVEL_MULT[clampi(level - 1, 0, 2)])))


func _performer_points(recipient: int, ability: String) -> int:
	var pts := 1  # calibrated performer morality
	if ability in LEADER_SKILLS and recipient > 0:
		pts = _spiritual_gain(recipient, pts)  # п.5
	return pts


func _skills_text(peer_id: int) -> String:
	var abilities := _abilities_of(peer_id)
	if abilities.is_empty():
		return ""
	var parts: Array[String] = []
	for ability in abilities:
		parts.append("%s %d" % [I18n.skill_name(str(ability), language, _confession_of(peer_id)), _ability_level(peer_id, str(ability))])
	return ", ".join(parts)


func _capital_of(peer_id: int) -> int:
	# Капитал для порогов профессий: деньги + стоимость акций.
	return _tiebreak_value(peer_id)


func _role_name(role: String) -> String:
	return _tr("archetype_" + I18n.normalize_role(role))


func _confession_of(peer_id: int) -> String:
	if players.has(peer_id):
		return I18n.normalize_path(str(players[peer_id].get("confession", "judaism")))
	return "judaism"


func _confession_name(confession: String) -> String:
	return I18n.confession_name(confession, language)


func _leader_skill(confession: String) -> String:
	return str(CONFESSION_LEADER.get(I18n.normalize_path(confession), "цадик"))


func _event_skill_for(peer_id: int, tile_index: int) -> String:
	# Навык события клетки для конкретного игрока: события наставника
	# (на поле канонически «цадик») адаптируются под конфессию игрока —
	# имам для ислама, священник для христианства; остальные навыки общие.
	if tile_index < 0 or tile_index >= tiles.size():
		return ""
	var skill := str(tiles[tile_index].get("skill", ""))
	if skill in LEADER_SKILLS:
		return _leader_skill(_confession_of(peer_id))
	return skill


func _worship_event_kind(tile_index: int) -> String:
	match int(tiles[tile_index].get("id", tile_index)) if tile_index >= 0 and tile_index < tiles.size() else tile_index:
		1:
			return "worship"  # синагога / мечеть / церковь
		13, 29:
			return "advice"
		0, 22:
			return "blessing"
		17:
			return "help"
		21:
			return "charity"
		_:
			return "advice"


func _event_name_for(peer_id: int, tile_index: int) -> String:
	return _event_name_localised(tile_index, _confession_of(peer_id), language)


func _event_name_localised(tile_index: int, confession: String, lang: String) -> String:
	if tile_index < 0 or tile_index >= tiles.size():
		return ""
	var skill := str(tiles[tile_index].get("skill", ""))
	var result := ""
	var comic := satirical_mode and lang == language
	if skill in LEADER_SKILLS:
		result = I18n.worship_event_name(confession, _worship_event_kind(tile_index), lang, comic)
	else:
		result = I18n.event_name(int(tiles[tile_index].get("id", tile_index)), lang, str(tiles[tile_index].get("event", "")), confession, comic)
	return result


func _questions_for(confession: String, lang: String) -> Array:
	# Набор вопросов конфессии на языке lang. Иудаизм: русский в
	# questions.gd, иврит/английский в i18n.gd; ислам и христианство —
	# confession_questions.gd (все три языка, тот же порядок и ответы).
	if confession == "judaism":
		var result: Array = []
		var base := Questions.get_questions()
		for i in base.size():
			result.append(I18n.question(i, lang, base[i]))
		return result
	var path_id := I18n.normalize_path(confession)
	var filtered: Array = []
	for q in ConfessionQuestions.get_questions(path_id, lang):
		if str((q as Dictionary).get("path", path_id)) in [path_id, "all"]:
			filtered.append(q)
	return filtered


func _question_localised(confession: String, q_index: int, lang: String) -> Dictionary:
	var questions := _questions_for(confession, lang)
	if q_index < 0 or q_index >= questions.size():
		return {"q": "", "options": [], "answer": 0, "explain": ""}
	return questions[q_index]


func _current_player_id() -> int:
	if player_order.is_empty():
		return -1
	return int(player_order[clampi(current_index, 0, player_order.size() - 1)])


func _my_id() -> int:
	if is_bot_game:
		return 1
	return multiplayer.get_unique_id() if is_connected else -1


func _pending_actor() -> int:
	return int(pending.get("actor", -999)) if not pending.is_empty() else -999


# п.49: коэффициент праведности ОТНОСИТЕЛЬНЫЙ. Очки всех активных
# игроков — распределение: самые низкие грешники, самые высокие
# праведники, отсчёт от среднего между игроками (z-score).
# Сглаживание +30 к разбросу: в начале партии разница в несколько
# очков не даёт крайних коэффициентов; все равны -> x1.0 у всех.
# Коэффициент = clamp(1 + 0.4*z, 0.5, 2.0). Тот же относительный
# z питает моральный рейтинг переговоров и наказание за обман.

func _relative_points_stats() -> Dictionary:
	var values: Array = []
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		if players.has(peer_id) and not bool(players[peer_id].get("left", false)):
			values.append(float(players[peer_id].get("points", 0)))
	if values.is_empty():
		return {"mean": 0.0, "sd": 0.0, "count": 0}
	var mean := 0.0
	for v in values:
		mean += float(v)
	mean /= float(values.size())
	var variance := 0.0
	for v in values:
		variance += pow(float(v) - mean, 2.0)
	variance /= float(values.size())
	return {"mean": mean, "sd": sqrt(variance), "count": values.size()}


func _relative_z(peer_id: int) -> float:
	if not players.has(peer_id):
		return 0.0
	var stats_now := _relative_points_stats()
	if int(stats_now.get("count", 0)) < 2:
		return 0.0
	var sd_eff := sqrt(pow(float(stats_now.get("sd", 0.0)), 2.0) + 900.0)
	return (float(players[peer_id].get("points", 0)) - float(stats_now.get("mean", 0.0))) / sd_eff


func _coefficient_from_z(z: float) -> float:
	return GameMath.coefficient_from_z(z)


func _player_coefficient(peer_id: int) -> float:
	return _coefficient_from_z(_relative_z(peer_id)) if players.has(peer_id) else 1.0


func _relative_rank(peer_id: int) -> int:
	# 1 = больше всех очков праведности среди активных игроков.
	var rank := 1
	if not players.has(peer_id):
		return rank
	var my_points := int(players[peer_id].get("points", 0))
	for peer_id_variant in player_order:
		var other := int(peer_id_variant)
		if other != peer_id and players.has(other) and not bool(players[other].get("left", false)) and int(players[other].get("points", 0)) > my_points:
			rank += 1
	return rank


# --- п.50/51: одноразовые карточки на круг ---
# Состояние в словаре игрока: "cards": {id: {"lap": круг покупки,
# "used": bool}}. Действует, пока идёт тот же круг игрока; дивиденды
# и десятина в конце этого круга ещё пользуются карточкой
# (settlement=true), после десятины карточки круга сгорают.

func _cards_of(peer_id: int) -> Dictionary:
	if not players.has(peer_id):
		return {}
	var cards: Dictionary = players[peer_id].get("cards", {})
	return cards


func _card_active(peer_id: int, card_id: String, settlement: bool = false) -> bool:
	if not players.has(peer_id):
		return false
	var entry: Dictionary = _cards_of(peer_id).get(card_id, {})
	if entry.is_empty() or bool(entry.get("used", false)):
		return false
	var lap := int(players[peer_id].get("laps", 0))
	var card_lap := int(entry.get("lap", -1))
	return card_lap == lap or (settlement and card_lap == lap - 1)


func _card_bought_this_lap(peer_id: int, card_id: String) -> bool:
	if not players.has(peer_id):
		return false
	var entry: Dictionary = _cards_of(peer_id).get(card_id, {})
	return not entry.is_empty() and int(entry.get("lap", -1)) == int(players[peer_id].get("laps", 0))


func _mode_active(peer_id: int) -> bool:
	# п.50: «Благословение» у Праведника, «Всё схвачено» у Бизнесмена.
	return _card_active(peer_id, "blessing") or _card_active(peer_id, "all_fixed")


func _card_price(peer_id: int, card_id: String) -> int:
	var def: Dictionary = CARD_DEFS.get(card_id, {})
	if def.is_empty() or not players.has(peer_id):
		return 0
	var capital := maxi(int(players[peer_id].get("money", 0)) + _share_value(peer_id), 0)
	var raw := float(def.get("base", 0)) + float(def.get("rate", 0.0)) * float(capital)
	# Остаток круга: покупка в конце круга дешевле (минимум 40%).
	var remaining := clampf(float(tiles.size() - int(players[peer_id].get("position", 0))) / float(maxi(tiles.size(), 1)), 0.4, 1.0)
	return maxi(10, int(round(raw * _cfg_float("card_price_scale", 1.0) * remaining / 10.0)) * 10)


func _card_available(peer_id: int, card_id: String) -> bool:
	var def: Dictionary = CARD_DEFS.get(card_id, {})
	if def.is_empty() or not players.has(peer_id):
		return false
	if str(players[peer_id].get("role", "")) != str(def.get("role", "")):
		return false
	if _card_bought_this_lap(peer_id, card_id):
		return false
	return int(players[peer_id].get("money", 0)) > _card_price(peer_id, card_id)


func _consume_card(peer_id: int, card_id: String) -> bool:
	if not _card_active(peer_id, card_id):
		return false
	var cards := _cards_of(peer_id)
	var entry: Dictionary = cards.get(card_id, {})
	entry["used"] = true
	cards[card_id] = entry
	players[peer_id]["cards"] = cards
	stats["card_uses"] = int(stats.get("card_uses", 0)) + 1
	_log_key("card_used", [{"player": peer_id}, {"card": card_id}])
	return true


func _expire_cards(peer_id: int) -> void:
	if not players.has(peer_id):
		return
	var cards := _cards_of(peer_id)
	var lap := int(players[peer_id].get("laps", 0))
	for card_id in cards.keys():
		if int((cards[card_id] as Dictionary).get("lap", -1)) < lap:
			cards.erase(card_id)
			_log_key("card_expired", [{"player": peer_id}, {"card": str(card_id)}])
	players[peer_id]["cards"] = cards


func _host_buy_card(peer_id: int, card_id: String) -> bool:
	# Покупка в свой ход, когда нет ожидаемого решения (как навыки).
	if not _is_valid_turn(peer_id) or not pending.is_empty():
		return false
	if not _card_available(peer_id, card_id):
		return false
	var price := _card_price(peer_id, card_id)
	_add_money(peer_id, -price, "money_cards_out")
	var cards := _cards_of(peer_id)
	cards[card_id] = {"lap": int(players[peer_id].get("laps", 0)), "used": false}
	players[peer_id]["cards"] = cards
	stats["cards_bought"] = int(stats.get("cards_bought", 0)) + 1
	stats["card_spend"] = int(stats.get("card_spend", 0)) + price
	_stat_p(peer_id, "cards_bought_count", 1)
	if not sim_fast:
		_logger().debug("DECISION", "player=%d action=buy_card card=%s amount=%d reason=lap_advantage" % [peer_id, card_id, price])
	_log_key("card_bought", [{"player": peer_id}, {"card": card_id}, price])
	_queue_narration("narr_card_bought_detail", [{"player": peer_id}, {"card": card_id}, price])
	if card_id == "all_fixed":
		# Цена репутации: очки праведности не растут, пока режим активен,
		# и сразу −5 очков (см. _add_points).
		_add_points(peer_id, -12, "cards")
	_broadcast_state()
	return true


func _tiebreak_value(peer_id: int) -> int:
	# Победа — по очкам заповедей; деньги + акции решают только при
	# равенстве очков.
	if not players.has(peer_id):
		return 0
	return int(players[peer_id].get("money", 0)) + _share_value(peer_id) + _asset_value_of(peer_id)


func _shares_of(peer_id: int, tile_index: int) -> int:
	if not players.has(peer_id):
		return 0
	var shares: Dictionary = players[peer_id].get("shares", {})
	return int(shares.get(str(tile_index), 0))


func _set_shares(peer_id: int, tile_index: int, amount: int) -> void:
	if not players.has(peer_id):
		return
	var shares: Dictionary = players[peer_id].get("shares", {})
	if amount <= 0:
		shares.erase(str(tile_index))
	else:
		shares[str(tile_index)] = amount
	players[peer_id]["shares"] = shares


func _enterprise_base_value(tile_index: int) -> int:
	if tile_index < 0 or tile_index >= tiles.size():
		return 0
	return int(tiles[tile_index].get("value", 0))


func _enterprise_value(tile_index: int) -> int:
	# Текущая рыночная стоимость предприятия (после переоценок).
	var base := _enterprise_base_value(tile_index)
	if base <= 0:
		return 0
	return int(enterprise_values.get(str(tile_index), base))


func _enterprise_total_value() -> int:
	var total := 0
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise":
			total += _enterprise_value(i)
	return total


func _share_money_value(tile_index: int, nominal_amount: int) -> int:
	# Денежная стоимость номинальных акций по текущей цене предприятия.
	var base := _enterprise_base_value(tile_index)
	if base <= 0 or nominal_amount <= 0:
		return 0
	return int(round(float(nominal_amount) * float(_enterprise_value(tile_index)) / float(base)))


func _share_value(peer_id: int) -> int:
	if not players.has(peer_id):
		return 0
	var total := 0
	var shares: Dictionary = players[peer_id].get("shares", {})
	for key in shares.keys():
		total += _share_money_value(int(key), int(shares[key]))
	return total


func _enterprise_owned_total(tile_index: int) -> int:
	var total := 0
	for peer_id in player_order:
		total += _shares_of(int(peer_id), tile_index)
	return total


func _majority_owner(tile_index: int) -> int:
	# Хозяин предприятия: владелец больше половины его стоимости, иначе -1.
	if tile_index < 0 or tile_index >= tiles.size():
		return -1
	var value := int(tiles[tile_index].get("value", 0))
	if value <= 0:
		return -1
	for peer_id in player_order:
		if _shares_of(int(peer_id), tile_index) * 2 > value:
			return int(peer_id)
	return -1


func _shareholders_text(tile_index: int, compact: bool, bbcode: bool = false) -> String:
	var value := maxi(int(tiles[tile_index].get("value", 0)), 1)
	var parts: Array[String] = []
	for peer_id in player_order:
		var amount := _shares_of(int(peer_id), tile_index)
		if amount > 0:
			var pct := int(round(100.0 * float(amount) / float(value)))
			if compact:
				parts.append("%s %d%%" % [_display_short_name(int(peer_id)), pct])
			else:
				parts.append("%s — %d %s (%d%%, %d %s)%s" % [_player_link(int(peer_id), _display_name(int(peer_id))) if bbcode else _display_name(int(peer_id)), amount, _tr("shares_word"), pct, _share_money_value(tile_index, amount), _tr("coins"), _tr("popup_owner_suffix") if amount * 2 > value else ""])
	return " · ".join(parts)


func _make_sfx_stream(kind: String) -> AudioStreamWAV:
	# Процедурные сигналы 80-150 мс, без файлов: тон с огибающей / шум.
	if _sfx_cache.has(kind):
		return _sfx_cache[kind]
	var rate := 22050
	var duration := 0.12
	var freq_a := 880.0
	var freq_b := 1320.0
	match kind:
		"dice":
			duration = 0.09
		"event":
			duration = 0.14
			freq_a = 660.0
			freq_b = 990.0
	var frames := int(rate * duration)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in frames:
		var t := float(i) / float(rate)
		var env := sin(PI * float(i) / float(frames))
		var sample := 0.0
		if kind == "dice":
			sample = rng.randf_range(-0.7, 0.7) * env
		else:
			var freq := freq_a if i < frames / 2 else freq_b
			sample = sin(TAU * freq * t) * 0.55 * env
		var value := int(clampf(sample, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, value)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.data = data
	_sfx_cache[kind] = stream
	return stream


func _play_sfx(kind: String) -> void:
	if sfx_volume <= 0.01 or test_mode != "":
		return
	var player: AudioStreamPlayer = null
	for candidate in _sfx_players:
		if is_instance_valid(candidate) and not candidate.playing:
			player = candidate
			break
	if player == null:
		if _sfx_players.size() >= 4:
			return
		player = AudioStreamPlayer.new()
		add_child(player)
		_sfx_players.append(player)
	player.stream = _make_sfx_stream(kind)
	player.volume_db = linear_to_db(maxf(sfx_volume, 0.01))
	player.play()


func _maybe_turn_quip() -> void:
	_human_turns_since_quip += 1
	if _human_turns_since_quip < _quip_threshold:
		return
	_human_turns_since_quip = 0
	_quip_threshold = randi_range(2, 4)
	if _quip_deck.is_empty():
		_quip_deck = range(1, 21)
		_quip_deck.shuffle()
	var quip_index := int(_quip_deck.pop_back())
	_show_tooltip_plate(_tr("turn_quip_%d" % quip_index))


func _detect_turn_sfx_and_quips() -> void:
	if phase != "playing":
		_last_current_for_sfx = -999
		return
	var current_id := _current_player_id()
	var actor_is_bot := players.has(current_id) and bool(players[current_id].get("is_bot", false))
	var instant_bot := actor_is_bot and not animate_bot_turns
	if current_id != _last_current_for_sfx:
		var first := _last_current_for_sfx == -999
		_last_current_for_sfx = current_id
		if not first and current_id == _my_id() and not actor_is_bot:
			_play_sfx("your_turn")
			_maybe_turn_quip()
	var dice_sig := "%d+%d|%d" % [int(last_dice[0]), int(last_dice[1]), current_id]
	if dice_sig != _last_dice_sig:
		var had_dice := _last_dice_sig != ""
		_last_dice_sig = dice_sig
		if had_dice and int(last_dice[0]) > 0 and not instant_bot and (not test_run_active or test_visualization_enabled):
			_play_sfx("dice")
	var pending_sig := str(pending.get("kind", "")) + "|" + str(pending.get("actor", -1))
	if pending_sig != _last_pending_sig:
		var had_pending := _last_pending_sig != ""
		_last_pending_sig = pending_sig
		if had_pending and str(pending.get("kind", "")) in ["question", "event", "trial", "tithe", "contract"] and not instant_bot and (not test_run_active or test_visualization_enabled):
			_play_sfx("event")


func _refresh_ui() -> void:
	if lobby_box == null:
		return
	lobby_box.visible = false  # legacy controls hidden, LobbyHub presents
	if lobby_hub != null:
		lobby_hub.visible = phase == "lobby"
	game_box.visible = phase != "lobby"
	var network_active := _network_active() and not is_bot_game
	host_button.disabled = network_active
	if relay_host_button != null:
		relay_host_button.disabled = network_active
	if invite_button != null:
		invite_button.visible = relay_room_code != "" and is_host
	join_button.disabled = false
	if lobby_join_button != null:
		lobby_join_button.disabled = is_connected and not is_host
	bot_button.disabled = false  # Solo always resets network first
	name_edit.editable = not network_active
	role_option.disabled = network_active
	if role_righteous_button != null:
		role_righteous_button.disabled = network_active
	if role_businessman_button != null:
		role_businessman_button.disabled = network_active
	if confession_option != null:
		confession_option.disabled = false
	if cancel_network_button != null:
		cancel_network_button.visible = phase == "lobby" and network_active
	start_button.visible = is_host and phase == "lobby" and not is_bot_game
	start_button.disabled = player_order.size() < 2 or player_order.size() > MAX_PLAYERS
	laps_option.disabled = network_active and not is_host
	if lobby_bot_option != null:
		lobby_bot_option.disabled = network_active and not is_host

	if player_order.is_empty():
		lobby_players_label.text = _bidi(_tr("players_none"))
	else:
		var lines: Array[String] = []
		for peer_id in player_order:
			var suffix := _tr("host_suffix") if int(peer_id) == 1 and not is_bot_game else ""
			lines.append("• %s — %s, %s%s" % [_display_name(int(peer_id)), _role_name(str(players[peer_id].get("role", "sage"))), _confession_name(_confession_of(int(peer_id))), suffix])
		lobby_players_label.text = _bidi((_tr("players_count") + "\n%s") % [player_order.size(), MAX_PLAYERS, "\n".join(lines)])

	_refresh_board()
	_refresh_sidebar()
	_detect_turn_sfx_and_quips()
	_refresh_live_statistics()

	_maybe_auto_end_turn()
	if phase == "finished" and not standings_shown and not standings.is_empty():
		standings_shown = true
		_show_standings()


func _tile_detail_text(i: int) -> String:
	var tile: Dictionary = tiles[i]
	match str(tile.get("type", "")):
		"enterprise":
			var change_pct := int(enterprise_changes.get(str(i), 0))
			var arrow := ""
			if change_pct > 0:
				arrow = " ▲%d%%" % change_pct
			elif change_pct < 0:
				arrow = " ▼%d%%" % absi(change_pct)
			var detail := "%d%s · " % [_enterprise_value(i), arrow] + _tr("tile_stake_short") % int(tile.get("stake", 0))
			var holders := _shareholders_text(i, true)
			if holders != "":
				detail += "\n" + holders
			var owner := _majority_owner(i)
			if owner > 0:
				detail += "\n★ " + _display_name(owner)
			return detail
		"loss":
			var detail := _tr("tile_loss") % int(tile.get("loss", 0))
			if bool(tile.get("prison", false)):
				detail += "\n" + _tr("tile_skip")
			return detail
		"mitzvah", "start":
			return _tr("tile_mitzvah") % MITZVAH_ONLY_POINTS
	return ""


func _board_themes() -> Dictionary:
	if not board_themes.is_empty():
		return board_themes
	board_themes = BOARD_THEME_FALLBACK.duplicate(true)
	# Редактируемый конфиг: user:// перекрывает встроенный res:// без пересборки.
	for path in ["user://board_themes.json", "res://board_themes.json"]:
		if FileAccess.file_exists(path):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary:
				for theme_id in BOARD_THEME_ORDER:
					if (parsed as Dictionary).has(theme_id) and (parsed as Dictionary)[theme_id] is Dictionary:
						(board_themes[theme_id] as Dictionary).merge((parsed as Dictionary)[theme_id], true)
				break
	return board_themes


func _board_palette(key: String) -> Color:
	var palette: Dictionary = _board_themes().get(board_theme, BOARD_THEME_FALLBACK["classic_parchment"])
	var fallback: Dictionary = BOARD_THEME_FALLBACK["classic_parchment"]
	return _adjust(Color.html(str(palette.get(key, fallback.get(key, "#FFFFFF")))))


func _sync_icon_palette() -> void:
	TileIcon.set_palette(_board_palette("icon_primary_color"), _board_palette("icon_accent_color"), _board_palette("trim_gold_color"), _board_palette("glow_color"))
	for node in get_tree().get_nodes_in_group("board_theme_icons"):
		if node is TileIcon and is_instance_valid(node):
			(node as TileIcon).set_icon((node as TileIcon).icon_kind, (node as TileIcon).icon_colour)
	# TileIcon вне группы (кнопки/клетки) перерисовываются через _apply_theme/_refresh_board.
	for node in find_children("*", "TileIcon", true, false):
		if node is TileIcon:
			(node as TileIcon).queue_redraw()


func _apply_board_theme(theme_id: String) -> void:
	if theme_id not in BOARD_THEME_ORDER:
		theme_id = "classic_parchment"
	board_theme = theme_id
	_tile_style_keys.clear()
	_token_style_keys.clear()
	_action_signature = ""
	_sync_icon_palette()
	_apply_theme()
	_layout_board_tiles()
	_refresh_board()
	_refresh_ui()


func _skin_colour(hex: String) -> Color:
	if not hex.begins_with("#"):
		return _theme_colour(hex)  # palette role, e.g. accent/tile_business
	# Исторические hex референса — роли палитры board_theme, поэтому смена
	# темы перекрашивает фон, пергамент, рамки, кнопки и витражное свечение.
	match hex.to_upper():
		"#1B201E": return _board_palette("bg_arena")
		"#262D2A": return _board_palette("bg_tile")
		"#E8DEC3", "#EFE9D5": return _board_palette("bg_parchment")
		"#231A10": return _board_palette("text")
		"#5C492E": return _board_palette("text").lerp(_board_palette("bg_parchment"), 0.35)
		"#7A653A", "#B89F6D", "#B8860B", "#C8962E": return _board_palette("trim_gold_color")
		"#D9B86C", "#D8B467", "#D4AF37", "#F0D488": return _board_palette("glow_color")
		"#2D5A43", "#2E7D55", "#1E3F20": return _board_palette("button_primary")
		"#67A883": return _board_palette("icon_accent_color")
		"#2B5B84", "#2E689E", "#388BFD": return _board_palette("button_secondary")
		"#68A4D8": return _board_palette("icon_accent_color")
		"#B8532A", "#A83838", "#D9531E": return _board_palette("button_danger")
		"#E68B65", "#C94A38": return _board_palette("glow_color")
		_: return Color.html(hex)


func _skin_kind_colours(tile: Dictionary) -> Array:
	# Двухцветные иконки референса: [тёмный фон-акцент, светлая иконка].
	var kind := str(tile.get("kind", tile.get("type", "")))
	if kind in ["enterprise", "business"]:
		return [_skin_colour("#2B5B84"), _skin_colour("#68A4D8")]
	if kind in ["loss", "penalty"]:
		return [_skin_colour("#B8532A"), _skin_colour("#E68B65")]
	if kind == "start":
		return [_skin_colour("#7A653A"), _skin_colour("#D9B86C")]
	return [_skin_colour("#2D5A43"), _skin_colour("#67A883")]


func _skin_style(bg: Color, border: Color, width: int = 2, radius: int = 6, shadow: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(width)  # 1.5px референса: Godot целочисленно, берём 2
	style.set_corner_radius_all(radius)
	style.corner_detail = 8
	style.anti_aliasing = true
	style.shadow_color = shadow if shadow.a > 0.0 else Color(0, 0, 0, 0.38)
	style.shadow_size = 12 if shadow.a > 0.0 else 5
	style.shadow_offset = Vector2(0, 2)
	return style


func _apply_board_skin(skin: String) -> void:
	# Мгновенное применение из настроек, без пересборки сцены.
	if skin not in ["accordion", "floating_cards", "stained_track", "focus_lens"]:
		skin = "accordion"
	board_skin = skin
	_tile_style_keys.clear()
	_token_style_keys.clear()
	apply_board_layout(board_layout_position)
	_apply_theme()
	_layout_board_tiles()
	_refresh_board()


func _apply_skin_chrome() -> void:
	# Арена/пергамент референса поверх темы: фон, поле, хаб, правая колонка.
	if bg_rect != null:
		bg_rect.color = _skin_colour("#1B201E")
	if top_hud != null:
		top_hud.add_theme_stylebox_override("panel", _skin_style(_skin_colour("#1B201E"), _skin_colour("#7A653A"), 1, 6))
	if board_panel != null:
		board_panel.add_theme_stylebox_override("panel", _skin_style(_skin_colour("#1B201E"), _skin_colour("#7A653A"), 1, 6))
	if board_bg != null:
		board_bg.add_theme_stylebox_override("panel", _skin_style(_skin_colour("#1B201E"), _skin_colour("#7A653A"), 2, 6))
	if centre_board_hub != null:
		centre_board_hub.add_theme_stylebox_override("panel", _skin_style(_theme_colour("centre"), _theme_colour("border"), 2, 14))
	for panel in [action_log_panel, player_info_panel]:
		if panel != null:
			panel.add_theme_stylebox_override("panel", _skin_style(_skin_colour("#E8DEC3"), _skin_colour("#B89F6D"), 2, 6))
	for label in [sidebar_journal_label, sidebar_quick_label, sidebar_professions_label]:
		if label != null:
			label.add_theme_color_override("font_color", _skin_colour("#231A10"))
	if centre_card_header != null:
		centre_card_header.add_theme_stylebox_override("panel", _plaque_style())
		if centre_card_label != null:
			centre_card_label.add_theme_color_override("font_color", _skin_colour("#231A10"))
	if quick_action_buttons.size() > 2 and quick_action_buttons[2] != null:
		var cards_btn: Button = quick_action_buttons[2]
		cards_btn.add_theme_stylebox_override("normal", _skin_style(_skin_colour("#E8DEC3"), _skin_colour("#B89F6D"), 2, 6))
		cards_btn.add_theme_stylebox_override("hover", _skin_style(_skin_colour("#E8DEC3").lightened(0.05), _skin_colour("#D9B86C"), 2, 6))
		cards_btn.add_theme_stylebox_override("pressed", _skin_style(_skin_colour("#E8DEC3").darkened(0.06), _skin_colour("#B89F6D"), 2, 6))
		for cname2 in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			cards_btn.add_theme_color_override(cname2, _skin_colour("#231A10"))
	if log_line_button != null:
		var log_style := _skin_style(_skin_colour("#E8DEC3"), _skin_colour("#B89F6D"), 1, 6)
		log_style.content_margin_left = 46.0
		log_style.content_margin_right = 10.0
		log_line_button.add_theme_stylebox_override("normal", log_style)
		log_line_button.add_theme_stylebox_override("hover", _skin_style(_skin_colour("#E8DEC3").lightened(0.05), _skin_colour("#D9B86C"), 2, 6))
		log_line_button.add_theme_stylebox_override("pressed", _skin_style(_skin_colour("#E8DEC3").darkened(0.06), _skin_colour("#B89F6D"), 2, 6))
		for cname in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			log_line_button.add_theme_color_override(cname, _skin_colour("#231A10"))
	if turn_label != null:
		_style_manuscript_label(turn_label)
		var turn_scroll := turn_label.get_parent().get_parent() as PanelContainer
		if turn_scroll != null:
			turn_scroll.add_theme_stylebox_override("panel", _plaque_style())
	if centre_card_label != null:
		_style_manuscript_label(centre_card_label)
	if action_title != null:
		_style_manuscript_label(action_title, false)
	if dice_label != null:
		dice_label.add_theme_color_override("font_color", _skin_colour("#D9B86C"))


func _stained_glow(tile: Dictionary) -> Color:
	match str(tile.get("type", "")):
		"enterprise":
			return _skin_colour("#B07D2B")  # золото-коричневый бизнес
		"loss":
			return _skin_colour("#C8962E")  # золотая витражная подсветка вместо красной обводки
		"start":
			return _skin_colour("#3D648C")  # синяя сталь
		_:
			return _skin_colour("#2E7D55")  # изумруд


func _update_stained_overlay() -> void:
	# Медальон активной клетки + витражный мост к центральной плашке.
	if stained_bridge == null or stained_medallion == null:
		return
	var show := board_skin == "stained_track" and active_tile_index >= 0 and phase != "lobby" and active_tile_index < tiles.size()
	stained_bridge.visible = show
	stained_medallion.visible = show
	if not show:
		return
	var rect := _tile_rect(active_tile_index)
	var glow := _stained_glow(tiles[active_tile_index])
	var d := minf(rect.size.x, rect.size.y) * 1.15
	var inward := (Vector2(board_w, board_h) * 0.5 - rect.get_center()).normalized()
	var centre := rect.get_center() + inward * minf(rect.size.x, rect.size.y) * 0.42
	stained_medallion.position = centre - Vector2(d, d) * 0.5
	stained_medallion.size = Vector2(d, d)
	var mstyle := _skin_style(glow, _skin_colour("#D9B86C"), 3, int(d * 0.5), Color(glow.r, glow.g, glow.b, 0.85))
	mstyle.corner_detail = 24
	stained_medallion.add_theme_stylebox_override("panel", mstyle)
	if stained_medallion_icon != null:
		stained_medallion_icon.set_icon(str(tiles[active_tile_index].get("icon", "")), Color.WHITE)
		var isz := d * 0.58
		stained_medallion_icon.position = Vector2(d, d) * 0.5 - Vector2(isz, isz) * 0.5
		stained_medallion_icon.size = Vector2(isz, isz)
	# Мост: полупрозрачная светящаяся полоса от медальона к плашке хаба.
	var hub := _centre_panel_rect()
	var target := Vector2(hub.position.x + hub.size.x * 0.5, hub.position.y + 26.0)
	var delta := target - centre
	var length := maxf(delta.length() - d * 0.4, 10.0)
	stained_bridge.size = Vector2(length, maxf(d * 0.42, 18.0))
	stained_bridge.position = centre + delta.normalized() * d * 0.35
	stained_bridge.pivot_offset = Vector2(0, stained_bridge.size.y * 0.5)
	stained_bridge.rotation = delta.angle()
	stained_bridge.color = Color(glow.r, glow.g, glow.b, 0.38)


func _update_skin_card() -> void:
	# floating_cards: плавающая пергаментная карточка над периметром;
	# stained_track: именная плашка-медальон у активной клетки.
	# Слой поля (z=25, под фишками 30 и модалками layer=10).
	if skin_card == null:
		return
	var show := board_skin == "floating_cards" and active_tile_index >= 0 and phase != "lobby"
	skin_card.visible = show
	if not show:
		return
	var rect := _tile_rect(active_tile_index)
	var card_size := Vector2(190, 96) if board_skin == "floating_cards" else Vector2(170, 54)
	var centre := rect.get_center()
	var inward := Vector2(board_origin.x + board_w * 0.5, board_origin.y + board_h * 0.5) - centre
	var pos := centre + inward.normalized() * (rect.size.length() * 0.5 + card_size.length() * 0.28) - card_size * 0.5
	pos.x = clampf(pos.x, board_origin.x + 6.0, board_origin.x + board_w - card_size.x - 6.0)
	pos.y = clampf(pos.y, board_origin.y + 6.0, board_origin.y + board_h - card_size.y - 6.0)
	# Не перекрывать центральные кнопки: запретная зона — верх хаба с
	# кнопками; карточка уходит под них в пустую часть центра.
	var hub := _centre_panel_rect()
	var button_zone := Rect2(hub.position, Vector2(hub.size.x, hub.size.y * 0.60))
	if Rect2(pos, card_size).intersects(button_zone):
		pos.y = button_zone.position.y + button_zone.size.y + 8.0
		pos.x = clampf(centre.x - card_size.x * 0.5, board_origin.x + 6.0, board_origin.x + board_w - card_size.x - 6.0)
		if pos.y + card_size.y > board_origin.y + board_h - 6.0:
			pos.y = button_zone.position.y - card_size.y - 8.0
	skin_card.position = pos
	skin_card.size = card_size
	skin_card.z_index = 25
	var tile: Dictionary = tiles[active_tile_index]
	var colours := _skin_kind_colours(tile)
	skin_card.add_theme_stylebox_override("panel", _skin_style(_skin_colour("#E8DEC3"), _skin_colour("#D9B86C"), 2, 6, Color(0, 0, 0, 0.45)))
	if skin_card_icon != null:
		skin_card_icon.set_icon(str(tile.get("icon", "")), colours[0])
		skin_card_icon.position = Vector2(10, 10)
		skin_card_icon.size = Vector2(40, 40) if board_skin == "floating_cards" else Vector2(32, 32)
	if skin_card_label != null:
		skin_card_label.text = _bidi(_tile_name(active_tile_index))
		skin_card_label.add_theme_color_override("font_color", _skin_colour("#231A10"))
		skin_card_label.position = Vector2(56, 8)
		skin_card_label.size = Vector2(card_size.x - 64, 30)
	if skin_card_detail != null:
		skin_card_detail.visible = board_skin == "floating_cards"
		skin_card_detail.text = _bidi(_tile_detail_text(active_tile_index))
		skin_card_detail.add_theme_color_override("font_color", _skin_colour("#5C492E"))
		skin_card_detail.position = Vector2(56, 40)
		skin_card_detail.size = Vector2(card_size.x - 64, card_size.y - 46)


func _refresh_board() -> void:
	if tile_panels.is_empty():
		return
	if board_container != null and board_container.size.x >= 50.0 and absf(board_w - board_container.size.x) > 2.0 or absf(board_h - board_container.size.y) > 2.0:
		_on_board_panel_resized()
	for _tp in tile_panels:
		(_tp as Control).visible = true
	if board_bg != null:
		board_bg.visible = true
	if centre_board_hub != null:
		centre_board_hub.visible = true
	var current_id := _current_player_id()
	if phase == "playing" and players.has(current_id) and anim_queues.get(current_id, []).is_empty() and not _tile_step_busy.get(current_id, false) and not (_tile_scale_tween != null and _tile_scale_tween.is_valid() and _tile_scale_tween.is_running()):
		_set_active_tile(int(players[current_id].get("position", -1)), false)
	var corner_indices := _corner_tile_indices()
	for i in tiles.size():
		var tile: Dictionary = tiles[i]
		var text := _tile_name(i)
		if i in [0, 10, 20, 30]:
			text = {0: "Старт", 10: "Суд", 20: "Биржа", 30: "Банк"}[i] if language == "ru" else ("Start" if i == 0 else _tile_name(i))
		var detail := _tile_detail_text(i)
		if tile_labels[i].text != _bidi(text):
			tile_labels[i].text = _bidi(text)
		if i < tile_detail_labels.size() and tile_detail_labels[i].text != _bidi(detail):
			tile_detail_labels[i].text = _bidi(detail)
		var is_active := i == active_tile_index
		var is_current_tile := phase == "playing" and players.has(current_id) and int(players[current_id].get("position", -1)) == i
		var is_pending_tile := int(pending.get("tile", -1)) == i and str(pending.get("kind", "")) in ["action", "question"]
		var style_key := "%s|%s|%.2f|%.2f|%s|%s|%s|%d" % [board_skin, theme_name, contrast, brightness, "active" if is_active else "passive", text, detail, current_id]
		if _tile_style_keys.size() <= i:
			_tile_style_keys.resize(tiles.size())
		if str(_tile_style_keys[i]) != style_key:
			_tile_style_keys[i] = style_key
			var colours := _skin_kind_colours(tile)
			tile_strips[i].color = colours[0]
			var expanded := board_skin in ["accordion", "focus_lens"] and is_active
			if expanded:
				# Активная клетка — пергаментная карточка.
				tile_panels[i].add_theme_stylebox_override("panel", _skin_style(_skin_colour("#E8DEC3"), _skin_colour("#B89F6D"), 2, 6, Color(0, 0, 0, 0.45)))
				tile_labels[i].add_theme_color_override("font_color", _skin_colour("#231A10"))
				if i < tile_detail_labels.size():
					tile_detail_labels[i].add_theme_color_override("font_color", _theme_colour("text").lerp(_theme_colour("tile"), 0.35))
				if i < tile_icons.size():
					tile_icons[i].set_icon(str(tile.get("icon", "")), colours[0])
			else:
				var border: Color = colours[0]
				var width := 2
				var shadow := Color(0, 0, 0, 0)
				if board_skin == "floating_cards" and (is_active or is_current_tile):
					border = _skin_colour("#D9B86C")  # золотая подсветка фиксированного периметра
					width = 3
					shadow = Color(0.85, 0.72, 0.42, 0.55)
				elif board_skin == "stained_track" and (is_active or is_current_tile or is_pending_tile):
					# Свечение цветом текущего игрока.
					var glow := _stained_glow(tile)  # изумруд/сапфир/золото по типу клетки
					border = glow
					width = 3
					shadow = Color(glow.r, glow.g, glow.b, 0.75)
				elif is_active or is_pending_tile or is_current_tile:
					border = _skin_colour("#D9B86C")
					width = 3
				var tile_bg := _theme_colour("tile").lerp(_theme_colour("accent2"), 0.28) if (is_active or is_current_tile or is_pending_tile) else _theme_colour("tile")
				var style := _skin_style(tile_bg, border, width, 8, shadow)
				# Этап 3D-объёма (базовый bevel): фаска, внутренняя/внешняя тень.
				style.border_width_top = width + 1
				style.border_width_left = width + 1
				style.border_width_bottom = width + 2
				style.border_width_right = width + 2
				style.shadow_size = 10 if is_active else 6
				style.shadow_offset = Vector2(2, 3)
				if i in corner_indices:
					style.set_corner_radius_all(12)  # corner medallions, slightly larger
				tile_panels[i].add_theme_stylebox_override("panel", style)
				tile_labels[i].add_theme_color_override("font_color", _theme_colour("text"))
				if i < tile_detail_labels.size():
					tile_detail_labels[i].add_theme_color_override("font_color", _theme_colour("text").lerp(_theme_colour("tile"), 0.35))
				if i < tile_icons.size():
					tile_icons[i].set_icon(str(tile.get("icon", "")), colours[0] if (is_active or is_current_tile) else colours[1])
	_layout_board_tiles()
	_sync_tokens()

func _token_target_position(peer_id: int) -> Vector2:
	# Круглые жетоны вдоль верхнего края клетки, слоты только среди
	# стоящих на этой клетке: без перекрытий и без закрытия подписей.
	var tile_index := int(displayed_pos.get(peer_id, 0))
	var rect := _tile_rect(tile_index)
	var occupants: Array = []
	for pid_variant in player_order:
		var pid := int(pid_variant)
		if int(displayed_pos.get(pid, -1)) == tile_index:
			occupants.append(pid)
	var slot := maxi(occupants.find(peer_id), 0)
	var d := minf(22.0, rect.size.y / 3.0 - 2.0)
	var per_row := maxi(int((rect.size.x - 4.0) / (d + 2.0)), 1)
	var col := slot % per_row
	var row := slot / per_row
	var used := minf(float(mini(occupants.size(), per_row)) * (d + 2.0) - 2.0, rect.size.x - 4.0)
	var x := rect.position.x + (rect.size.x - used) * 0.5 + float(col) * (d + 2.0)
	var y := rect.position.y + 2.0 + float(row) * (d + 2.0)
	return Vector2(x, y)  # always top-third slot, never over icon/price


func _sync_tokens() -> void:
	if token_layer == null:
		return
	for peer_id in token_nodes.keys():
		if not players.has(peer_id):
			token_nodes[peer_id].queue_free()
			token_nodes.erase(peer_id)
			displayed_pos.erase(peer_id)
			anim_queues.erase(peer_id)
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		if not players.has(peer_id):
			continue
		var player: Dictionary = players[peer_id]
		if not token_nodes.has(peer_id):
			var token := Panel.new()
			token.custom_minimum_size = Vector2(22, 22)
			token.size = Vector2(22, 22)
			token.mouse_filter = Control.MOUSE_FILTER_STOP
			token.gui_input.connect(_on_token_gui_input.bind(peer_id))
			var initial := _make_label("", 24)
			initial.set_anchors_preset(Control.PRESET_FULL_RECT)
			initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			initial.mouse_filter = Control.MOUSE_FILTER_IGNORE
			token.add_child(initial)
			for ring_i in range(2):
				var ring := Panel.new()
				ring.name = "ActiveRing%d" % ring_i
				var inset := -4.0 - float(ring_i) * 4.0
				ring.position = Vector2(inset, inset)
				ring.size = Vector2(26.0 - inset * 2.0, 26.0 - inset * 2.0)
				ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
				ring.visible = false
				var ring_style := StyleBoxFlat.new()
				ring_style.bg_color = Color(0, 0, 0, 0)
				ring_style.border_color = Color.html("#FFD873") if ring_i == 0 else Color(0.45, 0.95, 0.85, 0.85)
				ring_style.set_border_width_all(2)
				ring_style.set_corner_radius_all(int(ring.size.x * 0.5))
				ring_style.corner_detail = 24
				ring_style.shadow_color = Color(1.0, 0.85, 0.45, 0.75)
				ring_style.shadow_size = 6
				ring.add_theme_stylebox_override("panel", ring_style)
				token.add_child(ring)
			token_layer.add_child(token)
			token_nodes[peer_id] = token
			displayed_pos[peer_id] = int(player.get("position", 0))
			anim_queues[peer_id] = []
			token.position = _token_target_position(peer_id)
		var token: Panel = token_nodes[peer_id]
		token.size = Vector2(22, 22)
		token.visible = phase != "lobby" and not bool(player.get("left", false))
		var colour := _player_colour(int(player.get("colour_index", 0)))
		var is_active_token := peer_id == _current_player_id() and phase == "playing"
		token.scale = Vector2(1.18, 1.18) if is_active_token else Vector2.ONE
		token.pivot_offset = Vector2(11, 11)
		token.z_index = 32 if is_active_token else 30
		var token_key := "%s|%.2f|%.2f|%d|%s" % [theme_name, contrast, brightness, int(player.get("colour_index", 0)), str(is_active_token)]
		if str(_token_style_keys.get(peer_id, "")) != token_key:
			_token_style_keys[peer_id] = token_key
			var style := StyleBoxFlat.new()
			style.bg_color = colour
			style.border_color = _skin_colour("#D9B86C")
			style.set_border_width_all(5 if is_active_token else 3)
			style.shadow_color = Color(0.85, 0.72, 0.42, 0.85) if is_active_token else Color(0, 0, 0, 0.45)
			style.shadow_size = 8 if is_active_token else 4
			style.shadow_offset = Vector2(0, 2)
			style.set_corner_radius_all(11)
			style.corner_detail = 16
			style.anti_aliasing = true
			token.add_theme_stylebox_override("panel", style)
		for ring_i in range(2):
			var ring_node := token.get_node_or_null("ActiveRing%d" % ring_i) as Panel
			if ring_node != null:
				ring_node.visible = is_active_token
		var initial_label := token.get_child(0) as Label
		initial_label.text = _bidi(_display_short_name(peer_id))
		initial_label.add_theme_font_size_override("font_size", 11 if initial_label.text.length() > 1 else 14)
		initial_label.add_theme_color_override("font_color", _readable_on(colour))
		if anim_queues.get(peer_id, []).is_empty():
			token.position = _token_target_position(peer_id)


func _queue_token_animation(peer_id: int, new_position: int) -> void:
	var is_bot_peer := players.has(peer_id) and bool(players[peer_id].get("is_bot", false))
	if sim_fast or not token_animation_enabled or (test_run_active and not test_visualization_enabled) or (is_bot_peer and not animate_bot_turns and not (test_run_active and test_visualization_enabled)):
		displayed_pos[peer_id] = new_position
		anim_queues[peer_id] = []
		if token_nodes.has(peer_id):
			token_nodes[peer_id].position = _token_target_position(peer_id)
		return
	if not displayed_pos.has(peer_id):
		displayed_pos[peer_id] = new_position
		return
	var from := int(displayed_pos[peer_id])
	var queue: Array = anim_queues.get(peer_id, [])
	if not queue.is_empty():
		from = int(queue[queue.size() - 1])
	var distance := (new_position - from + tiles.size()) % tiles.size()
	if distance == 0:
		return
	if distance > 12:
		# Телепорт / сброс игры — без анимации.
		displayed_pos[peer_id] = new_position
		anim_queues[peer_id] = []
		if token_nodes.has(peer_id):
			token_nodes[peer_id].position = _token_target_position(peer_id)
		return
	for step in range(1, distance + 1):
		queue.append((from + step) % tiles.size())
	anim_queues[peer_id] = queue


func _advance_token_step(peer_id: int) -> void:
	if _tile_step_busy.get(peer_id, false):
		return
	var queue: Array = anim_queues.get(peer_id, [])
	if queue.is_empty():
		return
	_tile_step_busy[peer_id] = true
	displayed_pos[peer_id] = int(queue.pop_front())
	anim_queues[peer_id] = queue
	var tween := _set_active_tile(int(displayed_pos[peer_id]), true)
	if tween != null and tween.is_valid():
		# Ждём твин, но с жёстким предохранителем: убитый/зависший твин не блокирует ход.
		var finished := [false]
		tween.finished.connect(func(): finished[0] = true, CONNECT_ONE_SHOT)
		var wait_started := Time.get_ticks_msec()
		while not finished[0] and Time.get_ticks_msec() - wait_started < 300:
			await get_tree().process_frame
	_tile_step_busy[peer_id] = false
	if not displayed_pos.has(peer_id):
		return
	if anim_queues.get(peer_id, []).is_empty() and token_animation_enabled and not sim_fast:
		_zoom_pending[peer_id] = int(displayed_pos[peer_id])


func _animate_tokens(delta: float) -> void:
	anim_timer += delta
	var step_due := anim_timer >= 0.21
	if step_due:
		anim_timer = 0.0
	for peer_id in token_nodes.keys():
		var token: Panel = token_nodes[peer_id]
		if not is_instance_valid(token):
			continue
		var queue: Array = anim_queues.get(peer_id, [])
		if step_due and not queue.is_empty() and not _tile_step_busy.get(int(peer_id), false):
			_advance_token_step(int(peer_id))
		var target := _token_target_position(int(peer_id))
		token.position = token.position.lerp(target, clampf(delta * 12.0, 0.0, 1.0))
		if _zoom_pending.has(int(peer_id)) and token.position.distance_to(target) < 8.0:
			var zoom_tile := int(_zoom_pending[int(peer_id)])
			_zoom_pending.erase(int(peer_id))
			_show_tile_zoom(zoom_tile)

func _zoom_target_rect(tile_index: int) -> Rect2:
	# п.39: увеличенная клетка — примерно треть экрана по ширине и высоте,
	# центр совпадает с клеткой, края не выходят за экран.
	var size := Vector2(board_side / 1.6, board_side / 3.0)
	var centre := _tile_rect(tile_index).get_center()
	var pos := Vector2(clampf(centre.x - size.x * 0.5, board_origin.x + 6.0, maxf(board_origin.x + board_w - size.x - 6.0, board_origin.x + 6.0)),
		clampf(centre.y - size.y * 0.5, board_origin.y + 6.0, maxf(board_origin.y + board_h - size.y - 6.0, board_origin.y + 6.0)))
	return Rect2(pos, size)


func _show_tile_zoom(tile_index: int) -> void:
	if not token_animation_enabled or zoom_panel == null:
		return
	if tile_index < 0 or tile_index >= tiles.size() or phase == "lobby":
		return
	zoom_tile_index = tile_index
	zoom_t = 0.0
	zoom_active = true
	var tile: Dictionary = tiles[tile_index]
	var type_colour := _tile_type_colour(tile)
	var bg := _theme_colour("tile").lerp(type_colour, 0.30)
	bg.a = 0.97
	zoom_panel.add_theme_stylebox_override("panel", _panel_style(bg, type_colour, 4, 14))
	zoom_strip.color = type_colour
	zoom_icon.set_icon(str(tile.get("icon", "")), type_colour if _contrast_ratio(type_colour, bg) >= 3.0 else _readable_on(bg))
	var text := _tile_name(tile_index)
	match str(tile.get("type", "")):
		"enterprise":
			text += "\n%d · " % _enterprise_value(tile_index) + _tr("tile_stake_short") % int(tile.get("stake", 0))
			var holders := _shareholders_text(tile_index, true)
			if holders != "":
				text += "\n" + holders
		"loss":
			text += "\n" + _tr("tile_loss") % int(tile.get("loss", 0))
			if bool(tile.get("prison", false)):
				text += "\n" + _tr("tile_skip")
		_:
			text += "\n" + _tr("tile_mitzvah") % MITZVAH_ONLY_POINTS
	zoom_label.text = _bidi(text)
	zoom_label.add_theme_color_override("font_color", _readable_on(bg))
	zoom_panel.visible = true
	_apply_zoom_rect(_tile_rect(tile_index))


func _apply_zoom_rect(rect: Rect2) -> void:
	zoom_panel.position = rect.position
	zoom_panel.size = rect.size
	zoom_strip.position = Vector2.ZERO
	zoom_strip.size = Vector2(rect.size.x, clampf(rect.size.y * 0.10, 8.0, 26.0))
	var icon_size := clampf(rect.size.y * 0.42, 24.0, 96.0)
	zoom_icon.position = Vector2(12.0, zoom_strip.size.y + 10.0)
	zoom_icon.size = Vector2(icon_size, icon_size)
	zoom_label.position = Vector2(icon_size + 24.0, zoom_strip.size.y + 8.0)
	zoom_label.size = Vector2(maxf(rect.size.x - icon_size - 36.0, 40.0), rect.size.y - zoom_strip.size.y - 16.0)
	zoom_label.add_theme_font_size_override("font_size", int(clampf(rect.size.y * 0.13, 13.0, 32.0)))


func _animate_zoom(delta: float) -> void:
	# Рост 0.35 c, пауза 1.1 c, сворачивание 0.35 c; не блокирует ввод.
	if not zoom_active or zoom_panel == null:
		return
	zoom_t += delta
	var from_rect := _tile_rect(zoom_tile_index)
	var to_rect := _zoom_target_rect(zoom_tile_index)
	var k := 1.0
	if zoom_t < 0.35:
		k = zoom_t / 0.35
	elif zoom_t > 1.45:
		k = clampf(1.0 - (zoom_t - 1.45) / 0.35, 0.0, 1.0)
	if zoom_t >= 1.8:
		zoom_active = false
		zoom_panel.visible = false
		return
	var eased := k * k * (3.0 - 2.0 * k)
	_apply_zoom_rect(Rect2(from_rect.position.lerp(to_rect.position, eased), from_rect.size.lerp(to_rect.size, eased)))


func _refresh_sidebar() -> void:
	if turn_label == null:
		return
	var my_id := _my_id()
	var current_id := _current_player_id()
	if phase == "finished":
		turn_label.text = _bidi(_tr("game_over"))
	elif phase == "playing":
		turn_label.text = _bidi((_tr("your_turn") % _display_name(current_id)) if current_id == my_id else _tr("turn_of") % _display_name(current_id))
	else:
		turn_label.text = ""

	if hud_resources_label != null and players.has(current_id):
		var hp: Dictionary = players[current_id]
		hud_resources_label.text = _bidi("%s · %s %d · %s %d\n%d %s (×%.1f) · %s %+d · %s %d/%d" % [ConceptRules.format_money(int(hp.get("money", 0))), _tr("shares_word"), _share_value(current_id), _tr("capital_word"), _capital_of(current_id), int(hp.get("points", 0)), _tr("points_short"), _player_coefficient(current_id), _tr("joy_short"), int(hp.get("joy", 0)), _tr("lap_word"), int(hp.get("laps", 0)), total_laps])
		if false:
			hud_resources_label.text = _bidi("%d %s · %s %d · %s %d\n%d %s (×%.1f) · %s %+d · %s %d/%d · %s" % [int(hp.get("money", 0)), _tr("coins"), _tr("shares_word"), _share_value(current_id), _tr("capital_word"), _capital_of(current_id), int(hp.get("points", 0)), _tr("points_short"), _player_coefficient(current_id), _tr("joy_short"), int(hp.get("joy", 0)), _tr("lap_word"), int(hp.get("laps", 0)), total_laps, _skills_text(current_id)])
	if players.has(current_id) and hud_stat_labels.size() == 4:
		var hp2: Dictionary = players[current_id]
		var pill_texts := ["👛 " + ConceptRules.format_money(int(hp2.get("money", 0))), "📈 %s %d" % [_tr("shares_word"), _share_value(current_id)], "📖 %s %d" % [_tr("points_short"), int(hp2.get("points", 0))], "😊 %s %+d" % [_tr("joy_short"), int(hp2.get("joy", 0))]]
		var pill_kinds := ["neutral", "enterprise", "spiritual", "gain"]
		for pill_i in range(4):
			(hud_stat_labels[pill_i] as Label).add_theme_color_override("font_color", Color.html(_highlight_colour(str(pill_kinds[pill_i]), _skin_colour("#1B201E"))))
			(hud_stat_labels[pill_i] as Label).text = _bidi(str(pill_texts[pill_i]))
			(hud_stat_labels[pill_i] as Label).tooltip_text = _bidi("%s %d · %s %d/%d" % [_tr("capital_word"), _capital_of(current_id), _tr("lap_word"), int(hp2.get("laps", 0)), total_laps])
	if hud_capital_label != null and players.has(current_id):
		if hud_stat_labels.size() > 3:
			(hud_stat_labels[3] as Label).add_theme_color_override("font_color", Color.html(_highlight_colour("loss" if int(players[current_id].get("joy", 0)) <= 0 else "gain", _skin_colour("#1B201E"))))
		hud_capital_label.add_theme_color_override("font_color", Color.html(_highlight_colour("neutral", _skin_colour("#1B201E"))))
		hud_capital_label.text = _bidi("%s %s · %s %d/%d" % [_tr("capital_word"), ConceptRules.format_money(_capital_of(current_id)), _tr("lap_word"), int(players[current_id].get("laps", 0)), total_laps])
	if hud_counter_buttons.size() == 2 and players.has(current_id):
		(hud_counter_buttons[0] as Button).text = str(_cards_of(current_id).size())
		(hud_counter_buttons[1] as Button).text = str(_skills_text(current_id).split(",").size() if _skills_text(current_id) != "" else 0)
	_refresh_centre_card(current_id)
	dice_label.visible = false
	dice_label.text = ""
	if dice_face_a != null:
		dice_face_a.visible = false
		dice_face_b.visible = false
	var face_bg := _theme_colour("panel")
	var face_pip := _readable_on(face_bg)
	if dice_face_a != null:
		dice_face_a.set_value(int(last_dice[0]), face_bg, face_pip)
		dice_face_b.set_value(int(last_dice[1]), face_bg, face_pip)
	if business_pct_label != null:
		business_pct_label.visible = false  # result lives in journal/card, no lone % in hub
		if last_business_shown:
			business_pct_label.text = _bidi(_business_pct_text(last_business_pct))
			var pct_colour := _adjust(Color.html("#2e7d32" if last_business_pct > 0 else ("#b91c1c" if last_business_pct < 0 else "#616161")))
			business_pct_label.add_theme_color_override("font_color", _contrast_safe(pct_colour, _theme_colour("centre")))

	var players_sig := "%s|%d|%d|%s|%.2f|%.2f" % [phase, current_id, _centre_selected_id, theme_name, contrast, brightness]
	for pid in player_order:
		if players.has(pid):
			var pp: Dictionary = players[pid]
			players_sig += "|%d:%s:%s:%d:%d:%d:%d:%d:%d:%s:%d:%s" % [int(pid), str(pp.get("name","")), str(pp.get("role","")), total_laps, int(pp.get("money", 0)), int(pp.get("points", 0)), int(pp.get("laps", 0)), int(pp.get("employer", 0)), int(pp.get("contract_laps_left", 0)), str(pp.get("left", false)), _share_value(int(pid)), str(pp.get("skip_next", false)) + ":" + _skills_text(int(pid)) + ":" + str(pp.get("cards", {}))]
	if players_sig != _players_signature:
		_players_signature = players_sig
		_rebuild_player_buttons(my_id, current_id)
		call_deferred("_update_players_scroll_buttons")
	_refresh_log()
	_refresh_test_controls()
	_refresh_trade_banner(my_id)
	_rebuild_action_buttons(my_id, current_id)


func _on_centre_player_tab(peer_id: int) -> void:
	# Нажатие на имя игрока в HUD: выбрать его и сразу открыть подробную
	# карточку (баланс/бизнесы/очки/статус). Раньше клик только менял
	# _centre_selected_id, а информация жила в скрытом right_sidebar
	# (apply_board_layout: visible=false) — визуально ничего не происходило.
	_centre_selected_id = peer_id
	_players_signature = ""
	_refresh_sidebar()
	_show_player_popup(peer_id)


func _rebuild_player_buttons(my_id: int, current_id: int) -> void:
	# п.6+11: сверху всегда видимые кнопки-имена (тени остальных игроков,
	# текущий и выбранный выделены), ниже — информация только выбранного
	# игрока с переносом текста и прокруткой при переполнении.
	suppress_themed_register = true
	if current_id != _centre_last_current_id:
		_centre_last_current_id = current_id
		_centre_selected_id = current_id
	if not players.has(_centre_selected_id):
		_centre_selected_id = current_id if players.has(current_id) else (int(player_order[0]) if not player_order.is_empty() else -1)
	for child in players_tabs.get_children():
		players_tabs.remove_child(child)
		child.free()
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		if not players.has(peer_id):
			continue
		var is_current := peer_id == current_id and phase == "playing"
		var is_selected := peer_id == _centre_selected_id
		var you := _tr("you_suffix") if peer_id == my_id else ""
		var tab := _make_button(("▶ " if is_current else "") + _display_name(peer_id), 16, is_current, "", _tr("tip_centre_current") if is_current else _tr("tip_centre_shadow"))
		tab.name = "PlayerTab_%d" % peer_id
		tab.set_meta("peer_id", peer_id)
		tab.toggle_mode = true
		tab.set_pressed_no_signal(is_selected)
		tab.custom_minimum_size = Vector2(84, 44)  # читаемый минимум, дальше прокрутка
		tab.visible = true
		tab.disabled = false
		tab.mouse_filter = Control.MOUSE_FILTER_STOP  # имя игрока — полноценная кнопка
		tab.focus_mode = Control.FOCUS_ALL
		tab.clip_text = true
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var colour := _player_colour(int(players[peer_id].get("colour_index", 0)))
		tab.add_theme_color_override("font_color", _contrast_safe(colour.darkened(0.25), _theme_colour("centre")))
		tab.pressed.connect(_on_centre_player_tab.bind(peer_id))
		players_tabs.add_child(tab)
		if is_selected and players_tabs_row != null:
			players_tabs_row.refresh(tab)
	for child in players_box.get_children():
		players_box.remove_child(child)
		child.free()
	var peer_id := _centre_selected_id
	if players.has(peer_id):
		var player: Dictionary = players[peer_id]
		var you := _tr("you_suffix") if peer_id == my_id else ""
		var contract := ""
		if int(player.get("employer", 0)) != 0:
			contract = "\n" + _tr("contract_line") % [_employer_display_name(int(player["employer"])), int(player.get("contract_laps_left", 0))]
		var left_text := "\n" + _tr("disconnected") if bool(player.get("left", false)) else ""
		var skip_text := "   " + _tr("skip_turn") if bool(player.get("skip_next", false)) else ""
		var skills_text := _skills_text(peer_id)
		var abilities_word := _tr("professions_word") if str(player.get("role", "")) == "businessman" else _tr("skills_word")
		var skills_line := "\n%s: %s" % [abilities_word, skills_text] if skills_text != "" else ""
		var cards_text := _active_cards_text(peer_id)
		if cards_text != "":
			skills_line += "\n" + _tr("cards_active_line") % cards_text
		var info := _make_button("%s%s — %s · %s\n%d %s · %s %d · %s %d\n%d %s (×%.1f) · %s %d/%d%s%s%s" % [
			_display_name(peer_id), you, _role_name(str(player.get("role", "sage"))), _confession_name(_confession_of(peer_id)),
			int(player.get("money", 0)), _tr("coins"), _tr("shares_word"), _share_value(peer_id), _tr("capital_word"), _capital_of(peer_id),
			int(player.get("points", 0)), _tr("points_short"), _player_coefficient(peer_id), _tr("lap_word"),
			int(player.get("laps", 0)), total_laps, skip_text, contract + skills_line, left_text], 18, false, "person", _tr("tip_long_press"))
		info.alignment = HORIZONTAL_ALIGNMENT_LEFT
		info.clip_text = false  # п.6: текст переносится на следующую строку
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var extra_lines := (1 if skills_text != "" else 0) + (1 if cards_text != "" else 0) + (1 if contract != "" else 0) + (1 if left_text != "" else 0)
		info.custom_minimum_size = Vector2(150, 190 + 26 * extra_lines)
		info.add_theme_font_size_override("font_size", 16)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_set_tooltip(info, "%s · %s · %s" % [_tr("tip_money"), _tr("tip_shares"), _tr("tip_points")])
		info.pressed.connect(_show_player_popup.bind(peer_id))
		players_box.add_child(info)
	suppress_themed_register = false


func _employer_name(employer_id: int) -> String:
	return _employer_display_name(employer_id)


func _employer_display_name(employer_id: int) -> String:
	if employer_id == MUNICIPALITY:
		return _tr("municipality")
	if employer_id == BANK_EMPLOYER:
		return _tr("bank")
	if employer_id == NPC_EMPLOYER:
		return _tr("npc_background_name")
	return _display_name(employer_id)


func _make_central_dice_result() -> Button:
	# После броска центральная квадратная кнопка сама показывает две грани и сумму.
	var result := _make_button("", 15, true, "", _tr("tip_roll"))
	result.set_meta("square_dice", true)
	result.set_meta("dice_result", true)
	result.set_meta("accent_colour", "accent")
	result.custom_minimum_size = Vector2(104, 104)
	result.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	result.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_button(result)
	var face_bg := _board_palette("bg_parchment")
	var face_pip := _readable_on(face_bg)
	var face := DiceFace.new()
	face.position = Vector2(30.0, 8.0)
	face.size = Vector2(44, 44)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.set_value(int(last_dice[0]), face_bg, face_pip)
	result.add_child(face)
	var sum_label := _make_label("%d" % int(last_dice[0]), 17)
	sum_label.position = Vector2(0, 56)
	sum_label.size = Vector2(104, 36)
	sum_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sum_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sum_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sum_label.add_theme_color_override("font_color", _theme_colour("text"))
	result.add_child(sum_label)
	return result


func _action_row(buttons: Array) -> void:
	# Постоянный каркас Бизнес/Учёба/Удовольствие живёт вне action_box
	# (fixed_action_row) и сюда никогда не попадает: не пересаживаем и не
	# прячем эти кнопки при смене состояния хода.
	buttons = buttons.filter(func(b): return not bool((b as Button).has_meta("fixed_action")))
	if buttons.is_empty():
		return
	# После броска результат остаётся в центральной кнопке до конца хода.
	if has_rolled and int(last_dice[0]) > 0 and phase == "playing" and (not test_run_active or test_visualization_enabled) and (buttons.is_empty() or not bool(buttons[0].get_meta("square_dice", false))) and not bool(action_box.get_meta("dice_result_shown", false)):
		action_box.set_meta("dice_result_shown", true)
		buttons = [_make_central_dice_result()] + buttons
	# Квадратные кубики по центру, остальные действия симметрично по бокам.
	if bool(buttons[0].get_meta("square_dice", false)):
		# Large dice alone at centre of the ivory card; secondary actions
		# live only in QuickActionsRow below the card (no duplicates).
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_style_button(buttons[0])
		row.add_child(buttons[0])
		action_box.add_child(row)
		for i in range(1, buttons.size()):
			var extra_row := HBoxContainer.new()
			extra_row.add_theme_constant_override("separation", 10)
			extra_row.alignment = BoxContainer.ALIGNMENT_CENTER
			var extra: Button = buttons[i]
			extra.custom_minimum_size = Vector2(180, 48)
			extra.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			extra.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			extra_row.add_child(extra)
			action_box.add_child(extra_row)
		return
	# v4.4: main action full width, secondary actions two per row.
	var rows: Array = []
	if buttons.size() >= 3:
		rows.append([buttons[0]])
		var i := 1
		while i < buttons.size():
			rows.append(buttons.slice(i, mini(i + 2, buttons.size())))
			i += 2
	else:
		rows.append(buttons)
	for row_buttons in rows:
		var row := HBoxContainer.new()
		var central_row: bool = row_buttons.any(func(b): return bool(b.get_meta("central_action", false)))
		row.add_theme_constant_override("separation", 16 if central_row else 10)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for button in row_buttons:
			if bool(button.get_meta("central_action", false)):
				# Относительный компактный размер от доски/хаба; 160x56 — лишь ориентир.
				var hub_w := centre_board_hub.size.x if centre_board_hub != null and centre_board_hub.size.x > 100.0 else board_side * 0.72
				var btn_w := clampf(minf(board_side * 0.30, hub_w * 0.42), 118.0, 190.0)
				var btn_h := clampf(board_side * 0.09, 44.0, 60.0)
				button.custom_minimum_size = Vector2(btn_w, btn_h)
				button.add_theme_font_size_override("font_size", int(clampf(btn_h * 0.34, 15.0, 20.0)))
				button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
				button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				button.clip_text = true
				button.autowrap_mode = TextServer.AUTOWRAP_OFF
				_style_button(button)
			else:
				button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, 62.0)
				button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				button.clip_text = false
				button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # v4.5.1: «Устоять: заплатить…» не обрезается
			row.add_child(button)
		action_box.add_child(row)

func _refresh_trade_banner(my_id: int) -> void:
	if trade_banner == null:
		return
	var relevant: Array = []
	for offer in trade_offers:
		if int(offer.get("recipient", -1)) == my_id or int(offer.get("proposer", -1)) == my_id:
			relevant.append(offer)
	var signature := str(relevant) + language + str(satirical_mode)
	if str(trade_banner.get_meta("signature", "")) == signature:
		trade_banner.visible = not relevant.is_empty() and phase == "playing"
		return
	trade_banner.set_meta("signature", signature)
	for child in trade_banner_buttons.get_children():
		trade_banner_buttons.remove_child(child)
		child.free()
	if relevant.is_empty() or phase != "playing":
		trade_banner.visible = false
		return
	trade_banner.visible = true
	var offer: Dictionary = relevant[0]
	var offer_id := int(offer.get("id", -1))
	if int(offer.get("recipient", -1)) == my_id:
		trade_banner_label.text = _bidi(_tr("trade_pending_incoming") + " " + _trade_offer_text(offer))
		var accept := _make_button(_tr("trade_accept"), 18, true, "check", _tr("tip_trade_async"))
		accept.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		accept.pressed.connect(_on_trade_response_pressed.bind(true, offer_id))
		trade_banner_buttons.add_child(accept)
		var decline := _make_button(_tr("trade_decline"), 18, false, "close", _tr("tip_trade_async"))
		decline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		decline.pressed.connect(_on_trade_response_pressed.bind(false, offer_id))
		trade_banner_buttons.add_child(decline)
	else:
		trade_banner_label.text = _bidi(_tr("trade_pending_outgoing") % _display_name(int(offer.get("recipient", -1))))
		var cancel := _make_button(_tr("trade_cancel_offer"), 18, false, "close", _tr("tip_trade_async"))
		cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cancel.pressed.connect(_on_trade_cancel_pressed.bind(offer_id))
		trade_banner_buttons.add_child(cancel)


func _build_fixed_action_row(parent: VBoxContainer) -> void:
	# Постоянный каркас из трёх кнопок: создаётся ОДИН раз при построении
	# экрана игры и дальше только обновляется через
	# _sync_fixed_action_buttons(). Ряд не является ребёнком action_box,
	# поэтому очистка action_box при смене pending/хода его не трогает:
	# кнопки не исчезают, не пересоздаются и не меняют геометрию.
	if fixed_action_row != null and is_instance_valid(fixed_action_row):
		return
	fixed_action_row = HBoxContainer.new()
	fixed_action_row.name = "FixedActionRow"
	fixed_action_row.add_theme_constant_override("separation", 10)
	fixed_action_row.alignment = BoxContainer.ALIGNMENT_CENTER
	fixed_action_row.custom_minimum_size = Vector2(0, 56)
	fixed_action_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fixed_action_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fixed_action_row.mouse_filter = Control.MOUSE_FILTER_PASS
	fixed_action_row.visible = false
	parent.add_child(fixed_action_row)
	fixed_action_buttons.clear()
	for spec in [["business", "briefcase"], ["study", "angel"], ["relax", "cafe"]]:
		var choice := str(spec[0])
		var button := _make_button(_tr("action_" + choice), 16, true, str(spec[1]), _tr("tip_long_press"))
		button.name = "FixedAction_" + choice
		button.set_meta("central_action", true)
		button.set_meta("fixed_action", choice)
		button.pressed.connect(_on_action_choice_pressed.bind(choice))
		fixed_action_row.add_child(button)
		fixed_action_buttons[choice] = button
		_set_fixed_action_button(button, false, _tr("tip_long_press"))


func _sync_fixed_action_buttons(states: Dictionary = {}) -> void:
	# states: choice -> [enabled: bool, text: String, tooltip: String].
	# Отсутствующий choice = недоступна (gray out), но всегда видима на
	# своём месте с базовой подписью текущего языка.
	if fixed_action_row == null or not is_instance_valid(fixed_action_row):
		return
	fixed_action_row.visible = not states.is_empty()  # contextual: only in choice phase, dice otherwise
	for choice in ["business", "study", "relax"]:
		var button := fixed_action_buttons.get(choice) as Button
		if button == null or not is_instance_valid(button):
			continue
		var state: Array = states.get(choice, [false, _tr("action_" + choice), _tr("tip_long_press")])
		button.text = _bidi(str(state[1]))
		_set_fixed_action_button(button, bool(state[0]), str(state[2]), str(state[3]) if state.size() > 3 else "")


func _set_fixed_action_button(button: Button, enabled: bool, tooltip: String, blocked_reason: String = "") -> void:
	# Gray out + жёсткая геометрия: кнопка всегда видима, одинаковый
	# custom_minimum_size и size_flags у всех трёх, равные stretch_ratio —
	# ширина определяется только рядом, а не текстом/локализацией/состоянием.
	# Disabled не реагирует на press/hover и обесцвечена через modulate.
	button.visible = true
	button.disabled = not enabled
	button.custom_minimum_size = Vector2(0, 56)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_stretch_ratio = 1.0
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.clip_text = true
	button.autowrap_mode = TextServer.AUTOWRAP_OFF
	button.add_theme_font_size_override("font_size", 16)
	# Potentially active on this tile but blocked by joy/morality:
	# reddish warning tint, not gray. Tile-inapplicable stays gray.
	var resource_blocked := not enabled and blocked_reason in ["joy", "morality"]
	button.modulate = Color.WHITE if enabled or resource_blocked else Color(0.42, 0.42, 0.42, 0.55)
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.focus_mode = Control.FOCUS_ALL if enabled else Control.FOCUS_NONE
	_style_button(button)
	if resource_blocked:
		for style_name in ["normal", "disabled", "hover", "pressed", "focus"]:
			button.add_theme_stylebox_override(style_name, _panel_style(Color("#7A2E2E"), Color("#E05252"), 2, 8))
		button.add_theme_color_override("font_disabled_color", _readable_on(Color("#7A2E2E")))
		button.add_theme_color_override("font_color", _readable_on(Color("#7A2E2E")))
	_set_tooltip(button, tooltip)


func _rebuild_action_buttons(my_id: int, current_id: int) -> void:
	var my_money := int(players[my_id].get("money", 0)) if players.has(my_id) else 0
	var my_employer := int(players[my_id].get("employer", 0)) if players.has(my_id) else 0
	var action_sig := "%s|%d|%d|%s|%s|%d|%d|%s|%.2f|%.2f|%s|%s|%s|%s" % [phase, my_id, current_id, str(has_rolled) + str(last_dice), str(pending), my_money, my_employer, theme_name, contrast, brightness, str(test_run_active), board_theme, str(_ability_action_available(my_id)), _skills_text(my_id) + str(trade_offers) + str(satirical_mode) + str(_cards_of(my_id)) + str(int(players[my_id].get("points", 0)) if players.has(my_id) else 0)]
	if action_sig == _action_signature:
		return
	_action_signature = action_sig
	suppress_themed_register = true
	if action_warning_label != null:
		action_warning_label.visible = false
	action_box.set_meta("dice_result_shown", false)
	for child in action_box.get_children():
		child.queue_free()
	_sync_fixed_action_buttons()  # каркас на месте и серый, пока не наступил выбор действия
	if phase != "playing":
		action_title.text = _bidi(_tr("action_finished") if phase == "finished" else "")
		if phase == "finished":
			var finished_stats := _make_button(_tr("short_stats"), 20, false, "stats", _tr("tip_stats"))
			finished_stats.pressed.connect(_open_stats_overlay)
			var finished_rules := _make_button(_tr("short_rules"), 20, false, "bookshop", _tr("tip_rules"))
			finished_rules.pressed.connect(_open_rules_overlay)
			var finished_chart := _make_button(_tr("short_standings"), 20, false, "trophy", _tr("tip_standings"))
			finished_chart.pressed.connect(_open_chart_overlay)
			_action_row([finished_chart, finished_stats, finished_rules])
		suppress_themed_register = false
		return
	if test_run_active:
		action_title.text = _bidi(_tr("action_test_running"))
		if question_overlay != null:
			question_overlay.visible = false
		suppress_themed_register = false
		return

	var actor := _pending_actor()
	var kind := str(pending.get("kind", ""))

	if kind == "question" and actor == my_id:
		action_title.text = _bidi(_tr("action_answer"))
		var open_button := _make_button(_tr("short_open"), 20, true, "question", _tr("open_question"))
		open_button.pressed.connect(func(): _show_question())
		_action_row([open_button])
		_maybe_auto_show_question()
		return
	if kind == "buy_shares" and actor == my_id:
		var buy_tile := int(pending.get("tile", 0))
		action_title.text = _bidi(_tr("buy_shares_title") % _tile_name(buy_tile))
		var open_buy := _make_button(_tr("short_propose"), 20, true, "shares", _tr("tip_profile"))
		open_buy.pressed.connect(_open_buy_overlay)
		var skip_buy := _make_button(_tr("short_no"), 20, false, "close", _tr("buy_shares_skip"))
		skip_buy.pressed.connect(func(): _on_buy_pressed(0))
		_action_row([open_buy, skip_buy])
		var buy_key := "%d:%d" % [actor, buy_tile]
		if _buy_shown_key != buy_key and not test_run_active:
			_buy_shown_key = buy_key
			buy_percent = 0
			call_deferred("_open_buy_overlay")
		suppress_themed_register = false
		return
	if kind == "buy_counter" and actor == my_id:
		var counter_tile := int(pending.get("tile", 0))
		var counter_base := maxi(_enterprise_base_value(counter_tile), 1)
		var counter_owned_pct := int(round(100.0 * float(_shares_of(my_id, counter_tile) + _buy_nominal(counter_tile, int(pending.get("percent", 0)))) / float(counter_base)))
		var counter_majority := _tr("buy_shares_majority") if (_shares_of(my_id, counter_tile) + _buy_nominal(counter_tile, int(pending.get("percent", 0)))) * 2 > counter_base else ""
		action_title.text = _bidi((_tr("buy_counter_title") % _tile_name(counter_tile)) + "\n" + (_tr("buy_counter_text") % [int(pending.get("percent", 0)), int(pending.get("cost", 0)), int(pending.get("price_pct", 100)), counter_owned_pct, counter_majority]))
		var accept_counter := _make_button(_tr("trade_accept"), 20, true, "check", _tr("tip_profile"))
		accept_counter.pressed.connect(_on_buy_counter_pressed.bind(true))
		var walk_counter := _make_button(_tr("short_walk_away"), 20, false, "close", _tr("tip_profile"))
		walk_counter.pressed.connect(_on_buy_counter_pressed.bind(false))
		_action_row([accept_counter, walk_counter])
		suppress_themed_register = false
		return
	if kind in ["action", "action_roll"] and actor == my_id:
		var action_tile_index := int(pending.get("tile", 0))
		var action_tile: Dictionary = tiles[action_tile_index]
		var action_tile_type := str(action_tile.get("type", ""))
		var my_joy := int(players[my_id].get("joy", 0))
		var availability := ConceptRules.action_availability(action_tile_type, my_joy)
		var business_money := ConceptRules.action_business_money(action_tile_type)
		var study_gain := _study_gain_for(my_id, action_tile_type, action_tile_index)
		var relax_values := ConceptRules.action_relax(my_money)
		var relax_tip := _tr("tip_action_relax_free") if int(relax_values[0]) == 0 else _tr("tip_action_relax") % int(relax_values[0])
		var waiting_roll := kind == "action_roll"
		var business_tip := _tr("tip_action_business") % business_money
		if action_tile_type != "enterprise":
			business_tip = _tr("action_business_unavailable_tile")
		elif not ConceptRules.action_can_work(my_joy):
			business_tip = _tr("joy_burnout_block")
		# Тот же постоянный пул кнопок: меняются только текст/enabled/tooltip.
		var joy_blocked := not ConceptRules.action_can_work(my_joy) and not waiting_roll
		_sync_fixed_action_buttons({
			"business": [bool(availability.get("business", false)) and not waiting_roll, _tr("action_business") + " +%s ₪" % business_money, business_tip, "joy" if joy_blocked and action_tile_type == "enterprise" else ""],
			"study": [bool(availability.get("study", false)) and not waiting_roll, _tr("action_study") + " +%d" % study_gain, _tr("tip_action_study") % study_gain if ConceptRules.action_can_work(my_joy) else _tr("joy_burnout_block"), "joy" if joy_blocked else ""],
			"relax": [bool(availability.get("relax", false)) and not waiting_roll, _tr("action_relax") + " +%d" % int(relax_values[1]), relax_tip if bool(availability.get("relax", false)) else _tr("action_pleasure_unavailable_penalty"), ""],
		})
		if action_warning_label != null:
			action_warning_label.visible = joy_blocked
			action_warning_label.text = _bidi("⚠ " + _tr("joy_burnout_block")) if joy_blocked else ""
		action_box.set_meta("dice_result_shown", true)
		if waiting_roll:
			var chosen := str(pending.get("choice", "business"))
			action_title.text = _bidi(_tr("action_roll_title") % [_tr("action_" + chosen), _tile_name(action_tile_index)])
			var roll_btn := _make_button(_tr("action_roll_button"), 20, true, "dice_pair", _tr("tip_action_roll"))
			roll_btn.set_meta("square_dice", true)
			roll_btn.set_meta("accent_colour", "accent")
			roll_btn.custom_minimum_size = Vector2(180, 64)
			roll_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			_style_button(roll_btn)
			_set_tooltip(roll_btn, _tr("tip_action_roll"))
			roll_btn.pressed.connect(_on_action_roll_pressed)
			_action_row([roll_btn])
		else:
			action_title.text = _bidi(_tr("action_choice_title") % _tile_name(action_tile_index))
		suppress_themed_register = false
		return
	if kind == "trial" and actor == my_id:
		var trial_loss := int(pending.get("loss", 0))
		var trial_half := trial_loss  # п.37: схитрить — случайно от 0 до полного убытка
		var trial_localised := I18n.trial_text(int(pending.get("trial_index", -1)), language, str(pending.get("title", "")), str(pending.get("text", "")), satirical_mode)
		var trial_title_text := str(trial_localised[0])
		var trial_body_text := str(trial_localised[1])
		action_title.text = _bidi(_tr("trial_title") % [trial_title_text, trial_body_text, trial_loss])
		var withstand := _make_button(_tr("trial_withstand") % [trial_loss, int(pending.get("points_withstand", TRIAL_WITHSTAND_POINTS))], 20, false, "angel", _tr("tip_trial_angel"))
		withstand.pressed.connect(_on_trial_pressed.bind(true))
		var cheat := _make_button(_tr("trial_cheat") % [trial_half, -int(pending.get("points_cheat", absi(TRIAL_CHEAT_POINTS)))], 20, false, "devil", _tr("tip_trial_devil"))
		cheat.pressed.connect(_on_trial_pressed.bind(false))
		_action_row([withstand])
		_action_row([cheat])
		suppress_themed_register = false
		return
	if kind == "lap_event" and actor == my_id:
		action_title.text = _bidi(_tr("lap_event_title"))
		var open_event := _make_button(_tr("short_open"), 20, true, "event", _tr("tip_long_press"))
		open_event.pressed.connect(func(): _show_lap_event())
		_action_row([open_event])
		var key := str(pending.get("event", {}).get("id", "")) + str(actor)
		if key != _lap_event_shown_key and not test_run_active:
			_lap_event_shown_key = key
			call_deferred("_show_lap_event")
		suppress_themed_register = false
		return
	if kind == "event_notice" and actor == my_id:
		action_title.text = _bidi(_render_log_template(str(pending.get("text_key", "")), pending.get("text_args", []), language) if pending.has("text_key") else I18n.bidi_numbers(I18n.translate_log(str(pending.get("text", "")), language), language))
		var ok_button := _make_button(_tr("short_ok"), 20, true, "check", _tr("event_ok"))
		ok_button.pressed.connect(_on_event_ack_pressed)
		_action_row([ok_button])
		suppress_themed_register = false
		return
	if kind == "tithe" and actor == my_id:
		var amount := int(pending.get("amount", 0))
		var profit := int(pending.get("profit", 0))
		if amount <= 0:
			action_title.text = _bidi(_tr("tithe_none_title") % profit)
			var ok_button := _make_button(_tr("short_ok"), 20, true, "check", _tr("tithe_none_ok"))
			ok_button.pressed.connect(_on_tithe_pressed.bind(true))
			_action_row([ok_button])
			return
		action_title.text = _bidi(_tr("tithe_title") % [profit, amount, int(pending.get("points_gain", TITHE_POINTS_GAIN)), int(pending.get("points_loss", TITHE_POINTS_LOSS))])
		var pay := _make_button(_tr("tithe_pay") % amount, 20, true, "angel", _tr("tip_long_press"))
		pay.pressed.connect(_on_tithe_pressed.bind(true))
		var skip := _make_button(_tr("tithe_skip") % int(pending.get("points_loss", TITHE_POINTS_LOSS)), 20, false, "devil", _tr("tip_long_press"))
		skip.pressed.connect(_on_tithe_pressed.bind(false))
		_action_row([pay, skip])
		return
	if kind == "contract_employer" and actor == my_id:
		action_title.text = _bidi(_tr("contract_employer_title"))
		var buttons: Array = []
		var declined: Array = pending.get("declined", [])
		for peer_id_variant in player_order:
			var peer_id := int(peer_id_variant)
			if peer_id == my_id or not players.has(peer_id):
				continue
			if str(players[peer_id].get("role", "")) != "businessman" or bool(players[peer_id].get("left", false)):
				continue
			if peer_id in declined:
				continue
			var b := _make_button(_display_name(peer_id), 20, false, "person", _tr("tip_long_press"))
			b.pressed.connect(_on_contract_employer_pressed.bind(peer_id))
			buttons.append(b)
		var bank := _make_button(_tr("bank_button"), 20, false, "bank", _tr("tip_long_press"))
		bank.pressed.connect(_on_contract_employer_pressed.bind(BANK_EMPLOYER))
		buttons.append(bank)
		_action_row(buttons)
		return
	if kind == "contract_duration" and actor == my_id:
		action_title.text = _bidi(_tr("contract_duration_title") % _employer_display_name(int(pending.get("employer", BANK_EMPLOYER))))
		var buttons: Array = []
		for laps in [1, 2, 3]:
			var b := _make_button(_tr("laps_count") % laps, 20, false, "refresh", _tr("tip_long_press"))
			b.pressed.connect(_on_contract_duration_pressed.bind(laps))
			buttons.append(b)
		_action_row(buttons)
		return
	if kind == "contract_consent" and actor == my_id:
		action_title.text = _bidi(_tr("contract_consent_title") % [_display_name(int(pending.get("worker", -1))), int(pending.get("laps", 1))])
		var accept := _make_button(_tr("short_yes"), 20, true, "check", _tr("agree"))
		accept.pressed.connect(_on_contract_consent_pressed.bind(true))
		var decline := _make_button(_tr("short_no"), 20, false, "close", _tr("refuse"))
		decline.pressed.connect(_on_contract_consent_pressed.bind(false))
		_action_row([accept, decline])
		return
	if kind == "contract_end_offer" and actor == my_id:
		action_title.text = _bidi(_tr("contract_end_offer_title") % [_display_name(int(pending.get("proposer", -1))), _display_name(int(pending.get("worker", -1)))])
		var accept_end := _make_button(_tr("short_yes"), 20, true, "check", _tr("agree"))
		accept_end.pressed.connect(_on_contract_end_response_pressed.bind(true))
		var decline_end := _make_button(_tr("short_no"), 20, false, "close", _tr("refuse"))
		decline_end.pressed.connect(_on_contract_end_response_pressed.bind(false))
		_action_row([accept_end, decline_end])
		suppress_themed_register = false
		return
	if kind != "":
		action_title.text = _bidi(_tr("waiting_decision") % _display_name(actor))
		return

	if current_id != my_id:
		action_title.text = _bidi(_tr("turn_of") % _display_name(current_id))
		return
	if not has_rolled:
		action_title.text = _bidi(_tr("roll_or_trade"))
		var buttons: Array = []
		var roll := _make_button("", 15, true, "dice_pair", _tr("tip_roll"))  # v4.6: иконка без подписи
		roll.set_meta("square_dice", true)
		roll.set_meta("accent_colour", "accent")
		_style_button(roll)
		_set_tooltip(roll, _tr("tip_roll"))
		roll.pressed.connect(_on_roll_pressed)
		roll.pivot_offset = Vector2(52, 52)
		var pulse := create_tween().set_loops()
		pulse.tween_property(roll, "scale", Vector2(1.08, 1.08), 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		pulse.tween_property(roll, "scale", Vector2.ONE, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		buttons.append(roll)
		if players.has(my_id) and int(players[my_id].get("employer", 0)) != 0:
			var mutual_button := _make_button(_tr("contract_end_mutual"), 20, false, "contract", _tr("tip_long_press"))
			mutual_button.pressed.connect(_on_contract_end_offer_pressed.bind(my_id))
			buttons.append(mutual_button)
			var break_button := _make_button(_tr("break_contract") % CONTRACT_PENALTY, 20, false, "contract", _tr("tip_long_press"))
			break_button.disabled = int(players[my_id].get("money", 0)) <= CONTRACT_PENALTY
			break_button.pressed.connect(_on_break_contract_pressed)
			buttons.append(break_button)
		for worker_variant in player_order:
			var worker_id := int(worker_variant)
			if worker_id != my_id and players.has(worker_id) and int(players[worker_id].get("employer", 0)) == my_id:
				var employer_offer := _make_button(_tr("contract_end_mutual_worker") % _display_name(worker_id), 20, false, "contract", _tr("tip_long_press"))
				employer_offer.pressed.connect(_on_contract_end_offer_pressed.bind(worker_id))
				buttons.append(employer_offer)
		_action_row(buttons)
	else:
		if int(last_action_result.get("actor", -1)) == my_id and str(last_action_result.get("key", "")) != "":
			action_title.text = _bidi(_render_log_template(str(last_action_result["key"]), last_action_result.get("args", []), language))
		else:
			action_title.text = _bidi(_tr("action_done"))
		var end_button := _make_button(_tr("short_end"), 20, true, "check", _tr("tip_end"))
		_set_tooltip(end_button, _tr("tip_end"))
		end_button.pressed.connect(_on_end_turn_pressed)
		var after_buttons: Array = []
		if players.has(my_id) and int(players[my_id].get("employer", 0)) != 0:
			var mutual_button2 := _make_button(_tr("contract_end_mutual"), 20, false, "contract", _tr("tip_long_press"))
			mutual_button2.pressed.connect(_on_contract_end_offer_pressed.bind(my_id))
			after_buttons.append(mutual_button2)
		for worker_variant in player_order:
			var worker_id := int(worker_variant)
			if worker_id != my_id and players.has(worker_id) and int(players[worker_id].get("employer", 0)) == my_id:
				var employer_offer2 := _make_button(_tr("contract_end_mutual_worker") % _display_name(worker_id), 20, false, "contract", _tr("tip_long_press"))
				employer_offer2.pressed.connect(_on_contract_end_offer_pressed.bind(worker_id))
				after_buttons.append(employer_offer2)
		after_buttons.append(end_button)
		_action_row(after_buttons)
	suppress_themed_register = false


func _maybe_auto_show_question() -> void:
	if test_run_active:
		return
	var key := str(pending.get("key", ""))
	if key != "" and key != shown_question_key:
		shown_question_key = key
		call_deferred("_show_question")


func _show_question() -> void:
	if str(pending.get("kind", "")) != "question":
		return
	var localised_question := _question_localised(str(pending.get("confession", "judaism")), int(pending.get("q_index", -1)), language)
	if str(localised_question.get("q", "")) == "":
		localised_question = {"q": str(pending.get("q_text", "")), "options": pending.get("options", []), "answer": 0, "explain": ""}
	question_label.text = _bidi(str(localised_question.get("q", "")))
	_question_pending_answer = -1
	if question_result_label != null:
		question_result_label.visible = false
		question_result_label.text = ""
	if question_continue_button != null:
		question_continue_button.visible = false
	for child in question_options_box.get_children():
		child.queue_free()
	var options: Array = localised_question.get("options", [])
	for i in options.size():
		var button := _make_button("%s. %s" % [("АБВГ" if language == "ru" else ("אבגד" if language == "he" else "ABCD")).substr(i, 1), str(options[i])], 22, false, "question", _tr("tip_long_press"))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(_on_answer_pressed.bind(i))
		question_options_box.add_child(button)
	_raise_overlay(question_overlay)
	question_overlay.visible = true


func _reset_popup_scroll() -> void:
	if popup_scroll != null and is_instance_valid(popup_scroll):
		popup_scroll.scroll_vertical = 0


func _tile_type_group(index: int) -> String:
	if index < 0 or index >= tiles.size():
		return ""
	var t := str(tiles[index].get("type", ""))
	return "mitzvah" if t in ["mitzvah", "start"] else t


func _popup_tile_matches_filters(index: int) -> bool:
	# Совместный фильтр карточки: «по типу» И владелец предприятия.
	if popup_by_type_button != null and popup_by_type_button.button_pressed:
		if _tile_type_group(index) != _tile_type_group(popup_tile_index):
			return false
	if popup_owner_filter_id > 0 and _majority_owner(index) != popup_owner_filter_id:
		return false
	return true


func _popup_has_page_target() -> bool:
	for index in tiles.size():
		if index != popup_tile_index and _popup_tile_matches_filters(index):
			return true
	return false


func _refresh_popup_owner_filter() -> void:
	if popup_owner_option == null:
		return
	if popup_owner_filter_id > 0 and popup_owner_filter_id not in player_order:
		popup_owner_filter_id = -1
	popup_owner_option.clear()
	popup_owner_option.add_item(_bidi(_tr("filter_all_players")), -1)
	popup_owner_option.set_item_metadata(0, -1)
	var selected_index := 0
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		popup_owner_option.add_item(_bidi(_display_name(peer_id)), peer_id)
		var item_index := popup_owner_option.item_count - 1
		popup_owner_option.set_item_metadata(item_index, peer_id)
		if peer_id == popup_owner_filter_id:
			selected_index = item_index
	popup_owner_option.select(selected_index)
	popup_owner_option.tooltip_text = _tr("tip_owner_filter")


func _update_popup_nav_state() -> void:
	var paging := popup_kind in ["tile", "player"]
	var tile_paging := popup_kind == "tile"
	var can_page := paging and (not tile_paging or _popup_has_page_target())
	if popup_prev_button != null:
		popup_prev_button.visible = paging
		popup_prev_button.disabled = not can_page
	if popup_next_button != null:
		popup_next_button.visible = paging
		popup_next_button.disabled = not can_page
	if popup_by_type_button != null:
		popup_by_type_button.visible = tile_paging
	if popup_owner_option != null:
		popup_owner_option.visible = tile_paging


func _on_popup_owner_selected(item_index: int) -> void:
	popup_owner_filter_id = int(popup_owner_option.get_item_metadata(item_index)) if popup_owner_option != null and item_index >= 0 else -1
	_update_popup_nav_state()
	if popup_kind == "tile" and not _popup_tile_matches_filters(popup_tile_index) and _popup_has_page_target():
		_popup_page(1)


func _popup_page(delta: int) -> void:
	# Листание внутри открытой карточки (v1.12): игроки по кругу списка,
	# клетки по кругу поля (все 40, с переходом через СТАРТ). Для клеток
	# действуют совместные фильтры «по типу» и по владельцу.
	if popup_kind == "tile" and tiles.size() > 0:
		var idx := popup_tile_index
		for step in tiles.size():
			idx = posmod(idx + delta, tiles.size())
			if idx != popup_tile_index and _popup_tile_matches_filters(idx):
				_show_tile_popup(idx)
				return
	elif popup_kind == "player" and not player_order.is_empty():
		var idx := player_order.find(popup_player_id)
		if idx < 0:
			idx = 0
		else:
			idx = posmod(idx + delta, player_order.size())
		_show_player_popup(int(player_order[idx]))


func _try_popup_swipe(position: Vector2) -> bool:
	# Горизонтальный свайп листает карточку; вертикальный остаётся
	# прокруткой содержимого. Касание+эмуляция мыши не листают дважды.
	var delta := position - _popup_swipe_start
	if absf(delta.x) < 64.0 or absf(delta.x) < absf(delta.y) * 1.4:
		return false
	_popup_swipe_done = true
	var now := Time.get_ticks_msec()
	if now - _last_popup_swipe_msec < 350:
		return true
	_last_popup_swipe_msec = now
	_popup_page(1 if delta.x < 0.0 else -1)
	return true


func _popup_header_colour() -> Color:
	# Шапка карточки по типу клетки (макет: бирюза для заповеди).
	if popup_kind == "tile" and popup_tile_index >= 0 and popup_tile_index < tiles.size():
		match str(tiles[popup_tile_index].get("type", "")):
			"mitzvah", "start":
				return _adjust(Color.html("#0e6b7a"))
			"enterprise":
				return _adjust(Color.html("#8a6414"))
			"loss":
				return _adjust(Color.html("#8e2f2f"))
	return _theme_colour("accent").darkened(0.25)


func _add_popup_plate(heading: String, lines: Array) -> void:
	var plate := PanelContainer.new()
	var plate_bg := _theme_colour("centre").darkened(0.18)
	plate.add_theme_stylebox_override("panel", _panel_style(plate_bg, _theme_colour("accent").darkened(0.15), 1, 12))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	plate.add_child(box)
	if heading != "":
		var head := _make_label(heading, 22)
		head.add_theme_color_override("font_color", _adjust(Color.html("#e8b64c")) if _contrast_ratio(_adjust(Color.html("#e8b64c")), plate_bg) >= 4.5 else _readable_on(plate_bg))
		box.add_child(head)
	var text := "\n".join(lines).strip_edges()
	if text != "":
		var rich := _make_rich_label(20)
		rich.add_theme_color_override("default_color", _readable_on(plate_bg))
		_set_parameter_text(rich, text, false, plate_bg)
		box.add_child(rich)
	popup_sections_box.add_child(plate)


func _rebuild_popup_sections(body: String, body_bottom: String) -> void:
	for child in popup_sections_box.get_children():
		child.queue_free()
	var combined := body
	if body_bottom != "":
		combined += "\n\n" + body_bottom
	var heading := ""
	var lines: Array = []
	var symbols := ["■", "●", "★", "◆", "▲", "▼", "▶"]
	for raw_line in combined.split("\n"):
		var line := str(raw_line)
		var is_heading := false
		for sym in symbols:
			if line.begins_with(sym):
				is_heading = true
				break
		if is_heading:
			if heading != "" or not lines.is_empty():
				_add_popup_plate(heading, lines)
			heading = line
			lines = []
		elif line.strip_edges() == "":
			if heading == "" and not lines.is_empty():
				_add_popup_plate("", lines)
				lines = []
		else:
			lines.append(line)
	if heading != "" or not lines.is_empty():
		_add_popup_plate(heading, lines)


func _show_popup(title: String, body: String, body_bottom: String = "") -> void:
	popup_title.text = _bidi(title)
	popup_title.add_theme_color_override("font_color", _readable_on(_popup_header_colour()))
	if popup_header_panel != null:
		popup_header_panel.add_theme_stylebox_override("panel", _panel_style(_popup_header_colour(), _popup_header_colour().darkened(0.3), 1, 12))
	_set_parameter_text(popup_body, body)
	if popup_body_bottom != null:
		_set_parameter_text(popup_body_bottom, body_bottom)
	_rebuild_popup_sections(body, body_bottom)
	if popup_pie_row != null:
		popup_pie_row.visible = false
	if popup_dice_button != null:
		popup_dice_button.visible = false
		popup_dice_label.visible = false
	_refresh_popup_owner_filter()
	_update_popup_nav_state()
	popup_opened_msec = Time.get_ticks_msec()
	_raise_overlay(popup_overlay)
	popup_overlay.visible = true
	_reset_popup_scroll()
	call_deferred("_reset_popup_scroll")


func _ownership_slices(tile_index: int) -> Array:
	# Доли владения предприятием для круговой диаграммы: сектор каждого
	# акционера в его цвете + свободная доля; сумма процентов = 100.
	var value := maxi(int(tiles[tile_index].get("value", 0)), 1)
	var slices: Array = []
	var owned_total := 0
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		var amount := _shares_of(peer_id, tile_index)
		if amount > 0:
			owned_total += amount
			slices.append({
				"peer_id": peer_id,
				"pct": 100.0 * float(amount) / float(value),
				"colour": _player_colour(int(players[peer_id].get("colour_index", 0))) if players.has(peer_id) else Color.GRAY,
				"free": false,
			})
	var free_amount := maxi(value - owned_total, 0)
	slices.append({
		"peer_id": -1,
		"pct": 100.0 * float(free_amount) / float(value),
		"colour": Color(0.62, 0.64, 0.67),
		"free": true,
	})
	return slices


func _show_ownership_pie(tile_index: int) -> void:
	if popup_pie_row == null:
		return
	var slices := _ownership_slices(tile_index)
	popup_pie.set_slices(slices)
	for child in popup_legend_box.get_children():
		child.queue_free()
	var heading := _make_label(_tr("popup_ownership"), 20)
	popup_legend_box.add_child(heading)
	for slice in slices:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var swatch := ColorRect.new()
		swatch.color = slice["colour"]
		swatch.custom_minimum_size = Vector2(22, 22)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(swatch)
		var pct := int(round(float(slice["pct"])))
		var text := ""
		if bool(slice["free"]):
			text = _tr("popup_free_legend") % pct
		else:
			text = _tr("popup_legend_item") % [_display_name(int(slice["peer_id"])), pct] + " · %d %s" % [_share_money_value(popup_tile_index, _shares_of(int(slice["peer_id"]), popup_tile_index)), _tr("coins")]
		var label := _make_label(text, 19)
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.add_theme_color_override("font_color", _contrast_safe(Color.html(LogHighlight.COLOUR_ENTERPRISE), _theme_colour("panel")))
		row.add_child(label)
		popup_legend_box.add_child(row)
	popup_pie_row.visible = true


func _on_tile_gui_input(event: InputEvent, tile_index: int) -> void:
	# И мышь, и касание пальцем: на телефоне не полагаемся только на
	# эмуляцию мыши из касаний. Двойное событие одного касания
	# (touch + эмулированная мышь) обрабатываем один раз.
	var pressed: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or (event is InputEventScreenTouch and event.pressed)
	if not pressed:
		return
	var now := Time.get_ticks_msec()
	# Дубликат — только пара touch+мышь одного касания; повторное
	# нажатие тем же способом не блокируем.
	if tile_index == _last_tile_tap_index and now - _last_tile_tap_msec < 700 and (event is InputEventScreenTouch) != _last_tile_tap_was_touch:
		return
	_last_tile_tap_index = tile_index
	_last_tile_tap_msec = now
	_last_tile_tap_was_touch = event is InputEventScreenTouch
	_show_tile_popup(tile_index)


func _on_token_gui_input(event: InputEvent, peer_id: int) -> void:
	var pressed: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or (event is InputEventScreenTouch and event.pressed)
	if not pressed:
		return
	var now := Time.get_ticks_msec()
	if peer_id == _last_token_tap_id and now - _last_token_tap_msec < 700 and (event is InputEventScreenTouch) != _last_token_tap_was_touch:
		return
	_last_token_tap_id = peer_id
	_last_token_tap_msec = now
	_last_token_tap_was_touch = event is InputEventScreenTouch
	_show_player_popup(peer_id)


func _popup_event_line(tile_index: int) -> String:
	# Событие клетки в карточке: для событий наставника показываем вариант
	# конфессии смотрящего игрока (цадик/имам/священник, синагога/мечеть/
	# церковь); плата и очки у всех наставников одинаковые.
	var viewer := _my_id()
	var skill := _event_skill_for(viewer, tile_index) if viewer > 0 and players.has(viewer) else str(tiles[tile_index].get("skill", ""))
	if skill in LEADER_SKILLS and not (viewer > 0 and players.has(viewer)):
		skill = _leader_skill(my_confession)
	var event_name := _event_name_localised(tile_index, _confession_of(viewer) if viewer > 0 and players.has(viewer) else my_confession, language)
	return _tr("popup_event_short") % [event_name, "5–7", int(EVENT_PAY.get(skill, 100)), I18n.skill_name(skill, language, my_confession)]



func _log_arg_matches(arg: Variant, player_id: int, tile_index: int) -> bool:
	# П.30: рекурсивный поиск ссылок на игрока/клетку в структурированных
	# аргументах журнала, включая вложенные шаблоны, переоценку и пожертвования.
	if arg is Dictionary:
		var dict: Dictionary = arg
		if player_id > 0:
			if int(dict.get("player", -999)) == player_id:
				return true
			if int(dict.get("employer", -999)) == player_id:
				return true
		if tile_index >= 0:
			if int(dict.get("tile", -999)) == tile_index:
				return true
			if int(dict.get("event", -999)) == tile_index:
				return true
			if int(dict.get("service_event", -999)) == tile_index:
				return true
			if dict.has("reval_changes"):
				for change in dict["reval_changes"]:
					if change is Array and not change.is_empty() and int(change[0]) == tile_index:
						return true
			if dict.has("donation_parts"):
				for part in dict["donation_parts"]:
					if part is Array and part.size() > 1 and str(part[0]) != "cash" and int(part[1]) == tile_index:
						return true
		for value in dict.values():
			if _log_arg_matches(value, player_id, tile_index):
				return true
	elif arg is Array:
		for value in arg:
			if _log_arg_matches(value, player_id, tile_index):
				return true
	return false


func _object_log_lines(player_id: int, tile_index: int) -> Array:
	# п.45: лог объекта — последние события сверху.
	var lines: Array = []
	for i in range(log_lines.size() - 1, -1, -1):
		var entry = log_lines[i]
		if entry is Dictionary and entry.has("key") and _log_arg_matches(entry.get("args", []), player_id, tile_index):
			lines.append("• " + _render_log_entry(entry, language))
	if lines.is_empty():
		lines.append(_tr("object_log_empty"))
	return lines


func _rebuild_popup_tabs(tabs: Array) -> void:
	if popup_tabs_box == null:
		return
	for child in popup_tabs_box.get_children():
		popup_tabs_box.remove_child(child)
		child.free()
	if popup_tabs_row != null:
		popup_tabs_row.visible = not tabs.is_empty()
	for tab in tabs:
		var tab_key := str(tab)
		var button := _make_button(_tr("tab_" + tab_key), 17, tab_key == popup_tab, "", _tr("tab_" + tab_key))
		button.toggle_mode = true
		button.button_pressed = tab_key == popup_tab
		button.custom_minimum_size = Vector2(140, 48)  # читаемый минимум, дальше прокрутка
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func():
			popup_tab = tab_key
			if popup_kind == "player":
				_show_player_popup(popup_player_id)
			elif popup_kind == "tile":
				_show_tile_popup(popup_tile_index))
		popup_tabs_box.add_child(button)
		if tab_key == popup_tab and popup_tabs_row != null:
			popup_tabs_row.refresh(button)


func _portfolio_slices(peer_id: int) -> Array:
	# П.32: сектора портфеля игрока по предприятиям, доля от стоимости
	# всех его акций; цвета — палитра по индексу клетки.
	var total := maxi(_share_value(peer_id), 1)
	var slices: Array = []
	var shares: Dictionary = players[peer_id].get("shares", {}) if players.has(peer_id) else {}
	var keys := shares.keys()
	keys.sort()
	for key in keys:
		var idx := int(key)
		var amount := int(shares[key])
		if amount <= 0 or idx < 0 or idx >= tiles.size():
			continue
		var money_value := _share_money_value(idx, amount)
		slices.append({"tile": idx, "amount": amount, "money": money_value,
			"pct": 100.0 * float(money_value) / float(total),
			"colour": _player_colour(idx % 8), "free": false, "peer_id": peer_id})
	return slices


func _show_portfolio_pie(peer_id: int) -> void:
	if popup_pie_row == null:
		return
	var slices := _portfolio_slices(peer_id)
	popup_pie.set_slices(slices)
	for child in popup_legend_box.get_children():
		child.queue_free()
	popup_legend_box.add_child(_make_label(_tr("portfolio_pie"), 20))
	for slice in slices:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var swatch := ColorRect.new()
		swatch.color = slice["colour"]
		swatch.custom_minimum_size = Vector2(22, 22)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(swatch)
		var idx := int(slice["tile"])
		var enterprise_pct := int(round(100.0 * float(int(slice["amount"])) / float(maxi(int(tiles[idx].get("value", 1)), 1))))
		var label := _make_label(_tr("portfolio_item") % [_tile_name(idx), int(round(float(slice["pct"]))), enterprise_pct, int(slice["money"]), _tr("popup_owner_suffix") if enterprise_pct > 50 else ""], 18)
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		row.add_child(label)
		popup_legend_box.add_child(row)
	popup_pie_row.visible = not slices.is_empty()


func _show_tile_popup(tile_index: int) -> void:
	popup_kind = "tile"
	popup_tile_index = tile_index
	if popup_header_icon != null and tile_index >= 0 and tile_index < tiles.size():
		var ttype := str(tiles[tile_index].get("type", ""))
		var kind := _moral_icon_kind(_enterprise_moral(tile_index)) if ttype == "enterprise" else ("angel" if ttype in ["mitzvah", "start"] else "devil")
		popup_header_icon.set_icon(kind, _readable_on(_popup_header_colour()))
	# Карточка клетки разбита тематически (v1.10): короткие разделы с
	# иконками-заголовками вместо повторяющихся пояснений. Класс/вид
	# клетки объясняется здесь, а не на лице клетки.
	if tile_index < 0 or tile_index >= tiles.size():
		return
	var tile: Dictionary = tiles[tile_index]
	if popup_tab not in ["overview", "log"]:
		popup_tab = "overview"
	_rebuild_popup_tabs(["overview", "log"])
	if popup_tab == "log":
		var log_lines_text: Array[String] = ["■ " + _tr("tab_log"), _tr("object_log_tile")]
		for line in _object_log_lines(-1, tile_index):
			log_lines_text.append(str(line))
		_show_popup(_tile_name(tile_index), "\n".join(log_lines_text))
		_rebuild_popup_tabs(["overview", "log"])
		return
	var top: Array[String] = []
	var bottom: Array[String] = []
	match str(tile.get("type", "")):
		"start":
			top.append(_tr("section_start"))
			top.append(_tr("popup_start_short") % _cfg_int("pass_start_bonus", PASS_START_BONUS))
			top.append("")
			top.append(_tr("section_mitzvah"))
			top.append(_tr("popup_mitzvah_short") % ["5–7", "0–2"])
		"mitzvah":
			top.append(_tr("section_mitzvah"))
			top.append(_tr("popup_mitzvah_short") % ["5–7", "0–2"])
			if str(tile.get("skill", "")) != "":
				top.append("")
				top.append(_tr("section_skill"))
				top.append(_popup_event_line(tile_index))
		"loss":
			top.append(_tr("section_loss"))
			top.append(_tr("popup_loss_short") % int(tile.get("loss", 0)))
			if str(tile.get("loss_profession", "")) != "":
				top.append(_tr("popup_loss_profession_short") % I18n.profession_name(str(tile.get("loss_profession", "")), language))
			if bool(tile.get("prison", false)):
				top.append(_tr("popup_prison_short"))
			if str(tile.get("skill", "")) != "":
				top.append("")
				top.append(_tr("section_skill"))
				top.append(_popup_event_line(tile_index))
		"enterprise":
			var stake := int(tile.get("stake", 0))
			var value := int(tile.get("value", 0))
			var change_pct := int(enterprise_changes.get(str(tile_index), 0))
			var change_text := ""
			if change_pct != 0:
				change_text = _tr("popup_reval_change") % ["▲" if change_pct > 0 else "▼", absi(change_pct)]
			var group_key := "group_" + str(tile.get("group", ""))
			var free_pool := value - _enterprise_owned_total(tile_index)
			var my_shares := _shares_of(_my_id(), tile_index) if _my_id() > 0 else 0
			var owner_id := _majority_owner(tile_index)
			top.append("■ " + _tr("key_numbers"))
			top.append(_tr("popup_enterprise_short") % [_tr(group_key) if I18n.STRINGS.has(group_key) else str(tile.get("group", "")), _enterprise_value(tile_index), change_text, stake])
			top.append(_tr("your_share") % [int(round(100.0 * float(my_shares) / float(maxi(value, 1)))), _share_money_value(tile_index, my_shares)])
			top.append(_tr("owner_line") % _display_name(owner_id) if owner_id > 0 else _tr("owner_none"))
			top.append(_tr("popup_free_short") % [free_pool, int(round(100.0 * float(free_pool) / float(maxi(value, 1))))])
			top.append(_tr("dividends_line") % int(round(_cfg_float("dividend_rate", DIVIDEND_RATE) * 100.0)))
			top.append(_tr("profile_line") % [_tr(_profile_label_key(_enterprise_moral(tile_index))), _enterprise_moral(tile_index), _player_moral_rating(_my_id()), _tr(_match_label_key(_negotiation_match(_my_id(), tile_index)))])
			popup_dice_stake = stake
			bottom.append("")
			bottom.append(_tr("section_mitzvah"))
			bottom.append(_tr("popup_mitzvah_short") % ["4–6", "0–2"])
			bottom.append("")
			bottom.append(_tr("section_business"))
			bottom.append(_tr("popup_business_short"))
			bottom.append(_tr("popup_majority_short"))
			if str(tile.get("skill", "")) != "" or str(tile.get("profession", "")) != "":
				bottom.append("")
				bottom.append(_tr("section_skill"))
				if str(tile.get("skill", "")) != "":
					bottom.append(_popup_event_line(tile_index))
				if str(tile.get("profession", "")) != "":
					bottom.append(_tr("popup_service_short") % [I18n.service_event_name(int(tile.get("id", tile_index)), language, str(tile.get("service_event", "")), my_confession), int(round(float(int(PROFESSION_PAY.get(str(tile.get("profession", "")), 80))) * SERVICE_FEE_SCALE)), I18n.profession_name(str(tile.get("profession", "")), language), "1–3"])
	var here: Array[String] = []
	for peer_id in player_order:
		if players.has(peer_id) and int(players[peer_id].get("position", -1)) == tile_index and not bool(players[peer_id].get("left", false)):
			here.append(_display_name(int(peer_id)))
	if not here.is_empty():
		bottom.append("")
		bottom.append(_tr("section_here") + ": " + ", ".join(here))
	_show_popup(_tile_name(tile_index), "
".join(top), "
".join(bottom))
	_rebuild_popup_tabs(["overview", "log"])
	if str(tile.get("type", "")) == "enterprise":
		_show_ownership_pie(tile_index)
		var rows: Array[String] = [_tr("popup_business_short"),
			_tr("popup_business_range") % [popup_dice_stake, popup_dice_stake, popup_dice_stake]]
		popup_dice_label.text = _bidi("\n".join(rows))
		popup_dice_button.visible = true


func _show_player_popup(peer_id: int) -> void:
	if not players.has(peer_id):
		return
	popup_kind = "player"
	if popup_header_icon != null:
		popup_header_icon.set_icon(_moral_icon_kind(_player_moral_rating(peer_id)), _readable_on(_popup_header_colour()))
	popup_player_id = peer_id
	if popup_tab not in ["resources", "skills", "shares", "log"]:
		popup_tab = "resources"
	var player: Dictionary = players[peer_id]
	var position := int(player.get("position", 0))
	var tile_name := _tile_name(position) if position >= 0 and position < tiles.size() else "?"
	var lines: Array[String] = []
	match popup_tab:
		"skills":
			lines.append("■ " + _tr("tab_skills"))
			lines.append(_tr("popup_role") % _role_name(str(player.get("role", "sage"))))
			lines.append(_tr("popup_confession") % _confession_name(_confession_of(peer_id)))
			var skills_text := _skills_text(peer_id)
			if str(player.get("role", "")) == "businessman":
				var next_prof := -1
				for ability in _all_choices(peer_id, "profession"):
					var threshold := _ability_threshold(str(ability), "profession")
					if _choice_level(peer_id, "profession") < threshold and (next_prof < 0 or threshold < next_prof):
						next_prof = threshold
				lines.append(_tr("popup_shares_value") % [_share_value(peer_id), _capital_of(peer_id)])
				lines.append(_tr("popup_professions") % [skills_text if skills_text != "" else _tr("popup_skills_none"), _tr("popup_next_profession") % next_prof if next_prof > 0 else ""])
			else:
				var next_threshold := -1
				for ability in _all_choices(peer_id, "spiritual"):
					var threshold := _ability_threshold(str(ability), "spiritual")
					if _choice_level(peer_id, "spiritual") < threshold and (next_threshold < 0 or threshold < next_threshold):
						next_threshold = threshold
				lines.append(_tr("popup_skills") % [skills_text if skills_text != "" else _tr("popup_skills_none"), _tr("popup_next_skill") % next_threshold if next_threshold > 0 else ""])
		"shares":
			lines.append("■ " + _tr("tab_shares"))
			var portfolio: Array[String] = []
			var shares: Dictionary = player.get("shares", {})
			for key in shares.keys():
				var idx := int(key)
				if idx >= 0 and idx < tiles.size() and int(shares[key]) > 0:
					var val := maxi(int(tiles[idx].get("value", 0)), 1)
					portfolio.append(_tr("popup_portfolio_item") % [_tile_name(idx), int(shares[key]), int(round(100.0 * float(int(shares[key])) / float(val))), _share_money_value(idx, int(shares[key])), _tr("popup_owner_suffix") if int(shares[key]) * 2 > val else ""])
			lines.append(_tr("popup_portfolio") % [_share_value(peer_id), ", ".join(portfolio) if not portfolio.is_empty() else _tr("popup_none")])
		"log":
			lines.append("■ " + _tr("tab_log"))
			lines.append(_tr("object_log_player"))
			for line in _object_log_lines(peer_id, -1):
				lines.append(str(line))
		_:
			lines.append("■ " + _tr("tab_resources"))
			lines.append(_tr("popup_points") % [int(player.get("points", 0)), _player_coefficient(peer_id)])
			var rel_stats := _relative_points_stats()
			lines.append(_tr("popup_relative") % [_relative_rank(peer_id), maxi(int(rel_stats.get("count", 1)), 1), int(round(float(rel_stats.get("mean", 0.0)))), _player_moral_rating(peer_id)])
			var active_cards := _active_cards_text(peer_id)
			lines.append(_tr("cards_active_line") % active_cards if active_cards != "" else _tr("cards_none"))
			lines.append(_tr("profile_assets_line") % [_tr("profile_" + str(player.get("profile_id", "lubavitch_son"))), _role_name(str(player.get("role", "sage"))), _assets_of(peer_id).size(), _asset_income_of(peer_id), _asset_value_of(peer_id)])
			lines.append(_tr("popup_money") % int(player.get("money", 0)))
			lines.append(_tr("popup_shares_value") % [_share_value(peer_id), _capital_of(peer_id)])
			lines.append(_tr("popup_lap") % [int(player.get("laps", 0)), total_laps])
			lines.append(_tr("popup_tile_now") % tile_name)
			if int(player.get("employer", 0)) != 0:
				lines.append(_tr("popup_contract") % [_employer_display_name(int(player["employer"])), int(player.get("contract_laps_left", 0))])
			else:
				lines.append(_tr("popup_no_contract"))
			if bool(player.get("skip_next", false)):
				lines.append(_tr("popup_skip"))
			lines.append(_tr("popup_score") % [int(player.get("points", 0)), _tiebreak_value(peer_id)])
			if bool(player.get("is_bot", false)):
				lines.append(_tr("popup_is_bot"))
			if bool(player.get("left", false)):
				lines.append(_tr("popup_left"))
	_show_popup(_display_name(peer_id), "\n".join(lines))
	_rebuild_popup_tabs(["resources", "skills", "shares", "log"])
	if popup_tab == "shares":
		_show_portfolio_pie(peer_id)


func _standings_name(entry: Dictionary) -> String:
	var entry_name := str(entry.get("name", "?"))
	if bool(entry.get("is_bot", false)):
		var digits := ""
		for ch in entry_name:
			if ch >= "0" and ch <= "9":
				digits += ch
		return "%s %s" % [_tr("bot"), digits] if digits != "" else _tr("bot")
	return entry_name


func _show_standings() -> void:
	popup_kind = ""
	_rebuild_popup_tabs([])
	var lines: Array[String] = []
	for i in standings.size():
		var entry: Dictionary = standings[i]
		var entry_skills: Array = entry.get("skills", [])
		var entry_professions: Array = entry.get("professions", [])
		var localised_abilities: Array[String] = []
		for sk in entry_skills:
			localised_abilities.append("%s %d" % [I18n.skill_name(str(sk), language, my_confession), int((entry.get("skill_levels", {}) as Dictionary).get(str(sk), 1))])
		for pr in entry_professions:
			localised_abilities.append("%s %d" % [I18n.profession_name(str(pr), language), int((entry.get("profession_levels", {}) as Dictionary).get(str(pr), 1))])
		var abilities_label := _tr("standings_professions") if str(entry.get("role", "")) == "businessman" else _tr("standings_skills")
		lines.append(_tr("standings_row") % [
			i + 1, _standings_name(entry), _role_name(str(entry.get("role", "sage"))) + ", " + _confession_name(str(entry.get("confession", "judaism"))),
			int(entry.get("points", 0)), int(entry.get("money", 0)), int(entry.get("shares", 0)),
			abilities_label % ", ".join(localised_abilities) if not localised_abilities.is_empty() else ""])
	if not standings.is_empty():
		lines.append("")
		lines.append(_tr("standings_winner") % _standings_name(standings[0]))
	_show_popup(_tr("standings_title"), "\n".join(lines))


# ------------------------------------------------------------------ поиск хоста в сети

func _update_local_ip_label() -> void:
	var addresses: Array[String] = []
	for address in IP.get_local_addresses():
		var text := str(address)
		if text.contains(".") and not text.begins_with("127.") and not text.begins_with("169.254."):
			addresses.append(text)
	if addresses.is_empty():
		local_ip_label.text = _bidi(_tr("local_ip_none"))
	else:
		local_ip_label.text = _bidi(_tr("local_ip") % [", ".join(addresses), PORT])


func _start_discovery_listener() -> void:
	var err := discovery_listener.bind(DISCOVERY_PORT)
	if err != OK:
		print("Discovery listener unavailable (error %d); manual IP join still works." % err)
		return
	discovery_listener.set_broadcast_enabled(true)


func _broadcast_discovery() -> void:
	discovery_sender.set_broadcast_enabled(true)
	discovery_sender.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	var packet := "%s|%s" % [DISCOVERY_MAGIC, my_name]
	discovery_sender.put_packet(packet.to_utf8_buffer())


func _poll_discovery() -> void:
	while discovery_listener.get_available_packet_count() > 0:
		var bytes := discovery_listener.get_packet()
		var sender_ip := discovery_listener.get_packet_ip()
		if is_host or is_connected:
			continue
		var parts := bytes.get_string_from_utf8().split("|")
		if parts.size() != 2 or parts[0] != DISCOVERY_MAGIC or sender_ip == "":
			continue
		var is_new := not discovered_hosts.has(sender_ip)
		discovered_hosts[sender_ip] = {"name": parts[1], "seen_msec": Time.get_ticks_msec()}
		if is_new:
			_rebuild_discovered_buttons()


func _prune_discovered_hosts() -> void:
	var now := Time.get_ticks_msec()
	var changed := false
	for ip in discovered_hosts.keys():
		if now - int(discovered_hosts[ip].get("seen_msec", 0)) > 5000:
			discovered_hosts.erase(ip)
			changed = true
	if changed:
		_rebuild_discovered_buttons()


func _rebuild_discovered_buttons() -> void:
	if discovered_box == null:
		return
	# Автоподстановка: один найденный хост подставляется сам, ручной ввод не затирается.
	if discovered_hosts.size() == 1:
		var only_ip := str(discovered_hosts.keys()[0])
		if join_ip_edit != null and (join_ip_edit.text.strip_edges() == "" or join_ip_edit.text.strip_edges() == auto_filled_host_ip):
			join_ip_edit.text = only_ip
			auto_filled_host_ip = only_ip
	for child in discovered_box.get_children():
		child.queue_free()
	if discovered_hosts.is_empty():
		discovered_box.add_child(_make_label(_tr("discovered_none"), 15))
		return
	var ips: Array = discovered_hosts.keys()
	ips.sort_custom(func(a, b): return int(discovered_hosts[a].get("seen_msec", 0)) > int(discovered_hosts[b].get("seen_msec", 0)))
	for ip in ips:
		var seconds_ago := maxi(int((Time.get_ticks_msec() - int(discovered_hosts[ip].get("seen_msec", 0))) / 1000), 0)
		var button := _make_button(_tr("discovered_game_seen") % [str(discovered_hosts[ip].get("name", "Host")), str(ip), seconds_ago], 18, false, "wifi", _tr("tip_join"))
		button.pressed.connect(_on_discovered_host_pressed.bind(str(ip)))
		discovered_box.add_child(button)


func _on_discovered_host_pressed(ip: String) -> void:
	# v2.1: нажатие на найденную игру сразу присоединяет клиентом,
	# а не только подставляет адрес (иначе каждый ждал в своём хосте).
	join_ip_edit.text = ip
	auto_filled_host_ip = ip
	_on_join_pressed()


# ------------------------------------------------------------------ лобби и сеть

func _remember_name(text: String) -> void:
	# п.7: имя владельца из Google-аккаунта Android без отдельного
	# разрешения/входа не отдаёт, поэтому запоминаем введённое имя
	# на устройстве и подставляем при следующих запусках.
	var clean := text.strip_edges().substr(0, 16)
	if clean != "" and clean != saved_name:
		saved_name = clean
		my_name = clean
		_save_settings()


func _read_my_name_and_role() -> void:
	var entered := name_edit.text.strip_edges()
	my_name = entered.substr(0, 16) if entered != "" else _tr("player_default")
	if entered != "":
		_remember_name(entered)
	_apply_my_profile(false)
	my_confession = str(CONFESSIONS[clampi(confession_option.get_selected_id(), 0, CONFESSIONS.size() - 1)]) if confession_option != null else my_confession


func _sync_lobby_bots() -> void:
	if not is_host or is_bot_game or phase != "lobby":
		return
	var humans: Array = []
	for peer_id in player_order:
		if players.has(peer_id) and not bool(players[peer_id].get("is_bot", false)):
			humans.append(int(peer_id))
		else:
			players.erase(peer_id)
	player_order = humans
	var wanted := clampi(lobby_bot_count, 0, MAX_PLAYERS - player_order.size())
	for i in wanted:
		var righteous_count := 0
		var businessman_count := 0
		for peer_id in player_order:
			if str(players[peer_id].get("role", "")) == "businessman":
				businessman_count += 1
			else:
				righteous_count += 1
		var bot_profile := CharacterProfiles.by_index(CharacterProfiles.random_index())
		_add_player(1001 + i, "Бот %d" % (i + 1), true, str(bot_profile.get("archetype", "sage")), str(bot_profile.get("path", "judaism")), str(bot_profile.get("id", "")))
	_broadcast_state()


func _on_lobby_bot_count_selected(index: int) -> void:
	lobby_bot_count = lobby_bot_option.get_item_id(index) if lobby_bot_option != null else 0
	if is_host and phase == "lobby" and not is_bot_game:
		_sync_lobby_bots()
	else:
		_refresh_ui()



func _version_parts(version: String) -> Array:
	return VersionUtils.version_parts(version)


func _version_compatible(client_version: String, host_version: String = GAME_VERSION) -> bool:
	return VersionUtils.version_compatible(client_version, host_version)


func _parse_host_code(text: String) -> Array:
	return HostCode.parse_host_code(text, PORT)


func _host_code_text(address: String) -> String:
	return HostCode.host_code_text(address, PORT)


func _try_upnp_port_forward() -> void:
	# Интернет без EOS: честный прямой ENet + попытка UPnP в отдельном потоке,
	# чтобы discovery не тормозил лобби. Не сработало — статус подскажет
	# ручной проброс UDP в роутере; NAT-relay не имитируем.
	if _upnp_thread != null and _upnp_thread.is_alive():
		return
	_upnp_result = ""
	_upnp_thread = Thread.new()
	_upnp_thread.start(Callable(self, "_upnp_worker"))


func _upnp_worker() -> void:
	var upnp := UPNP.new()
	var result := "failed"
	if upnp.discover(2000, 2, "InternetGatewayDevice") == UPNP.UPNP_RESULT_SUCCESS:
		var gateway := upnp.get_gateway()
		if gateway != null and gateway.is_valid_gateway():
			if gateway.add_port_mapping(PORT, PORT, "PravednikBiznesmen", "UDP", 0) == UPNP.UPNP_RESULT_SUCCESS:
				result = "ok"
	call_deferred("_upnp_finished", result)


func _upnp_finished(result: String) -> void:
	_upnp_result = result
	if _upnp_thread != null:
		_upnp_thread.wait_to_finish()
		_upnp_thread = null
	if is_host and phase == "lobby" and not is_bot_game:
		var note := (_tr("internet_upnp_ok") % PORT) if result == "ok" else (_tr("internet_upnp_failed") % PORT)
		_set_status(_tr("status_hosting") + " " + (_tr("internet_host_help")) + " " + note)


@rpc("authority", "reliable")
func reject_version(host_version: String, client_version: String) -> void:
	_reset_to_lobby()
	_set_status(_tr("version_mismatch_status") % [host_version, client_version])
	_show_update_dialog(_tr("version_mismatch_body") % [host_version, client_version], "")


func _on_host_pressed() -> void:
	if phase != "lobby":
		return
	if _network_active():
		_reset_network_for_singleplayer()
	_read_my_name_and_role()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_PLAYERS - 1)
	_logger().log_info("enet host port=%d err=%d" % [PORT, err], "NET")
	if err != OK:
		_set_status(_tr("status_host_failed") % PORT)
		return
	multiplayer.multiplayer_peer = peer
	is_host = true
	is_connected = true
	is_connecting = false
	is_bot_game = false
	players.clear()
	player_order.clear()
	_add_player(1, my_name, false, my_role, my_confession, str(_my_profile().get("id", "")))
	host_identity_tokens.clear()
	disconnected_identities.clear()
	host_identity_tokens[1] = identity_token
	lobby_bot_count = lobby_bot_option.get_selected_id() if lobby_bot_option != null else 0
	_log_key("host_waiting", [{"name": my_name}])
	_update_local_ip_label()
	_set_status(_tr("status_hosting"))
	_try_upnp_port_forward()
	_sync_lobby_bots()
	_broadcast_state()


func _masked_room_code(code: String = relay_room_code) -> String:
	return RelayPeer.mask_room_code(code) if code != "" else "-"


func _mask_codes_in_text(text: String) -> String:
	var out := text
	if relay_room_code != "":
		out = out.replace(relay_room_code, _masked_room_code())
	return out


func _make_relay_room_code() -> String:
	return HostCode.make_relay_room_code()


func _normalize_relay_code(text: String) -> String:
	return HostCode.normalize_relay_code(text)


func _is_relay_code(text: String) -> bool:
	return HostCode.is_relay_code(text)


func _handle_relay_room_collision() -> bool:
	# Коллизия кода: в комнате уже есть другой хост. На этапе лобби хост
	# автоматически перегенерирует код и пересоздаёт комнату.
	if not is_host or phase != "lobby" or relay_room_code == "":
		return false
	var old_code := relay_room_code
	var new_code := _make_relay_room_code()
	while new_code == old_code:
		new_code = _make_relay_room_code()
	_logger().warn("NET", "relay room collision old=%s new=%s, regenerating" % [_masked_room_code(old_code), _masked_room_code(new_code)])
	relay_room_code = new_code
	relay_broker_reached = false
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	var peer = RelayPeer.new()
	peer.relay_status.connect(_on_relay_status)
	var err: int = peer.create_host(relay_room_code)
	if err != OK:
		_logger().log_error("relay host recreate failed err=%d" % err, "NET")
		relay_room_code = ""
		_set_status(_tr("relay_error_broker"))
		return true
	multiplayer.multiplayer_peer = peer
	is_connected = true
	is_connecting = false
	if local_ip_label != null:
		local_ip_label.text = _bidi(_tr("relay_room_code") % relay_room_code)
	DisplayServer.clipboard_set(relay_room_code)
	DisplayServer.screen_set_keep_on(true)
	_set_status(_tr("relay_stage_broker"))
	_sync_lobby_bots()
	_broadcast_state()
	_refresh_ui()
	return true


func _on_relay_status(text: String) -> void:
	relay_status_text = text
	if text == "another_host_in_room" and _handle_relay_room_collision():
		return
	if text.begins_with("error") or text.begins_with("disconnected") or text == "another_host_in_room":
		_logger().log_error("relay status " + _mask_codes_in_text(text) + " room=" + _masked_room_code(), "NET")
	else:
		_logger().log_info("relay status " + _mask_codes_in_text(text) + " room=" + _masked_room_code(), "NET")
	if text in ["reconnected", "host_returned"] and not is_host and relay_room_code != "":
		# Host/client returned after minimise/lock/network drop: re-register
		# so the host restores our player (token reconnect) / lobby entry.
		is_connected = true
		is_connecting = false
		connect_started_msec = 0
		register_player.rpc_id(1, my_name, my_role, my_confession, identity_token, GAME_VERSION, str(_my_profile().get("id", "")))
	if text.begins_with("mqtt_connected") or text.begins_with("waiting_for_host") or text.begins_with("host_seen") or text.begins_with("host_ready") or text.begins_with("connected"):
		relay_broker_reached = true
	if relay_room_code != "":
		DisplayServer.screen_set_keep_on(true)
	if phase != "lobby" or relay_room_code == "":
		if text.begins_with("reconnecting") or text == "waiting_host_return":
			_set_status(_tr("relay_reconnecting"))
		return
	if text.begins_with("connecting") or text.begins_with("tls_failed"):
		_set_status(_tr("relay_stage_broker"))
	elif text.begins_with("mqtt_connected") or text.begins_with("waiting_for_host"):
		_set_status(_tr("relay_stage_searching") % relay_room_code)
	elif text.begins_with("host_seen"):
		_set_status(_tr("relay_stage_found") % relay_room_code)
	elif text.begins_with("host_ready"):
		_set_status(_tr("relay_stage_host_ready") % relay_room_code)
	elif text.begins_with("connected"):
		_set_status(_tr("relay_stage_found") % relay_room_code)
	elif text.begins_with("reconnecting") or text == "waiting_host_return":
		_set_status(_tr("relay_reconnecting"))
	elif text in ["reconnected", "host_returned"]:
		_set_status(_tr("relay_stage_found") % relay_room_code)
	elif text.begins_with("error") or text.begins_with("disconnected") or text == "another_host_in_room":
		_set_status(_tr("relay_error_broker") if not relay_broker_reached else _tr("relay_failed"))


func _on_relay_host_pressed() -> void:
	if phase != "lobby":
		return
	if _network_active():
		_reset_network_for_singleplayer()
	_read_my_name_and_role()
	relay_room_code = _make_relay_room_code()
	relay_broker_reached = false
	_logger().log_info("relay host create room=" + _masked_room_code(), "NET")
	var peer = RelayPeer.new()
	peer.relay_status.connect(_on_relay_status)
	var err: int = peer.create_host(relay_room_code)
	if err != OK:
		_logger().log_error("relay host create failed err=%d" % err, "NET")
		relay_room_code = ""
		_set_status(_tr("relay_error_broker"))
		return
	multiplayer.multiplayer_peer = peer
	is_host = true
	is_connected = true
	is_connecting = false
	is_bot_game = false
	players.clear()
	player_order.clear()
	_add_player(1, my_name, false, my_role, my_confession, str(_my_profile().get("id", "")))
	host_identity_tokens.clear()
	disconnected_identities.clear()
	host_identity_tokens[1] = identity_token
	lobby_bot_count = lobby_bot_option.get_selected_id() if lobby_bot_option != null else 0
	_log_key("host_waiting", [{"name": my_name}])
	if local_ip_label != null:
		local_ip_label.text = _bidi(_tr("relay_room_code") % relay_room_code)
	DisplayServer.clipboard_set(relay_room_code)
	DisplayServer.screen_set_keep_on(true)
	_set_status(_tr("relay_stage_broker"))  # «комната готова» только по host_ready
	_sync_lobby_bots()
	_broadcast_state()
	_refresh_ui()


func _on_join_pressed() -> void:
	if phase != "lobby":
		return
	if _network_active() and not is_bot_game:
		# v2.1 баг: свой поднятый хост молча блокировал вход, и каждый
		# ждал в своём хосте. Присоединение всегда клиентское: сначала
		# закрываем свой хост/подключение, затем идём клиентом к адресу.
		_reset_to_lobby()
	_read_my_name_and_role()
	if _is_relay_code(join_ip_edit.text):
		relay_room_code = _normalize_relay_code(join_ip_edit.text)
		relay_broker_reached = false
		_logger().log_info("relay join room=" + _masked_room_code(), "NET")
		var relay_peer = RelayPeer.new()
		relay_peer.relay_status.connect(_on_relay_status)
		var relay_err: int = relay_peer.create_client(relay_room_code)
		if relay_err != OK:
			_logger().log_error("relay join create failed err=%d" % relay_err, "NET")
			relay_room_code = ""
			_set_status(_tr("relay_error_broker"))
			return
		multiplayer.multiplayer_peer = relay_peer
		is_host = false
		is_connected = false
		is_connecting = true
		is_bot_game = false
		connect_started_msec = Time.get_ticks_msec()
		DisplayServer.screen_set_keep_on(true)
		_set_status(_tr("relay_stage_broker"))
		_refresh_ui()
		return
	var parsed := _parse_host_code(join_ip_edit.text)
	var ip := str(parsed[0])
	var join_port := int(parsed[1])
	if ip == "":
		_set_status(_tr("status_enter_ip"))
		return
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, join_port)
	_logger().log_info("enet join %s:%d err=%d" % [ip, join_port, err], "NET")
	if err != OK:
		_set_status(_tr("status_connect_failed"))
		return
	multiplayer.multiplayer_peer = peer
	is_host = false
	is_connected = false
	is_connecting = true
	is_bot_game = false
	connect_started_msec = Time.get_ticks_msec()
	_set_status(_tr("status_joining") % ("%s:%d" % [ip, join_port]))
	_refresh_ui()


func _on_start_pressed() -> void:
	if not is_host or is_bot_game or phase != "lobby":
		return
	if player_order.size() < 2 or player_order.size() > MAX_PLAYERS:
		_set_status(_tr("status_need_players"))
		return
	total_laps = laps_option.get_selected_id()
	_begin_game()


func _on_bot_pressed() -> void:
	_reset_network_for_singleplayer()
	_read_my_name_and_role()
	var bot_count := bot_count_option.get_selected_id()
	var bot_names := ["Бот 1", "Бот 2", "Бот 3", "Бот 4", "Бот 5", "Бот 6", "Бот 7"]
	bot_generation += 1
	bot_turn_running = false
	is_bot_game = true
	is_host = true
	is_connected = false
	players.clear()
	player_order.clear()
	_add_player(1, my_name, false, my_role, my_confession, str(_my_profile().get("id", "")))
	# Каждый бот случайно получает профиль из пула 10 персонажей.
	for i in bot_count:
		var bot_profile := CharacterProfiles.by_index(CharacterProfiles.random_index())
		_add_player(1001 + i, bot_names[i], true, str(bot_profile.get("archetype", "sage")), str(bot_profile.get("path", "judaism")), str(bot_profile.get("id", "")))
	total_laps = laps_option.get_selected_id()
	_begin_game()
	_set_status(_tr("status_bot_game") % bot_count)


func _on_leave_pressed() -> void:
	_reset_to_lobby()
	_set_status(_tr("status_left"))


func _on_cancel_network_pressed() -> void:
	# Отмена хоста или подключения из лобби: закрываем ENet-пир (сервер и
	# рассылка поиска хоста останавливаются, т.к. is_host сбрасывается),
	# чистим лобби и возвращаемся к выбору режима.
	if phase != "lobby" or is_bot_game or not _network_active():
		return
	_reset_to_lobby()
	_set_status(_tr("status_network_cancelled"))


func _cancel_lobby_game() -> void:
	if phase != "lobby":
		return
	_reset_to_lobby()
	_set_status(_tr("status_network_cancelled"))
	_refresh_ui()

func _reset_to_lobby() -> void:
	DisplayServer.screen_set_keep_on(false)
	_logger().end_match_log()
	bot_generation += 1
	bot_turn_running = false
	test_run_generation += 1
	test_run_active = false
	test_run_start_laps.clear()
	test_run_included.clear()
	log_page = 1
	log_follow_latest = true
	log_has_new = false
	_log_signature = ""
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	is_host = false
	is_connected = false
	is_connecting = false
	is_bot_game = false
	relay_room_code = ""
	relay_broker_reached = false
	connect_started_msec = 0
	host_identity_tokens.clear()
	disconnected_identities.clear()
	phase = "lobby"
	players.clear()
	player_order.clear()
	pending = {}
	last_action_result = {}
	standings = []
	used_lap_event_ids = []
	standings_shown = false
	shown_question_key = ""
	current_index = 0
	has_rolled = false
	last_dice = [0, 0]
	last_business_pct = 0
	last_business_shown = false
	enterprise_values.clear()
	enterprise_changes.clear()
	last_revalued_lap = 0
	log_lines.clear()
	turn_cards.clear()
	_current_turn_card = {}
	_turn_card_queue.clear()
	_turn_card_seen_id = 0
	_hide_blocking_overlays()
	_refresh_ui()
	call_deferred("_reset_all_tabs")


func _on_peer_connected(peer_id: int) -> void:
	_logger().log_info("peer connected id=%d host=%s" % [peer_id, str(is_host)], "NET")
	if is_host and not is_bot_game:
		_set_status(_tr("status_peer_connected") % peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	_logger().log_warning("peer disconnected id=%d" % peer_id, "NET")
	if not is_host or not players.has(peer_id):
		return
	if phase == "lobby":
		_log_key("left_lobby", [{"player": peer_id}])
		players.erase(peer_id)
		player_order.erase(peer_id)
	else:
		_log_key("disconnected_skip_turns", [{"player": peer_id}])
		players[peer_id]["left"] = true
		var token := str(host_identity_tokens.get(peer_id, ""))
		if token != "":
			disconnected_identities[token] = peer_id
		test_run_included.erase(peer_id)
		if _pending_actor() == peer_id:
			pending = {}
		var active := 0
		for pid in player_order:
			if players.has(pid) and not bool(players[pid].get("left", false)):
				active += 1
		if active <= 1 and phase == "playing":
			_finish_game()
		elif phase == "playing" and _current_player_id() == peer_id:
			has_rolled = false
			_finalize_turn_card()
			_advance_turn()
			_start_turn_card(_current_player_id())
	_broadcast_state()


func _on_connected_to_server() -> void:
	_logger().log_info("connected to server room=" + _masked_room_code(), "NET")
	is_connected = true
	is_connecting = false
	connect_started_msec = 0
	_set_status(_tr("status_connected"))
	register_player.rpc_id(1, my_name, my_role, my_confession, identity_token, GAME_VERSION, str(_my_profile().get("id", "")))
	_refresh_ui()


func _on_connection_failed() -> void:
	_logger().log_error("connection failed status=" + relay_status_text, "NET")
	if not is_connecting:
		return  # устаревший сигнал после отмены подключения вручную
	_reset_to_lobby()
	_set_status(_tr("status_connect_failed"))


func _on_server_disconnected() -> void:
	_logger().log_warning("server disconnected", "NET")
	if is_bot_game:
		return
	_reset_to_lobby()
	_set_status(_tr("status_host_left"))


@rpc("any_peer", "reliable")
func register_player(player_name: String, role: String, confession: String = "judaism", token: String = "", client_version: String = "", profile_id: String = "") -> void:
	if not multiplayer.is_server() or is_bot_game:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _version_compatible(client_version):
		_logger().log_warning("version rejected host=%s client=%s" % [GAME_VERSION, client_version], "NET")
		# п.1: major/minor не совпали — не допускаем ни в лобби, ни в реконнект.
		reject_version.rpc_id(sender, GAME_VERSION, client_version if client_version != "" else "?")
		await get_tree().create_timer(0.35).timeout
		if multiplayer.multiplayer_peer != null:
			multiplayer.multiplayer_peer.disconnect_peer(sender)
		return
	var clean_name := player_name.strip_edges().substr(0, 16)
	if clean_name == "":
		clean_name = _tr("player_default")
	if phase == "playing":
		if _try_reconnect(sender, clean_name, token):
			return
		_log_key("late_joiner_rejected")
		if multiplayer.multiplayer_peer != null:
			multiplayer.multiplayer_peer.disconnect_peer(sender)
		_broadcast_state()
		return
	if phase != "lobby":
		if multiplayer.multiplayer_peer != null:
			multiplayer.multiplayer_peer.disconnect_peer(sender)
		return
	if not players.has(sender) and player_order.size() >= MAX_PLAYERS:
		multiplayer.multiplayer_peer.disconnect_peer(sender)
		return
	var clean_role := I18n.normalize_role(role)
	var clean_confession := I18n.normalize_path(confession)
	_add_player(sender, clean_name, false, clean_role, clean_confession, profile_id)
	if token != "":
		host_identity_tokens[sender] = token
	_log_key("joined_game", [{"name": clean_name}, {"role": clean_role}, {"confession": clean_confession}])
	_broadcast_state()


func _try_reconnect(sender: int, clean_name: String, token: String) -> bool:
	# Реконнект: сначала по токену устройства, запасной вариант — уникальное имя отключившегося.
	var old_id := int(disconnected_identities.get(token, -1)) if token != "" else -1
	if old_id <= 0 or not players.has(old_id) or not bool(players[old_id].get("left", false)):
		old_id = -1
		var matches: Array = []
		for peer_id in player_order:
			if players.has(peer_id) and bool(players[peer_id].get("left", false)) and not bool(players[peer_id].get("is_bot", false)) and str(players[peer_id].get("name", "")) == clean_name:
				matches.append(int(peer_id))
		if matches.size() == 1:
			old_id = int(matches[0])
	if old_id > 0 and _remap_player_id(old_id, sender, token):
		players[sender]["left"] = false
		_log_key("reconnected", [{"player": sender}])
		_queue_narration("narr_reconnected", [{"player": sender}])
		_broadcast_state()
		return true
	return false



func _remap_player_id(old_id: int, new_id: int, token: String = "") -> bool:
	if old_id == new_id:
		return players.has(old_id)
	if not players.has(old_id) or players.has(new_id):
		return false
	players[new_id] = players[old_id]
	players.erase(old_id)
	var order_index := player_order.find(old_id)
	if order_index >= 0:
		player_order[order_index] = new_id
	if token != "":
		host_identity_tokens[new_id] = token
		disconnected_identities.erase(token)
	host_identity_tokens.erase(old_id)
	for key in ["actor", "proposer", "worker", "employer"]:
		if int(pending.get(key, -999)) == old_id:
			pending[key] = new_id
	for peer_id in player_order:
		if players.has(peer_id) and int(players[peer_id].get("employer", 0)) == old_id:
			players[peer_id]["employer"] = new_id
	for dict_ref in [test_run_start_laps, test_run_included]:
		if dict_ref.has(old_id):
			dict_ref[new_id] = dict_ref[old_id]
			dict_ref.erase(old_id)
	var stats_players: Dictionary = game_stats.get("players", {})
	if stats_players.has(str(old_id)):
		stats_players[str(new_id)] = stats_players[str(old_id)]
		stats_players.erase(str(old_id))
		game_stats["players"] = stats_players
	for key in ["min_money", "negative_players"]:
		var bucket: Dictionary = stats.get(key, {})
		if bucket.has(str(old_id)):
			bucket[str(new_id)] = bucket[str(old_id)]
			bucket.erase(str(old_id))
			stats[key] = bucket
	var majority: Dictionary = stats.get("majority", {})
	var majority_keys: Array = majority.keys()
	for key_variant in majority_keys:
		var key := str(key_variant)
		if key.begins_with("%d:" % old_id):
			majority["%d:%s" % [new_id, key.split(":")[1]]] = majority[key]
			majority.erase(key)
	stats["majority"] = majority
	displayed_pos[new_id] = int(players[new_id].get("position", 0))
	anim_queues[new_id] = []
	displayed_pos.erase(old_id)
	anim_queues.erase(old_id)
	if token_nodes.has(old_id):
		token_nodes[old_id].queue_free()
		token_nodes.erase(old_id)
	return true


func _starting_morality_money(role: String) -> Array:
	return ConceptRules.start_values(role)


func _random_profile_id_for_role(role: String) -> String:
	var candidates: Array = []
	for i in CharacterProfiles.count():
		var profile := CharacterProfiles.by_index(i)
		if str(profile.get("archetype", "")) == role:
			candidates.append(str(profile.get("id", "")))
	return str(candidates[randi_range(0, candidates.size() - 1)]) if not candidates.is_empty() else str(CharacterProfiles.by_index(CharacterProfiles.random_index()).get("id", ""))

func _profile_assets_for_player(profile: Dictionary, player_slot: int) -> Array:
	var enterprise_tiles: Array = []
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise":
			enterprise_tiles.append(i)
	var assets: Array = []
	var profile_assets: Array = profile.get("assets", [])
	for asset_index in profile_assets.size():
		var asset: Dictionary = (profile_assets[asset_index] as Dictionary).duplicate(true)
		asset["tile"] = int(enterprise_tiles[(player_slot * 3 + asset_index) % enterprise_tiles.size()]) if not enterprise_tiles.is_empty() else -1
		assets.append(asset)
	return assets

func _assets_of(peer_id: int) -> Array:
	if not players.has(peer_id):
		return []
	var assets: Variant = players[peer_id].get("assets", [])
	return assets if assets is Array else []

func _asset_income_of(peer_id: int) -> int:
	var total := 0
	for asset_variant in _assets_of(peer_id):
		total += int((asset_variant as Dictionary).get("income", 0))
	return total

func _asset_value_of(peer_id: int) -> int:
	var total := 0
	for asset_variant in _assets_of(peer_id):
		total += int((asset_variant as Dictionary).get("value", 0))
	return total

func _add_player(peer_id: int, player_name: String, is_bot: bool, role: String, confession: String = "judaism", profile_id: String = "") -> void:
	role = I18n.normalize_role(role)
	confession = I18n.normalize_path(confession)
	if profile_id == "":
		profile_id = _random_profile_id_for_role(role)
	var profile := CharacterProfiles.by_id(profile_id)
	role = str(profile.get("archetype", role))
	if players.has(peer_id):
		players[peer_id]["name"] = player_name
		players[peer_id]["role"] = role
		players[peer_id]["confession"] = confession
		players[peer_id]["profile_id"] = profile_id
		return
	players[peer_id] = {
		"name": player_name,
		"role": role,
		"profile_id": profile_id,
		"assets": _profile_assets_for_player(profile, player_order.size()),
		"confession": confession,
		"money": int(profile.get("cash", 0)),
		"points": int(profile.get("wisdom", 0)),
		"joy": 6,
		"position": 0,
		"laps": 0,
		"colour_index": player_order.size(),
		"is_bot": is_bot,
		"left": false,
		"employer": 0,
		"contract_laps_left": 0,
		"contract_expires": false,
		"shares": {},
		"skip_next": false,
		"skills": [],
		"skill_levels": {},
		"skills_claimed": 0,
		"skill_choices_queued": 0,
		"professions": [],
		"profession_levels": {},
		"professions_claimed": 0,
		"profession_choices_queued": 0,
		"profession_learning": {},
		"lap_net_profit": 0,
		"peak_points": int(profile.get("wisdom", 0)),
		"peak_shares": 0,
		"cards": {},
		"donation_lap_value": 0,
		"consultation_lap": -1,
		"pending_tithe_bonus": 0,
	}
	player_order.append(peer_id)

# ------------------------------------------------------------------ синхронизация состояния

func _make_state() -> Dictionary:
	var player_list: Array = []
	for peer_id in player_order:
		var entry: Dictionary = players[peer_id].duplicate()
		entry["id"] = int(peer_id)
		player_list.append(entry)
	return {
		"phase": phase,
		"players": player_list,
		"current_index": current_index,
		"has_rolled": has_rolled,
		"pending": pending.duplicate(true),
		"last_action_result": last_action_result.duplicate(true),
		"trade_offers": trade_offers.duplicate(true),
		"turn_cards": turn_cards.duplicate(true),
		"last_dice": last_dice.duplicate(),
		"last_business_pct": last_business_pct,
		"last_business_shown": last_business_shown,
		"total_laps": total_laps,
		"standings": standings.duplicate(true),
		"used_lap_event_ids": used_lap_event_ids.duplicate(),
		"log": log_lines.duplicate(true),
		"test_run_active": test_run_active,
		"enterprise_values": enterprise_values.duplicate(),
		"enterprise_changes": enterprise_changes.duplicate(),
		"last_revalued_lap": last_revalued_lap,
		"game_stats": game_stats.duplicate(true),
		"stats": stats.duplicate(true),
		"narration_events": narration_events.duplicate(true),
	}


@rpc("authority", "reliable", "call_local")
func sync_state(state: Dictionary) -> void:
	phase = str(state.get("phase", "lobby"))
	players.clear()
	player_order.clear()
	for entry_variant in state.get("players", []):
		var entry: Dictionary = entry_variant
		var peer_id := int(entry.get("id", 0))
		var copy := entry.duplicate()
		copy.erase("id")
		players[peer_id] = copy
		player_order.append(peer_id)
	current_index = int(state.get("current_index", 0))
	has_rolled = bool(state.get("has_rolled", false))
	pending = (state.get("pending", {}) as Dictionary).duplicate(true)
	last_action_result = (state.get("last_action_result", {}) as Dictionary).duplicate(true)
	trade_offers = (state.get("trade_offers", []) as Array).duplicate(true)
	turn_cards = (state.get("turn_cards", []) as Array).duplicate(true)
	_queue_new_turn_cards()
	last_dice = (state.get("last_dice", [0, 0]) as Array).duplicate()
	last_business_pct = int(state.get("last_business_pct", 0))
	last_business_shown = bool(state.get("last_business_shown", false))
	total_laps = int(state.get("total_laps", 10))
	standings = (state.get("standings", []) as Array).duplicate(true)
	used_lap_event_ids = (state.get("used_lap_event_ids", []) as Array).duplicate()
	test_run_active = bool(state.get("test_run_active", false))
	enterprise_values = (state.get("enterprise_values", {}) as Dictionary).duplicate()
	enterprise_changes = (state.get("enterprise_changes", {}) as Dictionary).duplicate()
	last_revalued_lap = int(state.get("last_revalued_lap", 0))
	game_stats = (state.get("game_stats", {"players": {}, "enterprises": {}, "tiles": {}}) as Dictionary).duplicate(true)
	narration_events = (state.get("narration_events", []) as Array).duplicate(true)
	if state.has("stats"):
		stats = (state.get("stats", {}) as Dictionary).duplicate(true)
	log_lines.clear()
	for entry_variant in state.get("log", []):
		if entry_variant is Dictionary:
			if entry_variant.has("key"):
				log_lines.append({"lap": maxi(int(entry_variant.get("lap", 1)), 1), "key": str(entry_variant["key"]), "args": (entry_variant.get("args", []) as Array).duplicate(true)})
			else:
				log_lines.append({"lap": maxi(int(entry_variant.get("lap", 1)), 1), "text": str(entry_variant.get("text", ""))})
		else:
			log_lines.append({"lap": 1, "text": str(entry_variant)})
	for peer_id in player_order:
		_queue_token_animation(int(peer_id), int(players[peer_id].get("position", 0)))
	_process_narration_events()
	_refresh_ui()


func _broadcast_state() -> void:
	if is_host or is_bot_game:
		_update_choice_queues()
		_maybe_start_npc_calc()
	if sim_fast:
		return
	if is_host and _network_active() and not is_bot_game:
		sync_state.rpc(_make_state())
		_refresh_ui()
		_maybe_run_bot_turn()
	elif is_bot_game or is_host:
		for peer_id in player_order:
			_queue_token_animation(int(peer_id), int(players[peer_id].get("position", 0)))
		_process_narration_events()
		_refresh_ui()
		_maybe_run_bot_turn()


func _current_log_lap() -> int:
	# Запись относится к кругу игрока, чей сейчас ход/решение: завершённые
	# круги + 1. События завершения круга и десятины явно помечаются
	# завершённым кругом через _log_lap_override.
	if _log_lap_override > 0:
		return _log_lap_override
	var actor := _pending_actor()
	if actor <= 0 or not players.has(actor):
		actor = _current_player_id()
	if actor > 0 and players.has(actor):
		return clampi(int(players[actor].get("laps", 0)) + 1, 1, maxi(total_laps, 1))
	return 1


func _start_turn_card(peer_id: int) -> void:
	# п.42 (хост): начинаем собирать карточку хода игрока.
	if sim_fast or peer_id <= 0:
		_current_turn_card = {}
		return
	_current_turn_card = {"player": peer_id, "lap": clampi(int(players[peer_id].get("laps", 0)) + 1, 1, maxi(total_laps, 1)) if players.has(peer_id) else 1, "entries": []}


func _finalize_turn_card() -> void:
	# п.42 (хост): завершённый ход становится карточкой для просмотра.
	if _current_turn_card.is_empty():
		return
	turn_card_counter += 1
	var card := _current_turn_card.duplicate(true)
	card["id"] = turn_card_counter
	turn_cards.append(card)
	while turn_cards.size() > 80:
		turn_cards.pop_front()
	_current_turn_card = {}
	_queue_new_turn_cards()
	_autosave_game()  # п.8


func _log_key(key: String, args: Array = []) -> void:
	if sim_fast:
		return
	# Структурированная запись журнала: хост синхронизирует ключ шаблона и
	# аргументы-ссылки, каждое устройство рендерит на своём языке.
	var entry := {"lap": _current_log_lap(), "key": key, "args": args.duplicate(true)}
	log_lines.append(entry)
	while log_lines.size() > 3000:
		log_lines.pop_front()
	# п.42: запись относится к карточке текущего хода (кроме служебных
	# объявлений о начале хода/партии — они заголовок, а не результат).
	if not _current_turn_card.is_empty() and key not in ["game_started", "first_turn", "now_turn", "host_waiting"]:
		(_current_turn_card["entries"] as Array).append(entry.duplicate(true))


func _log_arg_text(arg: Variant, lang: String, bbcode: bool = false) -> String:
	# Аргумент-ссылка -> текст на языке lang. Имя, введённое игроком
	# ({"name": ...}), показывается как есть на любом языке.
	if arg is Dictionary:
		var dict: Dictionary = arg
		if dict.has("player"):
			var peer_id := int(dict["player"])
			if players.has(peer_id) and bool(players[peer_id].get("is_bot", false)):
				var digits := ""
				for ch in _player_name(peer_id):
					if ch >= "0" and ch <= "9":
						digits += ch
				var bot_text := "%s %s" % [I18n.t("bot", lang), digits] if digits != "" else I18n.t("bot", lang)
				return _player_link(peer_id, bot_text) if bbcode else bot_text
			return _player_link(peer_id, _player_name(peer_id)) if bbcode else _player_name(peer_id)
		if dict.has("name"):
			return _bbcode_escape(str(dict["name"])) if bbcode else str(dict["name"])
		if dict.has("tile"):
			var tile_index := int(dict["tile"])
			if tile_index >= 0 and tile_index < tiles.size() and int(tiles[tile_index].get("id", tile_index)) == 1:
				var place := I18n.t("worship_place_" + my_confession, lang)
				var place_text := place.substr(0, 1).to_upper() + place.substr(1)
				return _tile_link(tile_index, place_text) if bbcode else place_text
			if tile_index >= 0 and tile_index < tiles.size():
				var tile_text := I18n.tile_name(int(tiles[tile_index].get("id", tile_index)), lang, str(tiles[tile_index].get("name", "?")), my_confession)
				return _tile_link(tile_index, tile_text) if bbcode else tile_text
			return "?"
		if dict.has("ability"):
			var ability_text := I18n.skill_name(str(dict["ability"]), lang, my_confession)
			return _bbcode_bold_colour(ability_text, _highlight_colour("enterprise", _theme_colour("panel"))) if bbcode else ability_text
		if dict.has("action_choice"):
			return I18n.t("action_" + str(dict["action_choice"]), lang)
		if dict.has("i18n_key"):
			return I18n.t(str(dict["i18n_key"]), lang)
		if dict.has("card"):
			var card_text := I18n.t("card_name_" + str(dict["card"]), lang)
			return _bbcode_bold_colour(card_text, _highlight_colour("enterprise", _theme_colour("panel"))) if bbcode else card_text
		if dict.has("employer"):
			var employer_id := int(dict["employer"])
			if employer_id == MUNICIPALITY:
				return I18n.t("municipality", lang)
			if employer_id == BANK_EMPLOYER:
				return I18n.t("bank", lang)
			if employer_id == NPC_EMPLOYER:
				return I18n.t("npc_background_name", lang)
			return _log_arg_text({"player": employer_id}, lang, bbcode)
		if dict.has("role"):
			return I18n.t("archetype_" + I18n.normalize_role(str(dict["role"])), lang)
		if dict.has("operation"):
			return I18n.t("op_" + str(dict["operation"]), lang)
		if dict.has("event"):
			var event_text := _event_name_localised(int(dict["event"]), str(dict.get("confession", "judaism")), lang)
			return _bbcode_bold_colour(event_text, _highlight_colour("spiritual", _theme_colour("panel"))) if bbcode else event_text
		if dict.has("service_event"):
			var service_tile := int(dict["service_event"])
			if service_tile >= 0 and service_tile < tiles.size():
				return I18n.service_event_name(int(tiles[service_tile].get("id", service_tile)), lang, str(tiles[service_tile].get("service_event", "")), str(dict.get("confession", my_confession)))
			return ""
		if dict.has("confession"):
			return I18n.confession_name(str(dict["confession"]), lang)
		if dict.has("trial"):
			var trial_index := int(dict["trial"])
			if trial_index >= 0 and trial_index < BoardData.TRIALS.size():
				var trial: Dictionary = BoardData.TRIALS[trial_index]
				return str(I18n.trial_text(trial_index, lang, str(trial.get("title", "")), str(trial.get("text", "")))[0])
			return ""
		if dict.has("q_text"):
			var qref: Array = dict["q_text"]
			return str(_question_localised(str(qref[0]), int(qref[1]), lang).get("q", ""))
		if dict.has("q_chosen"):
			var cref: Array = dict["q_chosen"]
			var cquestion := _question_localised(str(cref[0]), int(cref[1]), lang)
			var coptions: Array = cquestion.get("options", [])
			var chosen := int(cref[2]) if cref.size() > 2 else -1
			return str(coptions[chosen]) if chosen >= 0 and chosen < coptions.size() else ""
		if dict.has("q_explain"):
			var ref: Array = dict["q_explain"]
			return str(_question_localised(str(ref[0]), int(ref[1]), lang).get("explain", ""))
		if dict.has("q_answer"):
			var ref: Array = dict["q_answer"]
			var question := _question_localised(str(ref[0]), int(ref[1]), lang)
			var options: Array = question.get("options", [])
			var answer := int(question.get("answer", 0))
			return str(options[answer]) if answer >= 0 and answer < options.size() else ""
		if dict.has("template"):
			var suffix_key := str(dict["template"])
			if suffix_key == "":
				return ""
			return _render_log_template(suffix_key, dict.get("args", []), lang, bbcode)
		if dict.has("reval_changes"):
			var lines: Array[String] = []
			for change in dict["reval_changes"]:
				var entry: Array = change
				var delta := int(entry[3])
				var pct := int(entry[4])
				var sign := "+" if delta > 0 else "−"
				lines.append(I18n.log_template("revaluation_line", lang) % ["▲" if pct > 0 else "▼", _log_arg_text({"tile": int(entry[0])}, lang, bbcode), str(int(entry[1])), str(int(entry[2])), sign, str(absi(delta)), sign, str(absi(pct))])
			var unchanged := int(dict.get("unchanged", 0))
			if unchanged > 0:
				lines.append(I18n.log_template("revaluation_unchanged", lang) % str(unchanged))
			if lines.is_empty():
				return I18n.log_template("revaluation_none", lang)
			return "\n".join(lines)
		if dict.has("donation_parts"):
			var parts: Array[String] = []
			for part in dict["donation_parts"]:
				var entry: Array = part
				if str(entry[0]) == "cash":
					parts.append(I18n.log_template("donation_cash_part", lang) % str(int(entry[1])))
				else:
					parts.append(I18n.log_template("donation_shares_part", lang) % [str(int(entry[2])), _log_arg_text({"tile": int(entry[1])}, lang, bbcode), str(int(entry[3]))])
			return I18n.log_template("donation_and", lang).join(parts)
	return str(arg)


func _render_log_template(key: String, args: Array, lang: String, bbcode: bool = false) -> String:
	var template := I18n.log_template(key, lang, satirical_mode and lang == language)
	if bbcode:
		template = _bbcode_escape(template)
	if args.is_empty():
		var plain := _highlight_log_numbers(template) if bbcode else template
		return I18n.bidi_numbers(plain, lang)
	var rendered: Array = []
	for arg in args:
		rendered.append(_log_arg_text(arg, lang, bbcode))
	var text := template % rendered
	if bbcode:
		text = _highlight_log_numbers(text)
	return I18n.bidi_numbers(text, lang)


func _render_log_entry(entry: Dictionary, lang: String, bbcode: bool = false) -> String:
	if entry.has("key"):
		return _render_log_template(str(entry["key"]), entry.get("args", []), lang, bbcode)
	# Запись старого формата {text}: фразовый перевод как запасной вариант.
	var old_text := I18n.translate_log(str(entry.get("text", "")), lang)
	if bbcode:
		old_text = _highlight_log_numbers(_bbcode_escape(old_text))
	return I18n.bidi_numbers(old_text, lang)


func _log_max_lap() -> int:
	var result := 1
	for entry in log_lines:
		result = maxi(result, int(entry.get("lap", 1)))
	return result


func _log_entries_for_lap(lap: int) -> Array:
	var result: Array = []
	for entry in log_lines:
		if int(entry.get("lap", 1)) == lap:
			result.append(entry)
	return result


func _refresh_log() -> void:
	if log_view == null or log_page_label == null:
		return
	# п.38: строка журнала в центре — последние 2–3 операции одной строкой.
	if log_line_button != null:
		var recent: Array[String] = []
		# п.45: свежее сверху/сначала — последние операции первыми.
		for i in range(log_lines.size() - 1, maxi(log_lines.size() - 4, -1), -1):
			recent.append(_render_log_entry(log_lines[i], language, false).replace("\n", " "))
		var line_text := _tr("tab_log") + ": " + (" · ".join(recent) if not recent.is_empty() else _tr("log_empty"))
		if log_line_button.text != line_text:
			log_line_button.text = _bidi(line_text)
	# Mini-log card: chronological (oldest -> newest) so scroll_following
	# keeps the latest events pinned at the bottom of the 4-line panel.
	if centre_log_view != null:
		var mini_lines: Array[String] = ["[b]" + _bbcode_escape(_tr("tab_log")) + "[/b]"]
		for i in range(maxi(log_lines.size() - 12, 0), log_lines.size()):
			mini_lines.append(_render_log_entry(log_lines[i], language, true))
		if log_lines.is_empty():
			mini_lines.append(_bbcode_escape(_tr("log_empty")))
		var mini_text := "\n".join(mini_lines)
		if centre_log_view.text != mini_text:
			centre_log_view.layout_direction = Control.LAYOUT_DIRECTION_RTL if language == "he" else Control.LAYOUT_DIRECTION_LTR
			centre_log_view.text = mini_text
			call_deferred("_scroll_centre_log_bottom")
	var max_lap := _log_max_lap()
	if log_follow_latest:
		log_page = max_lap
		log_has_new = false
	else:
		log_page = clampi(log_page, 1, max_lap)
		log_has_new = max_lap > log_page
	log_page_label.text = _bidi((_tr("log_lap") % [log_page, max_lap]) + (_tr("log_new") if log_has_new else ""))
	log_prev_button.disabled = log_page <= 1
	log_next_button.disabled = log_page >= max_lap
	var entries := _log_entries_for_lap(log_page).filter(func(entry): return _log_entry_matches_filters(entry))
	var sig := "%d|%d|%d|%d|%d|%s|%s|%s|%s|%d|%s" % [log_page, max_lap, entries.size(), log_lines.size(), turn_cards.size(), str(log_follow_latest), language, theme_name, str(satirical_mode), log_filter_player_id, log_filter_tile_type]
	if sig == _log_signature:
		return
	_log_signature = sig
	# п.45: журнал — последние события сверху, прокрутка сразу вверху;
	# справочные окна (правила/статистика/карточка) читаются с начала.
	log_view.scroll_following = false
	# v4.1 п.6: последний ход подсвечен заголовком и маркерами ▶.
	# BBCode here is colour/bold only; clickable [url] remains disabled.
	var last_turn_entries: Array = []
	if not turn_cards.is_empty():
		last_turn_entries = (turn_cards[turn_cards.size() - 1] as Dictionary).get("entries", [])
	var localised: Array[String] = []
	var header_added := false
	for i in range(entries.size() - 1, -1, -1):
		var is_last_turn: bool = entries[i] in last_turn_entries
		if is_last_turn and not header_added:
			localised.append("[b][color=%s]━━ " % _highlight_colour("neutral", _theme_colour("panel")) + _bbcode_escape(_tr("log_last_turn")) + " ━━[/color][/b]")
			header_added = true
		var line := _render_log_entry(entries[i], language, true)
		localised.append(("[color=%s]▶[/color] " % _highlight_colour("neutral", _theme_colour("panel")) + line) if is_last_turn else ("    " + line))
	var text := "\n".join(localised) if not localised.is_empty() else _bbcode_escape(_tr("log_filter_empty") if log_filter_player_id >= 0 or log_filter_tile_type != "all" else _tr("log_empty"))
	_write_breadcrumb("in_game_log lap=%d entries=%d pending=%s" % [log_page, entries.size(), str(pending.get("kind", ""))])
	if log_view.text != text:
		var scroll_value := log_view.get_v_scroll_bar().value
		log_view.layout_direction = Control.LAYOUT_DIRECTION_RTL if language == "he" else Control.LAYOUT_DIRECTION_LTR
		log_view.text = text
		if not log_follow_latest:
			# Читаем старый круг: не сбрасываем прокрутку при новых записях.
			call_deferred("_restore_log_scroll", scroll_value)
	if log_follow_latest and _log_bottom_follow:
		call_deferred("_scroll_log_bottom_actual")
	elif log_follow_latest:
		call_deferred("_scroll_log_to_top")


func _scroll_centre_log_bottom() -> void:
	if centre_log_view != null and is_instance_valid(centre_log_view):
		var bar := centre_log_view.get_v_scroll_bar()
		bar.value = bar.max_value


func _restore_log_scroll(value: float) -> void:
	if log_view != null and is_instance_valid(log_view) and not log_follow_latest:
		log_view.get_v_scroll_bar().value = value


func _scroll_log_to_bottom() -> void:
	# п.45: свежее сверху — «вниз» больше не нужно, оставлено для тестов.
	_scroll_log_to_top()


func _scroll_log_to_top() -> void:
	if log_view != null and is_instance_valid(log_view):
		_log_programmatic_scroll = true
		log_view.scroll_to_line(0)
		_log_last_scroll_value = log_view.get_v_scroll_bar().value
		_log_programmatic_scroll = false


func _scroll_log_bottom_actual() -> void:
	if log_view != null and is_instance_valid(log_view):
		_set_log_scroll(log_view.get_v_scroll_bar().max_value)


func _on_log_page_pressed(delta: int) -> void:
	var max_lap := _log_max_lap()
	log_page = clampi(log_page + delta, 1, max_lap)
	log_follow_latest = log_page >= max_lap
	if log_follow_latest:
		log_has_new = false
	_log_signature = ""
	_refresh_log()


func _on_centre_log_gui_input(event: InputEvent) -> void:
	# Tap (press+release without drag) opens the full journal; dragging
	# scrolls the 4-line mini-log instead.
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			_centre_log_press_pos = mb.position
		elif _centre_log_press_pos.is_finite() and mb.position.distance_to(_centre_log_press_pos) < 12.0:
			_centre_log_press_pos = Vector2.INF
			_open_journal_overlay()
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_centre_log_press_pos = touch.position
		elif _centre_log_press_pos.is_finite() and touch.position.distance_to(_centre_log_press_pos) < 12.0:
			_centre_log_press_pos = Vector2.INF
			_open_journal_overlay()


func _on_log_gui_input(event: InputEvent) -> void:
	# Горизонтальный свайп листает круги; вертикальная прокрутка внутри
	# страницы остаётся за самим RichTextLabel.
	var now := Time.get_ticks_msec()
	if event is InputEventScreenTouch:
		if event.pressed:
			_log_swipe_active = true
			_log_swipe_done = false
			_log_swipe_start = event.position
		else:
			_log_swipe_active = false
	elif event is InputEventScreenDrag and _log_swipe_active and not _log_swipe_done:
		_try_log_swipe(event.position, now)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_log_swipe_active = true
			_log_swipe_done = false
			_log_swipe_start = event.position
		else:
			_log_swipe_active = false
	elif event is InputEventMouseMotion and _log_swipe_active and not _log_swipe_done and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_try_log_swipe(event.position, now)


func _try_log_swipe(position: Vector2, now_msec: int) -> void:
	var delta := position - _log_swipe_start
	if absf(delta.x) < 64.0 or absf(delta.x) < absf(delta.y) * 1.4:
		return
	_log_swipe_done = true
	if now_msec - _log_last_swipe_msec < 350:
		return  # касание + эмуляция мыши не должны листать дважды
	_log_last_swipe_msec = now_msec
	_on_log_page_pressed(1 if delta.x < 0.0 else -1)
	if log_view != null:
		log_view.accept_event()


func _refresh_test_controls() -> void:
	if test_button == null:
		return
	if test_row_ref != null:
		test_row_ref.visible = is_developer_mode()
	var can_control := (is_bot_game or is_host) and is_developer_mode()
	test_button.visible = is_developer_mode()
	test_button.disabled = phase != "playing" or test_run_active or not can_control
	test_button.text = _bidi(_tr("short_test"))
	if test_count_spin != null:
		test_count_spin.visible = is_developer_mode()
		test_count_spin.editable = not test_run_active and can_control
		if int(test_count_spin.value) != test_selected_laps:
			test_count_spin.set_value_no_signal(test_selected_laps)
	if test_visual_toggle != null:
		test_visual_toggle.visible = is_developer_mode()
		test_visual_toggle.disabled = not can_control
		test_visual_toggle.set_pressed_no_signal(test_visualization_enabled)
		test_visual_toggle.text = _bidi(_tr("test_visual_on" if test_visualization_enabled else "test_visual_off"))
		test_visual_toggle.tooltip_text = _tr("tip_test_visual")
	test_stop_button.visible = test_run_active and can_control
	if test_run_active:
		test_status_label.text = _bidi(_tr("test_status") % test_run_target_laps)
	elif phase == "playing" and not can_control:
		test_status_label.text = _bidi(_tr("test_host_only"))
	else:
		test_status_label.text = ""


# ------------------------------------------------------------------ правила (только хост / локальная инстанция)

func _begin_game() -> void:
	_reload_model_config()  # user balance_config applies next game, no rebuild
	_write_breadcrumb("in_game_begin")
	match_seed = randi()
	seed(match_seed)
	_logger().start_match_log(relay_room_code if relay_room_code != "" else ("BOT" if is_bot_game else "LOCAL"))
	var roster: Array[String] = []
	for pid in player_order:
		roster.append("%d:%s/%s/%s/%s%s" % [int(pid), str(players[pid].get("name", "?")), str(players[pid].get("profile_id", "?")), str(players[pid].get("role", "?")), str(players[pid].get("confession", "?")), "/bot" if bool(players[pid].get("is_bot", false)) else ""])
	_logger().info("MATCH", "started seed=%d laps=%d players=%s" % [match_seed, total_laps, ", ".join(roster)])
	question_decks.clear()
	for confession in CONFESSIONS:
		var deck := range(_questions_for(str(confession), "ru").size())
		deck.shuffle()
		question_decks[str(confession)] = deck
	stats = {"questions": 0, "business": 0, "tithe": 0, "contracts": 0, "dividends": 0, "trades": 0, "prison": 0, "loss_money": 0, "majority": {}, "skills": 0, "events": 0, "event_payments": 0, "event_to_players": 0, "revaluations": 0, "market_abs_change": 0, "trials": 0, "trial_withstand": 0, "trial_cheat": 0, "trial_cheat_points_total": 0, "trial_withstand_points_total": 0, "trials_righteous": 0, "trial_withstand_righteous": 0, "trials_businessman": 0, "trial_withstand_businessman": 0, "donations": 0, "donation_value": 0, "donation_points": 0, "professions": 0, "profession_events": 0, "profession_payments": 0, "profession_to_players": 0, "min_money": {}, "negative_players": {}, "tithe_paid": 0, "tithe_skipped": 0, "share_purchases": 0, "share_purchase_spend": 0, "negotiations": 0, "neg_accepted": 0, "neg_counter": 0, "neg_refused": 0, "neg_counter_accepted": 0, "neg_counter_declined": 0, "neg_price_pct_sum": 0, "negative_occurrences": 0, "penalty_events": 0, "penalty_payments": 0, "penalty_to_players": 0, "banker_commission_total": 0, "banker_commission_count": 0, "ability_promotions": 0, "event_owner_share_total": 0, "event_performer_share_total": 0, "event_bank_share_total": 0, "tithe_profit_total": 0, "tithe_amount_total": 0, "tithe_none": 0, "cards_bought": 0, "card_spend": 0, "card_uses": 0}
	enterprise_values.clear()
	enterprise_changes.clear()
	last_revalued_lap = 0
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise":
			enterprise_values[str(i)] = int(tiles[i].get("value", 0))
	_reset_game_stats()
	for slot in player_order.size():
		var peer_id := int(player_order[slot])
		var profile := CharacterProfiles.by_id(str(players[peer_id].get("profile_id", "")))
		players[peer_id]["role"] = str(profile.get("archetype", players[peer_id].get("role", "sage")))
		players[peer_id]["assets"] = _profile_assets_for_player(profile, slot)
		players[peer_id]["money"] = int(profile.get("cash", 0))
		players[peer_id]["points"] = clampi(int(profile.get("wisdom", 0)), 0, CharacterProfiles.wisdom_cap(profile, ConceptRules.MAX_WISDOM))
		players[peer_id]["joy"] = 6
		_logger().info("MATCH", "profile player=%d profile=%s archetype=%s wisdom=%d cash=%d asset_income=%d lap_income=%d" % [peer_id, str(profile.get("id", "")), str(profile.get("archetype", "")), int(profile.get("wisdom", 0)), int(profile.get("cash", 0)), CharacterProfiles.asset_income(profile), CharacterProfiles.lap_income(profile, ConceptRules.BASE_SALARY)])
		players[peer_id]["position"] = 0
		players[peer_id]["laps"] = 0
		players[peer_id]["left"] = false
		players[peer_id]["employer"] = 0
		players[peer_id]["contract_laps_left"] = 0
		players[peer_id]["contract_expires"] = false
		players[peer_id]["shares"] = {}
		players[peer_id]["skip_next"] = false
		players[peer_id]["skills"] = []
		players[peer_id]["skill_levels"] = {}
		players[peer_id]["skills_claimed"] = 0
		players[peer_id]["skill_choices_queued"] = 0
		players[peer_id]["professions"] = []
		players[peer_id]["profession_levels"] = {}
		players[peer_id]["professions_claimed"] = 0
		players[peer_id]["profession_choices_queued"] = 0
		players[peer_id]["lap_net_profit"] = 0
		players[peer_id]["cards"] = {}
		players[peer_id]["peak_points"] = int(players[peer_id]["points"])
		players[peer_id]["donation_lap_value"] = 0
		players[peer_id]["pending_tithe_bonus"] = 0
		players[peer_id]["peak_shares"] = 0
		displayed_pos[peer_id] = 0
		anim_queues[peer_id] = []
	phase = "playing"
	current_index = 0
	has_rolled = false
	pending = {}
	standings = []
	standings_shown = false
	shown_question_key = ""
	last_dice = [0, 0]
	last_business_pct = 0
	last_business_shown = false
	test_run_generation += 1
	test_run_active = false
	test_run_start_laps.clear()
	test_run_included.clear()
	log_lines.clear()
	turn_cards.clear()
	turn_card_counter = 0
	_current_turn_card = {}
	_turn_card_seen_id = 0
	_turn_card_queue.clear()
	_turn_card_index = -1
	narration_events.clear()
	log_page = 1
	log_follow_latest = true
	log_has_new = false
	_log_signature = ""
	_log_key("game_started", [player_order.size(), total_laps, ConceptRules.BASE_SALARY])
	for peer_id in player_order:
		var assigned_profile := CharacterProfiles.by_id(str(players[peer_id].get("profile_id", "")))
		_log_key("profile_assigned", [{"player": int(peer_id)}, {"i18n_key": "profile_" + str(assigned_profile.get("id", ""))}, {"role": str(assigned_profile.get("archetype", "sage"))}, int(assigned_profile.get("wisdom", 0)), int(assigned_profile.get("cash", 0)), CharacterProfiles.lap_income(assigned_profile, ConceptRules.BASE_SALARY)])
	_log_key("first_turn", [{"player": _current_player_id()}])
	_start_turn_card(_current_player_id())
	_queue_narration("narr_turn", [{"player": _current_player_id()}], true)
	# Первый порог профессии равен стартовому капиталу: Бизнесмен
	# выбирает первую профессию в начале партии.
	_maybe_present_skill_choice(_current_player_id())
	_broadcast_state()


func _is_valid_turn(peer_id: int) -> bool:
	return phase == "playing" and peer_id == _current_player_id() and players.has(peer_id) and not bool(players[peer_id].get("left", false))


func _add_joy(peer_id: int, delta: int, source: String = "") -> void:
	if not players.has(peer_id):
		return
	var before := int(players[peer_id].get("joy", 0))
	players[peer_id]["joy"] = ConceptRules.clamp_joy(before + delta)
	if int(players[peer_id]["joy"]) != before and not sim_fast:
		_logger().debug("ECONOMY", "player=%d joy: %d -> %d (delta %+d, reason %s)" % [peer_id, before, int(players[peer_id]["joy"]), int(players[peer_id]["joy"]) - before, source])
		_log_key("joy_change", [{"player": peer_id}, int(players[peer_id]["joy"]) - before, int(players[peer_id]["joy"])])


func _add_points(peer_id: int, delta: int, source: String = "") -> void:
	# п.50: при «Всё схвачено» очки праведности не растут (цена режима).
	if delta > 0 and _card_active(peer_id, "all_fixed"):
		delta = 0
	var before := int(players[peer_id].get("points", 0))
	var points := before + delta
	players[peer_id]["points"] = clampi(points, 0, _wisdom_cap(peer_id))
	if int(players[peer_id]["points"]) != before:
		if not sim_fast:
			_logger().debug("ECONOMY", "player=%d wisdom: %d -> %d (delta %+d, reason %s)" % [peer_id, before, int(players[peer_id]["points"]), int(players[peer_id]["points"]) - before, source])
	if source != "":
		_stat_p(peer_id, "points_" + source, int(players[peer_id]["points"]) - before)
	_update_choice_queues()


func _ability_threshold(ability: String, track: String) -> int:
	return int(PROFESSION_THRESHOLDS.get(ability, 999999)) if track == "profession" else int(SKILL_THRESHOLDS.get(ability, 999999))


func _choice_level(peer_id: int, track: String) -> int:
	# Уровень допуска: Праведник — пик очков праведности, Бизнесмен —
	# пик стоимости акций (п.20); допуск не пропадает при падении.
	if not players.has(peer_id):
		return 0
	if track == "profession":
		return maxi(_share_value(peer_id), int(players[peer_id].get("peak_shares", 0)))
	return maxi(int(players[peer_id].get("points", 0)), int(players[peer_id].get("peak_points", 0)))


func _all_choices(peer_id: int, track: String) -> Array:
	var result: Array = []
	var universe: Array = PROFESSIONS if track == "profession" else SKILLS
	var owned: Array = _professions_of(peer_id) if track == "profession" else _skills_of(peer_id)
	for ability in universe:
		if ability in owned:
			continue
		# Верхний наставник — только своей конфессии; остальные навыки общие.
		if track != "profession" and str(ability) in LEADER_SKILLS and str(ability) != _leader_skill(_confession_of(peer_id)):
			continue
		result.append(ability)
	return result


func _available_choices(peer_id: int, track: String) -> Array:
	# Порог очков/стоимости акций — допуск к покупке; цена платится деньгами.
	# Максимум два одновременно проверяется при покупке (замена третьего).
	if not players.has(peer_id):
		return []
	var level := _choice_level(peer_id, track)
	var available: Array = []
	var learning_ability := str(_profession_learning(peer_id).get("ability", "")) if track == "profession" else ""
	for ability in _all_choices(peer_id, track):
		if str(ability) == learning_ability:
			continue
		if level >= _ability_threshold(str(ability), track):
			available.append(ability)
	return available


func _ability_action_available(peer_id: int) -> bool:
	if not players.has(peer_id) or bool(players[peer_id].get("left", false)):
		return false
	var track := _ability_track(peer_id)
	if track == "profession" and not _profession_learning(peer_id).is_empty():
		return false
	if not _available_choices(peer_id, track).is_empty():
		return true
	for ability in _abilities_of(peer_id):
		if _ability_level(peer_id, str(ability)) < 3:
			return true
	return false


func _update_choice_queues() -> void:
	# Пик очков/стоимости акций фиксирует допуск; выбор добровольный (пункт 9),
	# queued=1 означает лишь «кнопка выбора доступна».
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		if not players.has(peer_id):
			continue
		var player: Dictionary = players[peer_id]
		player["peak_points"] = maxi(int(player.get("peak_points", 0)), int(player.get("points", 0)))
		player["peak_shares"] = maxi(int(player.get("peak_shares", 0)), _share_value(peer_id))
		player["skills_claimed"] = _skills_of(peer_id).size()
		player["professions_claimed"] = _professions_of(peer_id).size()
		player["skill_choices_queued"] = 1 if str(player.get("role", "")) != "businessman" and _ability_action_available(peer_id) else 0
		player["profession_choices_queued"] = 1 if str(player.get("role", "")) == "businessman" and (_ability_action_available(peer_id) or not _profession_learning(peer_id).is_empty()) else 0
		players[peer_id] = player


func _maybe_present_skill_choice(_resume_peer: int) -> bool:
	# v1.14: выбор навыка/профессии добровольный, игра не заставляет
	# выбирать при достижении порога. Кнопка в свой ход — по инициативе.
	_update_choice_queues()
	return false


func _sim_ability_add(ability: String, field: String, amount: int) -> void:
	if test_mode != "simulate" or ability == "":
		return
	var bucket: Dictionary = sim_ability_stats.get(ability, {})
	bucket[field] = int(bucket.get(field, 0)) + amount
	sim_ability_stats[ability] = bucket


func _profession_learning(peer_id: int) -> Dictionary:
	if not players.has(peer_id):
		return {}
	var learning: Variant = players[peer_id].get("profession_learning", {})
	return learning if learning is Dictionary else {}


func _profession_learning_laps(ability: String, peer_id: int = 0) -> int:
	# One learning at a time; expensive professions take two laps.
	# Inclination accelerates by one lap (0 = learned immediately).
	var laps := 2 if _ability_price(ability, 1) >= PROFESSION_EXPENSIVE_PRICE else 1
	if _has_inclination(peer_id, ability):
		laps = maxi(0, laps - 1)
	return laps


func _profession_lap_active(peer_id: int) -> bool:
	if not _profession_learning(peer_id).is_empty():
		return true
	return players.has(peer_id) and not _professions_of(peer_id).is_empty() and int(players[peer_id].get("profession_lap", -1)) == int(players[peer_id].get("laps", 0))


func _study_gain_for(peer_id: int, tile_type: String, tile_index: int) -> int:
	var gain := ConceptRules.action_study_morality(tile_type, tile_index)
	if _profession_lap_active(peer_id):
		gain += PROFESSION_STUDY_BONUS
	return gain


func _study_joy_for(peer_id: int) -> int:
	return -3 if _profession_lap_active(peer_id) else ConceptRules.ACTION_STUDY_JOY


func _host_ability(peer_id: int, action: String, ability: String, replace_ability: String = "") -> bool:
	if not _is_valid_turn(peer_id) or not pending.is_empty():
		return false
	var track := _ability_track(peer_id)
	var universe: Array = PROFESSIONS if track == "profession" else SKILLS
	if ability not in universe:
		return false
	if track != "profession" and ability in LEADER_SKILLS and ability != _leader_skill(_confession_of(peer_id)):
		return false
	var owned: Array = _professions_of(peer_id) if track == "profession" else _skills_of(peer_id)
	var levels := _ability_levels(peer_id)
	var money := int(players[peer_id].get("money", 0))
	if track == "profession":
		# Only one learning at a time: no parallel second profession,
		# neither acquiring nor promoting another one meanwhile.
		if not _profession_learning(peer_id).is_empty():
			return false
		var target_level := 0
		if action == "promote":
			if ability not in owned:
				return false
			target_level = _ability_level(peer_id, ability) + 1
			if target_level > 3:
				return false
		elif action == "acquire":
			if ability in owned:
				if not sim_fast:
					_logger().info("DECISION", "player=%d action=acquire_ability blocked reason=duplicate_profession ability=%s" % [peer_id, ability])
				return false
			if _choice_level(peer_id, track) < _ability_threshold(ability, track):
				return false
			if owned.size() >= ABILITY_CAP and replace_ability not in owned:
				return false
			if owned.size() < ABILITY_CAP and replace_ability != "":
				return false
			target_level = 1
		else:
			return false
		var learn_price := _ability_price(ability, target_level, peer_id)
		if money <= learn_price:
			return false
		if not sim_fast:
			_logger().info("DECISION", "player=%d action=acquire_ability ability=%s amount=%d mode=%s" % [peer_id, ability, learn_price, action])
		_add_money(peer_id, -learn_price, "money_abilities_out")
		var learn_laps := _profession_learning_laps(ability, peer_id)
		players[peer_id]["profession_learning"] = {"ability": ability, "action": action, "target_level": target_level, "laps_left": learn_laps, "total_laps": learn_laps, "replace": replace_ability, "price": learn_price}
		players[peer_id]["profession_lap"] = int(players[peer_id].get("laps", 0))
		_log_key("profession_learning_started", [{"player": peer_id}, {"ability": ability}, learn_laps, learn_price])
		_queue_narration("narr_profession_learning", [{"player": peer_id}, {"ability": ability}, learn_laps])
		if learn_laps == 0:
			_advance_profession_learning(peer_id)  # inclination: instant
		_update_choice_queues()
		_broadcast_state()
		return true
	if action == "promote":
		if ability not in owned:
			return false
		var level := _ability_level(peer_id, ability)
		if level >= 3:
			return false
		var price := _ability_price(ability, level + 1, peer_id)
		if money <= price:
			return false
		if not sim_fast:
			_logger().info("DECISION", "player=%d action=acquire_ability ability=%s amount=%d mode=promote" % [peer_id, ability, price])
		_add_money(peer_id, -price, "money_abilities_out")
		levels[ability] = level + 1
		if _has_inclination(peer_id, ability):
			_add_points(peer_id, 1, "inclination_learning")
		_sim_ability_add(ability, "promoted", 1)
		_sim_ability_add(ability, "spend", price)
		stats["ability_promotions"] = int(stats.get("ability_promotions", 0)) + 1
		_stat_p(peer_id, "ability_promotions", 1)
		_log_key("ability_promoted", [{"player": peer_id}, {"ability": ability}, level + 1, price])
		_queue_narration("narr_ability_promoted", [{"player": peer_id}, {"ability": ability}, level + 1])
	elif action == "acquire":
		if ability in owned:
			if not sim_fast:
				_logger().info("DECISION", "player=%d action=acquire_ability blocked reason=duplicate_ability ability=%s" % [peer_id, ability])
			return false
		if _choice_level(peer_id, track) < _ability_threshold(ability, track):
			return false
		var price := _ability_price(ability, 1, peer_id)
		if money <= price:
			return false
		if owned.size() >= ABILITY_CAP:
			if replace_ability not in owned:
				return false
			owned.erase(replace_ability)
			levels.erase(replace_ability)
		elif replace_ability != "":
			return false
		if not sim_fast:
			_logger().info("DECISION", "player=%d action=acquire_ability ability=%s amount=%d mode=acquire" % [peer_id, ability, price])
		_add_money(peer_id, -price, "money_abilities_out")
		owned.append(ability)
		levels[ability] = 1
		if _has_inclination(peer_id, ability):
			_add_points(peer_id, 1, "inclination_learning")
		_sim_ability_add(ability, "chosen", 1)
		_sim_ability_add(ability, "lap_sum", int(players[peer_id].get("laps", 0)) + 1)
		_sim_ability_add(ability, "spend", price)
		if track == "profession":
			stats["professions"] = int(stats.get("professions", 0)) + 1
			_stat_p(peer_id, "professions_earned", 1)
		else:
			stats["skills"] = int(stats.get("skills", 0)) + 1
			_stat_p(peer_id, "skills_earned", 1)
		if replace_ability != "":
			_log_key("ability_replaced", [{"player": peer_id}, {"ability": replace_ability}, {"ability": ability}, price])
		else:
			_log_key("profession_gained" if track == "profession" else "skill_gained", [{"player": peer_id}, {"ability": ability}])
		_queue_narration("narr_profession_gained" if track == "profession" else "narr_skill_gained", [{"player": peer_id}, {"ability": ability}])
	else:
		return false
	if track == "profession":
		players[peer_id]["professions"] = owned
		players[peer_id]["profession_levels"] = levels
		players[peer_id]["profession_lap"] = int(players[peer_id].get("laps", 0))
		_add_joy(peer_id, PROFESSION_JOY_ACQUIRE if action == "acquire" else PROFESSION_JOY_PROMOTE, "profession_" + action)
	else:
		players[peer_id]["skills"] = owned
		players[peer_id]["skill_levels"] = levels
	_update_choice_queues()
	_broadcast_state()
	return true


func _advance_profession_learning(peer_id: int) -> void:
	# Called when the player completes a lap: one learning lap is done.
	var learning := _profession_learning(peer_id)
	if learning.is_empty():
		return
	var laps_left := int(learning.get("laps_left", 1)) - 1
	var ability := str(learning.get("ability", ""))
	if laps_left > 0:
		learning["laps_left"] = laps_left
		players[peer_id]["profession_learning"] = learning
		_log_key("profession_learning_progress", [{"player": peer_id}, {"ability": ability}, laps_left])
		return
	var owned: Array = _professions_of(peer_id)
	var levels := _ability_levels(peer_id)
	var replace_ability := str(learning.get("replace", ""))
	if replace_ability != "" and replace_ability in owned and replace_ability != ability:
		owned.erase(replace_ability)
		levels.erase(replace_ability)
	if ability not in owned:
		owned.append(ability)
	var target_level := clampi(int(learning.get("target_level", 1)), 1, 3)
	levels[ability] = target_level
	players[peer_id]["professions"] = owned
	players[peer_id]["profession_levels"] = levels
	players[peer_id]["profession_learning"] = {}
	players[peer_id]["profession_lap"] = int(players[peer_id].get("laps", 0))
	var action := str(learning.get("action", "acquire"))
	_add_joy(peer_id, PROFESSION_JOY_ACQUIRE if action == "acquire" else PROFESSION_JOY_PROMOTE, "profession_" + action)
	if action == "acquire":
		stats["professions"] = int(stats.get("professions", 0)) + 1
		_stat_p(peer_id, "professions_earned", 1)
		_log_key("profession_gained", [{"player": peer_id}, {"ability": ability}])
		_queue_narration("narr_profession_gained", [{"player": peer_id}, {"ability": ability}])
	else:
		stats["ability_promotions"] = int(stats.get("ability_promotions", 0)) + 1
		_stat_p(peer_id, "ability_promotions", 1)
		_log_key("ability_promoted", [{"player": peer_id}, {"ability": ability}, target_level, int(learning.get("price", 0))])
		_queue_narration("narr_ability_promoted", [{"player": peer_id}, {"ability": ability}, target_level])
	_update_choice_queues()


func _host_choose_skill(peer_id: int, skill: String, replace_ability: String = "") -> bool:
	# Совместимость со старыми вызовами/тестами: теперь это добровольная покупка.
	return _host_ability(peer_id, "acquire", skill, replace_ability)


func _ability_expected() -> Dictionary:
	return {"строитель": 5250.0, "торговец": 3750.0, "повар": 3300.0, "водитель": 2700.0, "банкир": 6000.0, "врач": 7200.0, "адвокат": 6450.0, "цадик": 520.0, "имам": 520.0, "священник": 520.0, "шохет": 320.0, "софер": 300.0, "моэль": 240.0, "кантор": 280.0, "учитель": 300.0, "CEO": 24000.0, "учёный": 520.0}


func _bot_choose_skill(actor: int) -> String:
	if not _profession_learning(actor).is_empty():
		return ""
	var track := _ability_track(actor)
	var expected := _ability_expected()
	var best := ""
	var best_score := -999999.0
	for ability in _available_choices(actor, track):
		if int(players[actor].get("money", 0)) - _ability_price(str(ability), 1, actor) < BotAI.CASH_RESERVE:
			continue  # duplicate-free choices only, 3000 reserve kept
		var holders := 0
		for peer_id in player_order:
			if players.has(peer_id) and ability in _abilities_of(int(peer_id)):
				holders += 1
		var score := float(expected.get(str(ability), 50.0)) - float(_ability_price(str(ability), 1, actor)) - float(holders) * 1800.0 + randf_range(-300.0, 300.0)
		if score > best_score:
			best_score = score
			best = str(ability)
	return best


func _bot_maybe_card(actor: int) -> bool:
	# п.50/51: боты покупают карточки редко — богатые или отстающие,
	# не больше одной за круг и в первой половине круга, чтобы эффект
	# успел поработать. Оценка — ожидаемая выгода минус цена.
	if phase != "playing" or not pending.is_empty() or actor != _current_player_id() or not players.has(actor):
		return false
	if has_rolled:
		return false
	var lap := int(players[actor].get("laps", 0))
	if int(players[actor].get("card_action_lap", -1)) == lap:
		return false
	if int(players[actor].get("position", 0)) > 24:
		return false
	var money := int(players[actor].get("money", 0))
	var behind := _relative_rank(actor) >= maxi(player_order.size() - 1, 2)
	if money < 8000 and not behind:
		return false
	var share_value := _share_value(actor)
	var near_majority := false
	for tile_i in tiles.size():
		if str(tiles[tile_i].get("type", "")) == "enterprise":
			var base := maxi(_enterprise_base_value(tile_i), 1)
			var owned := _shares_of(actor, tile_i)
			if owned * 4 >= base and owned * 2 <= base:
				near_majority = true
	var expected := {
		"blessing": 2500.0, "all_fixed": 3500.0, "grey_scheme": 2200.0,
		"monopolist": float(share_value) * 0.15, "raider": 2500.0 if near_majority else 600.0,
		"lobbyist": 1800.0, "credit_line": 1800.0 if money < 9000 else 600.0,
		"lawyer": 1300.0, "insider": 900.0,
		"accountant": float(maxi(int(players[actor].get("lap_net_profit", 0)), 0)) * 0.10 + 300.0,
		"bank_friend": 500.0,
	}
	var best_card := ""
	var best_score := 0.0
	for card_id_variant in CARD_ORDER:
		var card_id := str(card_id_variant)
		if not _card_available(actor, card_id):
			continue
		var price := _card_price(actor, card_id)
		var reserve := 1500 if card_id in ["credit_line", "lawyer"] else 3000
		if money - price < reserve:
			continue
		var score := float(expected.get(card_id, 0.0)) - float(price) + randf_range(-200.0, 200.0)
		if behind:
			score += 300.0
		if score > best_score:
			best_score = score
			best_card = card_id
	if best_card == "" or best_score < 100.0 or randf() > 0.4:
		players[actor]["card_action_lap"] = lap
		return false
	var acted := _host_buy_card(actor, best_card)
	players[actor]["card_action_lap"] = lap
	return acted


func _bot_maybe_ability(actor: int) -> bool:
	if phase != "playing" or not pending.is_empty() or actor != _current_player_id() or not players.has(actor):
		return false
	var laps_left := total_laps - int(players[actor].get("laps", 0))
	if laps_left <= 0 or (laps_left <= 1 and has_rolled):
		return false
	if int(players[actor].get("ability_action_lap", -1)) == int(players[actor].get("laps", 0)):
		return false  # бот делает не больше одной покупки/замены за круг
	var money := int(players[actor].get("money", 0))
	var reserve := 6000 if laps_left > 3 else 3500
	var remaining := clampf(float(laps_left) / 10.0, 0.2, 1.0)
	var expected := _ability_expected()
	var track := _ability_track(actor)
	var owned: Array = _professions_of(actor) if track == "profession" else _skills_of(actor)
	var best_action := ""
	var best_ability := ""
	var best_replace := ""
	var best_score := -600.0
	for ability_variant in owned:
		var ability := str(ability_variant)
		var level := _ability_level(actor, ability)
		if level >= 3:
			continue
		var price := _ability_price(ability, level + 1, actor)
		if money - price < reserve:
			continue
		var score := float(expected.get(ability, 50.0)) * 0.5 * remaining - float(price) - 900.0 + randf_range(-200.0, 200.0)
		if score > best_score:
			best_score = score
			best_action = "promote"
			best_ability = ability
			best_replace = ""
	for ability_variant in _available_choices(actor, track):
		var ability := str(ability_variant)
		var price := _ability_price(ability, 1, actor)
		# CEO дорогой и меняет всю деловую игру: бот готов вложить почти всё.
		var need_reserve := maxi(reserve, BotAI.CASH_RESERVE)
		if money - price < need_reserve:
			continue
		var holders := 0
		for peer_id in player_order:
			if players.has(peer_id) and ability in _abilities_of(int(peer_id)):
				holders += 1
		var replace := ""
		var replace_cost := 0.0
		if owned.size() >= ABILITY_CAP:
			var weakest := ""
			var weakest_value := 999999.0
			for old_variant in owned:
				var old := str(old_variant)
				var value := float(expected.get(old, 50.0)) * float(ABILITY_LEVEL_MULT[_ability_level(actor, old) - 1])
				if value < weakest_value:
					weakest_value = value
					weakest = old
			replace = weakest
			replace_cost = weakest_value * remaining * 0.25
		var score := float(expected.get(ability, 50.0)) * remaining - float(price) - float(holders) * 1800.0 - replace_cost + randf_range(-300.0, 300.0)
		if score > best_score:
			best_score = score
			best_action = "acquire"
			best_ability = ability
			best_replace = replace
	if best_action == "":
		return false
	var acted := _host_ability(actor, best_action, best_ability, best_replace)
	if acted:
		players[actor]["ability_action_lap"] = int(players[actor].get("laps", 0))
	return acted


func _host_roll(peer_id: int) -> void:
	if not _is_valid_turn(peer_id) or has_rolled or not pending.is_empty():
		return
	var die := randi_range(1, 6)  # 1d6: movement only
	dice_audit_move[die - 1] += 1
	last_dice = [die, 0]
	last_business_pct = 0
	last_business_shown = false
	var total := die
	has_rolled = true
	var old_position := int(players[peer_id]["position"])
	var raw_position := old_position + total
	var new_position := raw_position % tiles.size()
	players[peer_id]["position"] = new_position
	if not sim_fast:
		_logger().debug("DICE", "player=%d die=%d coeff=%.2f lap=%d" % [peer_id, die, _player_coefficient(peer_id), int(players[peer_id].get("laps", 0)) + 1])
	if not sim_fast:
		_logger().debug("MOVE", "player=%d %d -> %d tile=%s" % [peer_id, old_position, new_position, _tile_name(new_position)])
	_log_key("dice_move", [{"player": peer_id}, die, {"tile": new_position}])
	_queue_narration("narr_roll_detail", [{"player": peer_id}, die, {"tile": new_position}, _player_coefficient(peer_id)])
	if raw_position >= tiles.size():
		_log_lap_override = clampi(int(players[peer_id]["laps"]) + 1, 1, maxi(total_laps, 1))
		players[peer_id]["laps"] = int(players[peer_id]["laps"]) + 1
		_advance_profession_learning(peer_id)
		var start_bonus := ConceptRules.BASE_SALARY
		_add_money(peer_id, start_bonus, "money_start_in")
		_add_joy(peer_id, -2, "lap_decay")  # v0.3 lap_decay
		if not _professions_of(peer_id).is_empty():
			_add_joy(peer_id, PROFESSION_JOY_LAP * mini(_professions_of(peer_id).size(), 2), "profession_lap")
		players[peer_id]["donation_lap_value"] = 0
		var tithe_bonus := int(players[peer_id].get("pending_tithe_bonus", 0))
		if tithe_bonus > 0:
			players[peer_id]["pending_tithe_bonus"] = 0
			_add_money(peer_id, tithe_bonus, "money_tithe_bonus_in")
		_log_key("lap_completed", [{"player": peer_id}, int(players[peer_id]["laps"]), start_bonus])
		if not sim_fast:
			_logger().info("ECONOMY", "player=%d salary=%d reason money_start_in lap=%d" % [peer_id, start_bonus, int(players[peer_id]["laps"])])
		_pay_asset_income(peer_id)
		_pay_dividends(peer_id)
		_pay_npc_demand(peer_id)
		_maybe_bankruptcy_crisis(peer_id)
		_settle_negative_balance_at_start(peer_id)
		if int(players[peer_id].get("employer", 0)) != 0:
			players[peer_id]["contract_laps_left"] = int(players[peer_id]["contract_laps_left"]) - 1
			if int(players[peer_id]["contract_laps_left"]) <= 0:
				players[peer_id]["contract_expires"] = true
				_log_key("contract_ending", [{"player": peer_id}])
		# Десятина с прибыли круга (v1.15), а не со всего капитала:
		# 10% чистой прибыли круга, не ниже нуля.
		var lap_profit := int(players[peer_id].get("lap_net_profit", 0))
		var tithe_rate := 0.10  # v0.3 tithe_rate
		var tithe_amount := int(floor(float(maxi(lap_profit, 0)) * tithe_rate))
		if _card_active(peer_id, "accountant", true):
			tithe_amount = int(floor(float(tithe_amount) / 2.0))  # п.51 «Хороший бухгалтер»
		pending = {"kind": "tithe", "actor": peer_id, "amount": tithe_amount, "profit": lap_profit, "next_tile": new_position, "rate_pct": snappedf(tithe_rate * 100.0, 0.1), "points_gain": 0 if _card_active(peer_id, "all_fixed", true) else 1, "points_loss": 1}
		_log_lap_override = 0
	else:
		_resolve_landing(peer_id, new_position)
	_broadcast_state()


func _settle_negative_balance_at_start(peer_id: int) -> void:
	# Year-end debt settlement at START, after salary and dividends:
	# forced share sale at a 15% urgency discount until money >= 0
	# or all shares are sold; -2 morality for closing in the red,
	# another -3 if still negative after selling everything.
	if not players.has(peer_id) or int(players[peer_id].get("money", 0)) >= 0:
		return
	if not sim_fast:
		_logger().info("DECISION", "player=%d action=forced_sell_shares money=%d" % [peer_id, int(players[peer_id].get("money", 0))])
	var holdings: Array = []
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise" and _shares_of(peer_id, i) > 0:
			holdings.append(i)
	holdings.sort_custom(func(a: int, b: int) -> bool: return _share_money_value(a, _shares_of(peer_id, a)) > _share_money_value(b, _shares_of(peer_id, b)))
	for tile_index_variant in holdings:
		var tile_index := int(tile_index_variant)
		if int(players[peer_id].get("money", 0)) >= 0:
			break
		var owned := _shares_of(peer_id, tile_index)
		var base := maxi(_enterprise_base_value(tile_index), 1)
		var unit_value := float(_enterprise_value(tile_index)) / float(base) * 0.85
		if owned <= 0 or unit_value <= 0.0:
			continue
		var debt := -int(players[peer_id].get("money", 0))
		var sell_nominal := mini(owned, int(ceil(float(debt) / unit_value)))
		var proceeds := int(floor(float(_share_money_value(tile_index, sell_nominal)) * 0.85))
		if proceeds <= 0 and sell_nominal < owned:
			sell_nominal = owned
			proceeds = int(floor(float(_share_money_value(tile_index, sell_nominal)) * 0.85))
		_set_shares(peer_id, tile_index, owned - sell_nominal)
		if proceeds > 0:
			_add_money(peer_id, proceeds, "money_forced_share_sale_in")
		if not sim_fast:
			_logger().info("ECONOMY", "player=%d forced share sale tile=%d nominal=%d proceeds=%d reason money_forced_share_sale_in" % [peer_id, tile_index, sell_nominal, proceeds])
		_log_key("forced_share_sale", [{"player": peer_id}, sell_nominal, {"tile": tile_index}, proceeds])
	_add_points(peer_id, -2, "debt_penalty")
	if int(players[peer_id].get("money", 0)) < 0:
		_add_points(peer_id, -3, "default_penalty")
	if not sim_fast:
		_logger().info("DECISION", "player=%d action=forced_sell_shares done money=%d" % [peer_id, int(players[peer_id].get("money", 0))])
	_update_choice_queues()


func _pay_asset_income(peer_id: int) -> int:
	var income := _asset_income_of(peer_id)
	if income <= 0:
		return 0
	_add_money(peer_id, income, "money_asset_income_in")
	_log_key("asset_income", [{"player": peer_id}, income])
	if not sim_fast:
		_logger().info("ECONOMY", "player=%d asset_income=%d assets=%d reason money_asset_income_in" % [peer_id, income, _assets_of(peer_id).size()])
	return income

func _maybe_bankruptcy_crisis(peer_id: int, forced_roll: int = 0, force: bool = false) -> bool:
	# Crisis event once per completed lap: 15% base chance. Wisdom
	# saving throw uses the 0..60 shield bands; failure loses one
	# random starting enterprise asset and 2 joy. No asset: 1500 fine.
	if not players.has(peer_id):
		return false
	if not force and randf() >= ConceptRules.BANKRUPTCY_BASE_CHANCE:
		return false
	var assets := _assets_of(peer_id).duplicate(true)
	if assets.is_empty():
		_add_money(peer_id, -ConceptRules.BANKRUPTCY_NO_ASSET_FINE, "money_bankruptcy_fine_out")
		_log_key("bankruptcy_fine", [{"player": peer_id}, ConceptRules.BANKRUPTCY_NO_ASSET_FINE])
		if not sim_fast:
			_logger().info("ECONOMY", "player=%d bankruptcy crisis no_assets fine=%d" % [peer_id, ConceptRules.BANKRUPTCY_NO_ASSET_FINE])
		return true
	var roll := clampi(forced_roll, 1, 6) if forced_roll > 0 else randi_range(1, 6)
	var wisdom := int(players[peer_id].get("points", 0))
	if ConceptRules.bankruptcy_saved(wisdom, roll):
		_log_key("bankruptcy_saved", [{"player": peer_id}, roll, wisdom])
		if not sim_fast:
			_logger().info("ECONOMY", "player=%d bankruptcy saved roll=%d wisdom=%d" % [peer_id, roll, wisdom])
		return true
	var lost_index := randi_range(0, assets.size() - 1)
	var lost: Dictionary = assets[lost_index]
	assets.remove_at(lost_index)
	players[peer_id]["assets"] = assets
	_add_joy(peer_id, -2, "bankruptcy")
	_log_key("bankruptcy_lost", [{"player": peer_id}, roll, wisdom, {"tile": int(lost.get("tile", 0))}, int(lost.get("income", 0))])
	if not sim_fast:
		_logger().info("ECONOMY", "player=%d bankruptcy lost tile=%d income=%d value=%d roll=%d wisdom=%d joy_delta=-2" % [peer_id, int(lost.get("tile", -1)), int(lost.get("income", 0)), int(lost.get("value", 0)), roll, wisdom])
	_update_choice_queues()
	return true

func _maybe_spiritual_negative(peer_id: int, tile_index: int, force: bool = false) -> bool:
	if not players.has(peer_id):
		return false
	if not force and randf() >= ConceptRules.SPIRITUAL_NEGATIVE_CHANCE:
		return false
	var variants := ["doubts", "pride", "focus", "donation"]
	var variant := str(variants[randi_range(0, variants.size() - 1)])
	if variant == "donation":
		_add_money(peer_id, -ConceptRules.SPIRITUAL_NEGATIVE_DONATION, "money_spiritual_donation_out")
		_log_key("spiritual_negative_donation_log", [{"i18n_key": "spiritual_negative_donation"}, {"player": peer_id}, ConceptRules.SPIRITUAL_NEGATIVE_DONATION])
		if not sim_fast:
			_logger().info("ECONOMY", "player=%d spiritual_negative=%s tile=%d donation=%d" % [peer_id, variant, tile_index, ConceptRules.SPIRITUAL_NEGATIVE_DONATION])
		return true
	var wisdom_loss := randi_range(1, 2)
	_add_points(peer_id, -wisdom_loss, "spiritual_negative")
	_add_joy(peer_id, -1, "spiritual_negative")
	_log_key("spiritual_negative", [{"i18n_key": "spiritual_negative_" + variant}, {"player": peer_id}, wisdom_loss])
	if not sim_fast:
		_logger().info("ECONOMY", "player=%d spiritual_negative=%s tile=%d wisdom_delta=%d joy_delta=-1 wisdom=%d" % [peer_id, variant, tile_index, -wisdom_loss, int(players[peer_id].get("points", 0))])
	return true

func _pay_dividends(peer_id: int) -> int:
	var rate := 2600.0 / 18000.0  # v0.3 asset_yield/asset_cost
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise" and _majority_owner(i) == peer_id:
			rate += _cfg_float("dividend_majority_bonus", 0.02)
			break
	if _card_active(peer_id, "monopolist", true):
		rate *= 2.0  # п.51 «Монополист»: дивиденды круга удвоены
	if _is_ceo(peer_id):
		rate *= CEO_COEFF  # п.4: CEO — дивиденды тоже деловые
	var dividend := int(round(float(_share_value(peer_id)) * rate))
	if dividend > 0:
		for i in tiles.size():
			var owned_value := _share_money_value(i, _shares_of(peer_id, i))
			if owned_value > 0:
				_stat_e(i, "dividends_paid", int(round(float(owned_value) * rate)))
		_add_money(peer_id, dividend, "money_dividends_in")
		_banker_commission(peer_id, dividend, "dividends")
		stats["dividends"] = int(stats["dividends"]) + dividend
		_log_key("dividends", [{"player": peer_id}, dividend, "%.1f" % (rate * 100.0), _share_value(peer_id)])
		if not sim_fast:
			_logger().info("ECONOMY", "player=%d dividends=%d rate=%.4f share_value=%d reason money_dividends_in" % [peer_id, dividend, rate, _share_value(peer_id)])
	_update_choice_queues()
	return dividend


func _resolve_landing(peer_id: int, tile_index: int) -> void:
	var tile: Dictionary = tiles[tile_index]
	if str(tile.get("type", "")) == "enterprise":
		_stat_e(tile_index, "landings", 1)
	match str(tile.get("type", "")):
		"enterprise":
			# Сначала покупка до трети акций (v1.11), затем Заповедь/Бизнес:
			# так купленный контрольный пакет сразу даёт льготы хозяина.
			pending = {"kind": "buy_shares", "actor": peer_id, "tile": tile_index} if _buy_max_percent(peer_id, tile_index) > 0 else {"kind": "action", "actor": peer_id, "tile": tile_index}
			if str(pending.get("kind", "")) == "buy_shares" and _card_active(peer_id, "insider"):
				# п.51 «Инсайдер»: исход переговоров известен заранее и не
				# перебрасывается при предложении.
				pending["insider_roll"] = randf()
				pending["insider_price_roll"] = randf()
				pending["insider_counter_roll"] = randf_range(0.55, 0.95)
			_log_key("enterprise_choice", [{"player": peer_id}, {"tile": tile_index}, _enterprise_value(tile_index), int(tile["stake"])])
		"mitzvah", "start":
			_maybe_spiritual_negative(peer_id, tile_index)
			pending = {"kind": "action", "actor": peer_id, "tile": tile_index}
			_log_key("mitzvah_only_tile", [{"player": peer_id}, {"tile": tile_index}])
		"loss":
			if str(tile.get("skill", "")) != "" and randf() < event_chance:
				_resolve_mitzvah_event(peer_id, tile_index, true)
				return
			_resolve_loss_tile(peer_id, tile_index)
			if ConceptRules.action_can_work(int(players[peer_id].get("joy", 0))):
				pending = {"kind": "action", "actor": peer_id, "tile": tile_index}
			else:
				pending = {}
				_after_action(peer_id)
		_:
			_after_action(peer_id)

func _penalty_recipient(payer: int, required: String) -> Dictionary:
	# Получатель половины платежа штрафной клетки (v1.12): владельцы
	# профессии клетки; несколько — розыгрыш одного, плательщик в
	# розыгрыше не участвует; единственный владелец-плательщик половину
	# не платит; владельцев нет — вся сумма в банк.
	var holders: Array = []
	for other_variant in player_order:
		var other := int(other_variant)
		if players.has(other) and not bool(players[other].get("left", false)) and required in _professions_of(other):
			holders.append(other)
	if holders.is_empty():
		if _npc_service_available(required):
			return {"recipient": NPC_EMPLOYER, "reason": "npc", "holders": holders}
		return {"recipient": BANK_EMPLOYER, "reason": "bank", "holders": holders}
	if holders.size() == 1 and int(holders[0]) == payer:
		return {"recipient": payer, "reason": "self", "holders": holders}
	var candidates: Array = []
	for holder in holders:
		if int(holder) != payer:
			candidates.append(int(holder))
	if candidates.size() == 1:
		return {"recipient": int(candidates[0]), "reason": "single", "holders": holders}
	if candidates.size() > 1:
		return {"recipient": int(candidates[randi_range(0, candidates.size() - 1)]), "reason": "lottery", "holders": holders}
	return {"recipient": payer, "reason": "self", "holders": holders}


func _resolve_loss_tile(peer_id: int, tile_index: int) -> Dictionary:
	# Убыточная клетка (v1.12): потеря делится на коэффициент
	# праведности, как раньше, но 50% фактического платежа получает
	# владелец профессии клетки (больница — врач, тюрьма/иск — адвокат,
	# ремонт/пожар/потоп — строитель, авария — водитель, штраф/налоговая
	# — банкир), остальные 50% — банк. Общая потеря плательщика не
	# меняется, кроме случая единственного владельца-плательщика:
	# его половина не платится. Тюрьма по-прежнему пропускает ход.
	var tile: Dictionary = tiles[tile_index]
	if _mode_active(peer_id):
		# п.50: режим на круг — штрафы отменены, тюрьма не пропускает ход.
		_stat_t(tile_index, "landings", 1)
		_log_key("loss_cancelled_mode", [{"tile": tile_index}, {"player": peer_id}])
		return {"loss": 0, "paid": 0, "cut": 0, "recipient": BANK_EMPLOYER, "reason": "mode"}
	if _card_active(peer_id, "intercession"):
		_consume_card(peer_id, "intercession")
		_stat_t(tile_index, "landings", 1)
		_log_key("loss_cancelled_intercession", [{"tile": tile_index}, {"player": peer_id}])
		return {"loss": 0, "paid": 0, "cut": 0, "recipient": MUNICIPALITY, "reason": "intercession"}
	if _card_active(peer_id, "lawyer"):
		# п.51 «Свой юрист»: один штраф/иск отменён полностью.
		_consume_card(peer_id, "lawyer")
		_stat_t(tile_index, "landings", 1)
		_log_key("loss_cancelled_lawyer", [{"tile": tile_index}, {"player": peer_id}])
		return {"loss": 0, "paid": 0, "cut": 0, "recipient": BANK_EMPLOYER, "reason": "lawyer"}
	var shield_roll := randi_range(1, 6)
	if ConceptRules.shield_blocks(int(players[peer_id].get("points", 0)), shield_roll):
		_stat_t(tile_index, "landings", 1)
		_log_key("shield_blocked", [{"player": peer_id}, shield_roll, ConceptRules.shield_threshold(int(players[peer_id].get("points", 0))), {"tile": tile_index}])
		return {"loss": 0, "paid": 0, "cut": 0, "recipient": MUNICIPALITY, "reason": "shield", "shield_roll": shield_roll}
	var coeff := _player_coefficient(peer_id)
	var rolled_loss_base := _rand_money(int(tile.get("loss", 0)))
	var loss := clampi(int(round(float(rolled_loss_base + 450 * int(players[peer_id].get("laps", 0))) / coeff)), 200, 8000)
	var profession := str(tile.get("loss_profession", ""))
	var payment := _penalty_recipient(peer_id, profession) if profession != "" else {"recipient": BANK_EMPLOYER, "reason": "bank", "holders": []}
	var recipient := int(payment["recipient"])
	var reason := str(payment["reason"])
	# Уровень профессии: доля L1 50%, L2 62.5%, L3 75% платежа (банк получает остаток).
	var cut := 0
	if recipient > 0:
		cut = mini(int(floor(float(loss) * 0.75)), int(floor(float(loss) * PENALTY_PROFESSION_SHARE * float(ABILITY_LEVEL_MULT[_ability_level(recipient, profession) - 1]))))
	var paid := loss
	if reason == "self":
		paid = loss - cut
	_add_money(peer_id, -paid, "money_losses_out")
	_add_joy(peer_id, -3, "penalty")  # v0.3 joy_loss
	stats["loss_money"] = int(stats["loss_money"]) + paid
	stats["penalty_events"] = int(stats.get("penalty_events", 0)) + 1
	stats["penalty_payments"] = int(stats.get("penalty_payments", 0)) + paid
	_stat_t(tile_index, "landings", 1)
	_stat_t(tile_index, "paid_total", paid)
	var cut_suffix: Dictionary = {}
	if recipient > 0 and recipient != peer_id:
		_add_money(recipient, cut, "passive_income_in")
		_stat_p(recipient, "penalty_income_count", 1)
		_stat_t(tile_index, "profession_income", cut)
		stats["penalty_to_players"] = int(stats.get("penalty_to_players", 0)) + cut
		_sim_ability_add(profession, "penalty_income", cut)
		_sim_ability_add(profession, "penalty_paid_count", 1)
		cut_suffix = {"template": "loss_cut_lottery" if reason == "lottery" else "loss_cut", "args": [cut, {"ability": profession}, {"player": recipient}]}
		_queue_narration("narr_penalty", [{"player": peer_id}, paid, {"tile": tile_index}, cut, {"player": recipient}])
	elif reason == "self":
		cut_suffix = {"template": "loss_cut_self", "args": []}
	else:
		cut_suffix = {"template": "loss_cut_bank", "args": [{"ability": profession}]}
	var insurance_refund := 0
	if profession != "" and profession in _abilities_of(peer_id):
		insurance_refund = int(floor(float(paid) * _cfg_float("skill_insurance_refund", 0.5)))
		if insurance_refund > 0:
			_add_money(peer_id, insurance_refund, "money_penalty_insurance_in")
			_log_key("penalty_insurance_refund", [{"player": peer_id}, insurance_refund, {"ability": profession}])
	if bool(tile.get("prison", false)):
		players[peer_id]["skip_next"] = true
		stats["prison"] = int(stats["prison"]) + 1
		_log_key("loss_prison", [{"player": peer_id}, paid, rolled_loss_base, "%.1f" % coeff, cut_suffix])
	else:
		_log_key("loss_tile", [{"tile": tile_index}, {"player": peer_id}, paid, rolled_loss_base, "%.1f" % coeff, cut_suffix])
	return {"loss": loss, "paid": paid - insurance_refund, "cut": cut, "recipient": recipient, "reason": reason, "insurance_refund": insurance_refund}


func _after_action(peer_id: int) -> void:
	# Банкротства нет: игрок без денег заключает трудовой контракт.
	if phase == "playing" and pending.is_empty() and players.has(peer_id):
		if int(players[peer_id].get("money", 0)) <= 0 and int(players[peer_id].get("employer", 0)) == 0 and not bool(players[peer_id].get("left", false)) and not _card_active(peer_id, "credit_line"):  # п.51 «Кредитная линия»: минус без контракта на круг
			pending = {"kind": "contract_employer", "actor": peer_id, "declined": []}
			_log_key("out_of_money", [{"player": peer_id}])
			_queue_narration("narr_contract_needed", [{"player": peer_id}])
			return
	# Затем — выбор навыка, если кто-то достиг порога очков.
	_maybe_present_skill_choice(peer_id)


func _pay_service_holder(payer: int, tile_index: int, required: String, pay: int) -> Dictionary:
	# Плата за событие навыка/профессии (v1.9 + деление v1.15):
	# исполнитель выбирается как раньше: хозяин предприятия с нужным
	# навыком — гарантированно, несколько владельцев — розыгрыш одного,
	# один владелец — он, никого — исполнительская доля в банк.
	# Сама плата делится 50/50: половина хозяину заведения (контрольный
	# пакет), половина исполнителю. Хозяин и исполнитель один человек —
	# получает всё. Хозяина нет — его доля в банк; исполнителя нет —
	# его доля в банк. Плательщик-исполнитель свою долю не платит,
	# плательщик-хозяин свою долю получает обратно (платит половину).
	var holders: Array = []
	for other_variant in player_order:
		var other := int(other_variant)
		if players.has(other) and not bool(players[other].get("left", false)) and required in _abilities_of(other):
			holders.append(other)
	var recipient := BANK_EMPLOYER
	var reason := "bank"
	var owner := _majority_owner(tile_index) if tile_index >= 0 and tile_index < tiles.size() and str(tiles[tile_index].get("type", "")) == "enterprise" else -1
	if owner > 0 and owner in holders:
		recipient = owner
		reason = "owner"
	elif holders.is_empty():
		if _npc_service_available(required):
			recipient = NPC_EMPLOYER
			reason = "npc"
		else:
			recipient = BANK_EMPLOYER
			reason = "bank"
	elif holders.size() == 1 and int(holders[0]) == payer:
		recipient = payer
		reason = "self"
	else:
		var candidates: Array = []
		for holder in holders:
			if int(holder) != payer:
				candidates.append(int(holder))
		if candidates.size() == 1:
			recipient = int(candidates[0])
			reason = "single"
		elif candidates.size() > 1:
			recipient = int(candidates[randi_range(0, candidates.size() - 1)])
			reason = "lottery"
		else:
			recipient = payer
			reason = "self"
	var actual_pay := _ability_fee(pay, recipient, required) if recipient > 0 else pay
	var owner_amount := actual_pay / 2
	var performer_amount := actual_pay - owner_amount
	if owner > 0 and owner == recipient:
		owner_amount = actual_pay
		performer_amount = 0
	var bank_amount := 0
	var to_players := 0
	# v4.5.1: одно событие = ОДНА транзакция списания у плательщика.
	# Раньше доли хозяина и исполнителя списывались двумя строками
	# money_events_out (-29 и -29), что выглядело как двойное списание,
	# хотя вторая доля уходила муниципалитету. Теперь списываем сумму
	# один раз, а получателям начисляем их доли (пассивный доход).
	var payer_total := 0
	if owner > 0:
		if owner != payer:
			payer_total += owner_amount
	else:
		payer_total += owner_amount
		bank_amount += owner_amount
	if recipient > 0:
		if recipient != payer and performer_amount > 0:
			payer_total += performer_amount
	else:
		payer_total += performer_amount
		bank_amount += performer_amount
	if payer_total > 0:
		_add_money(payer, -payer_total, "money_events_out")
	if owner > 0 and owner != payer and owner_amount > 0:
		_add_money(owner, owner_amount, "passive_income_in")
		to_players += owner_amount
		_stat_p(owner, "event_owner_income", owner_amount)
	if recipient > 0 and recipient != payer and performer_amount > 0:
		_add_money(recipient, performer_amount, "passive_income_in")
		to_players += performer_amount
		_stat_p(recipient, "event_performer_income", performer_amount)
	stats["event_owner_share_total"] = int(stats.get("event_owner_share_total", 0)) + (owner_amount if owner > 0 and owner != payer else 0)
	stats["event_performer_share_total"] = int(stats.get("event_performer_share_total", 0)) + (performer_amount if recipient > 0 and recipient != payer else 0)
	stats["event_bank_share_total"] = int(stats.get("event_bank_share_total", 0)) + bank_amount
	if recipient == NPC_EMPLOYER and performer_amount > 0:
		stats["npc_service_total"] = int(stats.get("npc_service_total", 0)) + performer_amount
		stats["npc_service_count"] = int(stats.get("npc_service_count", 0)) + 1
		if not sim_fast:
			_logger().info("ECONOMY", "npc service required=%s amount=%d npc_count=%d" % [required, performer_amount, _npc_count()])
	var split_suffix: Dictionary = {"template": "", "args": []}
	if not (owner > 0 and owner == recipient):
		split_suffix = {"template": "event_split_suffix", "args": [
			{"player": owner} if owner > 0 else {"employer": MUNICIPALITY}, owner_amount,
			{"player": recipient} if recipient > 0 else {"employer": recipient if recipient == NPC_EMPLOYER else MUNICIPALITY}, performer_amount]}
	return {"recipient": recipient, "reason": reason, "holders": holders, "pay": actual_pay,
		"level": _ability_level(recipient, required) if recipient > 0 else 1,
		"owner": owner, "owner_amount": owner_amount, "performer_amount": performer_amount,
		"bank_amount": bank_amount, "to_players": to_players, "split_suffix": split_suffix}


func _resolve_mitzvah_event(peer_id: int, tile_index: int, resume_action: bool = false) -> void:
	# Событие заповеди вместо вопроса: игрок получает очки, но платит
	# владельцу нужного навыка по правилу приоритета/розыгрыша (v1.9).
	# События наставника адаптируются под конфессию игрока: цадик/имам/
	# священник и синагога/мечеть/церковь. Исполнитель получает +2 очка.
	# Никого с навыком нет — плата в банк (банкир получает комиссию).
	var skill := _event_skill_for(peer_id, tile_index)
	if skill == "":
		skill = _leader_skill(_confession_of(peer_id))
	var pay := _rand_money(int(round(float(int(EVENT_PAY.get(skill, 100))) * _cfg_float("event_pay_scale", 1.0))))
	var event_points := 1
	if _card_active(peer_id, "inspiration"):
		_consume_card(peer_id, "inspiration")
		event_points = int(round(float(event_points) * 1.5))
	if _card_active(peer_id, "all_fixed"):
		event_points = 0
	stats["events"] = int(stats["events"]) + 1
	_stat_e(tile_index, "good_deeds_events", 1)
	_stat_p(peer_id, "good_deeds_events_count", 1)
	var split := _add_mitzvah_points(peer_id, event_points, "good_deeds_events")
	var employer_id := int(players[peer_id].get("employer", 0))
	var payment := _pay_service_holder(peer_id, tile_index, skill, pay)
	pay = int(payment.get("pay", pay))
	var recipient := int(payment["recipient"])
	var reason := str(payment["reason"])
	var holder_points := 0 if recipient > 0 and _card_active(recipient, "all_fixed") else _performer_points(recipient, skill)
	var event_arg := {"event": tile_index, "confession": _confession_of(peer_id)}
	var contract_part: Dictionary = {"template": "contract_split_suffix", "args": [int(split[0]), {"employer": employer_id}, int(split[1])]} if employer_id != 0 else {"template": "", "args": []}
	var contract_suffix: Dictionary = {"template": "event_split_contract", "args": [payment.get("split_suffix", {"template": "", "args": []}), contract_part]}
	var text_key := ""
	var text_args: Array = []
	if reason == "self":
		_add_points(peer_id, holder_points, "performer")
		text_key = "event_self"
		text_args = [event_arg, {"tile": tile_index}, {"ability": skill}, event_points, contract_suffix]
	elif recipient == BANK_EMPLOYER or recipient == NPC_EMPLOYER:
		stats["event_payments"] = int(stats["event_payments"]) + pay
		stats["event_to_players"] = int(stats["event_to_players"]) + int(payment.get("to_players", 0))
		text_key = "event_bank"
		text_args = [event_arg, {"tile": tile_index}, {"ability": skill}, {"player": peer_id}, pay, event_points, contract_suffix]
	else:
		stats["event_payments"] = int(stats["event_payments"]) + pay
		stats["event_to_players"] = int(stats["event_to_players"]) + int(payment.get("to_players", 0))
		_add_points(recipient, holder_points, "performer")
		text_key = "event_owner" if reason == "owner" else ("event_lottery" if reason == "lottery" else "event_single")
		text_args = [event_arg, {"tile": tile_index}, {"ability": skill}, {"player": peer_id}, pay, {"player": recipient}, event_points, holder_points, contract_suffix]
	if reason == "self" or recipient > 0:
		_sim_ability_add(skill, "performer_points", holder_points)
	if recipient > 0 and recipient != peer_id:
		_sim_ability_add(skill, "mitzvah_income", int(payment.get("performer_amount", pay)) + (int(payment.get("owner_amount", 0)) if int(payment.get("owner", -1)) == recipient else 0))
		_sim_ability_add(skill, "mitzvah_paid_count", 1)
	_log_key(text_key, text_args)
	_queue_narration("narr_event_detail", [{"player": peer_id}, event_arg, {"tile": tile_index}, int(payment.get("owner_amount", 0)) if reason == "self" and int(payment.get("owner", -1)) > 0 and int(payment.get("owner", -1)) != peer_id else (0 if reason == "self" else pay), event_points])
	pending = {"kind": "event_notice", "actor": peer_id, "tile": tile_index, "text_key": text_key, "text_args": text_args, "resume_action": resume_action}


func _resolve_profession_event(peer_id: int, tile_index: int, resume_business: bool = false) -> void:
	# Событие услуги при выборе бизнеса (v1.9), бизнес после него продолжается: например, банкет в кафе —
	# нужен повар. Плательщик получает +2 очка заповедей (делятся по
	# контракту), владелец профессии — деньги по правилу
	# приоритета хозяина предприятия / розыгрыша между владельцами.
	var tile: Dictionary = tiles[tile_index]
	var profession := str(tile.get("profession", ""))
	if profession == "":
		return
	# п.37: услуга при бизнесе дешевле — 70% базовой платы (±20% разброс).
	var pay := _rand_money(int(round(float(int(PROFESSION_PAY.get(profession, 80))) * _cfg_float("profession_pay_scale", 1.0) * _cfg_float("service_fee_scale", SERVICE_FEE_SCALE))))
	var service_points := _spiritual_gain(peer_id, _rand_points(_cfg_int("profession_event_points", PROFESSION_EVENT_POINTS)))  # п.5
	if _card_active(peer_id, "all_fixed"):
		service_points = 0
	stats["profession_events"] = int(stats.get("profession_events", 0)) + 1
	_stat_e(tile_index, "service_events", 1)
	_stat_p(peer_id, "service_events_count", 1)
	var split := _add_mitzvah_points(peer_id, service_points, "service_events")
	var employer_id := int(players[peer_id].get("employer", 0))
	var payment := _pay_service_holder(peer_id, tile_index, profession, pay)
	pay = int(payment.get("pay", pay))
	var recipient := int(payment["recipient"])
	var reason := str(payment["reason"])
	var holder_points := 0 if recipient > 0 and _card_active(recipient, "all_fixed") else _performer_points(recipient, profession)
	var contract_part: Dictionary = {"template": "contract_split_suffix", "args": [int(split[0]), {"employer": employer_id}, int(split[1])]} if employer_id != 0 else {"template": "", "args": []}
	var contract_suffix: Dictionary = {"template": "event_split_contract", "args": [payment.get("split_suffix", {"template": "", "args": []}), contract_part]}
	var text_key := ""
	var text_args: Array = []
	if reason == "self":
		_add_points(peer_id, holder_points, "performer")
		text_key = "service_self"
		text_args = [{"service_event": tile_index, "confession": _confession_of(peer_id)}, {"tile": tile_index}, {"ability": profession}, service_points, contract_suffix]
	elif recipient == BANK_EMPLOYER or recipient == NPC_EMPLOYER:
		stats["profession_payments"] = int(stats.get("profession_payments", 0)) + pay
		stats["profession_to_players"] = int(stats.get("profession_to_players", 0)) + int(payment.get("to_players", 0))
		text_key = "service_bank"
		text_args = [{"service_event": tile_index, "confession": _confession_of(peer_id)}, {"tile": tile_index}, {"ability": profession}, {"player": peer_id}, pay, service_points, contract_suffix]
	else:
		stats["profession_payments"] = int(stats.get("profession_payments", 0)) + pay
		stats["profession_to_players"] = int(stats.get("profession_to_players", 0)) + int(payment.get("to_players", 0))
		_add_points(recipient, holder_points, "performer")
		text_key = "service_owner" if reason == "owner" else ("service_lottery" if reason == "lottery" else "service_single")
		text_args = [{"service_event": tile_index, "confession": _confession_of(peer_id)}, {"tile": tile_index}, {"ability": profession}, {"player": peer_id}, pay, {"player": recipient}, service_points, holder_points, contract_suffix]
	if reason == "self" or recipient > 0:
		_sim_ability_add(profession, "performer_points", holder_points)
	if recipient > 0 and recipient != peer_id:
		_sim_ability_add(profession, "service_income", int(payment.get("performer_amount", pay)) + (int(payment.get("owner_amount", 0)) if int(payment.get("owner", -1)) == recipient else 0))
		_sim_ability_add(profession, "service_paid_count", 1)
	_log_key(text_key, text_args)
	_queue_narration("narr_service_detail", [{"player": peer_id}, {"service_event": tile_index, "confession": _confession_of(peer_id)}, {"tile": tile_index}, int(payment.get("owner_amount", 0)) if reason == "self" and int(payment.get("owner", -1)) > 0 and int(payment.get("owner", -1)) != peer_id else (0 if reason == "self" else pay), service_points])
	pending = {"kind": "event_notice", "actor": peer_id, "tile": tile_index, "text_key": text_key, "text_args": text_args, "resume_business": resume_business}


func _host_ack_event(peer_id: int) -> void:
	if str(pending.get("kind", "")) != "event_notice" or _pending_actor() != peer_id:
		return
	var resume_business := bool(pending.get("resume_business", false))
	var resume_action := bool(pending.get("resume_action", false))
	var tile_index := int(pending.get("tile", -1))
	pending = {}
	if resume_business and tile_index >= 0 and tile_index < tiles.size():
		_apply_business(peer_id, _roll_business_pct(), int(tiles[tile_index].get("stake", 0)), tile_index, true)
		_after_action(peer_id)
	elif resume_action and tile_index >= 0 and tile_index < tiles.size():
		pending = {"kind": "action", "actor": peer_id, "tile": tile_index}
	else:
		_after_action(peer_id)
	_broadcast_state()


func _player_moral_rating(peer_id: int) -> int:
	# п.43+49: рейтинг −100…+100: роль (±25) + ОТНОСИТЕЛЬНОЕ положение
	# по очкам среди текущих игроков (z-score от среднего, как
	# коэффициент). Самый низкий — грешник, самый высокий — праведник;
	# все равны — решает только роль.
	if not players.has(peer_id):
		return 0
	var role_adj := 25 if str(players[peer_id].get("role", "sage")) == "sage" else (-25 if str(players[peer_id].get("role", "")) == "businessman" else 0)
	var points_part := clampf(_relative_z(peer_id) * 30.0, -75.0, 75.0)
	return clampi(int(round(float(role_adj) + points_part)), -100, 100)


func _enterprise_moral(tile_index: int) -> int:
	if tile_index < 0 or tile_index >= tiles.size():
		return 0
	return clampi(int(tiles[tile_index].get("moral", 0)), -100, 100)


func _negotiation_match(peer_id: int, tile_index: int) -> int:
	# Совпадение −100…+100: 100 при равном профиле, 0 при разнице 100.
	return 100 - absi(_player_moral_rating(peer_id) - _enterprise_moral(tile_index))


func _profile_label_key(moral: int) -> String:
	if moral >= 30:
		return "profile_righteous"
	if moral <= -30:
		return "profile_business"
	return "profile_neutral"


func _match_label_key(match_score: int) -> String:
	if match_score >= 45:
		return "match_good"
	if match_score <= -15:
		return "match_bad"
	return "match_medium"


func _moral_icon_kind(moral: int) -> String:
	# п.46: пиктограмма морального профиля: ангел/весы/чёрт.
	if moral >= 30:
		return "angel"
	if moral <= -30:
		return "devil"
	return "scales"


func _negotiation_outcome(peer_id: int, tile_index: int, percent: int, roll: float = -1.0, price_roll: float = -1.0, counter_roll: float = -1.0) -> Dictionary:
	# п.4 v2.0: доска никогда не предлагает частично лучше, чем просил игрок.
	# Разрешено только: принять как просили по рынку; пропорционально
	# меньшее количество по рыночной цене; то же количество по случайной
	# более высокой цене; или отказать. Никаких скидок ниже рынка и
	# никаких комбинаций «меньше, но дешевле за единицу».
	var match_score := _negotiation_match(peer_id, tile_index)
	if not weights_random_enabled:
		return {"outcome": "accept", "percent": percent, "price_pct": 100, "match": match_score, "counter_kind": ""}
	var accept_prob := clampf(0.68 + float(match_score) / 250.0 + (0.25 if _card_active(peer_id, "good_name") else 0.0), 0.20, 0.98)
	var refuse_prob := clampf(0.12 - float(match_score) / 300.0, 0.01, 0.40)
	var r := roll if roll >= 0.0 else randf()
	if r < accept_prob:
		return {"outcome": "accept", "percent": percent, "price_pct": 100, "match": match_score, "counter_kind": ""}
	if r >= 1.0 - refuse_prob:
		return {"outcome": "refuse", "percent": 0, "price_pct": 100, "match": match_score, "counter_kind": ""}
	var selector := price_roll if price_roll >= 0.0 else randf()
	# price_roll из старых сохранений мог быть фактором 0.92–1.08; нормируем.
	if selector > 1.0:
		selector = clampf((selector - 0.92) / 0.16, 0.0, 1.0)
	if percent > 1 and selector < 0.5:
		var factor := counter_roll if counter_roll > 0.0 else randf_range(0.55, 0.95)
		factor = clampf(factor, 0.10, 0.95)
		var counter_percent := clampi(int(floor(float(percent) * factor)), 1, percent - 1)
		return {"outcome": "counter", "percent": counter_percent, "price_pct": 100, "match": match_score, "counter_kind": "quantity"}
	var premium_roll := counter_roll if counter_roll > 0.0 else randf()
	if premium_roll > 1.0:
		premium_roll = clampf((premium_roll - 0.55) / 0.40, 0.0, 1.0)
	var badness := clampf((60.0 - float(match_score)) / 160.0, 0.0, 1.0)
	var premium := int(round(lerpf(2.0, 22.0, clampf(premium_roll * 0.65 + badness * 0.35, 0.0, 1.0))))
	return {"outcome": "counter", "percent": percent, "price_pct": 100 + maxi(premium, 1), "match": match_score, "counter_kind": "price"}


func _execute_share_purchase(peer_id: int, tile_index: int, percent: int, cost: int) -> bool:
	if not sim_fast:
		_logger().debug("DECISION", "player=%d action=buy_shares tile=%d percent=%d amount=%d reason=%s" % [peer_id, tile_index, percent, cost, "high_cash_reserve" if int(players[peer_id].get("money", 0)) > cost * 2 else "majority_or_income"])
	var nominal := _buy_nominal(tile_index, percent)
	var base := _enterprise_base_value(tile_index)
	var free_pool := maxi(base - _enterprise_owned_total(tile_index), 0)
	if percent <= 0 or nominal <= 0 or nominal > free_pool or cost > int(players[peer_id].get("money", 0)):
		return false
	_add_money(peer_id, -cost, "money_share_purchases_out")
	if percent > 33:
		_consume_card(peer_id, "raider")  # п.51: рейдерский захват использован
	_banker_commission(peer_id, cost, "share_purchase")
	_set_shares(peer_id, tile_index, _shares_of(peer_id, tile_index) + nominal)
	stats["share_purchases"] = int(stats.get("share_purchases", 0)) + 1
	stats["share_purchase_spend"] = int(stats.get("share_purchase_spend", 0)) + cost
	_stat_p(peer_id, "share_purchases_count", 1)
	_stat_p(peer_id, "share_purchases_percent", percent)
	_stat_e(tile_index, "shares_bought", nominal)
	_stat_e(tile_index, "share_purchase_spend", cost)
	var owned_pct := int(round(100.0 * float(_shares_of(peer_id, tile_index)) / float(maxi(base, 1))))
	_log_key("shares_bought", [{"player": peer_id}, percent, {"tile": tile_index}, cost, owned_pct, {"template": "became_owner_suffix" if _majority_owner(tile_index) == peer_id else "", "args": []}])
	_queue_narration("narr_buy_shares_detail", [{"player": peer_id}, percent, {"tile": tile_index}, cost])
	if _majority_owner(tile_index) == peer_id:
		var majority: Dictionary = stats.get("majority", {})
		majority["%d:%d" % [peer_id, tile_index]] = true
		stats["majority"] = majority
	return true


func _host_buy_shares(peer_id: int, percent: int) -> bool:
	# п.43: предложение купить до трети акций при попадании на
	# предприятие. Предприятие принимает / полностью отказывает /
	# делает контрпредложение (pending buy_counter). Лимиты — треть,
	# свободный пул и деньги (в минус покупкой уйти нельзя; цена
	# контрпредложения может быть выше рыночной, поэтому количество
	# урезается до доступного по деньгам).
	if str(pending.get("kind", "")) != "buy_shares" or _pending_actor() != peer_id:
		return false
	var tile_index := int(pending.get("tile", -1))
	if tile_index < 0 or tile_index >= tiles.size() or str(tiles[tile_index].get("type", "")) != "enterprise":
		return false
	percent = clampi(percent, 0, _buy_percent_cap(peer_id, tile_index))
	var nominal := _buy_nominal(tile_index, percent)
	var market_cost := _buy_cost(tile_index, percent)
	var base := _enterprise_base_value(tile_index)
	var free_pool := maxi(base - _enterprise_owned_total(tile_index), 0)
	if percent > 0 and (nominal <= 0 or nominal > free_pool or market_cost > int(players[peer_id].get("money", 0))):
		return false
	_buy_shown_key = ""
	if percent == 0:
		pending = {"kind": "action", "actor": peer_id, "tile": tile_index}
		_log_key("shares_not_bought", [{"player": peer_id}, {"tile": tile_index}])
		_broadcast_state()
		return true
	stats["negotiations"] = int(stats.get("negotiations", 0)) + 1
	var outcome: Dictionary
	if _card_active(peer_id, "lobbyist"):
		# п.51 «Лоббист»: одно предприятие принимает без отказа/контра по рынку.
		_consume_card(peer_id, "lobbyist")
		outcome = {"outcome": "accept", "percent": percent, "price_pct": 100, "match": _negotiation_match(peer_id, tile_index)}
	else:
		outcome = _negotiation_outcome(peer_id, tile_index, percent, float(pending.get("insider_roll", -1.0)), float(pending.get("insider_price_roll", -1.0)), float(pending.get("insider_counter_roll", -1.0)))
	var price_pct := int(outcome.get("price_pct", 100))
	stats["neg_price_pct_sum"] = int(stats.get("neg_price_pct_sum", 0)) + price_pct
	match str(outcome.get("outcome", "accept")):
		"refuse":
			stats["neg_refused"] = int(stats.get("neg_refused", 0)) + 1
			pending = {"kind": "action", "actor": peer_id, "tile": tile_index}
			_log_key("shares_offer_refused", [{"tile": tile_index}, {"player": peer_id}, percent])
		"counter":
			var counter_percent := clampi(int(outcome.get("percent", percent)), 1, maxi(33, percent))
			var counter_cost := int(round(float(_buy_cost(tile_index, counter_percent)) * float(price_pct) / 100.0))
			if counter_cost > int(players[peer_id].get("money", 0)) or _buy_nominal(tile_index, counter_percent) > free_pool:
				# Нельзя урезать количество по повышенной цене и нельзя дать
				# скидку: единственный допустимый запасной вариант — меньшее
				# количество строго по рыночной цене, доступное по деньгам/пулу.
				price_pct = 100
				counter_percent = mini(counter_percent, percent - 1) if percent > 1 else 0
				while counter_percent > 0 and (_buy_cost(tile_index, counter_percent) > int(players[peer_id].get("money", 0)) or _buy_nominal(tile_index, counter_percent) > free_pool):
					counter_percent -= 1
				counter_cost = _buy_cost(tile_index, counter_percent) if counter_percent > 0 else 0
			if counter_percent <= 0 or counter_cost > int(players[peer_id].get("money", 0)) or _buy_nominal(tile_index, counter_percent) > free_pool:
				stats["neg_refused"] = int(stats.get("neg_refused", 0)) + 1
				pending = {"kind": "action", "actor": peer_id, "tile": tile_index}
				_log_key("shares_offer_refused", [{"tile": tile_index}, {"player": peer_id}, percent])
			else:
				stats["neg_counter"] = int(stats.get("neg_counter", 0)) + 1
				pending = {"kind": "buy_counter", "actor": peer_id, "tile": tile_index, "percent": counter_percent, "cost": counter_cost, "price_pct": price_pct, "match": int(outcome.get("match", 0)), "proposed": percent}
				_log_key("shares_counter_offer", [{"tile": tile_index}, {"player": peer_id}, percent, counter_percent, counter_cost, price_pct])
		_:
			var cost := int(round(float(market_cost) * float(price_pct) / 100.0))
			if cost > int(players[peer_id].get("money", 0)):
				# Запасной вариант сохраняет инвариант: меньшее количество
				# только по рыночной цене, без скидки и без наценки.
				price_pct = 100
				var counter_percent := percent - 1
				while counter_percent > 0 and _buy_cost(tile_index, counter_percent) > int(players[peer_id].get("money", 0)):
					counter_percent -= 1
				var counter_cost := _buy_cost(tile_index, counter_percent) if counter_percent > 0 else 0
				if counter_percent <= 0 or counter_cost > int(players[peer_id].get("money", 0)):
					stats["neg_refused"] = int(stats.get("neg_refused", 0)) + 1
					pending = {"kind": "action", "actor": peer_id, "tile": tile_index}
					_log_key("shares_offer_refused", [{"tile": tile_index}, {"player": peer_id}, percent])
				else:
					stats["neg_counter"] = int(stats.get("neg_counter", 0)) + 1
					pending = {"kind": "buy_counter", "actor": peer_id, "tile": tile_index, "percent": counter_percent, "cost": counter_cost, "price_pct": price_pct, "match": int(outcome.get("match", 0)), "proposed": percent}
					_log_key("shares_counter_offer", [{"tile": tile_index}, {"player": peer_id}, percent, counter_percent, counter_cost, price_pct])
			else:
				stats["neg_accepted"] = int(stats.get("neg_accepted", 0)) + 1
				pending = {"kind": "action", "actor": peer_id, "tile": tile_index}
				_log_key("shares_offer_accepted", [{"tile": tile_index}, {"player": peer_id}, percent, cost, price_pct])
				_execute_share_purchase(peer_id, tile_index, percent, cost)
	_broadcast_state()
	return true


func _host_buy_counter_response(peer_id: int, accept: bool) -> bool:
	# п.43: ответ на контрпредложение предприятия.
	if str(pending.get("kind", "")) != "buy_counter" or _pending_actor() != peer_id:
		return false
	var tile_index := int(pending.get("tile", -1))
	var percent := int(pending.get("percent", 0))
	var cost := int(pending.get("cost", 0))
	pending = {"kind": "action", "actor": peer_id, "tile": tile_index}
	if accept and _execute_share_purchase(peer_id, tile_index, percent, cost):
		stats["neg_counter_accepted"] = int(stats.get("neg_counter_accepted", 0)) + 1
		_log_key("shares_counter_accepted", [{"player": peer_id}, {"tile": tile_index}])
	else:
		stats["neg_counter_declined"] = int(stats.get("neg_counter_declined", 0)) + 1
		_log_key("shares_counter_declined", [{"player": peer_id}, {"tile": tile_index}])
	_broadcast_state()
	return true


func _bot_accepts_counter(actor: int) -> bool:
	var cost := int(pending.get("cost", 0))
	var price_pct := int(pending.get("price_pct", 100))
	var tile_index := int(pending.get("tile", -1))
	var money := int(players[actor].get("money", 0)) if players.has(actor) else 0
	var base := maxi(_enterprise_base_value(tile_index), 1)
	var becomes_owner := (_shares_of(actor, tile_index) + _buy_nominal(tile_index, int(pending.get("percent", 0)))) * 2 > base
	return BotAI.accepts_counter(cost, price_pct, money, becomes_owner, players.has(actor) and str(players[actor].get("role", "")) == "businessman", _choice_level(actor, "profession"))


func _bot_buy_percent(actor: int) -> int:
	# Бот покупает акции к контрольному пакету, особенно на предприятии
	# своей профессии/навыка, но держит операционный резерв.
	var tile_index := int(pending.get("tile", -1))
	if tile_index < 0 or not players.has(actor):
		return 0
	if _majority_owner(tile_index) == actor:
		return 0
	var base := maxi(_enterprise_base_value(tile_index), 1)
	var owned := _shares_of(actor, tile_index)
	var tile: Dictionary = tiles[tile_index]
	var ability_match := str(tile.get("profession", "")) in _professions_of(actor) or str(tile.get("skill", "")) in _skills_of(actor)
	# Покупка — путь к контрольному пакету, а не способ каждый ход
	# перекладывать деньги в акции: без существующей доли или совпадения
	# профессии/навыка бот не распыляется по всем предприятиям.
	var wants_shares := false
	if str(players[actor].get("role", "")) == "businessman":
		for ability in _all_choices(actor, "profession"):
			if _choice_level(actor, "profession") < _ability_threshold(str(ability), "profession"):
				wants_shares = true
				break
	if owned == 0 and not ability_match:
		return 0
	var needed_pct := BotAI.needed_percent(base, owned)
	var laps_left := total_laps - int(players[actor].get("laps", 0))
	var reserve := BotAI.buy_reserve(laps_left, ability_match, owned, base, wants_shares)
	if laps_left <= 1 and owned + _buy_nominal(tile_index, 33) <= base / 2:
		return 0
	var budget := int(players[actor].get("money", 0)) - reserve
	if budget <= 0:
		return 0
	var result := 0
	for percent in range(0, mini(needed_pct, _buy_max_percent(actor, tile_index)) + 1):
		if _buy_cost(tile_index, percent) <= budget:
			result = percent
	# Не покупаем совсем мелкую долю без шанса на контроль, если денег мало.
	if result > 0 and result < 5 and owned == 0:
		return 0
	return result


func _host_choose_action(peer_id: int, choice: String) -> void:
	if str(pending.get("kind", "")) != "action" or _pending_actor() != peer_id:
		return
	if choice == "mitzvah":
		choice = "study"  # legacy alias from older clients/tests
	if choice not in ["business", "study", "relax"]:
		return
	var tile_index := int(pending.get("tile", 0))
	var tile: Dictionary = tiles[tile_index]
	var tile_type := str(tile.get("type", ""))
	var joy := int(players[peer_id].get("joy", 0))
	var availability := ConceptRules.action_availability(tile_type, joy)
	if not bool(availability.get(choice, false)):
		if not sim_fast:
			_logger().info("DECISION", "player=%d action=%s blocked tile_type=%s joy=%d tile=%d" % [peer_id, choice, tile_type, joy, tile_index])
		# Penalty + burnout has no available fixed button after the
		# mandatory penalty: resolve without a soft-lock.
		if not bool(availability.get("business", false)) and not bool(availability.get("study", false)) and not bool(availability.get("relax", false)):
			pending = {}
			_after_action(peer_id)
		_broadcast_state()
		return
	# Study opens the quiz modal (top CanvasLayer); bonuses are applied
	# in _host_answer after the player answers, joy cost included there.
	if choice == "study":
		var confession := _confession_of(peer_id)
		var deck: Array = question_decks.get(confession, [])
		if deck.is_empty():
			deck = range(_questions_for(confession, "ru").size())
			deck.shuffle()
		var q_index := int(deck.pop_back()) if not deck.is_empty() else 0
		question_decks[confession] = deck
		question_counter += 1
		pending = {"kind": "question", "actor": peer_id, "tile": tile_index, "confession": confession, "q_index": q_index, "key": "study-%d-%d" % [peer_id, question_counter], "study_gain": _study_gain_for(peer_id, tile_type, tile_index), "study_joy": _study_joy_for(peer_id)}
		if not sim_fast:
			_logger().info("DECISION", "player=%d action=study quiz tile=%d q=%d" % [peer_id, tile_index, q_index])
		_broadcast_state()
		return
	# Business and Pleasure are resolved by the player's own manual 1d6
	# roll (second roll in the card), not a hidden background calculation.
	if choice in ["business", "relax"]:
		pending = {"kind": "action_roll", "actor": peer_id, "tile": tile_index, "choice": choice}
		if not sim_fast:
			_logger().info("DECISION", "player=%d action=%s awaiting manual 1d6 tile=%d" % [peer_id, choice, tile_index])
		_broadcast_state()
		return
	pending = {}
	var money_delta := 0
	var morality_delta := 0
	var joy_delta := 0
	match choice:
		"relax":
			var relax := ConceptRules.action_relax(int(players[peer_id].get("money", 0)))
			money_delta = -int(relax[0])
			joy_delta = int(relax[1])
			if money_delta != 0:
				_add_money(peer_id, money_delta, "money_relax_out")
	_add_joy(peer_id, joy_delta, "action_" + choice)
	last_action_result = {"actor": peer_id, "key": "post_landing_action", "args": [{"player": peer_id}, {"action_choice": choice}, {"tile": tile_index}, money_delta, morality_delta, joy_delta]}
	if not sim_fast:
		_logger().info("DECISION", "player=%d action=%s tile=%d delta_money=%+d delta_morality=%+d delta_joy=%+d joy=%d money=%d morality=%d" % [peer_id, choice, tile_index, money_delta, morality_delta, joy_delta, int(players[peer_id].get("joy", 0)), int(players[peer_id].get("money", 0)), int(players[peer_id].get("points", 0))])
	_log_key("post_landing_action", last_action_result["args"])
	_after_action(peer_id)
	_broadcast_state()


func _host_action_roll(peer_id: int, forced_roll: int = 0) -> void:
	# The player presses the dice button; the host generates and validates
	# the authoritative 1d6 result (forced_roll is only for self-tests).
	if str(pending.get("kind", "")) != "action_roll" or _pending_actor() != peer_id:
		return
	var tile_index := int(pending.get("tile", 0))
	var choice := str(pending.get("choice", "business"))
	var roll := clampi(forced_roll, 1, 6) if forced_roll > 0 else randi_range(1, 6)
	var outcome := ConceptRules.action_roll_outcome(choice, roll, int(players[peer_id].get("money", 0)), str(tiles[tile_index].get("type", "")))
	var money_delta := int(outcome[0])
	var morality_delta := int(outcome[1])
	var joy_delta := int(outcome[2])
	var success := bool(outcome[3])
	if choice == "business" and success and not _professions_of(peer_id).is_empty():
		joy_delta += PROFESSION_JOY_BUSINESS
	pending = {}
	last_dice = [roll, 0]
	last_business_pct = 0
	last_business_shown = false
	if money_delta != 0:
		var money_category := "money_business_in" if money_delta > 0 else "money_business_out"
		if choice == "relax":
			money_category = "money_relax_out" if money_delta < 0 else "money_business_in"
		_add_money(peer_id, money_delta, money_category)
	if morality_delta != 0:
		_add_mitzvah_points(peer_id, morality_delta, "action_roll")
	_add_joy(peer_id, joy_delta, "action_roll_" + choice)
	if choice == "business":
		stats["business"] = int(stats.get("business", 0)) + 1
	last_action_result = {"actor": peer_id, "key": "business_roll_result", "args": [{"player": peer_id}, {"action_choice": choice}, {"tile": tile_index}, roll, {"i18n_key": "action_roll_success" if success else "action_roll_failure"}, money_delta, morality_delta, joy_delta]}
	if not sim_fast:
		_logger().info("DECISION", "player=%d action=%s manual_roll=%d success=%s tile=%d delta_money=%+d delta_morality=%+d delta_joy=%+d joy=%d money=%d morality=%d" % [peer_id, choice, roll, str(success), tile_index, money_delta, morality_delta, joy_delta, int(players[peer_id].get("joy", 0)), int(players[peer_id].get("money", 0)), int(players[peer_id].get("points", 0))])
	_log_key("business_roll_result", last_action_result["args"])
	_after_action(peer_id)
	_broadcast_state()


func _apply_business(peer_id: int, rolled_pct: int, stake: int, tile_index: int = -1, allow_trial: bool = false) -> int:
	# п.37: rolled_pct — случайный процент ставки −100…+100. Хозяин
	# предприятия берёт модуль (всегда плюс, минимум +1%), прибыль деньгами.
	# Не-хозяин: прибыль 60% деньгами / 40% акциями (сверх свободного пула —
	# деньгами), убыток деньгами и только при убытке — испытание.
	stats["business"] = int(stats["business"]) + 1
	_add_points(peer_id, -1, "business")  # v0.3 morality_cost
	_add_joy(peer_id, -1, "business")  # v0.3 joy_cost
	_record_business_pct(rolled_pct)
	var is_enterprise := tile_index >= 0 and tile_index < tiles.size() and str(tiles[tile_index].get("type", "")) == "enterprise"
	var is_majority_owner := is_enterprise and _majority_owner(tile_index) == peer_id
	var pct_int := clampi(rolled_pct, _cfg_int("business_pct_min", -35), _cfg_int("business_pct_max", 110))
	if is_majority_owner:
		pct_int = maxi(absi(pct_int), 5)  # хозяин: бизнес всегда прибыльный
	elif _mode_active(peer_id):
		pct_int = maxi(absi(pct_int), 5)  # п.50: режим на круг — бизнес только в плюс
	elif pct_int < 0 and _card_active(peer_id, "grey_scheme"):
		# п.51 «Серая схема»: один убыток превращается в прибыль той же
		# величины, но очки праведности падают.
		_consume_card(peer_id, "grey_scheme")
		pct_int = absi(pct_int)
		var grey_drop := _rand_int_range(6, 10, 8)
		_add_points(peer_id, -grey_drop, "cards")
		_log_key("card_grey_scheme", [{"player": peer_id}, grey_drop])
	var coeff := _player_coefficient(peer_id)
	var gross := int(round(float(stake) * float(pct_int) / 100.0 * coeff * 0.4))  # calibrated base_income cap
	if gross > 0:
		gross = int(round(float(gross) * ConceptRules.joy_business_coeff(int(players[peer_id].get("joy", 0)))))
	if gross > 0 and str(players[peer_id].get("role", "")) == "businessman":
		gross = int(round(float(gross) * 1.18))  # v0.3 businessman_bonus_mult
	if _is_ceo(peer_id):
		# п.4: CEO ×1.25 поверх бонуса Бизнесмена (итого прибыль ×1.875
		# от базы), убыток делится на 1.25 — всё деловое улучшается.
		var ceo_coeff := _cfg_float("ceo_coeff", CEO_COEFF)
		gross = int(round(float(gross) * ceo_coeff)) if gross > 0 else int(round(float(gross) / ceo_coeff))
	if gross < 0 and is_enterprise:
		var loss_cap := maxi(1, int(round(float(_enterprise_value(tile_index)) * 0.33 * _cfg_float("business_loss_cap_share_of_33pct", 0.2))))
		gross = maxi(gross, -loss_cap)
	if gross > 0:
		_stat_p(peer_id, "business_profit_count", 1)
		_stat_p(peer_id, "business_profit_value", gross)
		_stat_e(tile_index, "business_profit", gross)
	elif gross < 0:
		_stat_p(peer_id, "business_loss_count", 1)
		_stat_p(peer_id, "business_loss_value", absi(gross))
		_stat_e(tile_index, "business_loss", absi(gross))
	var employer_id := int(players[peer_id].get("employer", 0))
	var contract_suffix: Dictionary = {"template": "contract_earnings_suffix", "args": []} if employer_id != 0 and gross > 0 else {"template": "", "args": []}
	var pct_text := _business_pct_text(pct_int)
	if gross > 0 and is_enterprise and not is_majority_owner:
		# п.37 смягчение: 60% прибыли деньгами, 40% акциями этого
		# предприятия; сверх свободного пула акций остаток — деньгами.
		var value := int(tiles[tile_index].get("value", 0))
		var free_pool := maxi(value - _enterprise_owned_total(tile_index), 0)
		var shares_gain := mini(int(round(float(gross) * (1.0 - _cfg_float("business_cash_share", BUSINESS_CASH_SHARE)))), free_pool)
		var cash_gain := gross - shares_gain
		if shares_gain > 0:
			players[peer_id]["lap_net_profit"] = int(players[peer_id].get("lap_net_profit", 0)) + shares_gain
			_set_shares(peer_id, tile_index, _shares_of(peer_id, tile_index) + shares_gain)
			if _shares_of(peer_id, tile_index) * 2 > value:
				var majority: Dictionary = stats.get("majority", {})
				majority["%d:%d" % [peer_id, tile_index]] = true
				stats["majority"] = majority
				_log_key("majority_gained", [{"player": peer_id}, {"tile": tile_index}])
		if cash_gain > 0:
			_add_money(peer_id, cash_gain, "money_business_in")
		var owned_pct := int(round(100.0 * float(_shares_of(peer_id, tile_index)) / float(maxi(value, 1))))
		_log_key("business_profit_shares", [pct_text, gross, "%.1f" % coeff, {"player": peer_id}, cash_gain, shares_gain, {"tile": tile_index}, owned_pct, contract_suffix])
		_queue_narration("narr_business_profit_detail", [{"player": peer_id}, {"tile": tile_index}, gross])
		return gross
	if gross > 0:
		_add_money(peer_id, gross, "money_business_in")
		if is_majority_owner:
			_log_key("business_owner_profit", [pct_text, {"player": peer_id}, {"tile": tile_index}, gross, "%.1f" % coeff, contract_suffix])
		else:
			_log_key("business_profit_cash", [pct_text, {"player": peer_id}, gross, stake, "%.1f" % coeff, contract_suffix])
		_queue_narration("narr_business_profit_detail", [{"player": peer_id}, {"tile": tile_index}, gross])
		return gross
	if gross < 0 and allow_trial and is_enterprise and not is_majority_owner:
		# Испытание только при отрицательном проценте: убыток ещё не списан,
		# игрок выбирает — устоять полностью или схитрить (п.37: схитрить
		# уменьшает платёж до случайного значения от 0 до полного убытка).
		var trial_index := randi_range(0, BoardData.TRIALS.size() - 1)
		var trial: Dictionary = BoardData.TRIALS[trial_index]
		pending = {"kind": "trial", "actor": peer_id, "tile": tile_index, "loss": absi(gross),
			"pct": pct_int, "stake": stake, "points_withstand": _spiritual_gain(peer_id, _roll_trial_withstand_points(peer_id)), "points_cheat": _roll_trial_cheat_points(peer_id), "trial_index": trial_index, "title": str(trial.get("title", "")), "text": str(trial.get("text", ""))}
		_log_key("business_loss_trial", [pct_text, {"player": peer_id}, absi(gross), stake, "%.1f" % coeff, {"trial": trial_index}])
		_queue_narration("narr_trial", [{"player": peer_id}, absi(gross)])
		return gross
	if gross < 0:
		_add_money(peer_id, gross, "money_business_out")
		_banker_commission(peer_id, absi(gross), "business_loss")
		_log_key("business_loss", [pct_text, {"player": peer_id}, absi(gross), stake, "%.1f" % coeff])
		_queue_narration("narr_business_loss_detail", [{"player": peer_id}, {"tile": tile_index}, absi(gross)])
	else:
		_log_key("business_zero", [pct_text, {"player": peer_id}, {"tile": tile_index}])
	return gross


func _host_trial(peer_id: int, withstand: bool) -> void:
	if str(pending.get("kind", "")) != "trial" or _pending_actor() != peer_id:
		return
	var loss := int(pending.get("loss", 0))
	var trial_index := int(pending.get("trial_index", -1))
	var points_withstand := int(pending.get("points_withstand", TRIAL_WITHSTAND_POINTS))
	var points_cheat := int(pending.get("points_cheat", absi(TRIAL_CHEAT_POINTS)))
	pending = {}
	var role := str(players[peer_id].get("role", "sage"))
	stats["trials"] = int(stats["trials"]) + 1
	stats["trials_" + role] = int(stats.get("trials_" + role, 0)) + 1
	if withstand:
		stats["trial_withstand"] = int(stats["trial_withstand"]) + 1
		_stat_p(peer_id, "trials_withstood", 1)
		stats["trial_withstand_" + role] = int(stats.get("trial_withstand_" + role, 0)) + 1
		_add_money(peer_id, -loss, "money_business_out")
		_banker_commission(peer_id, loss, "business_loss")
		stats["trial_withstand_points_total"] = int(stats.get("trial_withstand_points_total", 0)) + points_withstand
		var split := _add_mitzvah_points(peer_id, points_withstand, "trials")
		_queue_narration("narr_trial_withstand", [{"player": peer_id}, points_withstand])
		var employer_id := int(players[peer_id].get("employer", 0))
		if employer_id != 0:
			_log_key("trial_withstand_contract", [{"trial": trial_index}, {"player": peer_id}, loss, points_withstand, int(split[0]), {"employer": employer_id}, int(split[1])])
		else:
			_log_key("trial_withstand", [{"trial": trial_index}, {"player": peer_id}, loss, points_withstand])
	else:
		stats["trial_cheat"] = int(stats["trial_cheat"]) + 1
		_stat_p(peer_id, "trials_cheated", 1)
		# п.37: схитрить — платёж случайно от 0 до полного убытка
		# (например убыток 50% ставки может ужаться до 20%); в среднем половина.
		var paid := randi_range(0, loss) if weights_random_enabled else int(round(float(loss) * 0.5))
		_add_money(peer_id, -paid, "money_business_out")
		_banker_commission(peer_id, paid, "business_loss")
		stats["trial_cheat_points_total"] = int(stats.get("trial_cheat_points_total", 0)) + points_cheat
		_add_points(peer_id, -points_cheat, "trials")
		_queue_narration("narr_trial_cheat", [{"player": peer_id}, points_cheat])
		_log_key("trial_cheat", [{"trial": trial_index}, {"player": peer_id}, paid, loss, points_cheat])
	_after_action(peer_id)
	_broadcast_state()


func _bot_withstands_trial(actor: int) -> bool:
	var loss := int(pending.get("loss", 0))
	var cheat_points := int(pending.get("points_cheat", absi(TRIAL_CHEAT_POINTS)))
	return BotAI.withstands_trial(str(players[actor].get("role", "")), loss, cheat_points)

func _add_mitzvah_points(peer_id: int, gain: int, source: String = "questions") -> Array:
	# Очки за заповедь: без контракта все игроку; по контракту делятся
	# пополам с работодателем, нечётное очко — работнику (5 -> 3 и 2).
	# Если работодатель — банк, его половина просто теряется.
	# Очки за десятину сюда не попадают и не делятся.
	var employer_id := int(players[peer_id].get("employer", 0))
	if employer_id == 0:
		_add_points(peer_id, gain, source)
		return [gain, 0]
	var employer_share := gain / 2
	var worker_share := gain - employer_share
	_add_points(peer_id, worker_share, source)
	if employer_id > 0 and players.has(employer_id) and employer_share > 0:
		_add_points(employer_id, employer_share, source)
	return [worker_share, employer_share]


func _host_answer(peer_id: int, answer_index: int) -> void:
	if str(pending.get("kind", "")) != "question" or _pending_actor() != peer_id:
		return
	var q_confession := str(pending.get("confession", _confession_of(peer_id)))
	var q_index := int(pending.get("q_index", 0))
	var question := _question_localised(q_confession, q_index, "ru")
	var answered_tile := int(pending.get("tile", -1))
	var study_gain := int(pending.get("study_gain", 0))
	var study_joy := int(pending.get("study_joy", 0))
	stats["questions"] = int(stats["questions"]) + 1
	_stat_p(peer_id, "questions", 1)
	pending = {}
	var employer_id := int(players[peer_id].get("employer", 0))
	if answer_index == int(question["answer"]) or _mode_active(peer_id):  # п.50: в режиме всё получается, ответ засчитывается
		_stat_p(peer_id, "questions_correct", 1)
		var base_points := study_gain if study_gain > 0 else 1  # study quiz bonus; else calibrated base
		var gain := base_points  # calibrated: sage bonus capped morality
		if _card_active(peer_id, "inspiration"):
			_consume_card(peer_id, "inspiration")
			gain = int(round(float(gain) * 1.5))
		if _card_active(peer_id, "all_fixed"):
			gain = 0  # п.50: очки не растут
		var split := _add_mitzvah_points(peer_id, gain)
		if answered_tile in ConceptRules.STUDY_TILES:
			_add_joy(peer_id, 3, "study")
		_queue_narration("narr_answer_correct_detail", [{"player": peer_id}, {"q_chosen": [q_confession, q_index, answer_index]}, gain])
		if employer_id != 0:
			_log_key("answer_correct_contract", [{"player": peer_id}, gain, {"player": peer_id}, int(split[0]), {"employer": employer_id}, int(split[1]), {"q_explain": [q_confession, q_index]}])
		else:
			_log_key("answer_correct", [{"player": peer_id}, gain, {"q_explain": [q_confession, q_index]}])
	else:
		var consolation := _rand_points(_cfg_int("mitzvah_consolation", MITZVAH_CONSOLATION))
		if _card_active(peer_id, "all_fixed"):
			consolation = 0
		var split := _add_mitzvah_points(peer_id, consolation)
		_queue_narration("narr_answer_wrong_detail", [{"player": peer_id}, {"q_chosen": [q_confession, q_index, answer_index]}, {"q_answer": [q_confession, q_index]}, consolation])
		if employer_id != 0:
			_log_key("answer_wrong_contract", [{"player": peer_id}, consolation, int(split[0]), int(split[1]), {"q_answer": [q_confession, q_index]}, {"q_explain": [q_confession, q_index]}])
		else:
			_log_key("answer_wrong", [{"player": peer_id}, consolation, {"q_answer": [q_confession, q_index]}, {"q_explain": [q_confession, q_index]}])
	if study_joy != 0:
		_add_joy(peer_id, study_joy, "action_study")
		_log_key("post_landing_action", [{"player": peer_id}, {"action_choice": "study"}, {"tile": answered_tile}, 0, study_gain if answer_index == int(question["answer"]) else 0, study_joy])
	_after_action(peer_id)
	_broadcast_state()


func _apply_tithe(peer_id: int, pay: bool, amount: int, profit: int = 0, points_gain: int = TITHE_POINTS_GAIN, points_loss: int = TITHE_POINTS_LOSS) -> void:
	# Десятина — 10% чистой прибыли круга (v1.15). Прибыли не было —
	# десятина не взимается и очки не меняются.
	stats["tithe"] = int(stats["tithe"]) + 1
	stats["tithe_profit_total"] = int(stats.get("tithe_profit_total", 0)) + maxi(profit, 0)
	if amount <= 0:
		stats["tithe_none"] = int(stats.get("tithe_none", 0)) + 1
		_log_key("tithe_none", [{"player": peer_id}, profit])
		return
	if pay and int(players[peer_id]["money"]) > 0:
		var paid := mini(amount, int(players[peer_id]["money"]))
		stats["tithe_paid"] = int(stats.get("tithe_paid", 0)) + 1
		stats["tithe_amount_total"] = int(stats.get("tithe_amount_total", 0)) + paid
		_stat_p(peer_id, "tithe_paid_count", 1)
		_add_money(peer_id, -paid, "money_tithe_out")
		_add_points(peer_id, points_gain, "tithe")
		_add_joy(peer_id, 2, "tithe")  # v0.3 tithe_joy_gain
		players[peer_id]["pending_tithe_bonus"] = int(round(float(maxi(profit, 0)) * _cfg_float("tithe_next_lap_bonus", 0.05)))
		_log_key("tithe_paid", [{"player": peer_id}, profit, paid, points_gain])
		_queue_narration("narr_tithe_paid", [{"player": peer_id}, paid, points_gain])
	else:
		stats["tithe_skipped"] = int(stats.get("tithe_skipped", 0)) + 1
		_stat_p(peer_id, "tithe_skipped_count", 1)
		_add_points(peer_id, -points_loss, "tithe")
		_log_key("tithe_skipped", [{"player": peer_id}, profit, points_loss])
		_queue_narration("narr_tithe_skipped", [{"player": peer_id}, points_loss])


func _host_tithe(peer_id: int, pay: bool) -> void:
	if str(pending.get("kind", "")) != "tithe" or _pending_actor() != peer_id:
		return
	var amount := int(pending.get("amount", 0))
	var profit := int(pending.get("profit", int(players[peer_id].get("lap_net_profit", 0))))
	var next_tile := int(pending.get("next_tile", int(players[peer_id]["position"])))
	var pending_points_gain := int(pending.get("points_gain", TITHE_POINTS_GAIN))
	var pending_points_loss := int(pending.get("points_loss", TITHE_POINTS_LOSS))
	pending = {}
	_log_lap_override = clampi(int(players[peer_id].get("laps", 1)), 1, maxi(total_laps, 1))
	_apply_tithe(peer_id, pay, amount, profit, int(pending_points_gain), int(pending_points_loss))
	players[peer_id]["lap_net_profit"] = 0
	_expire_cards(peer_id)  # п.50/51: карточки завершённого круга сгорели
	_log_lap_override = 0
	if _maybe_lap_event(peer_id, next_tile):
		_broadcast_state()
		return
	_resolve_landing(peer_id, next_tile)
	_broadcast_state()


func _maybe_lap_event(peer_id: int, next_tile: int) -> bool:
	var lap := int(players[peer_id].get("laps", 0)) + 1
	if lap < 2:
		return false
	var data := LapEventManager.load_events()
	if randf() >= float(data.get("trigger_probability", 0.70)):
		return false
	var events: Array = data.get("events", [])
	if used_lap_event_ids.size() >= events.size():
		used_lap_event_ids.clear()
	var event := LapEventManager.pick_event(events, used_lap_event_ids, int(players[peer_id].get("money", 0)), int(players[peer_id].get("joy", 0)))
	if event.is_empty():
		return false
	used_lap_event_ids.append(str(event.get("id", "")))
	if (event.get("choice", {}) as Dictionary).is_empty():
		_apply_lap_event(peer_id, event, true)
		return false
	pending = {"kind": "lap_event", "actor": peer_id, "event": event, "next_tile": next_tile}
	return true


func _apply_lap_event(peer_id: int, event: Dictionary, accept: bool) -> void:
	var effects: Dictionary = event.get("effects", {})
	var choice: Dictionary = event.get("choice", {})
	if not choice.is_empty():
		effects = choice.get("accept" if accept else "decline", {}).get("effects", {})
	var result := LapEventManager.apply_effects(int(players[peer_id].get("money", 0)), int(players[peer_id].get("points", 0)), int(players[peer_id].get("joy", 0)), effects, _wisdom_cap(peer_id))
	players[peer_id]["money"] = int(result["money"])
	players[peer_id]["points"] = int(result["morality"])
	players[peer_id]["joy"] = int(result["joy"])
	_update_choice_queues()
	if not sim_fast:
		_logger().info("LAP_EVENT", "player=%d event=%s accept=%s dmoney=%+d dmorality=%+d djoy=%+d" % [peer_id, str(event.get("id", "")), str(accept), int(result["d_money"]), int(result["d_morality"]), int(result["d_joy"])])
	_log_key("lap_event", [{"player": peer_id}, _tr(str(event.get("text_key", event.get("id", "")))).split("\n")[0], int(result["d_money"]), int(result["d_morality"]), int(result["d_joy"])])


func _host_lap_event(peer_id: int, accept: bool) -> void:
	if str(pending.get("kind", "")) != "lap_event" or _pending_actor() != peer_id:
		return
	var event: Dictionary = pending.get("event", {})
	var next_tile := int(pending.get("next_tile", int(players[peer_id].get("position", 0))))
	pending = {}
	if lap_event_overlay != null:
		lap_event_overlay.visible = false
	_apply_lap_event(peer_id, event, accept)
	_resolve_landing(peer_id, next_tile)
	_broadcast_state()


func _on_lap_event_pressed(accept: bool) -> void:
	if test_run_active:
		return
	if lap_event_overlay != null:
		lap_event_overlay.visible = false
	if is_host:
		_host_lap_event(1, accept)
	else:
		request_lap_event.rpc_id(1, accept)


@rpc("any_peer", "reliable")
func request_lap_event(accept: bool) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_lap_event(multiplayer.get_remote_sender_id(), accept)


func _host_contract_employer(peer_id: int, employer_id: int) -> void:
	if str(pending.get("kind", "")) != "contract_employer" or _pending_actor() != peer_id:
		return
	var declined: Array = pending.get("declined", [])
	if employer_id != BANK_EMPLOYER:
		if employer_id == peer_id or not players.has(employer_id):
			return
		if str(players[employer_id].get("role", "")) != "businessman" or bool(players[employer_id].get("left", false)):
			return
		if employer_id in declined:
			return
	pending = {"kind": "contract_duration", "actor": peer_id, "employer": employer_id, "declined": declined}
	_broadcast_state()


func _host_contract_duration(peer_id: int, laps: int) -> void:
	if str(pending.get("kind", "")) != "contract_duration" or _pending_actor() != peer_id:
		return
	if laps < 1 or laps > 3:
		return
	var employer_id := int(pending.get("employer", BANK_EMPLOYER))
	var declined: Array = pending.get("declined", [])
	if employer_id > 0 and players.has(employer_id) and not bool(players[employer_id].get("is_bot", false)):
		# Работодатель-человек должен согласиться.
		pending = {"kind": "contract_consent", "actor": employer_id, "worker": peer_id, "employer": employer_id, "laps": laps, "declined": declined}
		_log_key("contract_offer", [{"player": peer_id}, {"player": employer_id}, laps])
		_broadcast_state()
	else:
		_finalize_contract(peer_id, employer_id, laps)
		_broadcast_state()


func _host_contract_consent(peer_id: int, accept: bool) -> void:
	if str(pending.get("kind", "")) != "contract_consent" or _pending_actor() != peer_id:
		return
	var worker := int(pending.get("worker", -1))
	var laps := int(pending.get("laps", 1))
	var declined: Array = pending.get("declined", [])
	if accept:
		_finalize_contract(worker, peer_id, laps)
	else:
		declined.append(peer_id)
		pending = {"kind": "contract_employer", "actor": worker, "declined": declined}
		_log_key("contract_declined", [{"player": peer_id}, {"player": worker}])
	_broadcast_state()


func _finalize_contract(worker: int, employer_id: int, laps: int) -> void:
	players[worker]["employer"] = employer_id
	players[worker]["contract_laps_left"] = laps
	players[worker]["contract_expires"] = false
	pending = {}
	stats["contracts"] = int(stats["contracts"]) + 1
	_stat_p(worker, "contracts_count", 1)
	_log_key("contract_signed", [{"player": worker}, {"employer": employer_id}, laps])
	_queue_narration("narr_contract_detail", [{"player": worker}, {"employer": employer_id}, laps])
	_maybe_present_skill_choice(worker)


func _trade_is_valid(proposer: int, recipient: int, give_tile: int, give_amount: int, get_tile: int, get_amount: int, cash: int) -> bool:
	if phase != "playing" or proposer == recipient:
		return false
	if not players.has(proposer) or not players.has(recipient):
		return false
	if bool(players[proposer].get("left", false)) or bool(players[recipient].get("left", false)):
		return false
	if give_amount < 0 or get_amount < 0 or (give_amount <= 0 and get_amount <= 0):
		return false
	if give_amount > 0:
		if give_tile < 0 or give_tile >= tiles.size() or str(tiles[give_tile].get("type", "")) != "enterprise":
			return false
		if _shares_of(proposer, give_tile) < give_amount:
			return false
	if get_amount > 0:
		if get_tile < 0 or get_tile >= tiles.size() or str(tiles[get_tile].get("type", "")) != "enterprise":
			return false
		if _shares_of(recipient, get_tile) < get_amount:
			return false
	if cash > 0 and int(players[proposer].get("money", 0)) < cash:
		return false
	if cash < 0 and int(players[recipient].get("money", 0)) < absi(cash):
		return false
	return true


func _trade_offer_by_id(offer_id: int) -> Dictionary:
	for offer in trade_offers:
		if int(offer.get("id", -1)) == offer_id:
			return offer
	return {}


func _remove_trade_offer(offer_id: int) -> void:
	for i in range(trade_offers.size() - 1, -1, -1):
		if int(trade_offers[i].get("id", -1)) == offer_id:
			trade_offers.remove_at(i)


func _host_propose_trade(proposer: int, recipient: int, give_tile: int, give_amount: int, get_tile: int, get_amount: int, cash: int) -> bool:
	# П.36: предложение асинхронное — не занимает pending и не блокирует
	# ход предлагающего. Одно исходящее предложение на игрока: новое
	# заменяет старое (старое отзывается с записью в журнале).
	if phase != "playing" or not _is_valid_turn(proposer):
		return false
	if not _trade_is_valid(proposer, recipient, give_tile, give_amount, get_tile, get_amount, cash):
		return false
	for offer in trade_offers.duplicate():
		if int(offer.get("proposer", -1)) == proposer:
			_remove_trade_offer(int(offer.get("id", -1)))
			_log_key("trade_withdrawn", [{"player": proposer}, {"player": int(offer.get("recipient", -1))}])
	trade_offer_counter += 1
	trade_offers.append({"id": trade_offer_counter, "proposer": proposer, "recipient": recipient,
		"give_tile": give_tile, "give_amount": give_amount,
		"get_tile": get_tile, "get_amount": get_amount, "cash": cash})
	_log_key("trade_offer", [{"player": proposer}, {"player": recipient}])
	_broadcast_state()
	return true


func _host_cancel_trade(peer_id: int, offer_id: int) -> void:
	var offer := _trade_offer_by_id(offer_id)
	if offer.is_empty() or int(offer.get("proposer", -1)) != peer_id:
		return
	_remove_trade_offer(offer_id)
	_log_key("trade_withdrawn", [{"player": peer_id}, {"player": int(offer.get("recipient", -1))}])
	_broadcast_state()


func _host_trade_response(peer_id: int, accept: bool, offer_id: int = -1) -> void:
	# Ответ получателя; offer_id=-1 — первое предложение этому игроку
	# (совместимость со старыми вызовами/тестами).
	var offer: Dictionary = {}
	if offer_id >= 0:
		offer = _trade_offer_by_id(offer_id)
	else:
		for candidate in trade_offers:
			if int(candidate.get("recipient", -1)) == peer_id:
				offer = candidate
				break
	if offer.is_empty() or int(offer.get("recipient", -1)) != peer_id:
		return
	var proposer := int(offer.get("proposer", -1))
	var give_tile := int(offer.get("give_tile", -1))
	var give_amount := int(offer.get("give_amount", 0))
	var get_tile := int(offer.get("get_tile", -1))
	var get_amount := int(offer.get("get_amount", 0))
	var cash := int(offer.get("cash", 0))
	_remove_trade_offer(int(offer.get("id", -1)))
	if not accept:
		_log_key("trade_declined", [{"player": peer_id}, {"player": proposer}])
		_broadcast_state()
		return
	if not _trade_is_valid(proposer, peer_id, give_tile, give_amount, get_tile, get_amount, cash):
		_log_key("trade_cancelled", [{"player": proposer}, {"player": peer_id}])
		_broadcast_state()
		return
	if give_amount > 0:
		_set_shares(proposer, give_tile, _shares_of(proposer, give_tile) - give_amount)
		_set_shares(peer_id, give_tile, _shares_of(peer_id, give_tile) + give_amount)
	if get_amount > 0:
		_set_shares(peer_id, get_tile, _shares_of(peer_id, get_tile) - get_amount)
		_set_shares(proposer, get_tile, _shares_of(proposer, get_tile) + get_amount)
	if cash != 0:
		_add_money(proposer, -cash, "money_trades_out" if cash > 0 else "money_trades_in")
		_add_money(peer_id, cash, "money_trades_in" if cash > 0 else "money_trades_out")
	stats["trades"] = int(stats["trades"]) + 1
	_stat_p(proposer, "trades_count", 1)
	_stat_p(peer_id, "trades_count", 1)
	for tile_index in [give_tile, get_tile]:
		if tile_index >= 0:
			var owner := _majority_owner(tile_index)
			if owner > 0:
				var majority: Dictionary = stats.get("majority", {})
				majority["%d:%d" % [owner, tile_index]] = true
				stats["majority"] = majority
	_log_key("trade_done", [{"player": proposer}, {"player": peer_id}, {"tile": give_tile}, {"tile": get_tile}, cash])
	_broadcast_state()


func _bot_trade_accepts(recipient: int, offer: Dictionary = {}) -> bool:
	# Бот оценивает обмен по номиналу акций с небольшой наценкой:
	# принимает, если получает не меньше 105% от отдаваемого, а если обмен
	# даёт ему контрольный пакет — от 95%.
	if offer.is_empty():
		for candidate in trade_offers:
			if int(candidate.get("recipient", -1)) == recipient:
				offer = candidate
				break
	if offer.is_empty():
		return false
	var give_amount := int(offer.get("give_amount", 0))
	var get_amount := int(offer.get("get_amount", 0))
	var cash := int(offer.get("cash", 0))
	var received := float(_share_money_value(int(offer.get("give_tile", -1)), give_amount) + cash)
	var given := float(_share_money_value(int(offer.get("get_tile", -1)), get_amount))
	var get_tile := int(offer.get("get_tile", -1))
	var gives_majority := false
	if get_tile >= 0 and get_amount > 0:
		var proposer := int(offer.get("proposer", -1))
		gives_majority = (_shares_of(proposer, get_tile) + get_amount) * 2 > int(tiles[get_tile].get("value", 0))
	var give_tile := int(offer.get("give_tile", -1))
	var recipient_majority := give_tile >= 0 and give_amount > 0 and (_shares_of(recipient, give_tile) + give_amount) * 2 > int(tiles[give_tile].get("value", 0))
	return BotAI.trade_accepts(received, given, recipient_majority, gives_majority)


func _host_donate(peer_id: int, cash: int, tile_index: int, share_amount: int) -> bool:
	# Пожертвование (цдака): деньги и/или акции превращаются в очки
	# заповедей. Акции возвращаются в свободный пул предприятия.
	# Очки за пожертвование НЕ делятся по контракту. Дар разрешён и в
	# обычной фазе выбора Бизнес/Учёба/Удовольствие: pending сохраняется.
	var pending_ok := pending.is_empty() or (str(pending.get("kind", "")) == "action" and int(pending.get("actor", -1)) == peer_id)
	if not _is_valid_turn(peer_id) or not pending_ok:
		return false
	if cash < 0 or share_amount < 0 or (cash <= 0 and share_amount <= 0):
		return false
	if int(players[peer_id].get("laps", 0)) >= maxi(total_laps - 1, 0):
		return false  # v4.0: на последнем круге пожертвования запрещены
	if int(players[peer_id].get("money", 0)) <= 0 or cash > int(players[peer_id].get("money", 0)):
		if not sim_fast:
			_logger().info("DECISION", "player=%d action=donate blocked reason=negative_balance cash=%d money=%d" % [peer_id, cash, int(players[peer_id].get("money", 0))])
		return false
	var share_value := 0
	if share_amount > 0:
		if tile_index < 0 or tile_index >= tiles.size() or str(tiles[tile_index].get("type", "")) != "enterprise":
			return false
		if _shares_of(peer_id, tile_index) < share_amount:
			return false
		share_value = _share_money_value(tile_index, share_amount)
	if not sim_fast:
		_logger().debug("DECISION", "player=%d action=donate amount=%d reason=%s" % [peer_id, cash + share_value, "high_cash_reserve" if int(players[peer_id].get("money", 0)) > 1200 else "wisdom_gain"])
	var total_value := cash + share_value
	if int(players[peer_id].get("donation_lap_value", 0)) >= 2000:
		if not sim_fast:
			_logger().info("DECISION", "player=%d action=donate blocked reason=duplicate_donate_lap lap_value=%d" % [peer_id, int(players[peer_id].get("donation_lap_value", 0))])
		return false  # v0.3: one moral unit per lap (anti-arbitrage vs scoring)
	var points_value := total_value
	var points_gain := 2 if total_value >= 2000 else 0
	if _card_active(peer_id, "generous_hand"):
		points_gain += 2
	if points_gain <= 0:
		return false
	_add_money(peer_id, -cash, "money_donations_out")
	if share_amount > 0:
		_set_shares(peer_id, tile_index, _shares_of(peer_id, tile_index) - share_amount)
	_add_points(peer_id, points_gain, "donations")
	_add_joy(peer_id, 3, "mitzvah")  # v0.3 moral joy_gain
	players[peer_id]["donation_lap_value"] = int(players[peer_id].get("donation_lap_value", 0)) + points_value
	stats["donations"] = int(stats.get("donations", 0)) + 1
	stats["donation_value"] = int(stats.get("donation_value", 0)) + total_value
	stats["donation_points"] = int(stats.get("donation_points", 0)) + points_gain
	_stat_p(peer_id, "donations_count", 1)
	_stat_p(peer_id, "donations_value", total_value)
	var parts: Array = []
	if cash > 0:
		parts.append(["cash", cash])
	if share_amount > 0:
		parts.append(["shares", tile_index, share_amount, share_value])
	_log_key("donation", [{"player": peer_id}, {"donation_parts": parts}, points_gain])
	_queue_narration("narr_donate_detail", [{"player": peer_id}, cash + share_value, points_gain])
	_after_action(peer_id)
	_broadcast_state()
	return true


func _host_contract_end_offer(proposer: int, worker: int) -> bool:
	if not _is_valid_turn(proposer) or not pending.is_empty() or not players.has(worker):
		return false
	var employer_id := int(players[worker].get("employer", 0))
	if employer_id == 0 or (proposer != worker and proposer != employer_id):
		return false
	if employer_id == BANK_EMPLOYER:
		players[worker]["employer"] = 0
		players[worker]["contract_laps_left"] = 0
		players[worker]["contract_expires"] = false
		_log_key("contract_ended_mutual", [{"player": worker}, {"employer": employer_id}])
		_broadcast_state()
		return true
	var other := employer_id if proposer == worker else worker
	if bool(players[other].get("left", false)):
		return false
	players[worker]["mutual_offer_lap"] = int(players[worker].get("laps", 0))
	pending = {"kind": "contract_end_offer", "actor": other, "worker": worker, "employer": employer_id, "proposer": proposer}
	_log_key("contract_end_offer", [{"player": proposer}, {"player": worker}, {"player": employer_id}])
	_broadcast_state()
	return true


func _host_contract_end_response(peer_id: int, accept: bool) -> void:
	if str(pending.get("kind", "")) != "contract_end_offer" or _pending_actor() != peer_id:
		return
	var worker := int(pending.get("worker", -1))
	var employer_id := int(pending.get("employer", 0))
	pending = {}
	if accept and players.has(worker) and int(players[worker].get("employer", 0)) == employer_id:
		players[worker]["employer"] = 0
		players[worker]["contract_laps_left"] = 0
		players[worker]["contract_expires"] = false
		_log_key("contract_ended_mutual", [{"player": worker}, {"employer": employer_id}])
		_queue_narration("narr_contract_ended", [{"player": worker}])
	else:
		_log_key("contract_end_declined", [{"player": peer_id}, {"player": worker}])
	_broadcast_state()


func _bot_accepts_contract_end(actor: int) -> bool:
	var worker := int(pending.get("worker", -1))
	if not players.has(worker):
		return false
	return BotAI.accepts_contract_end(actor == worker, int(players[worker].get("money", 0)), int(players[worker].get("contract_laps_left", 0)))


func _host_break_contract(peer_id: int) -> void:
	if not _is_valid_turn(peer_id) or has_rolled or not pending.is_empty():
		return
	var employer_id := int(players[peer_id].get("employer", 0))
	if employer_id == 0 or int(players[peer_id]["money"]) <= CONTRACT_PENALTY:
		return
	var penalty := _rand_int_range(_cfg_int("contract_penalty_min", 60), _cfg_int("contract_penalty_max", 100), _cfg_int("contract_penalty", CONTRACT_PENALTY))
	_add_money(peer_id, -penalty, "money_losses_out")
	if employer_id > 0 and players.has(employer_id):
		_add_money(employer_id, penalty, "money_events_in")
	elif employer_id == BANK_EMPLOYER:
		_banker_commission(peer_id, penalty, "contract_penalty")
	players[peer_id]["employer"] = 0
	players[peer_id]["contract_laps_left"] = 0
	players[peer_id]["contract_expires"] = false
	_log_key("contract_broken", [{"player": peer_id}, penalty, {"employer": employer_id}])
	_maybe_present_skill_choice(peer_id)
	_broadcast_state()


func _revalue_enterprises(lap: int) -> void:
	# Переоценка рынка в конце круга: одни предприятия растут, другие
	# падают, общая стоимость всех 20 предприятий не меняется (нулевая
	# сумма). Делается переводами стоимости между предприятиями, поэтому
	# сумма сохраняется точно. Изменение каждого — не больше ±20% за круг,
	# стоимость в пределах v0.3 8000..36000.
	var indices: Array = []
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise":
			indices.append(i)
	if indices.size() < 2:
		return
	var start_values := {}
	var total_before := 0
	for i in indices:
		start_values[i] = _enterprise_value(i)
		total_before += int(start_values[i])
		if not enterprise_values.has(str(i)):
			enterprise_values[str(i)] = int(start_values[i])
	var transfers := 0
	var attempts := 0
	while transfers < 12 and attempts < 300:
		attempts += 1
		var donor := int(indices[randi_range(0, indices.size() - 1)])
		var recipient := int(indices[randi_range(0, indices.size() - 1)])
		if donor == recipient:
			continue
		var amount := int(round(float(int(start_values[donor])) * randf_range(0.02, 0.08) / 10.0)) * 10
		amount = maxi(amount, 10)
		var donor_new := _enterprise_value(donor) - amount
		var recipient_new := _enterprise_value(recipient) + amount
		if donor_new < 8000 or recipient_new > 36000:
			continue
		if float(donor_new) < float(int(start_values[donor])) * (1.0 - _cfg_float("revaluation_max_pct", REVALUATION_MAX_PCT)):
			continue
		if float(recipient_new) > float(int(start_values[recipient])) * (1.0 + _cfg_float("revaluation_max_pct", REVALUATION_MAX_PCT)):
			continue
		enterprise_values[str(donor)] = donor_new
		enterprise_values[str(recipient)] = recipient_new
		transfers += 1
	enterprise_changes.clear()
	var changes: Array = []
	var abs_change := 0
	for i in indices:
		var old_value := int(start_values[i])
		var new_value := _enterprise_value(i)
		var pct := int(round(100.0 * float(new_value - old_value) / float(maxi(old_value, 1))))
		enterprise_changes[str(i)] = pct
		var ent_stats := _stat_enterprise(i)
		var price_history: Array = ent_stats.get("price_history", [old_value])
		price_history.append(new_value)
		ent_stats["price_history"] = price_history
		(game_stats["enterprises"] as Dictionary)[str(i)] = ent_stats
		abs_change += absi(new_value - old_value)
		if pct != 0:
			changes.append({"index": i, "pct": pct, "value": new_value, "old": old_value, "delta": new_value - old_value})
	stats["revaluations"] = int(stats["revaluations"]) + 1
	stats["market_abs_change"] = int(stats["market_abs_change"]) + abs_change
	changes.sort_custom(func(a, b): return int(a["pct"]) > int(b["pct"]))
	# Полный список изменений в журнале круга (v1.10): каждое изменившееся
	# предприятие — старая цена -> новая, сумма и процент; журнал страницы
	# круга прокручивается, поэтому список не обрезаем до топ-3.
	var change_args: Array = []
	for entry in changes:
		change_args.append([int(entry["index"]), int(entry["old"]), int(entry["value"]), int(entry["delta"]), int(entry["pct"])])
	var unchanged := indices.size() - changes.size()
	_log_lap_override = clampi(lap, 1, maxi(total_laps, 1))
	_log_key("revaluation", [lap, total_before, {"reval_changes": change_args, "unchanged": unchanged}])
	_queue_narration("narr_revaluation", [lap])
	_log_lap_override = 0


func _maybe_revalue_market() -> void:
	# Рынок переоценивается, когда все активные игроки завершили очередной
	# круг. Дивиденды следующего круга считаются уже от новых цен.
	if phase != "playing":
		return
	var min_laps := 9999
	for peer_id in player_order:
		if players.has(peer_id) and not bool(players[peer_id].get("left", false)):
			min_laps = mini(min_laps, int(players[peer_id].get("laps", 0)))
	if min_laps == 9999:
		return
	while last_revalued_lap < mini(min_laps, total_laps):
		last_revalued_lap += 1
		_revalue_enterprises(last_revalued_lap)


func _host_end_turn(peer_id: int) -> void:
	if not _is_valid_turn(peer_id) or not has_rolled or not pending.is_empty():
		return
	if _maybe_present_skill_choice(peer_id):
		_broadcast_state()
		return
	# Контракт, срок которого истёк на этом круге, завершается сейчас.
	if bool(players[peer_id].get("contract_expires", false)):
		players[peer_id]["employer"] = 0
		players[peer_id]["contract_laps_left"] = 0
		players[peer_id]["contract_expires"] = false
		_log_lap_override = clampi(int(players[peer_id].get("laps", 1)), 1, maxi(total_laps, 1))
		_log_key("contract_finished", [{"player": peer_id}])
		_log_lap_override = 0
		_after_action(peer_id)
	_finalize_turn_card()
	var wrapped := _advance_turn()
	has_rolled = false
	# Тюрьма: игроки с флагом пропуска пропускают свой ход.
	var skip_guard := 0
	while phase == "playing" and skip_guard < player_order.size() * 2:
		skip_guard += 1
		var next_id := _current_player_id()
		if next_id <= 0 or not players.has(next_id) or not bool(players[next_id].get("skip_next", false)):
			break
		if wrapped and _any_player_finished_laps():
			break
		players[next_id]["skip_next"] = false
		_start_turn_card(next_id)
		_log_key("skip_turn_prison", [{"player": next_id}])
		_finalize_turn_card()
		if _advance_turn():
			wrapped = true
	_maybe_revalue_market()
	if wrapped and _any_player_finished_laps():
		_finish_game()
	elif phase == "playing":
		_log_key("now_turn", [{"player": _current_player_id()}])
		_queue_narration("narr_turn", [{"player": _current_player_id()}])
		_start_turn_card(_current_player_id())
		_maybe_present_skill_choice(_current_player_id())
	_broadcast_state()


func _any_player_finished_laps() -> bool:
	for peer_id in player_order:
		if players.has(peer_id) and int(players[peer_id].get("laps", 0)) >= total_laps:
			return true
	return false


func _advance_turn() -> bool:
	# Возвращает true, если ход вернулся к первому игроку (конец раунда).
	if player_order.is_empty():
		return false
	for step in player_order.size():
		current_index += 1
		var wrapped := false
		if current_index >= player_order.size():
			current_index = 0
			wrapped = true
		var next_id := int(player_order[current_index])
		if players.has(next_id) and not bool(players[next_id].get("left", false)):
			return wrapped
	return true


func _finish_game() -> void:
	_logger().log_info("match finished", "GAME")
	_logger().end_match_log()
	_finalize_turn_card()
	var test_was_active := test_run_active
	test_run_active = false
	test_run_generation += 1
	phase = "finished"
	pending = {}
	for offer in trade_offers:
		_log_key("trade_expired", [{"player": int(offer.get("proposer", -1))}, {"player": int(offer.get("recipient", -1))}])
	trade_offers.clear()
	standings = []
	for peer_id in player_order:
		if not players.has(peer_id):
			continue
		standings.append({
			"id": int(peer_id),
			"name": _player_name(int(peer_id)),
			"role": str(players[peer_id].get("role", "sage")),
			"confession": _confession_of(int(peer_id)),
			"money": int(players[peer_id].get("money", 0)),
			"shares": _share_value(int(peer_id)),
			"profile_id": str(players[peer_id].get("profile_id", "")),
			"assets": _assets_of(int(peer_id)).duplicate(true),
			"asset_income": _asset_income_of(int(peer_id)),
			"asset_value": _asset_value_of(int(peer_id)),
			"points": int(players[peer_id].get("points", 0)),
			"skills": _skills_of(int(peer_id)),
			"professions": _professions_of(int(peer_id)),
			"skill_levels": _ability_levels(int(peer_id)) if str(players[peer_id].get("role", "")) != "businessman" else {},
			"profession_levels": _ability_levels(int(peer_id)) if str(players[peer_id].get("role", "")) == "businessman" else {},
			"is_bot": bool(players[peer_id].get("is_bot", false)),
			"tiebreak": _tiebreak_value(int(peer_id)),
			"joy": int(players[peer_id].get("joy", 0)),
			"score": ConceptRules.final_score(_tiebreak_value(int(peer_id)), int(players[peer_id].get("points", 0)), int(players[peer_id].get("joy", 0))),
		})
	# v0.3 scoring: capital/1000 + morality*2.2 + joy*1.2.
	standings.sort_custom(func(a, b):
		if not is_equal_approx(float(a["score"]), float(b["score"])):
			return float(a["score"]) > float(b["score"])
		return int(a["points"]) > int(b["points"]))
	if not standings.is_empty():
		_log_key("game_over_winner", [{"player": int(standings[0]["id"])}, int(standings[0]["points"])])
		_queue_narration("narr_winner", [{"player": int(standings[0]["id"])}, int(standings[0]["points"])], true)
	if test_was_active:
		_log_key("test_finished_with_game")


# ------------------------------------------------------------------ кнопки и RPC-запросы

func _on_roll_pressed() -> void:
	_interrupt_narration_for_local_action()
	if test_run_active:
		return
	if is_host:
		_host_roll(1)
	else:
		request_roll.rpc_id(1)


func _on_end_turn_pressed() -> void:
	if test_run_active:
		return
	_resume_narration_after_turn()
	if is_host:
		_host_end_turn(1)
	else:
		request_end_turn.rpc_id(1)


func _on_action_choice_pressed(choice: String) -> void:
	if not sim_fast:
		_logger().debug("DECISION", "player=%d choice=%s pending=%s" % [_my_id(), choice, str(pending.get("kind", ""))])
	_interrupt_narration_for_local_action()
	if test_run_active:
		return
	if is_host:
		_host_choose_action(1, choice)
	else:
		request_action.rpc_id(1, choice)


func _on_action_roll_pressed() -> void:
	_interrupt_narration_for_local_action()
	if test_run_active:
		return
	if is_host:
		_host_action_roll(1)
	else:
		request_action_roll.rpc_id(1)


func _on_answer_pressed(answer_index: int) -> void:
	# v4.1 п.9: сначала показать правильный ответ и объяснение на месте;
	# хосту ответ уходит только по кнопке «Понятно, дальше».
	_interrupt_narration_for_local_action()
	if test_run_active:
		return
	_question_pending_answer = answer_index
	var localised_question := _question_localised(str(pending.get("confession", "judaism")), int(pending.get("q_index", -1)), language)
	var options: Array = localised_question.get("options", [])
	var correct := int(localised_question.get("answer", -1))
	var correct_text := str(options[correct]) if correct >= 0 and correct < options.size() else ""
	var explain := str(localised_question.get("explain", ""))
	if question_result_label != null:
		var head := _tr("question_correct") % correct_text if answer_index == correct else _tr("question_wrong") % correct_text
		question_result_label.text = _bidi(head + ("\n" + explain if explain != "" else ""))
		question_result_label.visible = true
	for i in question_options_box.get_child_count():
		var button := question_options_box.get_child(i) as Button
		if button != null:
			button.disabled = true
			if i == correct:
				button.text = "✓ " + button.text
			elif i == answer_index:
				button.text = "✗ " + button.text
	if question_continue_button != null:
		question_continue_button.visible = true


func _on_question_continue_pressed() -> void:
	if _question_pending_answer < 0:
		return
	var answer_index := _question_pending_answer
	_question_pending_answer = -1
	question_overlay.visible = false
	if test_run_active:
		return
	if is_host:
		_host_answer(1, answer_index)
	else:
		request_answer.rpc_id(1, answer_index)


func _on_tithe_pressed(pay: bool) -> void:
	_interrupt_narration_for_local_action()
	if test_run_active:
		return
	if is_host:
		_host_tithe(1, pay)
	else:
		request_tithe.rpc_id(1, pay)


func _on_contract_employer_pressed(employer_id: int) -> void:
	if test_run_active:
		return
	if is_host:
		_host_contract_employer(1, employer_id)
	else:
		request_contract_employer.rpc_id(1, employer_id)


func _on_contract_duration_pressed(laps: int) -> void:
	if test_run_active:
		return
	if is_host:
		_host_contract_duration(1, laps)
	else:
		request_contract_duration.rpc_id(1, laps)


func _on_contract_consent_pressed(accept: bool) -> void:
	if test_run_active:
		return
	if is_host:
		_host_contract_consent(1, accept)
	else:
		request_contract_consent.rpc_id(1, accept)


func _on_trial_pressed(withstand: bool) -> void:
	_interrupt_narration_for_local_action()
	if test_run_active:
		return
	if is_host:
		_host_trial(1, withstand)
	else:
		request_trial.rpc_id(1, withstand)


func _on_skill_choice_pressed(skill: String) -> void:
	_on_ability_pressed("acquire", skill, "")


func _on_contract_end_offer_pressed(worker: int) -> void:
	if test_run_active:
		return
	if is_host:
		_host_contract_end_offer(1, worker)
	else:
		request_contract_end_offer.rpc_id(1, worker)


func _on_contract_end_response_pressed(accept: bool) -> void:
	if test_run_active:
		return
	if is_host:
		_host_contract_end_response(1, accept)
	else:
		request_contract_end_response.rpc_id(1, accept)


func _on_event_ack_pressed() -> void:
	_interrupt_narration_for_local_action()
	if test_run_active:
		return
	if is_host:
		_host_ack_event(1)
	else:
		request_ack_event.rpc_id(1)


func _on_break_contract_pressed() -> void:
	if test_run_active:
		return
	if is_host:
		_host_break_contract(1)
	else:
		request_break_contract.rpc_id(1)


@rpc("any_peer", "reliable")
func request_roll() -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_roll(multiplayer.get_remote_sender_id())


@rpc("any_peer", "reliable")
func request_end_turn() -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_end_turn(multiplayer.get_remote_sender_id())


@rpc("any_peer", "reliable")
func request_buy_counter(accept: bool) -> void:
	if multiplayer.is_server():
		_host_buy_counter_response(multiplayer.get_remote_sender_id(), accept)


@rpc("any_peer", "reliable")
func request_buy_shares(percent: int) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_buy_shares(multiplayer.get_remote_sender_id(), percent)


@rpc("any_peer", "reliable")
func request_action(choice: String) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_choose_action(multiplayer.get_remote_sender_id(), choice)


@rpc("any_peer", "reliable")
func request_action_roll() -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_action_roll(multiplayer.get_remote_sender_id())


@rpc("any_peer", "reliable")
func request_answer(answer_index: int) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_answer(multiplayer.get_remote_sender_id(), answer_index)


@rpc("any_peer", "reliable")
func request_tithe(pay: bool) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_tithe(multiplayer.get_remote_sender_id(), pay)


@rpc("any_peer", "reliable")
func request_contract_employer(employer_id: int) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_contract_employer(multiplayer.get_remote_sender_id(), employer_id)


@rpc("any_peer", "reliable")
func request_contract_duration(laps: int) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_contract_duration(multiplayer.get_remote_sender_id(), laps)


@rpc("any_peer", "reliable")
func request_contract_consent(accept: bool) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_contract_consent(multiplayer.get_remote_sender_id(), accept)


@rpc("any_peer", "reliable")
func request_trade(recipient: int, give_tile: int, give_amount: int, get_tile: int, get_amount: int, cash: int) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_propose_trade(multiplayer.get_remote_sender_id(), recipient, give_tile, give_amount, get_tile, get_amount, cash)


@rpc("any_peer", "reliable")
func request_trade_response(accept: bool, offer_id: int = -1) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_trade_response(multiplayer.get_remote_sender_id(), accept, offer_id)


@rpc("any_peer", "reliable")
func request_trade_cancel(offer_id: int) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_cancel_trade(multiplayer.get_remote_sender_id(), offer_id)


@rpc("any_peer", "reliable")
func request_trial(withstand: bool) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_trial(multiplayer.get_remote_sender_id(), withstand)


@rpc("any_peer", "reliable")
func request_skill(skill: String) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_choose_skill(multiplayer.get_remote_sender_id(), skill)


@rpc("any_peer", "reliable")
func request_ability(action: String, ability: String, replace_ability: String) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_ability(multiplayer.get_remote_sender_id(), action, ability, replace_ability)


@rpc("any_peer", "reliable")
func request_contract_end_offer(worker: int) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_contract_end_offer(multiplayer.get_remote_sender_id(), worker)


@rpc("any_peer", "reliable")
func request_contract_end_response(accept: bool) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_contract_end_response(multiplayer.get_remote_sender_id(), accept)


@rpc("any_peer", "reliable")
func request_ack_event() -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_ack_event(multiplayer.get_remote_sender_id())


@rpc("any_peer", "reliable")
func request_donate(cash: int, tile_index: int, share_amount: int) -> void:
	if is_host and not test_run_active:
		_host_donate(multiplayer.get_remote_sender_id(), cash, tile_index, share_amount)


@rpc("any_peer", "reliable")
func request_consultation() -> void:
	if is_host and not test_run_active:
		var sender := multiplayer.get_remote_sender_id()
		var approved := _host_use_consultation(sender)
		var lap := int(players[sender].get("laps", 0)) if players.has(sender) else -1
		consultation_result.rpc_id(sender, approved, lap)


@rpc("any_peer", "reliable")
func request_buy_card(card_id: String) -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_buy_card(multiplayer.get_remote_sender_id(), card_id)


@rpc("any_peer", "reliable")
func request_break_contract() -> void:
	if multiplayer.is_server() and not is_bot_game and not test_run_active:
		_host_break_contract(multiplayer.get_remote_sender_id())


# ------------------------------------------------------------------ тест: случайный круг

func _can_start_test_run() -> bool:
	return phase == "playing" and not test_run_active and (is_bot_game or is_host) and not player_order.is_empty()


func _on_test_run_pressed(target_laps: int = 0) -> void:
	if target_laps <= 0:
		target_laps = clampi(test_selected_laps, 1, 100)
	_logger().info("UI", "test run pressed laps=%d visual=%s dev=%s" % [target_laps, str(test_visualization_enabled), str(is_developer_mode())])
	if not is_developer_mode():
		return
	if _can_start_test_run():
		_start_test_run(true, target_laps)


func _on_test_stop_pressed() -> void:
	# Внутренние вызовы (конец игры/симуляции) не блокируем: стоп безопасен.
	sim_stop_requested = true
	if test_run_active and (is_bot_game or is_host):
		_finish_test_run("test_stopped_manual", [])


func _start_test_run(run_async: bool, target_laps: int = 1) -> void:
	# Случайно доигрывает за всех игроков, пока каждый (не отключившийся)
	# не завершит целый круг с момента нажатия. Если кнопка нажата посреди
	# выбора (вопрос/десятина/контракт), этот выбор тоже делается случайно.
	if not _can_start_test_run():
		return
	test_run_start_laps.clear()
	test_run_included.clear()
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		if players.has(peer_id) and not bool(players[peer_id].get("left", false)):
			test_run_start_laps[peer_id] = int(players[peer_id].get("laps", 0))
			test_run_included[peer_id] = true
	if test_run_included.is_empty():
		return
	test_run_active = true
	sim_stop_requested = false
	test_run_target_laps = maxi(target_laps, 1)
	test_run_steps = 0
	test_run_generation += 1
	bot_generation += 1
	bot_turn_running = false
	_move_test_row_to_board()
	_hide_blocking_overlays(true)  # явный старт теста пользователем
	_log_key("test_started", [test_run_target_laps])
	_queue_narration("narr_test_start", [], true, true)
	_broadcast_state()
	if run_async:
		_run_test_driver(test_run_generation)


func _run_test_driver(generation: int) -> void:
	while test_run_active and generation == test_run_generation and phase == "playing":
		if test_visualization_enabled:
			await get_tree().create_timer(TEST_RUN_STEP_DELAY).timeout
			if not test_run_active or generation != test_run_generation or phase != "playing":
				break
			if _test_run_step_and_check():
				break
		else:
			# Fast run: time-sliced batches (~250 ms), then yield a
			# frame so the UI and Stop stay responsive.
			var finished := false
			var slice_start := Time.get_ticks_msec()
			while Time.get_ticks_msec() - slice_start < 250:
				if sim_stop_requested or not test_run_active or generation != test_run_generation or phase != "playing":
					finished = true
					break
				if _test_run_step_and_check():
					finished = true
					break
			if finished:
				break
			await get_tree().process_frame


func _test_run_all_done() -> bool:
	for peer_id in test_run_included.keys():
		if players.has(peer_id) and not bool(players[peer_id].get("left", false)):
			if int(players[peer_id].get("laps", 0)) - int(test_run_start_laps.get(peer_id, 0)) < test_run_target_laps:
				return false
	return true


func _test_run_step_and_check() -> bool:
	# Один случайный шаг + проверка завершения. True, если прогон окончен.
	if not test_run_active:
		return true
	if phase != "playing":
		test_run_active = false
		test_run_generation += 1
		return true
	_perform_random_step()
	test_run_steps += 1
	if phase != "playing":
		return true  # _finish_game уже остановил тест и записал это в журнал
	if _test_run_all_done() and pending.is_empty() and not has_rolled:
		_finish_test_run("test_completed", [test_run_target_laps])
		return true
	if test_run_steps >= TEST_RUN_MAX_STEPS:
		_finish_test_run("test_stopped_limit", [TEST_RUN_MAX_STEPS])
		return true
	return false


func _finish_test_run(message_key: String, message_args: Array = []) -> void:
	if not test_run_active:
		return
	test_run_active = false
	test_run_generation += 1
	# Никакое полноэкранное окно не должно остаться поверх поля после теста:
	# клетки обязаны нажиматься сразу. Если тест остановили посреди вопроса
	# игроку, вопрос не всплывает сам — его можно открыть кнопкой в центре.
	_hide_blocking_overlays()
	if str(pending.get("kind", "")) == "question":
		shown_question_key = str(pending.get("key", ""))
	_log_key(message_key, message_args)
	_queue_narration("narr_test_stop", [], true, true)
	_broadcast_state()


func _perform_random_step() -> void:
	# Одно случайное, но допустимое действие за игрока, чьё сейчас решение.
	# Случайность только в выборе; правила — те же host-функции.
	if phase != "playing":
		return
	var actor := _pending_actor()
	if actor <= 0 or not players.has(actor):
		actor = _current_player_id()
	if actor <= 0 or not players.has(actor):
		return
	for offer in trade_offers:
		var recipient := int(offer.get("recipient", -1))
		if recipient > 0 and players.has(recipient) and not bool(players[recipient].get("left", false)):
			_host_trade_response(recipient, randi_range(0, 1) == 0, int(offer.get("id", -1)))
			return
	var kind := str(pending.get("kind", ""))
	if kind == "" and bool(players[actor].get("left", false)):
		# Отключившийся игрок не должен вешать прогон.
		has_rolled = false
		_advance_turn()
		_log_key("disconnected_skip_turn", [{"player": actor}])
		_broadcast_state()
		return
	match kind:
		"buy_shares":
			var buy_max := _buy_max_percent(actor, int(pending.get("tile", -1)))
			_host_buy_shares(actor, 0 if randf() < 0.4 else randi_range(0, buy_max))
		"buy_counter":
			_host_buy_counter_response(actor, randi_range(0, 1) == 0)
		"action":
			var test_tile := int(pending.get("tile", 0))
			var test_availability := ConceptRules.action_availability(str(tiles[test_tile].get("type", "")), int(players[actor].get("joy", 0)))
			var test_choices: Array = []
			for test_choice in ["business", "study", "relax"]:
				if bool(test_availability.get(test_choice, false)):
					test_choices.append(test_choice)
			if test_choices.is_empty():
				pending = {}
				_after_action(actor)
			else:
				_host_choose_action(actor, str(test_choices[randi_range(0, test_choices.size() - 1)]))
		"action_roll":
			_host_action_roll(actor)
		"question":
			var options: Array = pending.get("options", [])
			_host_answer(actor, randi_range(0, maxi(options.size() - 1, 0)))
		"tithe":
			var amount := int(pending.get("amount", 0))
			_host_tithe(actor, amount > 0 and randi_range(0, 1) == 0)
		"contract_employer":
			var declined: Array = pending.get("declined", [])
			var choices: Array = [BANK_EMPLOYER]
			for peer_id_variant in player_order:
				var peer_id := int(peer_id_variant)
				if peer_id == actor or not players.has(peer_id) or peer_id in declined:
					continue
				if str(players[peer_id].get("role", "")) == "businessman" and not bool(players[peer_id].get("left", false)):
					choices.append(peer_id)
			_host_contract_employer(actor, int(choices[randi_range(0, choices.size() - 1)]))
		"contract_duration":
			_host_contract_duration(actor, randi_range(1, 3))
		"contract_consent":
			_host_contract_consent(actor, randi_range(0, 1) == 0)
		"contract_end_offer":
			_host_contract_end_response(actor, randi_range(0, 1) == 0)
		"event_notice":
			_host_ack_event(actor)
		"lap_event":
			_host_lap_event(actor, randi_range(0, 1) == 0)
		"trial":
			_host_trial(actor, randi_range(0, 1) == 0)
		"":
			if actor != _current_player_id():
				return
			if randf() < 0.35 and _bot_maybe_ability(actor):
				pass
			elif randf() < 0.10 and _random_donate(actor):
				pass
			elif not has_rolled:
				if int(players[actor].get("employer", 0)) != 0 and int(players[actor].get("money", 0)) > CONTRACT_PENALTY and randf() < 0.25:
					_host_break_contract(actor)
				elif randf() < 0.08 and _random_trade_proposal(actor):
					pass
				else:
					_host_roll(actor)
			else:
				_host_end_turn(actor)


func _random_donate(actor: int) -> bool:
	# Случайное допустимое пожертвование для тестового прогона.
	var money := int(players[actor].get("money", 0))
	if money <= 0:
		return false
	var share_tiles: Array = []
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise" and _shares_of(actor, i) >= 5000:
			share_tiles.append(i)
	if not share_tiles.is_empty() and randi_range(0, 1) == 0:
		var tile_index := int(share_tiles[randi_range(0, share_tiles.size() - 1)])
		return _host_donate(actor, 0, tile_index, mini(5000 * randi_range(1, 4), _shares_of(actor, tile_index)))
	if money > 22000:
		return _host_donate(actor, 2000, -1, 0)
	return false


func _random_trade_proposal(actor: int) -> bool:
	# Случайное допустимое предложение обмена (для тестового прогона).
	var others: Array = []
	for peer_id_variant in player_order:
		var peer_id := int(peer_id_variant)
		if peer_id != actor and players.has(peer_id) and not bool(players[peer_id].get("left", false)):
			others.append(peer_id)
	if others.is_empty():
		return false
	var recipient := int(others[randi_range(0, others.size() - 1)])
	var my_tiles: Array = []
	var their_tiles: Array = []
	for i in tiles.size():
		if str(tiles[i].get("type", "")) != "enterprise":
			continue
		if _shares_of(actor, i) >= 50:
			my_tiles.append(i)
		if _shares_of(recipient, i) >= 50:
			their_tiles.append(i)
	if my_tiles.is_empty() and their_tiles.is_empty():
		return false
	var give_tile := int(my_tiles[randi_range(0, my_tiles.size() - 1)]) if not my_tiles.is_empty() else -1
	var get_tile := int(their_tiles[randi_range(0, their_tiles.size() - 1)]) if not their_tiles.is_empty() else -1
	var give_amount := 50 if give_tile >= 0 else 0
	var get_amount := 50 if get_tile >= 0 else 0
	var cash := clampi(_share_money_value(get_tile, get_amount) - _share_money_value(give_tile, give_amount) + randi_range(-1, 1) * 50, -500, 500)
	if cash > 0:
		cash = mini(cash, int(players[actor].get("money", 0)))
	elif cash < 0:
		cash = -mini(absi(cash), int(players[recipient].get("money", 0)))
	if not _trade_is_valid(actor, recipient, give_tile, give_amount, get_tile, get_amount, cash):
		return false
	_host_propose_trade(actor, recipient, give_tile, give_amount, get_tile, get_amount, cash)
	return not trade_offers.is_empty()


func _bot_maybe_donate(actor: int) -> bool:
	# Бот превращает капитал в очки пожертвованием: в конце партии —
	# почти всё, раньше — только излишки и ради порога навыка. Победа
	# считается по очкам, поэтому держать деньги до конца бессмысленно,
	# но операционный запас нужен, чтобы не уйти в минус раньше времени.
	if phase != "playing" or not pending.is_empty() or actor != _current_player_id():
		return false
	var player: Dictionary = players[actor]
	var money := int(player.get("money", 0))
	if money <= 2000:
		return false
	var laps_done := int(player.get("laps", 0))
	var laps_left := total_laps - laps_done
	var final_phase := laps_done >= total_laps or (laps_left <= 1 and has_rolled)
	var reserve := 350 if final_phase else (1150 if laps_left <= 3 else 1700)
	if not final_phase and str(player.get("role", "")) == "businessman":
		# Бот-Бизнесмен копит деньги на акции до следующего порога
		# профессии (п.20), а не жертвует излишки раньше времени.
		var next_prof_threshold := 999999
		for ability in _all_choices(actor, "profession"):
			if _choice_level(actor, "profession") < _ability_threshold(str(ability), "profession"):
				next_prof_threshold = mini(next_prof_threshold, _ability_threshold(str(ability), "profession"))
		if next_prof_threshold < 999999:
			reserve = maxi(reserve, clampi(next_prof_threshold - _share_value(actor) + 500, 900, 2200))
	# Ради порога навыка: не хватает немного очков, а денег много.
	var next_skill_threshold := 999999
	for ability in _all_choices(actor, "spiritual"):
		if _choice_level(actor, "spiritual") < _ability_threshold(str(ability), "spiritual"):
			next_skill_threshold = mini(next_skill_threshold, _ability_threshold(str(ability), "spiritual"))
	# v0.3: one 2000 moral unit/lap; score gain 3-4*2.2+3*1.2 > 2 capital.
	if int(player.get("donation_lap_value", 0)) < 2000 and money > 18000 and money - 2000 >= BotAI.CASH_RESERVE:
		if _host_donate(actor, 2000, -1, 0):
			return true
	return false  # v0.3 capital is score: no excess/share dumping


func _bot_maybe_trade(actor: int) -> bool:
	# Бот иногда предлагает купить акции предприятия, где у него уже есть
	# заметная доля, чтобы собрать контрольный пакет. Только у ботов-получателей,
	# чтобы не дёргать человека предложениями посреди хода бота.
	if randf() > 0.35:
		return false
	for i in tiles.size():
		if str(tiles[i].get("type", "")) != "enterprise":
			continue
		var mine := _shares_of(actor, i)
		var value := int(tiles[i].get("value", 0))
		if mine * 4 < value or mine * 2 > value:
			continue  # интересны доли от 25% до 50%
		for peer_id_variant in player_order:
			var peer_id := int(peer_id_variant)
			if peer_id == actor or not players.has(peer_id) or not bool(players[peer_id].get("is_bot", false)):
				continue
			var theirs := _shares_of(peer_id, i)
			if theirs < 50:
				continue
			var amount := mini(theirs, 200)
			var cash := int(round(float(_share_money_value(i, amount)) * 1.1 / 10.0)) * 10
			if int(players[actor].get("money", 0)) < cash + BotAI.CASH_RESERVE:
				continue
			if _trade_is_valid(actor, peer_id, -1, 0, i, amount, cash):
				_host_propose_trade(actor, peer_id, -1, 0, i, amount, cash)
				return not trade_offers.is_empty()
	return false


# ------------------------------------------------------------------ боты

func _bot_actor_id() -> int:
	# Бот может быть должен принять решение, даже если ход не его
	# (например, согласие работодателя на контракт).
	var actor := _pending_actor()
	if actor > 0 and players.has(actor) and bool(players[actor].get("is_bot", false)):
		return actor
	for offer in trade_offers:
		var recipient := int(offer.get("recipient", -1))
		if recipient > 0 and players.has(recipient) and bool(players[recipient].get("is_bot", false)) and not bool(players[recipient].get("left", false)):
			return recipient
	var current_id := _current_player_id()
	if current_id > 0 and players.has(current_id) and bool(players[current_id].get("is_bot", false)):
		return current_id
	return -1


func _maybe_run_bot_turn() -> void:
	if not is_host or bot_turn_running or suppress_bot_auto or test_run_active or phase != "playing":
		return
	if _bot_actor_id() == -1:
		return
	bot_turn_running = true
	_run_bot_turns(bot_generation)


func _run_bot_turns(generation: int) -> void:
	var guard := 0
	while is_host and phase == "playing" and not test_run_active and generation == bot_generation and guard < 200:
		guard += 1
		var actor := _bot_actor_id()
		if actor == -1:
			break
		if animate_bot_turns:
			await get_tree().create_timer(0.85).timeout
		else:
			await get_tree().process_frame
		if generation != bot_generation or phase != "playing" or test_run_active:
			break
		if _bot_actor_id() != actor:
			continue
		_perform_bot_step(actor)
	bot_turn_running = false
	_maybe_run_bot_turn()


func _perform_bot_step(actor: int) -> void:
	# Один шаг решения бота (используется и в самотесте для всех игроков).
	if phase != "playing" or not players.has(actor):
		return
	# П.36: бот-получатель отвечает на предложение обмена вне своего хода.
	for offer in trade_offers:
		if int(offer.get("recipient", -1)) == actor:
			_host_trade_response(actor, _bot_trade_accepts(actor, offer), int(offer.get("id", -1)))
			return
	var kind := str(pending.get("kind", ""))
	var player: Dictionary = players[actor]
	match kind:
		"buy_shares":
			if _pending_actor() != actor:
				return
			_host_buy_shares(actor, _bot_buy_percent(actor))
		"buy_counter":
			if _pending_actor() != actor:
				return
			_host_buy_counter_response(actor, _bot_accepts_counter(actor))
		"action":
			if _pending_actor() != actor:
				return
			var pending_tile := int(pending.get("tile", -1))
			var tile_type := str(tiles[pending_tile].get("type", "")) if pending_tile >= 0 else ""
			var spiritual := tile_type in ["mitzvah", "start"] or pending_tile in ConceptRules.STUDY_TILES
			var bot_choice := BotAI.post_landing_choice(int(player.get("joy", 0)), str(player.get("role", "sage")), tile_type, spiritual)
			if not sim_fast:
				_logger().info("DECISION", "player=%d action=%s reason=%s joy=%d money=%d tile_type=%s" % [actor, bot_choice, BotAI.post_landing_reason(int(player.get("joy", 0)), tile_type, spiritual), int(player.get("joy", 0)), int(player.get("money", 0)), tile_type])
			_host_choose_action(actor, bot_choice)
		"action_roll":
			if _pending_actor() != actor:
				return
			_host_action_roll(actor)
		"question":
			if _pending_actor() != actor:
				return
			var question: Dictionary = _question_localised(str(pending.get("confession", _confession_of(actor))), int(pending.get("q_index", 0)), "ru")
			var correct := int(question["answer"])
			if randf() < 0.6:
				_host_answer(actor, correct)
			else:
				var wrong_options: Array = []
				for i in (question["options"] as Array).size():
					if i != correct:
						wrong_options.append(i)
				_host_answer(actor, int(wrong_options[randi_range(0, wrong_options.size() - 1)]))
		"tithe":
			if _pending_actor() != actor:
				return
			var amount := int(pending.get("amount", 0))
			var pay := false
			if amount > 0:
				if str(player.get("role", "")) == "sage":
					pay = randf() < 0.9
				else:
					pay = int(player.get("money", 0)) >= 300
			_host_tithe(actor, pay)
		"contract_employer":
			if _pending_actor() != actor:
				return
			var declined: Array = pending.get("declined", [])
			var best := BANK_EMPLOYER
			var best_money := -999999
			for peer_id_variant in player_order:
				var peer_id := int(peer_id_variant)
				if peer_id == actor or not players.has(peer_id) or peer_id in declined:
					continue
				if str(players[peer_id].get("role", "")) != "businessman" or bool(players[peer_id].get("left", false)):
					continue
				if int(players[peer_id].get("money", 0)) > best_money:
					best_money = int(players[peer_id]["money"])
					best = peer_id
			_host_contract_employer(actor, best)
		"contract_duration":
			if _pending_actor() != actor:
				return
			_host_contract_duration(actor, 1 if int(player.get("money", 0)) > -150 else 2)
		"contract_consent":
			if _pending_actor() != actor:
				return
			_host_contract_consent(actor, true)
		"contract_end_offer":
			if _pending_actor() != actor:
				return
			_host_contract_end_response(actor, _bot_accepts_contract_end(actor))
		"lap_event":
			if _pending_actor() != actor:
				return
			_host_lap_event(actor, LapEventManager.bot_accepts(pending.get("event", {}), str(player.get("role", "sage")), int(player.get("money", 0)), int(player.get("points", 0))))
		"event_notice":
			if _pending_actor() != actor:
				return
			_host_ack_event(actor)
		"trial":
			if _pending_actor() != actor:
				return
			_host_trial(actor, _bot_withstands_trial(actor))
		"":
			if actor != _current_player_id():
				return
			if _bot_maybe_ability(actor):
				pass
			elif _bot_maybe_card(actor):
				pass
			elif _bot_maybe_donate(actor):
				pass
			elif not has_rolled:
				if int(player.get("employer", 0)) != 0 and int(player.get("money", 0)) > 700 and int(player.get("mutual_offer_lap", -1)) != int(player.get("laps", 0)):
					_host_contract_end_offer(actor, actor)
				elif int(player.get("employer", 0)) != 0 and int(player.get("money", 0)) > 1200:
					_host_break_contract(actor)
				elif _bot_maybe_trade(actor):
					pass
				else:
					_host_roll(actor)
			else:
				_host_end_turn(actor)


# ------------------------------------------------------------------ самотесты (headless)
# godot --headless --path . -- --bot-test
# godot --headless --path . -- --host-test   (терминал 1)
# godot --headless --path . -- --join-test   (терминал 2)

func _setup_self_test() -> void:
	var args := OS.get_cmdline_user_args()
	if "--dice-audit" in args:
		test_mode = "dice_audit"
		call_deferred("_run_dice_audit")
	elif "--bot-test" in args:
		test_mode = "bot"
		call_deferred("_run_bot_self_test")
	elif "--simulate" in args:
		test_mode = "simulate"
		var idx := args.find("--simulate")
		var count := int(args[idx + 1]) if idx + 1 < args.size() else 20
		var base_seed := 20261223
		var seed_idx := args.find("--simulate-seed")
		if seed_idx >= 0 and seed_idx + 1 < args.size():
			base_seed = int(args[seed_idx + 1])
		var players_idx := args.find("--simulate-players")
		if players_idx >= 0 and players_idx + 1 < args.size():
			sim_player_count = clampi(int(args[players_idx + 1]), 2, MAX_PLAYERS)
		var strategy_idx := args.find("--simulate-strategy")
		if strategy_idx >= 0 and strategy_idx + 1 < args.size():
			sim_strategy = str(args[strategy_idx + 1])
		call_deferred("_run_simulations", maxi(count, 1), base_seed)
	elif "--skin-preview-accordion" in args or "--skin-preview-floating_cards" in args or "--skin-preview-stained_track" in args or "--skin-preview-focus_lens" in args:
		test_mode = "screenshot"
		var skin_arg := "accordion"
		for a in args:
			if str(a).begins_with("--skin-preview-"):
				skin_arg = str(a).trim_prefix("--skin-preview-")
		call_deferred("_run_skin_preview", skin_arg)
	elif Array(args).any(func(a): return str(a).begins_with("--board-theme-preview-")):
		test_mode = "screenshot"
		var theme_arg := "classic_parchment"
		for a in args:
			if str(a).begins_with("--board-theme-preview-"):
				theme_arg = str(a).trim_prefix("--board-theme-preview-")
		call_deferred("_run_board_theme_preview", theme_arg)
	elif "--stats-preview-narrow" in args or "--stats-preview-wide" in args:
		test_mode = "screenshot"
		call_deferred("_run_stats_preview", "--stats-preview-narrow" in args)
	elif "--screenshot" in args:
		test_mode = "screenshot"
		call_deferred("_run_screenshot")
	elif "--host-lobby-test" in args:
		test_mode = "host_lobby"
		test_deadline_msec = Time.get_ticks_msec() + 20000
		name_edit.text = "HostTester"
		identity_token = "host-test-token"
		call_deferred("_on_host_pressed")
	elif "--discovery-test" in args:
		test_mode = "discovery"
		test_deadline_msec = Time.get_ticks_msec() + 20000
		name_edit.text = "DiscoveryTester"
	elif "--host-test" in args:
		test_mode = "host"
		test_deadline_msec = Time.get_ticks_msec() + 30000
		name_edit.text = "HostTester"
		identity_token = "host-test-token"
		call_deferred("_on_host_pressed")
	elif "--join-test" in args:
		test_mode = "join"
		test_deadline_msec = Time.get_ticks_msec() + 30000
		name_edit.text = "JoinTester"
		identity_token = "join-test-token"
		join_ip_edit.text = "127.0.0.1"
		call_deferred("_on_join_pressed")


func _run_bot_self_test() -> void:
	var test_t0 := Time.get_ticks_msec()
	# Самотест проверяет русские подписи; язык устройства мог остаться
	# ивритом/английским после скриншотов, поэтому фиксируем русский.
	language = "ru"
	layout_direction = Control.LAYOUT_DIRECTION_LTR
	seed(20261223)
	suppress_bot_auto = true
	weights_random_enabled = false  # точные проверки ниже; диапазоны п.29 проверяются отдельно в конце
	auto_end_turn = false
	token_animation_enabled = true
	name_edit.text = "Тестер"
	# п.23: персонаж по умолчанию случайный; тест фиксирует своего.
	_select_role(0)
	my_confession = "judaism"
	confession_option.select(0)
	bot_count_option.select(1)  # 2 бота
	for i in laps_option.item_count:
		if laps_option.get_item_id(i) == 3:
			laps_option.select(i)
	# Отмена хоста (v1.8): создать хост -> кнопка отмены видна -> отменить ->
	# сеть и лобби чистые, можно играть с ботами и хостить снова.
	var host_cancel_ok := phase == "lobby"
	_on_host_pressed()
	host_cancel_ok = host_cancel_ok and is_host and is_connected and cancel_network_button.visible and not bot_button.disabled  # Solo resets network, so it stays available
	_on_cancel_network_pressed()
	host_cancel_ok = host_cancel_ok and phase == "lobby" and not is_host and not is_connected and not is_connecting
	host_cancel_ok = host_cancel_ok and multiplayer.multiplayer_peer == null and player_order.is_empty()
	host_cancel_ok = host_cancel_ok and not cancel_network_button.visible and not bot_button.disabled and not host_button.disabled
	_on_host_pressed()
	host_cancel_ok = host_cancel_ok and is_host and cancel_network_button.visible
	_on_cancel_network_pressed()
	host_cancel_ok = host_cancel_ok and multiplayer.multiplayer_peer == null and not bot_button.disabled
	_on_bot_pressed()
	# Первая профессия Бизнесмена предлагается в начале партии; для
	# детерминированных проверок ниже считаем её уже выбранной.
	pending = {}
	for pid in player_order:
		if str(players[pid].get("role", "")) == "businessman":
			players[pid]["professions"] = ["торговец"]
			players[pid]["profession_levels"] = {"торговец": 1}
			players[pid]["professions_claimed"] = 1
			players[pid]["profession_choices_queued"] = 0
	var ok := is_bot_game and phase == "playing" and player_order.size() == 3 and tiles.size() == 40
	var checks: Array[String] = []
	event_chance = 0.0  # детерминированные проверки ниже без случайных событий
	profession_event_chance = 0.0
	ok = ok and _player_name(int(player_order[1])) == "Бот 1" and _player_name(int(player_order[2])) == "Бот 2"
	ok = ok and _short_name(int(player_order[1])) == "Б1" and _short_name(int(player_order[2])) == "Б2"
	ok = ok and host_cancel_ok
	checks.append("host_cancel")
	var refactor_ok := _version_compatible("5.0.9", "5.0.0") and not _version_compatible("5.1.0", "5.0.0")
	refactor_ok = refactor_ok and _parse_host_code("example.org:1234") == ["example.org", 1234]
	refactor_ok = refactor_ok and _trial_cheat_boundary(-100) == 2 and _trial_cheat_boundary(100) == 16
	refactor_ok = refactor_ok and _trial_withstand_boundary(-100) == 6 and _trial_withstand_boundary(100) == 2
	refactor_ok = refactor_ok and _business_pct_text(-35) == "−35%" and _business_pct_text(0) == "0%"
	refactor_ok = refactor_ok and _contrast_ratio(Color.BLACK, Color.WHITE) > 20.0
	refactor_ok = refactor_ok and _bbcode_escape("[x]") == "[lb[rb]x[rb]"
	refactor_ok = refactor_ok and _remap_refs_in_value({"player": 7}, {7: 9}) == {"player": 9}
	refactor_ok = refactor_ok and int(_dice_stats([10, 10, 10, 10, 10, 10]).get("total", 0)) == 60
	ok = ok and refactor_ok
	checks.append("refactor_modules")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	checks.append("bot_numbers")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Коэффициент праведности относительный (п.49): все равны -> x1.0.
	for pid_coeff in player_order:
		players[pid_coeff]["points"] = 0
	ok = ok and is_equal_approx(_player_coefficient(1), 1.0) and is_equal_approx(_coefficient_from_z(0.0), 1.0) and is_equal_approx(_coefficient_from_z(10.0), 1.3) and is_equal_approx(_coefficient_from_z(-10.0), 0.7)
	checks.append("coeff")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Десятина: 1000 монет, платим 100 -> 900 и +TITHE_POINTS_GAIN очков.
	players[1]["money"] = 1000
	players[1]["points"] = 0
	_apply_tithe(1, true, 100)
	ok = ok and int(players[1]["money"]) == 900 and int(players[1]["points"]) == int(TITHE_POINTS_GAIN)
	var tithe_log_ok := false
	for entry in log_lines:
		if _render_log_entry(entry, "ru").contains("★ Десятина:") and _render_log_entry(entry, "ru").contains("заплатил десятину 100 монет"):
			tithe_log_ok = true
	players[1]["money"] = 500
	_apply_tithe(1, false, 50)
	for entry in log_lines:
		if _render_log_entry(entry, "ru").contains("☆ Десятина:") and _render_log_entry(entry, "ru").contains("пропустил десятину"):
			tithe_log_ok = tithe_log_ok and true
	ok = ok and tithe_log_ok
	checks.append("tithe")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Вопрос: клетка только заповедей, верный ответ Праведника даёт +7 очков.
	players[1]["points"] = 0
	pending = {"kind": "question", "actor": 1, "tile": 4, "q_index": 0, "q_text": "?", "options": ["а", "б"], "key": "test"}
	_host_answer(1, int(Questions.get_questions()[0]["answer"]))
	ok = ok and int(players[1]["points"]) == 1 and pending.is_empty()
	checks.append("question")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Контракт: деньги кончились -> выбор работодателя -> банк -> 2 круга.
	var bot_id := int(player_order[1])
	players[1]["money"] = -10
	players[1]["points"] = 0
	pending = {}
	_after_action(1)
	ok = ok and str(pending.get("kind", "")) == "contract_employer"
	_host_contract_employer(1, BANK_EMPLOYER)
	ok = ok and str(pending.get("kind", "")) == "contract_duration"
	_host_contract_duration(1, 2)
	ok = ok and int(players[1]["employer"]) == BANK_EMPLOYER and int(players[1]["contract_laps_left"]) == 2
	checks.append("contract")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Контракт v1.2: заработок 100% работнику, работодатель денег не получает.
	players[1]["employer"] = bot_id
	players[1]["money"] = 0
	players[bot_id]["money"] = 1000
	var worker_got := _apply_business(1, 100, 200)
	ok = ok and worker_got > 0 and int(players[1]["money"]) == worker_got and int(players[bot_id]["money"]) == 1000
	# Убыток несёт работник сам.
	var worker_lost := _apply_business(1, -100, 100)
	ok = ok and worker_lost < 0 and int(players[bot_id]["money"]) == 1000
	checks.append("contract_income_100")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Очки за заповеди делятся пополам с работодателем.
	players[1]["money"] = 500
	players[1]["points"] = 0
	players[bot_id]["points"] = 0
	pending = {"kind": "question", "actor": 1, "tile": 2, "q_index": 0, "q_text": "?", "options": ["а", "б"], "key": "test2"}
	_host_answer(1, int(Questions.get_questions()[0]["answer"]))  # Праведник: +6 -> 3 и 3
	ok = ok and int(players[1]["points"]) == 1 and int(players[bot_id]["points"]) == 0
	var wrong_index := (int(Questions.get_questions()[0]["answer"]) + 1) % (Questions.get_questions()[0]["options"] as Array).size()
	pending = {"kind": "question", "actor": 1, "tile": 2, "q_index": 0, "q_text": "?", "options": ["а", "б"], "key": "test3"}
	_host_answer(1, wrong_index)  # утешение +1 -> работнику 1, работодателю 0
	ok = ok and int(players[1]["points"]) == 2 and int(players[bot_id]["points"]) == 1
	players[1]["role"] = "businessman"
	players[1]["points"] = 0
	players[bot_id]["points"] = 0
	pending = {"kind": "question", "actor": 1, "tile": 2, "q_index": 0, "q_text": "?", "options": ["а", "б"], "key": "test4"}
	_host_answer(1, int(Questions.get_questions()[0]["answer"]))  # +5 -> 3 и 2
	ok = ok and int(players[1]["points"]) == 1 and int(players[bot_id]["points"]) == 0
	players[1]["role"] = "sage"
	# Очки за десятину не делятся.
	players[1]["points"] = 0
	players[bot_id]["points"] = 0
	_apply_tithe(1, true, 50)
	ok = ok and int(players[1]["points"]) == int(TITHE_POINTS_GAIN) and int(players[bot_id]["points"]) == 0
	checks.append("mitzvah_points_split")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Победа по очкам; деньги + акции — только тай-брейк.
	players[1]["employer"] = 0
	players[1]["money"] = 500
	players[1]["points"] = 10
	players[1]["peak_points"] = 10
	players[1]["skills_claimed"] = 0
	players[1]["skill_choices_queued"] = 0
	players[1]["shares"] = {"21": 100}
	ok = ok and _tiebreak_value(1) == 600
	checks.append("tiebreak")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Круговая диаграмма владения: сектора суммируются в 100%, есть свободная доля.
	players[bot_id]["shares"] = {"21": 250}
	var pie_slices := _ownership_slices(21)
	var pie_total := 0.0
	var pie_has_free := false
	for slice in pie_slices:
		pie_total += float(slice["pct"])
		pie_has_free = pie_has_free or bool(slice["free"])
	ok = ok and is_equal_approx(pie_total, 100.0) and pie_has_free and pie_slices.size() == 3
	checks.append("ownership_pie")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Пожертвование: деньги + акции -> очки, акции возвращаются в пул.
	current_index = 0
	has_rolled = false
	pending = {}
	players[1]["money"] = 50000
	players[1]["points"] = 10
	players[1]["joy"] = 0
	players[1]["peak_points"] = 10
	players[1]["skills_claimed"] = 0
	players[1]["skill_choices_queued"] = 0
	players[1]["shares"] = {"21": 100000}
	players[1]["donation_lap_value"] = 0
	# Israel ILS scale: points_value = 20000/100 + 0.7*50000/100 = 550,
	# raw tier gain then concept morality scale 0.15 in _add_points.
	var donate_gain := 2  # calibrated moral unit
	ok = ok and donate_gain > 0 and _host_donate(1, 20000, 21, 50000)
	ok = ok and int(players[1]["money"]) == 30000 and _shares_of(1, 21) == 50000 and int(players[1]["points"]) == 10 + donate_gain
	ok = ok and int(players[1]["joy"]) == 3  # крупная цдака поднимает «Кайф»
	# Нельзя пожертвовать больше, чем есть.
	ok = ok and not _host_donate(1, 999999, -1, 0)
	ok = ok and not _host_donate(1, 0, 21, 999999)
	# Пожертвование акций может стоить контрольного пакета.
	players[1]["shares"] = {"21": int(tiles[21]["value"]) / 2 + 1}
	players[1]["donation_lap_value"] = 0
	ok = ok and _majority_owner(21) == 1 and _host_donate(1, 0, 21, 5000) and _majority_owner(21) == -1
	# Очки за пожертвование не делятся по контракту.
	players[1]["employer"] = bot_id
	players[1]["money"] = 50000
	players[1]["points"] = 0
	players[bot_id]["points"] = 0
	players[1]["donation_lap_value"] = 0
	var contract_donate_gain := 2
	ok = ok and contract_donate_gain > 0 and _host_donate(1, 20000, -1, 0)
	ok = ok and int(players[1]["points"]) == contract_donate_gain and int(players[bot_id]["points"]) == 0
	players[1]["employer"] = 0
	players[1]["shares"] = {}
	players[bot_id]["shares"] = {}
	checks.append("donate")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Состав поля: 20 предприятий, 10 убыточных, 9 только заповедей + старт.
	var type_counts := {}
	for tile in tiles:
		type_counts[str(tile.get("type", ""))] = int(type_counts.get(str(tile.get("type", "")), 0)) + 1
	ok = ok and int(type_counts.get("enterprise", 0)) == 20 and int(type_counts.get("loss", 0)) == 10 and int(type_counts.get("mitzvah", 0)) == 9 and int(type_counts.get("start", 0)) == 1
	checks.append("board_20_10_10")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# п.37: прибыль не-хозяина 60% деньгами / 40% акциями.
	players[1]["money"] = 100000
	players[1]["points"] = 0
	players[1]["joy"] = 0
	players[1]["shares"] = {}
	var bank_stake := int(tiles[21]["stake"])  # Банк, Israel ILS stake, коэф. 1.0, joy 0
	var share_gain := _apply_business(1, 100, bank_stake, 21)
	ok = ok and share_gain > 0 and _shares_of(1, 21) == int(round(float(share_gain) * 0.4)) and int(players[1]["money"]) == 100000 + share_gain - int(round(float(share_gain) * 0.4))
	# Контрольный пакет: хозяин берёт модуль процента, прибыль деньгами.
	var majority_shares := int(tiles[21]["value"]) / 2 + 1
	players[1]["shares"] = {"21": majority_shares}
	players[1]["money"] = 100000
	var majority_gain := _apply_business(1, -100, bank_stake, 21)
	ok = ok and majority_gain > 0 and int(players[1]["money"]) == 100000 + majority_gain and _shares_of(1, 21) == majority_shares and _majority_owner(21) == 1
	checks.append("shares_majority")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Дивиденды: 10% от стоимости акций в конце круга.
	players[1]["shares"] = {"21": 500}
	players[1]["money"] = 0
	var dividend := _pay_dividends(1)
	ok = ok and dividend == int(round(500.0 * 2600.0 / 18000.0)) and int(players[1]["money"]) == dividend
	checks.append("dividends")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Убыточные клетки: потеря делится на относительный коэффициент;
	# Israel ILS loss scale, clamp 200..3500. Shield roll is seeded so it
	# does not block here (threshold 1 at morality 0), then checked at 60.
	for pid_loss in player_order:
		players[pid_loss]["points"] = 0
		players[pid_loss]["professions"] = []
	var loss_coeff := _player_coefficient(1)
	players[1]["skills_claimed"] = 3  # чтобы очередь выбора навыка не мешала проверке
	players[1]["skill_choices_queued"] = 0
	players[1]["money"] = 10000
	players[1]["joy"] = 20
	players[1]["skip_next"] = false
	pending = {}
	for seed_try in range(1000):
		seed(seed_try)
		var _probe_randf6 := randf()
		if randi_range(1, 6) > ConceptRules.shield_threshold(0):
			seed(seed_try)
			break
	_resolve_landing(1, 6)  # Больница: randf event-check (chance 0), then shield roll
	ok = ok and is_equal_approx(loss_coeff, 1.0) and int(players[1]["money"]) == 10000 - clampi(int(round(float(int(tiles[6]["loss"]) + 450 * int(players[1].get("laps", 0))) / loss_coeff)), 200, 8000) and str(pending.get("kind", "")) == "action"
	pending = {}
	var money_before_prison := int(players[1]["money"])
	for seed_try in range(1000):
		seed(seed_try)
		var _probe_randf := randf()
		if randi_range(1, 6) > ConceptRules.shield_threshold(0):
			seed(seed_try)
			break
	_resolve_landing(1, 38)  # Тюрьма: потеря + пропуск хода
	ok = ok and int(players[1]["money"]) == money_before_prison - clampi(int(round(float(int(tiles[38]["loss"])) / loss_coeff)), 200, 3500) and bool(players[1]["skip_next"])
	# Духовный щит: morality >= 50 -> threshold 6, 1d6 always blocks, no prison skip.
	players[1]["points"] = 60
	players[1]["money"] = 10000
	players[1]["skip_next"] = false
	pending = {}
	var shield_result := _resolve_loss_tile(1, 38)
	ok = ok and str(shield_result.get("reason", "")) == "shield" and int(players[1]["money"]) == 10000 and not bool(players[1]["skip_next"])
	players[1]["skip_next"] = false
	players[1]["points"] = 0
	checks.append("loss_prison")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Обмен акциями: предложение, принятие, проверка владения.
	current_index = 0
	has_rolled = false
	pending = {}
	players[1]["money"] = 500
	players[1]["shares"] = {"21": 200}
	players[bot_id]["money"] = 500
	players[bot_id]["shares"] = {"3": 150}
	_host_propose_trade(1, bot_id, 21, 100, 3, 100, 50)
	ok = ok and pending.is_empty() and trade_offers.size() == 1  # п.36: ход не заблокирован
	_host_trade_response(bot_id, true)
	ok = ok and trade_offers.is_empty() and _shares_of(1, 21) == 100 and _shares_of(bot_id, 21) == 100
	ok = ok and _shares_of(1, 3) == 100 and _shares_of(bot_id, 3) == 50
	ok = ok and int(players[1]["money"]) == 450 and int(players[bot_id]["money"]) == 550
	_host_propose_trade(1, bot_id, 21, 999, 3, 50, 0)  # акций не хватает — отказ хоста
	ok = ok and pending.is_empty() and trade_offers.is_empty()
	checks.append("trade")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Навыки/профессии v1.14: добровольный выбор, цены деньгами, уровни,
	# максимум два и замена третьего. Порог — допуск, цена — деньги.
	var bot2_id := int(player_order[2])
	for pid in player_order:
		players[pid]["skills"] = []
		players[pid]["skill_levels"] = {}
		players[pid]["skills_claimed"] = 0
		players[pid]["skill_choices_queued"] = 0
		players[pid]["professions"] = []
		players[pid]["profession_levels"] = {}
		players[pid]["professions_claimed"] = 0
		players[pid]["profession_choices_queued"] = 0
		players[pid]["peak_points"] = 0
		players[pid]["peak_shares"] = 0
		players[pid]["employer"] = 0
		players[pid]["shares"] = {}
	players[1]["role"] = "sage"
	players[bot_id]["role"] = "businessman"
	players[bot2_id]["role"] = "sage"
	current_index = 0
	has_rolled = false
	pending = {}
	players[1]["money"] = 1000
	players[1]["points"] = 29
	_add_points(1, 7)  # concept scale: round(7*0.15)=1, crosses 30 threshold
	ok = ok and int(players[1]["skill_choices_queued"]) == 1 and pending.is_empty()
	ok = ok and not _maybe_present_skill_choice(1) and pending.is_empty()
	# Кнопка добровольного выбора видна в свой ход; окно можно закрыть без выбора.
	_action_signature = ""
	_refresh_ui()
	await get_tree().process_frame
	var choose_button_found := false
	for child in centre_board_hub.find_children("*", "Button", true, false):
		if child is Button and (child.text.contains("Выбрать навык") or child.text.contains("Выбрать профессию")):
			choose_button_found = true
	ok = ok and choose_button_found
	_open_ability_overlay()
	ok = ok and ability_overlay.visible and ability_title_label.text.contains("Выберите навык")
	ability_overlay.visible = false
	ok = ok and _skills_of(1).is_empty() and int(players[1]["money"]) == 1000
	# При 30 очках доступны только кантор/учитель; цадик закрыт порогом.
	ok = ok and _available_choices(1, "spiritual") == ["кантор", "учитель"]
	ok = ok and not _host_ability(1, "acquire", "цадик") and _skills_of(1).is_empty()
	ok = ok and _host_ability(1, "acquire", "кантор") and "кантор" in _skills_of(1)
	ok = ok and int(players[1]["money"]) == 1000 - _ability_price("кантор", 1) and _ability_level(1, "кантор") == 1
	ok = ok and _host_ability(1, "promote", "кантор") and _ability_level(1, "кантор") == 2
	ok = ok and int(players[1]["money"]) == 1000 - _ability_price("кантор", 1) - _ability_price("кантор", 2)
	# Второй навык, затем третий только с заменой.
	players[1]["points"] = 120
	players[1]["peak_points"] = 120
	ok = ok and _host_ability(1, "acquire", "учитель") and _skills_of(1).size() == 2
	ok = ok and _host_ability(1, "acquire", "цадик") and _skills_of(1).size() == 3
	ok = ok and not _host_ability(1, "acquire", "шохет") and _skills_of(1).size() == 3
	ok = ok and _host_ability(1, "acquire", "шохет", "кантор") and "шохет" in _skills_of(1) and "кантор" not in _skills_of(1) and _skills_of(1).size() == ABILITY_CAP
	# Цены: сильные дороже слабых, моэль включён и дешевле цадика.
	ok = ok and _ability_price("цадик", 1) > _ability_price("шохет", 1) and _ability_price("шохет", 1) > _ability_price("моэль", 1)
	ok = ok and _ability_price("строитель", 1) > _ability_price("водитель", 1)
	# Падение очков навык не отбирает.
	_add_points(1, -100)
	ok = ok and "цадик" in _skills_of(1)
	checks.append("human_skill_choice")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	checks.append("voluntary_choice")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	checks.append("ability_prices_levels_max2_replace")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# П.20: Бизнесмен очки в духовные навыки не превращает, а деньги без
	# акций профессий не открывают — только стоимость акций.
	players[bot_id]["points"] = 0
	players[bot_id]["money"] = 5000
	players[bot_id]["shares"] = {}
	players[bot_id]["peak_shares"] = 0
	_add_points(bot_id, 200)
	_update_choice_queues()
	ok = ok and int(players[bot_id].get("skill_choices_queued", 0)) == 0
	ok = ok and int(players[bot_id]["profession_choices_queued"]) == 0 and _available_choices(bot_id, "profession").is_empty()
	# Акции на 3500 открывают только водителя (порог 3000); повар — 4000.
	players[bot_id]["shares"] = {"21": 3500}
	_update_choice_queues()
	ok = ok and _share_value(bot_id) >= 3000 and int(players[bot_id]["profession_choices_queued"]) == 1 and pending.is_empty()
	ok = ok and _available_choices(bot_id, "profession") == ["водитель"]
	# Акции проданы/пожертвованы после порога — допуск по пику не пропадает.
	players[bot_id]["shares"] = {}
	players[bot_id]["money"] = 100
	_update_choice_queues()
	ok = ok and int(players[bot_id]["profession_choices_queued"]) == 1
	pending = {}
	current_index = player_order.find(bot_id)
	ok = ok and not _maybe_present_skill_choice(bot_id) and pending.is_empty()
	# Пик акций 8500: доступны все, кроме строителя (9000) и CEO.
	players[bot_id]["money"] = 10000
	players[bot_id]["peak_shares"] = 8500
	players[bot_id]["shares"] = {"15": 401}
	ok = ok and _available_choices(bot_id, "profession") == ["повар", "банкир", "торговец", "врач", "водитель", "адвокат"]
	ok = ok and _bot_choose_skill(bot_id) != ""
	var bot_profession := _bot_choose_skill(bot_id)
	ok = ok and _host_choose_skill(bot_id, bot_profession)
	ok = ok and bot_profession not in _professions_of(bot_id) and not _profession_learning(bot_id).is_empty() and not _host_choose_skill(bot_id, "водитель")
	_advance_profession_learning(bot_id)
	_advance_profession_learning(bot_id)
	ok = ok and bot_profession in _professions_of(bot_id) and _ability_level(bot_id, bot_profession) == 1 and pending.is_empty()
	players[bot_id]["shares"] = {}
	# Человек-Бизнесмен тоже сам выбирает профессию кнопками.
	players[1]["role"] = "businessman"
	players[1]["skills"] = []
	players[1]["skill_levels"] = {}
	players[1]["skills_claimed"] = 0
	players[1]["professions"] = []
	players[1]["profession_levels"] = {}
	players[1]["money"] = 30000
	players[1]["shares"] = {"21": 9000}
	players[1]["peak_shares"] = 17000
	current_index = 0
	_update_choice_queues()
	pending = {}
	ok = ok and not _maybe_present_skill_choice(1) and pending.is_empty()
	_open_ability_overlay()
	ok = ok and ability_overlay.visible and ability_title_label.text.contains("Выберите профессию")
	ability_overlay.visible = false
	_on_skill_choice_pressed("банкир")
	ok = ok and "банкир" not in _professions_of(1) and int(_profession_learning(1).get("laps_left", 0)) == 2 and int(players[1]["money"]) == 30000 - _ability_price("банкир", 1) and pending.is_empty()
	ok = ok and not _host_ability(1, "acquire", "водитель")
	_advance_profession_learning(1)
	ok = ok and "банкир" not in _professions_of(1) and int(_profession_learning(1).get("laps_left", 0)) == 1
	_advance_profession_learning(1)
	ok = ok and "банкир" in _professions_of(1) and _profession_learning(1).is_empty()
	players[1]["profession_learning"] = {}
	players[1]["role"] = "sage"
	players[1]["professions"] = []
	players[1]["professions_claimed"] = 0
	players[1]["profession_choices_queued"] = 0
	players[1]["skills"] = ["шохет"]
	players[1]["skill_levels"] = {"шохет": 1}
	players[1]["skills_claimed"] = 1
	checks.append("professions")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	checks.append("profitability_thresholds")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# События v1.15: сам исполнитель, хозяина нет — своя половина не платится, половина хозяина в банк.
	players[1]["money"] = 1000
	players[1]["points"] = 30
	_resolve_mitzvah_event(1, 15)  # Кафе, нужен шохет
	ok = ok and int(players[1]["money"]) == 1000 - int(EVENT_PAY["шохет"]) / 2 and int(players[1]["points"]) == 32
	ok = ok and str(pending.get("kind", "")) == "event_notice"
	_host_ack_event(1)
	# Событие платит владельцу навыка (половину; хозяина нет).
	players[1]["money"] = 1000
	players[1]["skills"] = []
	players[1]["points"] = 0
	players[bot_id]["skills"] = ["шохет"]
	players[bot_id]["money"] = 1000
	players[bot_id]["points"] = 0
	_resolve_mitzvah_event(1, 15)
	ok = ok and int(players[1]["money"]) == 1000 - int(EVENT_PAY["шохет"]) and int(players[bot_id]["money"]) == 1000 + int(EVENT_PAY["шохет"]) - int(EVENT_PAY["шохет"]) / 2
	ok = ok and int(players[1]["points"]) == 1 and int(players[bot_id]["points"]) == 1
	_host_ack_event(1)
	# Несколько владельцев: розыгрыш исполнителя, он получает свою половину (хозяина нет — половина в банк).
	players[bot2_id]["skills"] = ["шохет"]
	players[bot2_id]["money"] = 1000
	players[bot_id]["money"] = 1000
	players[1]["money"] = 1000
	players[1]["shares"] = {}
	players[bot_id]["shares"] = {}
	players[bot2_id]["shares"] = {}
	seed(4242)
	_resolve_mitzvah_event(1, 15)
	var lottery_winners := (1 if int(players[bot_id]["money"]) == 1000 + int(EVENT_PAY["шохет"]) - int(EVENT_PAY["шохет"]) / 2 else 0) + (1 if int(players[bot2_id]["money"]) == 1000 + int(EVENT_PAY["шохет"]) - int(EVENT_PAY["шохет"]) / 2 else 0)
	ok = ok and lottery_winners == 1 and int(players[1]["money"]) == 1000 - int(EVENT_PAY["шохет"])
	ok = ok and _render_log_template(str(pending.get("text_key", "")), pending.get("text_args", []), "ru").contains("розыгрыш между владельцами")
	_host_ack_event(1)
	checks.append("event_lottery")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Хозяин предприятия с нужным навыком получает гарантированно.
	players[bot2_id]["shares"] = {"15": int(tiles[15]["value"]) / 2 + 1}
	players[bot2_id]["money"] = 1000
	players[bot_id]["money"] = 1000
	players[1]["money"] = 1000
	_resolve_mitzvah_event(1, 15)
	ok = ok and int(players[bot2_id]["money"]) == 1000 + int(EVENT_PAY["шохет"]) and int(players[bot_id]["money"]) == 1000
	ok = ok and _render_log_template(str(pending.get("text_key", "")), pending.get("text_args", []), "ru").contains("хозяину-исполнителю")
	_host_ack_event(1)
	players[bot2_id]["shares"] = {}
	checks.append("owner_priority")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Плательщик с навыком не участвует в розыгрыше, если есть другой владелец.
	players[1]["skills"] = ["шохет"]
	players[bot2_id]["skills"] = []
	players[1]["money"] = 1000
	players[bot_id]["money"] = 1000
	_resolve_mitzvah_event(1, 15)
	ok = ok and int(players[1]["money"]) == 1000 - int(EVENT_PAY["шохет"]) and int(players[bot_id]["money"]) == 1000 + int(EVENT_PAY["шохет"]) - int(EVENT_PAY["шохет"]) / 2
	_host_ack_event(1)
	players[1]["skills"] = []
	# Никого с навыком нет: плата в банк (больница, моэль).
	players[1]["money"] = 1000
	_resolve_mitzvah_event(1, 6)
	ok = ok and int(players[1]["money"]) == 1000 - int(EVENT_PAY["моэль"])
	_host_ack_event(1)
	# По контракту очки события делятся пополам с работодателем.
	players[1]["employer"] = bot_id
	players[1]["money"] = 1000
	players[1]["points"] = 0
	players[bot_id]["points"] = 0
	_resolve_mitzvah_event(1, 15)
	ok = ok and int(players[1]["points"]) == 1 and int(players[bot_id]["points"]) == 1
	_host_ack_event(1)
	players[1]["employer"] = 0
	checks.append("events")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Событие услуги: банкет в кафе платит повару, плательщику +2 очка.
	for pid in player_order:
		players[pid]["skills"] = []
		players[pid]["professions"] = []
		players[pid]["shares"] = {}
	players[bot_id]["professions"] = ["повар"]
	players[1]["money"] = 1000
	players[1]["points"] = 0
	players[bot_id]["money"] = 1000
	_resolve_profession_event(1, 15)
	ok = ok and int(players[1]["money"]) == 1000 - int(round(float(int(PROFESSION_PAY["повар"])) * SERVICE_FEE_SCALE)) and int(players[bot_id]["money"]) == 1000 + int(round(float(int(PROFESSION_PAY["повар"])) * SERVICE_FEE_SCALE)) / 2
	ok = ok and int(players[1]["points"]) == int(PROFESSION_EVENT_POINTS) and _render_log_template(str(pending.get("text_key", "")), pending.get("text_args", []), "ru").contains("Банкет в")
	_host_ack_event(1)
	# Несколько поваров: розыгрыш исполнителя, половина ему, половина хозяина в банк.
	players[bot2_id]["professions"] = ["повар"]
	players[1]["money"] = 1000
	players[bot_id]["money"] = 1000
	players[bot2_id]["money"] = 1000
	seed(777)
	_resolve_profession_event(1, 15)
	var cook_winners := (1 if int(players[bot_id]["money"]) == 1000 + int(round(float(int(PROFESSION_PAY["повар"])) * SERVICE_FEE_SCALE)) / 2 else 0) + (1 if int(players[bot2_id]["money"]) == 1000 + int(round(float(int(PROFESSION_PAY["повар"])) * SERVICE_FEE_SCALE)) / 2 else 0)
	ok = ok and cook_winners == 1 and _render_log_template(str(pending.get("text_key", "")), pending.get("text_args", []), "ru").contains("розыгрыш между владельцами")
	_host_ack_event(1)
	# Хозяин кафе и повар получает гарантированно, даже если поваров несколько.
	players[bot2_id]["shares"] = {"15": int(tiles[15]["value"]) / 2 + 1}
	players[1]["money"] = 1000
	players[bot_id]["money"] = 1000
	players[bot2_id]["money"] = 1000
	_resolve_profession_event(1, 15)
	ok = ok and int(players[bot2_id]["money"]) == 1000 + int(round(float(int(PROFESSION_PAY["повар"])) * SERVICE_FEE_SCALE)) and int(players[bot_id]["money"]) == 1000
	ok = ok and _render_log_template(str(pending.get("text_key", "")), pending.get("text_args", []), "ru").contains("хозяину-исполнителю")
	_host_ack_event(1)
	players[bot2_id]["shares"] = {}
	# Единственный повар сам заказывает банкет: своя половина не платится, половина хозяина в банк.
	players[bot2_id]["professions"] = []
	players[1]["professions"] = ["повар"]
	players[bot_id]["professions"] = []
	players[1]["money"] = 1000
	_resolve_profession_event(1, 15)
	ok = ok and int(players[1]["money"]) == 1000 - int(round(float(int(PROFESSION_PAY["повар"])) * SERVICE_FEE_SCALE)) / 2
	_host_ack_event(1)
	players[1]["professions"] = []
	# Банкира ни у кого нет: консультация в банке платится в банк.
	players[1]["money"] = 1000
	_resolve_profession_event(1, 21)
	ok = ok and int(players[1]["money"]) == 1000 - int(round(float(int(PROFESSION_PAY["банкир"])) * SERVICE_FEE_SCALE))
	_host_ack_event(1)
	# Событие услуги при выборе «Бизнес», затем бизнес продолжается.
	players[bot_id]["professions"] = ["повар"]
	players[1]["money"] = 1000
	players[bot_id]["money"] = 1000
	profession_event_chance = 1.0
	pending = {"kind": "action", "actor": 1, "tile": 15}
	players[1]["joy"] = 20
	_host_choose_action(1, "business")
	ok = ok and str(pending.get("kind", "")) == "action_roll"
	_host_action_roll(1, 6)
	ok = ok and pending.is_empty() and int(players[1]["money"]) == 1000 + ConceptRules.action_business_money("enterprise") and int(players[1]["joy"]) == 26
	# Хозяин на своём предприятии услугу не заказывает: идёт обычный бизнес.
	players[1]["shares"] = {"15": int(tiles[15]["value"]) / 2 + 1}
	players[1]["money"] = 1000
	players[1]["points"] = 0
	pending = {"kind": "action", "actor": 1, "tile": 15}
	players[1]["joy"] = 20
	_host_choose_action(1, "business")
	_host_action_roll(1, 1)
	ok = ok and pending.is_empty() and int(players[1]["money"]) == 425 and int(players[1]["joy"]) == 8
	profession_event_chance = 0.0
	players[1]["shares"] = {}
	players[bot_id]["professions"] = []
	checks.append("profession_events")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# v1.12: адвокат и доход профессий со штрафных клеток.
	var penalty_ok := PROFESSIONS.size() == 8 and "адвокат" in PROFESSIONS and "CEO" in PROFESSIONS
	for tile_i in tiles.size():
		if str(tiles[tile_i].get("type", "")) == "loss":
			penalty_ok = penalty_ok and str(tiles[tile_i].get("loss_profession", "")) in PROFESSIONS
	penalty_ok = penalty_ok and str(tiles[38].get("loss_profession", "")) == "адвокат" and str(tiles[30].get("loss_profession", "")) == "адвокат"
	penalty_ok = penalty_ok and str(tiles[6].get("loss_profession", "")) == "врач" and str(tiles[18].get("loss_profession", "")) == "водитель"
	# Человек-Бизнесмен может выбрать адвоката из списка профессий.
	players[1]["role"] = "businessman"
	players[1]["professions"] = []
	players[1]["professions_claimed"] = 0
	players[1]["profession_choices_queued"] = 1
	players[1]["money"] = 10000
	players[1]["peak_shares"] = 17000
	current_index = 0
	has_rolled = false
	pending = {}
	penalty_ok = penalty_ok and not _maybe_present_skill_choice(1) and pending.is_empty() and "адвокат" in _available_choices(1, "profession")
	penalty_ok = penalty_ok and _host_choose_skill(1, "адвокат")
	penalty_ok = penalty_ok and "адвокат" not in _professions_of(1) and int(_profession_learning(1).get("laps_left", 0)) == 1
	_advance_profession_learning(1)
	penalty_ok = penalty_ok and "адвокат" in _professions_of(1) and pending.is_empty()
	players[1]["role"] = "sage"
	players[1]["professions"] = []
	players[1]["professions_claimed"] = 0
	# Один адвокат у другого игрока: тюрьма 46, половина адвокату.
	for pid in player_order:
		players[pid]["professions"] = []
		players[pid]["skills"] = []
		players[pid]["shares"] = {}
		players[pid]["employer"] = 0
		players[pid]["points"] = 0
		players[pid]["skills_claimed"] = 3
		players[pid]["skill_choices_queued"] = 0
		players[pid]["skip_next"] = false
	players[bot_id]["professions"] = ["адвокат"]
	players[1]["money"] = 1000
	players[bot_id]["money"] = 1000
	pending = {}
	event_chance = 0.0
	var penalty_before := int(stats.get("penalty_to_players", 0))
	players[1]["money"] = 10000
	players[bot_id]["money"] = 10000
	for seed_try in range(1000):
		seed(seed_try)
		var _probe_penalty := randf()
		if randi_range(1, 6) > ConceptRules.shield_threshold(0):
			seed(seed_try)
			break
	_resolve_landing(1, 38)
	var prison_loss := clampi(int(tiles[38]["loss"]), 200, 3500)  # coeff 1.0 at equal morality
	var lawyer_cut := int(floor(float(prison_loss) * PENALTY_PROFESSION_SHARE))
	penalty_ok = penalty_ok and lawyer_cut > 0 and int(players[1]["money"]) == 10000 - prison_loss and int(players[bot_id]["money"]) == 10000 + lawyer_cut and bool(players[1]["skip_next"])
	penalty_ok = penalty_ok and int(stats.get("penalty_to_players", 0)) == penalty_before + lawyer_cut
	penalty_ok = penalty_ok and int(_stat_player(bot_id).get("money_penalty_in", 0)) >= lawyer_cut
	penalty_ok = penalty_ok and int(_stat_tile(38).get("profession_income", 0)) >= lawyer_cut
	var penalty_log_ok := false
	for entry in log_lines:
		if _render_log_entry(entry, "ru").contains("из них %d получил адвокат" % lawyer_cut):
			penalty_log_ok = true
	penalty_ok = penalty_ok and penalty_log_ok
	players[1]["skip_next"] = false
	# Несколько адвокатов: розыгрыш, половину иска получает один.
	players[bot2_id]["professions"] = ["адвокат"]
	players[1]["money"] = 10000
	players[bot_id]["money"] = 10000
	players[bot2_id]["money"] = 10000
	for seed_try in range(1000):
		seed(seed_try)
		var _probe_lawsuit := randf()
		if randi_range(1, 6) > ConceptRules.shield_threshold(0):
			seed(seed_try)
			break
	_resolve_landing(1, 30)  # Судебный иск, ILS loss, половина адвокату
	var lawsuit_loss := clampi(int(tiles[30]["loss"]), 200, 3500)
	var lawsuit_cut := int(floor(float(lawsuit_loss) * PENALTY_PROFESSION_SHARE))
	var lawyer_winners := (1 if int(players[bot_id]["money"]) == 10000 + lawsuit_cut else 0) + (1 if int(players[bot2_id]["money"]) == 10000 + lawsuit_cut else 0)
	penalty_ok = penalty_ok and int(players[1]["money"]) == 10000 - lawsuit_loss and lawyer_winners == 1
	# Адвоката ни у кого нет: вся сумма в банк.
	players[bot_id]["professions"] = []
	players[bot2_id]["professions"] = []
	players[1]["money"] = 10000
	for seed_try in range(1000):
		seed(seed_try)
		var _probe_bank := randf()
		if randi_range(1, 6) > ConceptRules.shield_threshold(0):
			seed(seed_try)
			break
	_resolve_landing(1, 30)
	penalty_ok = penalty_ok and int(players[1]["money"]) == 10000 - lawsuit_loss
	# Единственный адвокат — сам плательщик: его половина не платится.
	players[1]["professions"] = ["адвокат"]
	players[1]["money"] = 10000
	players[1]["skip_next"] = false
	for seed_try in range(1000):
		seed(seed_try)
		var _probe_self := randf()
		if randi_range(1, 6) > ConceptRules.shield_threshold(0):
			seed(seed_try)
			break
	_resolve_landing(1, 38)
	penalty_ok = penalty_ok and int(players[1]["money"]) == 10000 - (prison_loss - lawyer_cut) + int(floor(float(prison_loss - lawyer_cut) * 0.5)) and bool(players[1]["skip_next"])
	players[1]["professions"] = []
	players[1]["skip_next"] = false
	pending = {}
	ok = ok and penalty_ok
	checks.append("penalty_profession_income")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	checks.append("lawyer_profession")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Комиссия банкира: 5% с банковских операций, своя операция — без
	# комиссии себе, несколько банкиров — розыгрыш одного получателя.
	for pid in player_order:
		players[pid]["professions"] = []
		players[pid]["money"] = 1000
	players[bot_id]["professions"] = ["банкир"]
	var commission_result := _banker_commission(1, 200, "test")
	var commission_ok := int(commission_result.get("commission", 0)) == 2 and int(players[bot_id]["money"]) == 1002 and int(players[1]["money"]) == 1000
	commission_result = _banker_commission(bot_id, 200, "test")
	commission_ok = commission_ok and int(commission_result.get("commission", 0)) == 0 and int(players[bot_id]["money"]) == 1002
	players[bot2_id]["professions"] = ["банкир"]
	players[bot_id]["money"] = 1000
	players[bot2_id]["money"] = 1000
	seed(4242)
	commission_result = _banker_commission(1, 400, "test")
	var banker_winners := (1 if int(players[bot_id]["money"]) == 1004 else 0) + (1 if int(players[bot2_id]["money"]) == 1004 else 0)
	commission_ok = commission_ok and int(commission_result.get("commission", 0)) == 4 and banker_winners == 1
	commission_ok = commission_ok and int(stats.get("banker_commission_total", 0)) >= 6
	for pid in player_order:
		players[pid]["professions"] = []
	ok = ok and commission_ok
	checks.append("banker_commission")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Переоценка: общая стоимость предприятий точно не меняется.
	enterprise_values.clear()
	enterprise_changes.clear()
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise":
			enterprise_values[str(i)] = int(tiles[i].get("value", 0))
	var total_before := _enterprise_total_value()
	seed(777)
	_revalue_enterprises(1)
	ok = ok and _enterprise_total_value() == total_before
	var reval_log_ok := false
	for entry in log_lines:
		var entry_text := _render_log_entry(entry, "ru")
		if entry_text.contains("◆ Переоценка в конце круга 1") and entry_text.contains("→") and entry_text.contains("нулевая сумма"):
			reval_log_ok = int(entry.get("lap", 0)) == 1
	ok = ok and reval_log_ok
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise":
			ok = ok and _enterprise_value(i) >= 8000 and _enterprise_value(i) <= 36000
			ok = ok and absi(int(enterprise_changes.get(str(i), 0))) <= 21
	# Дивиденды после переоценки считаются от новой цены.
	enterprise_values["21"] = int(tiles[21]["value"]) * 2  # Банк подорожал вдвое
	players[1]["shares"] = {"21": int(tiles[21]["value"]) / 2}
	players[1]["money"] = 0
	ok = ok and absi(_share_value(1) - int(tiles[21]["value"])) <= 1
	players[1]["cards"] = {}
	var dividend_after := _pay_dividends(1)
	ok = ok and dividend_after == int(round(float(int(tiles[21]["value"])) * 2600.0 / 18000.0)) and int(players[1]["money"]) == dividend_after
	enterprise_values.clear()
	enterprise_changes.clear()
	for i in tiles.size():
		if str(tiles[i].get("type", "")) == "enterprise":
			enterprise_values[str(i)] = int(tiles[i].get("value", 0))
	checks.append("revaluation")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Испытание при убытке бизнеса: устоять = полный убыток и +3 очк.
	players[1]["employer"] = 0
	players[1]["shares"] = {}
	players[1]["money"] = 1000
	players[1]["points"] = 0
	players[1]["joy"] = 0
	pending = {}
	var trial_result := _apply_business(1, -100, 200, 21, true)
	ok = ok and trial_result < 0 and int(players[1]["money"]) == 1000 and str(pending.get("kind", "")) == "trial" and int(pending.get("points_withstand", 0)) > 0
	_host_trial(1, true)
	ok = ok and int(players[1]["money"]) == 1000 + trial_result and int(players[1]["points"]) > 0 and pending.is_empty()
	# Схитрить: половина убытка и −10 очк.
	players[1]["money"] = 1000
	players[1]["points"] = 20
	_apply_business(1, -60, 200, 21, true)
	ok = ok and str(pending.get("kind", "")) == "trial" and int(pending.get("loss", 0)) > 0
	_host_trial(1, false)
	ok = ok and int(players[1]["money"]) < 1000 and int(players[1]["points"]) < 20
	# Хозяин предприятия испытания не получает: бизнес всегда прибыльный.
	players[1]["shares"] = {"21": int(tiles[21]["value"]) / 2 + 1}
	players[1]["points"] = 0
	players[1]["joy"] = 0
	players[1]["money"] = 1000
	pending = {}
	_apply_business(1, -100, 200, 21, true)
	ok = ok and pending.is_empty() and int(players[1]["money"]) > 1000
	# По контракту очки за устояние делятся пополам, штраф за хитрость не делится.
	players[1]["shares"] = {}
	players[1]["employer"] = bot_id
	players[1]["money"] = 1000
	players[1]["points"] = 0
	players[bot_id]["points"] = 0
	players[1]["joy"] = 0
	_apply_business(1, -100, 100, 21, true)
	ok = ok and int(pending.get("points_withstand", 0)) > 0
	_host_trial(1, true)
	ok = ok and int(players[1]["points"]) > 0 and int(players[bot_id]["points"]) > 0
	players[1]["employer"] = 0
	checks.append("trial")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Журнал по кругам: записи группируются по страницам кругов.
	var saved_log := log_lines.duplicate(true)
	log_lines = [
		{"lap": 1, "text": "а"},
		{"lap": 2, "text": "б"},
		{"lap": 1, "text": "в"},
	]
	ok = ok and _log_max_lap() == 2 and _log_entries_for_lap(1).size() == 2 and _log_entries_for_lap(2).size() == 1 and _log_entries_for_lap(3).is_empty()
	log_lines = saved_log
	checks.append("log_pages")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Тест-кнопка: случайный прогон завершает круг для всех игроков.
	# v1.8 регрессии: панель игроков фиксированного размера с прокруткой
	# (4 игрока с навыками не расширяют её поверх поля) и клетки нажимаются
	# во время теста, после ручной остановки и после естественного финиша.
	event_chance = EVENT_CHANCE
	profession_event_chance = PROFESSION_EVENT_CHANCE
	bot_count_option.select(2)  # 3 бота, всего 4 игрока
	_on_bot_pressed()
	total_laps = 10  # чтобы партия не закончилась раньше тестового круга
	for pid_variant in player_order:
		var pid := int(pid_variant)
		players[pid]["skills"] = ["шохет", "цадик"]
		players[pid]["skill_levels"] = {"шохет": 2, "цадик": 1}
		players[pid]["skills_claimed"] = 2
		players[pid]["professions"] = ["повар", "банкир"]
		players[pid]["profession_levels"] = {"повар": 1, "банкир": 2}
		players[pid]["professions_claimed"] = 2
		players[pid]["points"] = 180
	_players_signature = ""
	_refresh_ui()
	await get_tree().process_frame
	await get_tree().process_frame
	var panel_ok := players_scroll != null and player_order.size() == 4
	panel_ok = panel_ok and (players_scroll.size.x > 170.0 or not right_sidebar.visible)
	panel_ok = panel_ok and (not right_sidebar.visible or (players_scroll.size.y > 0.0 and players_scroll.size.y <= player_info_panel.size.y))
	# п.6+11: кнопки-имени сверху видны, информация одного игрока ниже.
	panel_ok = panel_ok and players_tabs.get_child_count() == 4 and players_box.get_child_count() == 1
	panel_ok = panel_ok and (not right_sidebar.visible or players_tabs.get_global_rect().position.y < players_scroll.get_global_rect().position.y)
	panel_ok = panel_ok and main_layout != null and main_layout.get_child_count() == 1 and not right_sidebar.visible
	panel_ok = panel_ok and centre_log_panel != null and centre_log_panel.is_visible_in_tree()
	for tile_i in tiles.size():
		panel_ok = panel_ok and tile_panels[tile_i].mouse_filter == Control.MOUSE_FILTER_STOP
	ok = ok and panel_ok
	# Прокрутка пальцем за любую часть списка (кнопки игроков раньше
	# перехватывали касание): перетаскивание двигает список и не
	# открывает карточку игрока; стрелки ▲▼ прокручивают по шагу.
	players_scroll.scroll_vertical = 0
	_update_players_scroll_buttons()
	popup_overlay.visible = false
	var drag_point := players_scroll.get_global_rect().position + Vector2(120, 50)  # п.11: область информации ниже вкладок-имён
	var press_touch := InputEventScreenTouch.new()
	press_touch.pressed = true
	press_touch.position = drag_point
	_input(press_touch)
	var drag_touch := InputEventScreenDrag.new()
	drag_touch.position = drag_point + Vector2(0, -140)
	_input(drag_touch)
	var release_touch := InputEventScreenTouch.new()
	release_touch.pressed = false
	release_touch.position = drag_point + Vector2(0, -140)
	_input(release_touch)
	# v4.3: панель игроков на всю высоту — содержимое может влезать целиком.
	var scroll_max430 := maxi(int(players_box.get_combined_minimum_size().y - players_scroll.size.y), 0)
	panel_ok = (players_scroll.scroll_vertical > 0 or scroll_max430 == 0 or not right_sidebar.visible) and not popup_overlay.visible
	panel_ok = panel_ok and players_scroll.get_v_scroll_bar().custom_minimum_size.x >= 28.0
	panel_ok = panel_ok and players_up_button != null and players_down_button != null
	_players_scroll_by(-10000)
	panel_ok = panel_ok and players_scroll.scroll_vertical == 0 and players_up_button.disabled
	players_down_button.pressed.emit()
	panel_ok = panel_ok and (players_scroll.scroll_vertical > 0 or scroll_max430 == 0 or not right_sidebar.visible)
	ok = ok and panel_ok
	if not panel_ok: print("PANEL_DIAG scroll=",players_scroll.scroll_vertical," max=",scroll_max430," bar=",players_scroll.get_v_scroll_bar().custom_minimum_size.x," updis=",players_up_button.disabled," popup=",popup_overlay.visible)
	checks.append("players_panel_scroll")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	var tile_mouse := InputEventMouseButton.new()
	tile_mouse.pressed = true
	tile_mouse.button_index = MOUSE_BUTTON_LEFT
	var tile_touch := InputEventScreenTouch.new()
	tile_touch.pressed = true
	_start_test_run(false)
	ok = ok and test_run_active
	_on_tile_gui_input(tile_mouse, 21)
	ok = ok and popup_overlay.visible
	popup_overlay.visible = false
	for manual_step in 3:
		if test_run_active:
			_test_run_step_and_check()
	_on_test_stop_pressed()
	await get_tree().process_frame
	ok = ok and not test_run_active and not question_overlay.visible and not popup_overlay.visible
	_on_tile_gui_input(tile_touch, 21)
	ok = ok and popup_overlay.visible
	popup_overlay.visible = false
	checks.append("tile_tap_after_test_stop")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# v1.10: все 40 клеток открывают карточку касанием (включая левый и
	# правый края), а эмулированная мышь того же касания по затемнению
	# вне окна не закрывает карточку мгновенно.
	var all_tiles_ok := tile_icons.size() == tiles.size()
	for tile_i in tiles.size():
		all_tiles_ok = all_tiles_ok and str(tiles[tile_i].get("icon", "")) != ""
		all_tiles_ok = all_tiles_ok and tile_icons[tile_i].icon_kind == str(tiles[tile_i].get("icon", ""))
		all_tiles_ok = all_tiles_ok and board_panel.get_global_rect().encloses(tile_panels[tile_i].get_global_rect())
		_last_tile_tap_index = -1
		popup_overlay.visible = false
		_on_tile_gui_input(tile_touch, tile_i)
		all_tiles_ok = all_tiles_ok and popup_overlay.visible and popup_title.text == _tile_name(tile_i)
		# Двойное событие: эмулированная мышь по затемнению вне окна.
		var dim_mouse := InputEventMouseButton.new()
		dim_mouse.pressed = true
		dim_mouse.button_index = MOUSE_BUTTON_LEFT
		_on_overlay_dim_input(dim_mouse, popup_overlay)
		all_tiles_ok = all_tiles_ok and popup_overlay.visible
	popup_overlay.visible = false
	# После паузы нажатие вне окна закрывает карточку как обычно.
	_show_tile_popup(15)
	popup_opened_msec = Time.get_ticks_msec() - 1000
	var dim_mouse2 := InputEventMouseButton.new()
	dim_mouse2.pressed = true
	dim_mouse2.button_index = MOUSE_BUTTON_LEFT
	_on_overlay_dim_input(dim_mouse2, popup_overlay)
	all_tiles_ok = all_tiles_ok and not popup_overlay.visible
	ok = ok and all_tiles_ok
	checks.append("tile_tap_all_sides")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	checks.append("tile_icons")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# v1.11: правила на трёх языках, статистика и покупка до трети акций.
	var rules_ok := true
	for lang in I18n.LANGS:
		var rules_text := RulesText.rules_for(lang)
		rules_ok = rules_ok and rules_text.length() > 3000
	rules_ok = rules_ok and RulesText.rules_for("ru").contains("33%") and RulesText.rules_for("en").contains("one-third") and RulesText.rules_for("he").contains("33%")
	_open_rules_overlay()
	rules_ok = rules_ok and rules_overlay.visible and rules_section_box.get_child_count() == _rules_sections(language).size() and rules_body.text == _bidi(str(_rules_sections(language)[rules_section_index]))
	rules_overlay.visible = false
	ok = ok and rules_ok
	checks.append("rules_i18n")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Покупка: кафе ILS value, 33% nominal at base price.
	# Роль фиксируем: переговоры зависят от рейтинга, тест детерминирован.
	players[1]["role"] = "businessman"
	players[1]["points"] = 0
	weights_random_enabled = false  # переговоры детерминированы: принятие по рыночной цене
	enterprise_values["15"] = int(tiles[15]["value"])
	var cafe_nominal33 := _buy_nominal(15, 33)
	for pid in player_order:
		players[pid]["shares"] = {}
	players[1]["money"] = 200000
	players[1]["employer"] = 0
	pending = {}
	_resolve_landing(1, 15)
	ok = ok and str(pending.get("kind", "")) == "buy_shares" and _buy_max_percent(1, 15) == 33
	ok = ok and _host_buy_shares(1, 33) and _shares_of(1, 15) == cafe_nominal33 and int(players[1]["money"]) == 200000 - cafe_nominal33
	ok = ok and str(pending.get("kind", "")) == "action"
	# Вторая покупка доводит до контрольного пакета.
	players[1]["money"] = 200000
	pending = {"kind": "buy_shares", "actor": 1, "tile": 15}
	ok = ok and _host_buy_shares(1, 33) and _shares_of(1, 15) == cafe_nominal33 * 2 and _majority_owner(15) == 1
	# Нельзя купить больше трети за раз: 40% обрезается до 33%.
	for pid in player_order:
		players[pid]["shares"] = {}
	players[1]["money"] = 200000
	pending = {"kind": "buy_shares", "actor": 1, "tile": 15}
	ok = ok and _host_buy_shares(1, 40) and _shares_of(1, 15) == cafe_nominal33
	# Нельзя купить сверх свободного пула или денег; пропуск работает.
	players[bot_id]["shares"] = {"15": int(tiles[15]["value"]) - _buy_nominal(15, 12)}
	players[1]["shares"] = {}
	players[1]["money"] = 200000
	pending = {"kind": "buy_shares", "actor": 1, "tile": 15}
	ok = ok and _buy_max_percent(1, 15) == 12 and not _host_buy_shares(1, 33)
	ok = ok and str(pending.get("kind", "")) == "buy_shares" and _host_buy_shares(1, 0) and str(pending.get("kind", "")) == "action"
	players[bot_id]["shares"] = {}
	players[1]["money"] = _buy_cost(15, 12)
	pending = {"kind": "buy_shares", "actor": 1, "tile": 15}
	ok = ok and _buy_max_percent(1, 15) == 12 and not _host_buy_shares(1, 33) and int(players[1]["money"]) == _buy_cost(15, 12)
	_host_buy_shares(1, 0)
	players[1]["money"] = 200000
	pending = {}
	checks.append("buy_shares_third")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Статистика: счётчики игрока и предприятия, текст окна.
	var stats_text := _statistics_text()
	var stats_ok := int(_stat_player(1).get("share_purchases_count", 0)) >= 3
	stats_ok = stats_ok and int(_stat_enterprise(15).get("landings", 0)) >= 1
	stats_ok = stats_ok and int(_stat_enterprise(15).get("shares_bought", 0)) >= cafe_nominal33 * 2
	stats_ok = stats_ok and stats_text.contains(_tile_name(15)) and stats_text.contains(_tr("stats_enterprises"))
	stats_tab = "details"
	_open_stats_overlay()
	stats_ok = stats_ok and stats_overlay.visible and stats_body.text.length() > 500
	stats_overlay.visible = false
	stats_tab = "resources"
	ok = ok and stats_ok
	checks.append("game_statistics")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# v1.12: листание карточек стрелками и свайпом, озвучка.
	var paging_ok := true
	_show_tile_popup(39)
	paging_ok = paging_ok and popup_overlay.visible and popup_prev_button.visible and popup_next_button.visible
	_popup_page(1)
	paging_ok = paging_ok and popup_tile_index == 0 and popup_title.text == _tile_name(0)
	_popup_page(-1)
	paging_ok = paging_ok and popup_tile_index == 39 and popup_title.text == _tile_name(39)
	popup_next_button.pressed.emit()
	paging_ok = paging_ok and popup_tile_index == 0
	# Горизонтальный свайп листает, вертикальный — нет (прокрутка).
	await get_tree().process_frame
	var swipe_point := (popup_overlay.get_child(1) as Control).get_global_rect().get_center()
	var swipe_press := InputEventScreenTouch.new()
	swipe_press.pressed = true
	swipe_press.position = swipe_point
	_input(swipe_press)
	var swipe_drag := InputEventScreenDrag.new()
	swipe_drag.position = swipe_point + Vector2(-120, 0)
	_input(swipe_drag)
	var swipe_release := InputEventScreenTouch.new()
	swipe_release.pressed = false
	swipe_release.position = swipe_point + Vector2(-120, 0)
	_input(swipe_release)
	paging_ok = paging_ok and popup_tile_index == 1
	_last_popup_swipe_msec = 0
	var v_press := InputEventScreenTouch.new()
	v_press.pressed = true
	v_press.position = swipe_point
	_input(v_press)
	var v_drag := InputEventScreenDrag.new()
	v_drag.position = swipe_point + Vector2(0, -120)
	_input(v_drag)
	var v_release := InputEventScreenTouch.new()
	v_release.pressed = false
	v_release.position = swipe_point + Vector2(0, -120)
	_input(v_release)
	paging_ok = paging_ok and popup_tile_index == 1
	# Карточка игрока листается по кругу списка игроков.
	_show_player_popup(int(player_order[0]))
	paging_ok = paging_ok and popup_kind == "player" and popup_prev_button.visible
	_popup_page(1)
	paging_ok = paging_ok and popup_player_id == int(player_order[1])
	_popup_page(-1)
	_popup_page(-1)
	paging_ok = paging_ok and popup_player_id == int(player_order[player_order.size() - 1])
	popup_overlay.visible = false
	ok = ok and paging_ok
	checks.append("card_paging")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Озвучка: шаблоны на трёх языках, настройки сохраняются, очередь
	# событий форматируется на языке устройства. Реальный звук в
	# headless не проверяется (нет голоса телефона).
	var narration_ok := true
	for key in I18n.STRINGS.keys():
		if str(key).begins_with("narr_"):
			for lang in I18n.LANGS:
				narration_ok = narration_ok and I18n.t(str(key), lang).strip_edges() != "" and I18n.t(str(key), lang) != str(key)
	narration_ok = narration_ok and I18n.STRINGS.has("narration") and I18n.STRINGS.has("narration_rate")
	var saved_narration := narration_enabled
	var saved_rate := narration_rate
	_on_narration_toggled(false)
	narration_ok = narration_ok and not narration_enabled
	_on_narration_rate_changed(1.25)
	narration_ok = narration_ok and is_equal_approx(narration_rate, 1.25)
	var cfg_check := ConfigFile.new()
	narration_ok = narration_ok and cfg_check.load("user://settings.cfg") == OK
	narration_ok = narration_ok and bool(cfg_check.get_value("appearance", "narration_enabled", true)) == false
	narration_ok = narration_ok and is_equal_approx(float(cfg_check.get_value("appearance", "narration_rate", 1.0)), 1.25)
	_on_narration_toggled(saved_narration)
	_on_narration_rate_changed(saved_rate)
	narration_ok = narration_ok and not I18n.t("narr_roll", "ru").contains("%d и %d") and _narration_text({"key": "narr_roll", "args": [{"player": 1}, {"tile": 15}]}).contains(_tile_name(15))
	var narr_text := _narration_text({"key": "narr_penalty", "args": [{"player": 1}, 90, {"tile": 37}, 45, {"player": int(player_order[1])}]})
	narration_ok = narration_ok and narr_text.contains("90") and narr_text.contains("45")
	var counter_before := narration_counter
	_queue_narration("narr_turn", [{"player": 1}])
	narration_ok = narration_ok and narration_counter == counter_before + 1
	ok = ok and narration_ok
	checks.append("narration_tts")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	_start_test_run(false)
	ok = ok and test_run_active
	var test_steps := 0
	while test_run_active and phase == "playing" and test_steps <= TEST_RUN_MAX_STEPS:
		var ended := _test_run_step_and_check()
		test_steps += 1
		if ended:
			break
		if test_steps % 10 == 0:
			await get_tree().process_frame
	ok = ok and not test_run_active and phase == "playing" and test_steps <= TEST_RUN_MAX_STEPS
	ok = ok and pending.is_empty() and not has_rolled
	for peer_id in player_order:
		ok = ok and int(players[peer_id].get("laps", 0)) >= 1
	ok = ok and _log_max_lap() >= 2 and not _log_entries_for_lap(1).is_empty()
	await get_tree().process_frame
	_on_tile_gui_input(tile_mouse, 7)
	ok = ok and popup_overlay.visible and not question_overlay.visible
	popup_overlay.visible = false
	checks.append("test_run")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Победитель по очкам заповедей; при равенстве — деньги + акции.
	bot_count_option.select(1)  # обратно 2 бота для проверок ниже
	_on_bot_pressed()
	var win_bot1 := int(player_order[1])
	var win_bot2 := int(player_order[2])
	players[1]["points"] = 100
	players[1]["money"] = 10
	players[1]["shares"] = {}
	players[win_bot1]["points"] = 120
	players[win_bot1]["money"] = 0
	players[win_bot1]["shares"] = {}
	players[win_bot2]["points"] = 120
	players[win_bot2]["money"] = 500
	players[win_bot2]["shares"] = {}
	_finish_game()
	ok = ok and int(standings[0]["id"]) == win_bot2 and int(standings[1]["id"]) == win_bot1 and int(standings[2]["id"]) == 1
	checks.append("winner_by_points")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Полная партия на 3 круга: все игроки принимают решения как боты.
	_on_bot_pressed()
	var steps := 0
	while phase == "playing" and steps < 2000:
		var actor := _pending_actor()
		if actor <= 0 or not players.has(actor):
			actor = _current_player_id()
		_perform_bot_step(actor)
		steps += 1
		if steps % 10 == 0:
			await get_tree().process_frame
	ok = ok and phase == "finished" and standings.size() == 3
	ok = ok and int(stats["business"]) > 0 and int(stats["tithe"]) > 0
	checks.append("full_game")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Сериализация состояния, которую использует мультиплеер.
	sync_state(_make_state())
	ok = ok and phase == "finished" and standings.size() == 3 and player_order.size() == 3
	checks.append("sync")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Локализация: все ключи UI есть на трёх языках, клетки/навыки/события/
	# испытания/вопросы переведены полностью.
	var i18n_ok := true
	for key in I18n.STRINGS.keys():
		var values: Array = I18n.STRINGS[key]
		if values.size() != 3:
			i18n_ok = false
		else:
			for value in values:
				if str(value).strip_edges() == "":
					i18n_ok = false
	i18n_ok = i18n_ok and I18n.TILE_NAMES.size() == tiles.size()
	for i in tiles.size():
		if not I18n.TILE_NAMES.has(int(tiles[i].get("id", i))):
			i18n_ok = false
		if str(tiles[i].get("skill", "")) != "" and not I18n.EVENT_NAMES.has(int(tiles[i].get("id", i))):
			i18n_ok = false
		if str(tiles[i].get("type", "")) == "enterprise":
			if str(tiles[i].get("profession", "")) == "" or not I18n.SERVICE_EVENT_NAMES.has(int(tiles[i].get("id", i))):
				i18n_ok = false
	i18n_ok = i18n_ok and I18n.SKILL_NAMES.size() == SKILLS.size()
	for skill in SKILLS:
		if not I18n.SKILL_NAMES.has(skill):
			i18n_ok = false
	i18n_ok = i18n_ok and I18n.PROFESSION_NAMES.size() == PROFESSIONS.size()
	for profession in PROFESSIONS:
		if not I18n.PROFESSION_NAMES.has(profession):
			i18n_ok = false
	i18n_ok = i18n_ok and I18n.TRIAL_TEXTS.size() == BoardData.TRIALS.size()
	var ru_questions := Questions.get_questions()
	i18n_ok = i18n_ok and I18n.QUESTIONS_HE.size() == ru_questions.size() and I18n.QUESTIONS_EN.size() == ru_questions.size()
	for i in ru_questions.size():
		for table in [I18n.QUESTIONS_HE, I18n.QUESTIONS_EN]:
			if i < table.size():
				var entry: Array = table[i]
				if str(entry[0]).strip_edges() == "" or (entry[1] as Array).size() != (ru_questions[i]["options"] as Array).size() or str(entry[2]).strip_edges() == "":
					i18n_ok = false
	i18n_ok = i18n_ok and I18n.t("app_title", "he") != I18n.t("app_title", "ru")
	# Структурированный журнал: каждый шаблон на иврите/английском без
	# кириллицы (имя игрока здесь латинское/бот; введённое игроком имя
	# показывается как есть и шаблонной утечкой не считается).
	var cyrillic := RegEx.new()
	cyrillic.compile("[А-Яа-яЁё]")
	for key in I18n.LOG_TEMPLATES.keys():
		var values: Array = I18n.LOG_TEMPLATES[key]
		if values.size() != 3:
			i18n_ok = false
			continue
		for lang in ["he", "en"]:
			if cyrillic.search(str(values[I18n.lang_index(lang)])) != null:
				i18n_ok = false
	for key in I18n.STRINGS.keys():
		if str(key) == "language":
			continue  # подпись селектора языка намеренно трёхъязычная
		var values: Array = I18n.STRINGS[key]
		if values.size() == 3:
			for lang in ["he", "en"]:
				if cyrillic.search(str(values[I18n.lang_index(lang)])) != null:
					i18n_ok = false
	for key in I18n.LOG_TEMPLATES.keys():
		for lang in ["he", "en"]:
			var template := I18n.log_template(str(key), lang)
			var placeholder_count := template.count("%s") + template.count("%d") + template.count("%.1f")
			var generic_args: Array = []
			for i in placeholder_count:
				generic_args.append(1)
			var rendered_all := _render_log_template(str(key), generic_args, lang)
			if cyrillic.search(rendered_all) != null:
				i18n_ok = false
	var sample_args := {
		"banker_commission": [{"player": 1001}, 12, {"operation": "dividends"}, 1200, {"template": "banker_commission_lottery", "args": []}],
		"dice_move": [{"player": 1001}, 3, {"tile": 15}],
		"event_owner": [{"event": 1, "confession": "islam"}, {"tile": 1}, {"ability": "имам"}, {"player": 1002}, 85, {"player": 1001}, 6, 2, {"template": "", "args": []}],
		"service_lottery": [{"service_event": 15}, {"tile": 15}, {"ability": "повар"}, {"player": 1002}, 100, {"player": 1001}, 2, 2, {"template": "", "args": []}],
		"answer_wrong": [{"player": 1001}, 1, {"q_answer": ["christianity", 0]}, {"q_explain": ["christianity", 0]}],
		"trial_cheat": [{"trial": 0}, {"player": 1001}, 50, 100, 6],
		"revaluation": [1, 16800, {"reval_changes": [[21, 1000, 1100, 100, 10]], "unchanged": 19}],
		"donation": [{"player": 1001}, {"donation_parts": [["cash", 100], ["shares", 21, 50, 55]]}, 9],
		"loss_tile": [{"tile": 8}, {"player": 1002}, 90, 90, "1.0", {"template": "loss_cut", "args": [45, {"ability": "врач"}, {"player": 1001}]}],
		"joined_game": [{"name": "Yuri"}, {"role": "sage"}, {"confession": "islam"}],
	}
	for key in sample_args.keys():
		for lang in ["he", "en"]:
			var rendered := _render_log_template(str(key), sample_args[key], lang)
			if cyrillic.search(rendered) != null:
				i18n_ok = false
	# Bidi: числа/проценты/диапазоны/IP изолируются в иврите, ru/en без изменений.
	var bidi_sample := I18n.bidi_numbers("טווח −20%…+20%, מקדם ×1.5, מחיר 1200, IP 192.168.1.20:7777, סיבוב 2/10", "he")
	i18n_ok = i18n_ok and bidi_sample.contains("\u2066−20%…+20%\u2069") and bidi_sample.contains("\u20661.5\u2069") and bidi_sample.contains("\u20661200\u2069") and bidi_sample.contains("\u2066192.168.1.20:7777\u2069") and bidi_sample.contains("\u20662/10\u2069")
	i18n_ok = i18n_ok and I18n.bidi_numbers("диапазон −20%…+20%", "ru") == "диапазон −20%…+20%"
	i18n_ok = i18n_ok and I18n.bidi_numbers(bidi_sample, "he") == bidi_sample
	ok = ok and i18n_ok
	checks.append("i18n")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	checks.append("structured_log")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	checks.append("bidi_numbers")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Конфессии: наборы вопросов 3 конфессии × 3 языка по 36, лидеры равны
	# (порог 120, плата 85), выбор навыков фильтруется по конфессии,
	# событие наставника адаптируется (мечеть/имам, церковь/священник).
	var confession_ok := true
	for confession in CONFESSIONS:
		for lang in I18n.LANGS:
			var questions := _questions_for(str(confession), str(lang))
			confession_ok = confession_ok and questions.size() == 36
			for question in questions:
				confession_ok = confession_ok and str(question.get("q", "")).strip_edges() != "" and str(question.get("explain", "")).strip_edges() != ""
				var options: Array = question.get("options", [])
				confession_ok = confession_ok and options.size() >= 3 and int(question.get("answer", -1)) >= 0 and int(question.get("answer", -1)) < options.size()
		var leader := _leader_skill(str(confession))
		confession_ok = confession_ok and int(SKILL_THRESHOLDS[leader]) == 120 and int(EVENT_PAY[leader]) == 95
	confession_ok = confession_ok and _leader_skill("judaism") == "цадик" and _leader_skill("islam") == "имам" and _leader_skill("christianity") == "священник"
	var saved_confession_before := str(players[1].get("confession", "judaism"))
	players[1]["confession"] = "islam"
	players[1]["skills"] = []
	confession_ok = confession_ok and "имам" in _all_choices(1, "spiritual") and "цадик" not in _all_choices(1, "spiritual") and "священник" not in _all_choices(1, "spiritual") and "шохет" in _all_choices(1, "spiritual")
	confession_ok = confession_ok and _event_skill_for(1, 4) == "имам" and _event_name_for(1, 4) == I18n.worship_event_name("islam", "worship", language)
	players[1]["confession"] = "christianity"
	confession_ok = confession_ok and _event_skill_for(1, 4) == "священник" and _event_name_for(1, 4) == I18n.worship_event_name("christianity", "worship", language)
	players[1]["confession"] = saved_confession_before
	ok = ok and confession_ok
	checks.append("confessions")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# Темы: каждая тема из списка есть в THEMES, её название переведено
	# на все три языка, а у голубой темы текст контрастен на всех
	# поверхностях (отношение контраста WCAG >= 4.5).
	var themes_ok := THEME_ORDER.has("blue")
	for theme_id in THEME_ORDER:
		themes_ok = themes_ok and THEMES.has(theme_id)
		for lang in I18n.LANGS:
			themes_ok = themes_ok and I18n.t("theme_" + str(theme_id), lang).strip_edges() != "" and I18n.t("theme_" + str(theme_id), lang) != "theme_" + str(theme_id)
	var blue_text := Color.html(str(THEMES["blue"]["text"]))
	for surface in ["bg", "panel", "centre", "tile"]:
		var surface_colour := Color.html(str(THEMES["blue"][surface]))
		themes_ok = themes_ok and _contrast_ratio(blue_text, surface_colour) >= 4.5
	ok = ok and themes_ok
	checks.append("themes")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])


	# v1.14 новые пункты: взаимное расторжение, авто-ход, анимация,
	# автоподстановка хоста, реконнект, 8 игроков и смешанное лобби.
	bot_count_option.select(1)
	_on_bot_pressed()
	total_laps = 10
	var mutual_ok := true
	var mutual_bot := int(player_order[1])
	current_index = 0
	has_rolled = false
	pending = {}
	players[1]["money"] = 800
	players[mutual_bot]["money"] = 800
	players[1]["employer"] = mutual_bot
	players[1]["contract_laps_left"] = 2
	mutual_ok = mutual_ok and _host_contract_end_offer(1, 1) and str(pending.get("kind", "")) == "contract_end_offer" and _pending_actor() == mutual_bot
	_host_contract_end_response(mutual_bot, false)
	mutual_ok = mutual_ok and int(players[1]["employer"]) == mutual_bot and pending.is_empty()
	mutual_ok = mutual_ok and _host_contract_end_offer(1, 1)
	_host_contract_end_response(mutual_bot, true)
	mutual_ok = mutual_ok and int(players[1]["employer"]) == 0 and int(players[1]["money"]) == 800
	# Предложение со стороны работодателя.
	players[mutual_bot]["employer"] = 1
	players[mutual_bot]["contract_laps_left"] = 2
	mutual_ok = mutual_ok and _host_contract_end_offer(1, mutual_bot) and _pending_actor() == mutual_bot
	_host_contract_end_response(mutual_bot, true)
	mutual_ok = mutual_ok and int(players[mutual_bot]["employer"]) == 0
	ok = ok and mutual_ok
	checks.append("mutual_contract_end")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Авто-окончание хода: включено — ход уходит сам; выключено — ждёт кнопку.
	current_index = 0
	has_rolled = true
	pending = {}
	auto_end_turn = true
	_maybe_auto_end_turn()
	await get_tree().process_frame
	await get_tree().process_frame
	var auto_ok := _current_player_id() != 1
	auto_end_turn = false
	current_index = 0
	has_rolled = true
	pending = {}
	_refresh_ui()
	await get_tree().process_frame
	auto_ok = auto_ok and _current_player_id() == 1
	_host_end_turn(1)
	auto_ok = auto_ok and _current_player_id() != 1
	ok = ok and auto_ok
	checks.append("auto_end_turn")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Анимация фишки: выключена — сразу на клетке; включена — очередь шагов.
	displayed_pos[1] = 0
	anim_queues[1] = []
	token_animation_enabled = false
	_queue_token_animation(1, 5)
	var anim_ok := int(displayed_pos[1]) == 5 and (anim_queues[1] as Array).is_empty()
	token_animation_enabled = true
	displayed_pos[1] = 0
	anim_queues[1] = []
	_queue_token_animation(1, 5)
	anim_ok = anim_ok and (anim_queues[1] as Array).size() == 5
	ok = ok and anim_ok
	checks.append("token_animation_setting")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Автоподстановка хоста: один найденный подставляется, ручной IP не затирается,
	# несколько показываются списком с временем отклика.
	discovered_hosts = {"192.168.1.20": {"name": "HostA", "seen_msec": Time.get_ticks_msec()}}
	join_ip_edit.text = ""
	auto_filled_host_ip = ""
	_rebuild_discovered_buttons()
	var discovery_ok := join_ip_edit.text == "192.168.1.20" and auto_filled_host_ip == "192.168.1.20"
	join_ip_edit.text = "10.0.0.9"
	discovered_hosts["192.168.1.21"] = {"name": "HostB", "seen_msec": Time.get_ticks_msec() - 2000}
	_rebuild_discovered_buttons()
	discovery_ok = discovery_ok and join_ip_edit.text == "10.0.0.9" and discovered_box.get_child_count() >= 2
	var discovery_text := ""
	for child in discovered_box.get_children():
		if child is Button:
			discovery_text += child.text + "|"
	discovery_ok = discovery_ok and discovery_text.contains("192.168.1.20") and discovery_text.contains("сек")
	discovered_hosts.clear()
	_rebuild_discovered_buttons()
	ok = ok and discovery_ok
	checks.append("host_autofill_discovery")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Реконнект: состояние сохраняется, новый peer id подменяет старый.
	bot_count_option.select(1)
	_on_bot_pressed()
	total_laps = 10
	var reconnect_bot := int(player_order[1])
	players[reconnect_bot]["money"] = 777
	players[reconnect_bot]["position"] = 9
	players[reconnect_bot]["left"] = true
	players[reconnect_bot]["is_bot"] = false
	players[reconnect_bot]["name"] = "Reconnecter"
	host_identity_tokens[reconnect_bot] = "token-123"
	disconnected_identities["token-123"] = reconnect_bot
	var reconnect_ok := _try_reconnect(555001, "Reconnecter", "token-123")
	reconnect_ok = reconnect_ok and players.has(555001) and int(players[555001]["money"]) == 777 and int(players[555001]["position"]) == 9 and not bool(players[555001]["left"])
	reconnect_ok = reconnect_ok and 555001 in player_order and reconnect_bot not in player_order
	ok = ok and reconnect_ok
	checks.append("reconnect_state")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# 8 игроков офлайн: 7 ботов, цвета различны, панель прокручивается.
	bot_count_option.select(6)
	_on_bot_pressed()
	total_laps = 10
	var eight_ok := player_order.size() == 8 and MAX_PLAYERS == 8
	var colours := {}
	for pid_variant in player_order:
		colours[int(players[pid_variant].get("colour_index", -1))] = true
	eight_ok = eight_ok and colours.size() == 8
	_players_signature = ""
	_refresh_ui()
	await get_tree().process_frame
	eight_ok = eight_ok and players_tabs.get_child_count() == 8 and players_box.get_child_count() == 1  # п.11: тени-имени + один игрок
	ok = ok and eight_ok
	checks.append("eight_players_bots")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Смешанное сетевое лобби: хост + боты, старт партии с ботами.
	_reset_to_lobby()
	lobby_bot_option.select(3)
	lobby_bot_count = 3
	_on_host_pressed()
	var mixed_ok := is_host and player_order.size() == 4
	var mixed_bots := 0
	for pid_variant in player_order:
		if bool(players[pid_variant].get("is_bot", false)):
			mixed_bots += 1
	mixed_ok = mixed_ok and mixed_bots == 3
	_on_start_pressed()
	mixed_ok = mixed_ok and phase == "playing" and player_order.size() == 4
	_reset_to_lobby()
	ok = ok and mixed_ok
	checks.append("mixed_human_bot_lobby")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# v1.15 пункты 13-17: голосовой поиск по правилам, деление платы,
	# кликабельные имена, график рейтинга, десятина с прибыли круга.
	bot_count_option.select(2)
	_on_bot_pressed()
	total_laps = 10
	var vbot := int(player_order[1])
	var vbot2 := int(player_order[2])
	# 13: поиск ответа офлайн на трёх языках + отсутствие ответа.
	var voice_ok := _rules_answer_for("Как считается десятина?", "ru").contains("прибыли за круг")
	voice_ok = voice_ok and _rules_answer_for("How is the tithe calculated?", "en").contains("lap profit")
	voice_ok = voice_ok and _rules_answer_for("איך מחשבים מעשר?", "he").contains("רווח")
	voice_ok = voice_ok and _rules_answer_for("контракт работник работодатель", "ru").contains("контракт")
	voice_ok = voice_ok and _rules_answer_for("zxqw vbnm kjhg", "ru") == ""
	voice_ok = voice_ok and rules_voice_button != null and rules_question_edit != null
	_open_rules_overlay()
	voice_ok = voice_ok and rules_overlay.visible and rules_voice_button.visible
	rules_overlay.visible = false
	ok = ok and voice_ok
	checks.append("voice_rules_search")
	var vc := _ensure_voice_controller()
	var vc_button := _make_button("Кубики", 18, false, "dice", "Бросок")
	add_child(vc_button)
	vc_button.visible = true
	var vc_ok: bool = not voice_commands_enabled and vc.language_tag() in ["ru-RU", "he-IL", "en-US"]
	vc_ok = vc_ok and VoiceCommandControllerScript.normalize("  Кубики?! ") == "кубики"
	vc_ok = vc_ok and vc.handle_text("кубики") and vc.focused_button != null
	vc_ok = vc_ok and vc.handle_text("следующая")
	vc_button.queue_free()
	if not vc_ok: print("BOT_TEST_BLOCK_FAIL voice_command_controller")
	ok = ok and vc_ok
	checks.append("voice_command_controller_hybrid")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# 14: деление платы хозяин/исполнитель во всех сочетаниях.
	for pid in player_order:
		players[pid]["skills"] = []
		players[pid]["professions"] = []
		players[pid]["shares"] = {}
		players[pid]["money"] = 1000
	players[vbot]["shares"] = {"15": int(tiles[15]["value"]) / 2 + 1}  # хозяин кафе без навыка
	players[vbot2]["skills"] = ["шохет"]  # исполнитель
	var split_payment := _pay_service_holder(1, 15, "шохет", 70)
	var split_ok := int(players[1]["money"]) == 930 and int(players[vbot]["money"]) == 1035 and int(players[vbot2]["money"]) == 1035
	split_ok = split_ok and int(split_payment["owner_amount"]) == 35 and int(split_payment["performer_amount"]) == 35 and int(split_payment["bank_amount"]) == 0
	# Хозяин и исполнитель один человек — всё ему.
	players[vbot]["skills"] = ["шохет"]
	for pid in player_order:
		players[pid]["money"] = 1000
	split_payment = _pay_service_holder(1, 15, "шохет", 70)
	split_ok = split_ok and int(players[1]["money"]) == 930 and int(players[vbot]["money"]) == 1070 and int(players[vbot2]["money"]) == 1000
	# Нет исполнителя: его половина в банк, хозяину половина.
	players[vbot]["skills"] = []
	players[vbot2]["skills"] = []
	for pid in player_order:
		players[pid]["money"] = 1000
	split_payment = _pay_service_holder(1, 15, "шохет", 70)
	split_ok = split_ok and int(players[vbot]["money"]) == 1035 and int(split_payment["bank_amount"]) == 35
	# Нет хозяина: его половина в банк, исполнителю половина.
	players[vbot]["shares"] = {}
	players[vbot2]["skills"] = ["шохет"]
	for pid in player_order:
		players[pid]["money"] = 1000
	split_payment = _pay_service_holder(1, 15, "шохет", 70)
	split_ok = split_ok and int(players[vbot2]["money"]) == 1035 and int(split_payment["bank_amount"]) == 35
	# Плательщик-хозяин платит только половину исполнителю.
	players[1]["shares"] = {"15": int(tiles[15]["value"]) / 2 + 1}
	for pid in player_order:
		players[pid]["money"] = 1000
	split_payment = _pay_service_holder(1, 15, "шохет", 70)
	split_ok = split_ok and int(players[1]["money"]) == 965 and int(players[vbot2]["money"]) == 1035
	players[1]["shares"] = {}
	ok = ok and split_ok
	checks.append("event_payment_split")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# Journal BBCode is highlight-only ([b]/[color], token/tile/number
	# colours), never clickable [url]; Hebrew bidi keeps tags intact.
	var link_log := _render_log_entry({"lap": 1, "key": "dice_move", "args": [{"player": vbot}, 3, {"tile": 15}]}, "ru", true)
	var link_ok := not link_log.contains("[url=") and log_view.bbcode_enabled and stats_body is RichTextLabel
	link_ok = link_ok and link_log.contains("[b][color=#") and link_log.contains(_highlight_colour("neutral", _theme_colour("panel")))
	if not link_ok: print("BOT_TEST_DIAG journal_bbcode=", link_log, " enabled=", log_view.bbcode_enabled)
	var link_he := _render_log_entry({"lap": 1, "key": "dice_move", "args": [{"player": vbot}, 3, {"tile": 15}]}, "he", true)
	link_ok = link_ok and not link_he.contains("[url=") and link_he.contains("[b][color=#")
	var stats_plain := _statistics_text(false)
	link_ok = link_ok and not stats_plain.contains("[url=")
	# П.15 отложен: никаких гиперссылок/кнопок-карточек в журнале/статистике.
	link_ok = link_ok and log_links_box == null and stats_links_box == null
	_open_stats_overlay()
	link_ok = link_ok and stats_overlay.visible
	stats_overlay.visible = false
	_on_link_meta("player:%d" % vbot)
	link_ok = link_ok and popup_overlay.visible and popup_kind == "player"
	popup_overlay.visible = false
	_on_link_meta("tile:15")
	link_ok = link_ok and popup_overlay.visible and popup_kind == "tile"
	popup_overlay.visible = false
	ok = ok and link_ok
	checks.append("no_hyperlinks_plain_log_stats")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# 16: данные и окно рейтинга с графиком.
	players[1]["points"] = 50
	players[1]["money"] = 900
	players[vbot]["points"] = 80
	players[vbot]["money"] = 300
	players[vbot2]["points"] = 80
	players[vbot2]["money"] = 700
	var chart_data := _standings_chart_data()
	var chart_ok := chart_data.size() == 4 and int(chart_data[0]["id"]) == vbot2 and int(chart_data[2]["id"]) == 1
	_open_chart_overlay()
	chart_ok = chart_ok and chart_overlay.visible and chart_box.get_child_count() >= 4  # плашка на игрока (п.22)
	chart_overlay.visible = false
	ok = ok and chart_ok
	checks.append("standings_chart")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# 17: десятина с чистой прибыли круга.
	players[1]["money"] = 1000
	players[1]["points"] = 0
	players[1]["lap_net_profit"] = 0
	_add_money(1, 300, "money_business_in")
	_add_money(1, -100, "money_business_out")
	_add_money(1, 50, "money_dividends_in")
	_add_money(1, PASS_START_BONUS, "money_start_in")
	_add_money(1, -400, "money_share_purchases_out")
	var tithe_profit_ok := int(players[1]["lap_net_profit"]) == 250
	pending = {"kind": "tithe", "actor": 1, "amount": 25, "profit": 250, "next_tile": 0}
	_host_tithe(1, true)
	tithe_profit_ok = tithe_profit_ok and int(players[1]["points"]) == int(TITHE_POINTS_GAIN) and int(players[1]["lap_net_profit"]) == 0
	# Без прибыли: очки не меняются.
	players[1]["points"] = 10
	pending = {"kind": "tithe", "actor": 1, "amount": 0, "profit": -80, "next_tile": 0}
	_host_tithe(1, false)
	tithe_profit_ok = tithe_profit_ok and int(players[1]["points"]) == 10
	var tithe_profit_log := false
	for entry in log_lines:
		if _render_log_entry(entry, "ru").contains("прибыль") and _render_log_entry(entry, "ru").contains("250"):
			tithe_profit_log = true
	tithe_profit_ok = tithe_profit_ok and tithe_profit_log
	pending = {}
	ok = ok and tithe_profit_ok
	checks.append("tithe_lap_profit")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# v1.15.1: регрессия краша при запуске на Redmi/Android 16.
	var crash_ok := stats_body != null and stats_body is RichTextLabel and log_view.bbcode_enabled
	crash_ok = crash_ok and not _tr("voice_ask").contains("🎤")
	var he_stats := _statistics_text(false)
	crash_ok = crash_ok and not he_stats.contains("[url=") and not log_view.fit_content
	_write_breadcrumb("bot_test")
	crash_ok = crash_ok and FileAccess.file_exists("user://startup_breadcrumb.txt")
	ok = ok and crash_ok
	checks.append("startup_crash_regression")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# v1.17 п.18/19: Safe Area, лобби без скролла, компактная карточка,
	# прерывание озвучки действием локального игрока.
	simulated_safe_insets = Vector4(48, 36, 64, 24)
	_apply_safe_area()
	var ux_ok := safe_insets == simulated_safe_insets
	ux_ok = ux_ok and lobby_margin.get_theme_constant("margin_left") == 72
	ux_ok = ux_ok and lobby_margin.get_theme_constant("margin_top") == 48
	ux_ok = ux_ok and game_margin.get_theme_constant("margin_left") == 48
	ux_ok = ux_ok and game_margin.get_theme_constant("margin_top") == 36
	ux_ok = ux_ok and lobby_scroll == null
	_select_role(1)
	ux_ok = ux_ok and role_option.selected == 1 and role_businessman_button.button_pressed and not role_righteous_button.button_pressed
	_select_role(0)
	ux_ok = ux_ok and join_overlay != null and join_ip_edit != null and manual_ip_button != null
	_show_tile_popup(15)
	var popup_panel := popup_overlay.get_child(1) as Panel
	ux_ok = ux_ok and popup_overlay.visible and popup_panel.size.x <= VIEW_W * 0.80 and popup_panel.size.y <= VIEW_H * 0.70 and popup_panel.position.y > 0.0
	ux_ok = ux_ok and popup_sections_box.get_child_count() >= 2
	ux_ok = ux_ok and popup_prev_button.visible and popup_next_button.visible
	popup_overlay.visible = false
	simulated_safe_insets = Vector4.ZERO
	_apply_safe_area()
	ux_ok = ux_ok and safe_insets == Vector4.ZERO and game_margin.get_theme_constant("margin_left") == 0
	ok = ok and ux_ok
	checks.append("ux_redesign_safe_area_lobby_card")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	var narr_ok := narration_enabled
	_narration_queue = ["тест"]
	_interrupt_narration_for_local_action()
	narr_ok = narr_ok and narration_suppressed and _narration_queue.is_empty()
	_queue_narration("narr_turn", [{"player": vbot}])
	_process_narration_events()
	narr_ok = narr_ok and _narration_queue.is_empty()
	_resume_narration_after_turn()
	narr_ok = narr_ok and not narration_suppressed
	_queue_narration("narr_turn", [{"player": vbot}])
	_queue_narration("narr_roll_detail", [{"player": vbot}, 6, {"tile": 15}, 1.0])
	_queue_narration("narr_turn", [{"player": 1}])
	_process_narration_events()
	narr_ok = narr_ok and _narration_queue.size() <= 1
	_narration_queue.clear()
	ok = ok and narr_ok
	checks.append("narration_interrupt")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# П.20/21/22: допуск по акциям, иконки/тултипы, все окна компактны.
	var v118_ok := PROFESSION_THRESHOLDS["водитель"] == 3000 and PROFESSION_THRESHOLDS["строитель"] == 9000
	v118_ok = v118_ok and PROFESSION_SLOT_THRESHOLDS == [3000, 6500, 10000]
	v118_ok = v118_ok and _ability_icon_kind("банкир") == "bank" and _ability_icon_kind("цадик") == "synagogue" and _ability_icon_kind("имам") == "crescent"
	var chip := _icon_caption("shares", "900", _tr("tip_shares"))
	v118_ok = v118_ok and chip.get_child_count() == 2 and (chip.get_child(0) as Control).tooltip_text != ""
	_show_tooltip_plate(_tr("tip_shares"))
	v118_ok = v118_ok and tooltip_overlay.visible and tooltip_label.text != ""
	tooltip_overlay.visible = false
	for overlay in [settings_overlay, question_overlay, trade_overlay, donate_overlay, rules_overlay, stats_overlay, buy_overlay, ability_overlay, chart_overlay, join_overlay, popup_overlay]:
		var panel := overlay.get_child(1) as Panel
		v118_ok = v118_ok and panel.size.x <= VIEW_W * 0.86 and panel.size.y <= VIEW_H * 0.95
		v118_ok = v118_ok and panel.position.x >= -1.0 and panel.position.y >= -1.0
		if panel.size.x > VIEW_W * 0.86 or panel.size.y > VIEW_H * 0.95 or panel.position.x < -1.0 or panel.position.y < -1.0: print("BOT_TEST_DIAG v118 panel=", panel.size, " pos=", panel.position, " overlay=", overlay)
	_open_ability_overlay()
	v118_ok = v118_ok and ability_overlay.visible and ability_box.get_child_count() >= 3
	ability_overlay.visible = false
	ok = ok and v118_ok
	checks.append("share_eligibility_icons_windows_v118")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# v1.19 п.23–28.
	var v119_ok := true
	# 23: случайный персонаж выбран в лобби и меняется игроком.
	v119_ok = v119_ok and my_role in ["sage", "ordinary", "businessman"] and my_confession in CONFESSIONS
	v119_ok = v119_ok and role_option.selected == (1 if my_role == "businessman" else (2 if my_role == "ordinary" else 0))
	v119_ok = v119_ok and confession_option.selected == CONFESSIONS.find(my_confession)
	# 26: раскладка 20/10/10, без соседей одного типа, цвета по типу.
	var v119_counts := {}
	for i in tiles.size():
		var t := str(tiles[i].get("type", ""))
		v119_counts[t] = int(v119_counts.get(t, 0)) + 1
		var next_t := str(tiles[(i + 1) % tiles.size()].get("type", ""))
		v119_ok = v119_ok and not (t == next_t)
		var expected_colour := "#d97706" if t == "enterprise" else ("#b91c1c" if t == "loss" else ("#15803d" if t == "start" else "#0f766e"))
		v119_ok = v119_ok and str(tiles[i].get("colour", "")) == expected_colour
	v119_ok = v119_ok and int(v119_counts.get("enterprise", 0)) == 20 and int(v119_counts.get("loss", 0)) == 10
	v119_ok = v119_ok and int(v119_counts.get("mitzvah", 0)) + int(v119_counts.get("start", 0)) == 10
	v119_ok = v119_ok and str(tiles[0].get("type", "")) == "start" and _tile_name(4) != ""
	# 25: контраст всех тем — текст к фонам и читаемый текст кнопок.
	var saved_theme := theme_name
	for tid in THEMES.keys():
		theme_name = str(tid)
		for bg_key in ["bg", "panel", "centre", "tile"]:
			v119_ok = v119_ok and _contrast_ratio(_theme_colour("bg_text") if bg_key == "bg" and _theme_dict().has("bg_text") else _theme_colour("text"), _theme_colour(bg_key)) >= 4.5
		v119_ok = v119_ok and _contrast_ratio(_readable_on(_theme_colour("accent")), _theme_colour("accent")) >= 4.5
		for tile_i in tiles.size():
			var tbg := _theme_colour("tile").lerp(_adjust(Color.html(str(tiles[tile_i].get("colour", "#888888")))), 0.30)
			v119_ok = v119_ok and _contrast_ratio(_readable_on(tbg), tbg) >= 4.5
	theme_name = saved_theme
	_apply_theme()
	# 24: у кнопок есть иконка и тултип.
	var icon_buttons := 0
	for b in themed_buttons:
		if is_instance_valid(b) and b.has_meta("icon_kind"):
			icon_buttons += 1
			var has_icon := false
			for child in b.get_children():
				if child is TileIcon:
					has_icon = true
			v119_ok = v119_ok and has_icon
	v119_ok = v119_ok and icon_buttons >= 25
	# 25: нарисованные кубики показывают значения.
	last_dice = [3, 0]
	last_business_pct = 37
	last_business_shown = true
	_refresh_ui()
	v119_ok = v119_ok and dice_face_a.value == 3 and dice_face_b.value == 0 and not business_pct_label.visible and business_pct_label.text.contains("37")
	# 27: аудит генератора на месте (600k — отдельным --dice-audit).
	seed(20261224)
	var audit_counts := [0, 0, 0, 0, 0, 0]
	for i in range(60000):
		audit_counts[randi_range(1, 6) - 1] += 1
	v119_ok = v119_ok and float(_dice_stats(audit_counts)["chi_square"]) < 15.09
	# 28: карточка предприятия — диаграмма и главные цифры первыми,
	# таблица кубика скрыта до кнопки.
	players[1]["shares"] = {"21": 300}
	_show_tile_popup(21)
	v119_ok = v119_ok and popup_pie_row.visible and popup_dice_button.visible and not popup_dice_label.visible
	v119_ok = v119_ok and popup_dice_label.text.contains("110")
	var sections_text := ""
	for child in popup_sections_box.get_children():
		for sub in child.get_children():
			if sub is Label:
				sections_text += (sub as Label).text + "\n"
			for sub2 in sub.get_children():
				if sub2 is Label:
					sections_text += (sub2 as Label).text + "\n"
	v119_ok = v119_ok and sections_text.contains(_tr("key_numbers"))
	popup_dice_button.pressed.emit()
	v119_ok = v119_ok and popup_dice_label.visible
	popup_overlay.visible = false
	if not v119_ok: print("BOT_TEST_DIAG v119 role=", my_role, "/", role_option.selected, " conf=", my_confession, "/", confession_option.selected, " counts=", v119_counts, " icons=", icon_buttons, " dice=", dice_face_a.value, "/", dice_face_b.value, " pctvis=", business_pct_label.visible, " pct=", business_pct_label.text, " pie=", popup_pie_row.visible, " dicebtn=", popup_dice_button.visible, " dicelab=", popup_dice_label.text, " sections_has_key=", sections_text.contains(_tr("key_numbers")))
	ok = ok and v119_ok
	checks.append("random_character_icons_contrast_layout_dice_hierarchy_v119")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])


	# v1.20 п.29–36.
	var v120_ok := true
	# 29: диапазоны и средние значения.
	weights_random_enabled = true
	seed(20261224)
	var pct_sum := 0
	var pct_neg := 0
	for i in range(20000):
		var rolled_pct := _roll_business_pct()
		v120_ok = v120_ok and rolled_pct >= -35 and rolled_pct <= 110
		pct_sum += rolled_pct
		if rolled_pct < 0:
			pct_neg += 1
	v120_ok = v120_ok and absf(float(pct_sum) / 20000.0 - 37.5) < 2.0
	v120_ok = v120_ok and absf(float(pct_neg) / 20000.0 - 0.24) < 0.02
	var money_sum := 0
	for i in range(4000):
		var rolled := _rand_money(100)
		v120_ok = v120_ok and rolled >= 80 and rolled <= 120
		money_sum += rolled
	v120_ok = v120_ok and absf(float(money_sum) / 4000.0 - 100.0) < 2.0
	for i in range(500):
		v120_ok = v120_ok and _rand_points(6) >= 5 and _rand_points(6) <= 7
	weights_random_enabled = false
	# 31: безбожник — 36 научных вопросов x3, наставник учёный равен другим.
	v120_ok = v120_ok and CONFESSIONS.size() == 4 and "science" in CONFESSIONS
	for lang in ["ru", "he", "en"]:
		var science := _questions_for("science", lang)
		v120_ok = v120_ok and science.size() == 36
		for q in science:
			v120_ok = v120_ok and (q["options"] as Array).size() == 3 and str(q["explain"]) != ""
	v120_ok = v120_ok and _leader_skill("science") == "учёный" and int(SKILL_THRESHOLDS["учёный"]) == 120
	v120_ok = v120_ok and int(EVENT_PAY["учёный"]) == 95 and ABILITY_PRICES["учёный"] == [340, 260, 340]
	v120_ok = v120_ok and I18n.confession_name("science", "ru") == "наука"
	v120_ok = v120_ok and I18n.worship_event_name("science", "worship", "en").contains("University")
	v120_ok = v120_ok and confession_option.item_count == 4
	# 30/32: журнал объекта и вкладки игрока с диаграммой портфеля.
	players[1]["shares"] = {"21": 300, "15": 200}
	_log_key("trade_done", [{"player": 1}, {"player": bot_id}, {"tile": 21}, {"tile": 22}, 0])
	var player_log := _object_log_lines(1, -1)
	var tile_log := _object_log_lines(-1, 21)
	v120_ok = v120_ok and player_log.size() >= 1 and tile_log.size() >= 1
	v120_ok = v120_ok and _log_arg_matches([{"template": "x", "args": [{"tile": 21}]}], -1, 21)
	v120_ok = v120_ok and not _log_arg_matches([{"player": bot_id}], 1, -1)
	popup_tab = "shares"
	_show_player_popup(1)
	v120_ok = v120_ok and popup_tabs_box.visible and popup_tabs_box.get_child_count() == 4
	v120_ok = v120_ok and popup_pie_row.visible and _portfolio_slices(1).size() == 2
	popup_tab = "log"
	_show_player_popup(1)
	v120_ok = v120_ok and popup_body.text.contains(_tr("object_log_player"))
	popup_tab = "log"
	_show_tile_popup(21)
	v120_ok = v120_ok and popup_tabs_box.get_child_count() == 2 and popup_body.text.contains(_tr("object_log_tile"))
	popup_overlay.visible = false
	popup_tab = "resources"
	# 34: сохранение персонажа.
	_select_role(1)
	confession_option.select(3)
	_set_character_save_mode(true)
	v120_ok = v120_ok and character_save_mode and saved_role == "businessman" and saved_confession == "science"
	v120_ok = v120_ok and character_save_button.button_pressed and not character_random_button.button_pressed
	_set_character_save_mode(false)
	v120_ok = v120_ok and not character_save_mode and character_random_button.button_pressed
	_select_role(0)
	confession_option.select(0)
	my_confession = "judaism"
	# 35: сатирический режим — журнал/правила/события, плейсхолдеры целы.
	satirical_mode = true
	var satire_line := _render_log_template("trade_done", [{"player": 1}, {"player": bot_id}, {"tile": 21}, {"tile": 22}, 50], "ru")
	v120_ok = v120_ok and not satire_line.begins_with("[") and satire_line.contains("50") and satire_line != _render_log_template("trade_done", [{"player": 1}, {"player": bot_id}, {"tile": 21}, {"tile": 22}, 50], "en")
	v120_ok = v120_ok and RulesText.rules_for("ru", true).contains("Очки решают всё")
	v120_ok = v120_ok and RulesText.rules_for("en", true).contains("Points decide everything")
	v120_ok = v120_ok and _event_name_localised(1, "science", "ru").contains("Открытая лекция")
	for key in I18n.LOG_TEMPLATES.keys():
		for lang in ["ru", "he", "en"]:
			var normal := I18n.log_template(str(key), lang, false)
			var satirical := I18n.log_template(str(key), lang, true)
			v120_ok = v120_ok and normal.count("%s") == satirical.count("%s")
	satirical_mode = false
	# 36: асинхронный обмен — бот отвечает, предлагающий не заблокирован,
	# отзыв и отмена при изменившихся условиях.
	phase = "playing"
	current_index = 0
	has_rolled = false
	pending = {}
	trade_offers.clear()
	players[1]["money"] = 1000
	players[1]["shares"] = {"21": 200}
	players[bot_id]["money"] = 1000
	players[bot_id]["shares"] = {"3": 150}
	players[1]["left"] = false
	players[bot_id]["left"] = false
	v120_ok = v120_ok and _host_propose_trade(1, bot_id, 21, 50, 3, 50, 200)
	v120_ok = v120_ok and pending.is_empty() and trade_offers.size() == 1
	_refresh_trade_banner(1)
	v120_ok = v120_ok and trade_banner.visible
	_perform_bot_step(bot_id)  # бот отвечает вне своего хода
	v120_ok = v120_ok and trade_offers.is_empty()
	# Отзыв предлагающим.
	v120_ok = v120_ok and _host_propose_trade(1, bot_id, 21, 10, 3, 10, 0)
	if not trade_offers.is_empty():
		_host_cancel_trade(1, int(trade_offers[0]["id"]))
	v120_ok = v120_ok and trade_offers.is_empty()
	# Условия изменились до принятия — вежливая отмена.
	v120_ok = v120_ok and _host_propose_trade(1, bot_id, 21, 100, 3, 10, 0)
	players[1]["shares"] = {}
	_host_trade_response(bot_id, true)
	v120_ok = v120_ok and trade_offers.is_empty()
	var trade_cancel_logged := false
	for entry in log_lines:
		if str(entry.get("key", "")) == "trade_cancelled":
			trade_cancel_logged = true
	v120_ok = v120_ok and trade_cancel_logged
	# 33: единая терминология очков праведности.
	v120_ok = v120_ok and not RulesText.rules_for("ru").contains("очков заповедей")
	v120_ok = v120_ok and not RulesText.rules_for("en").contains("mitzvah points")
	ok = ok and v120_ok
	checks.append("randomizer_objectlog_atheist_tabs_text_character_satire_async_trade_v120")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# v1.21 п.37–39.
	var v121_ok := true
	var ok_before_v121 := ok
	# 37: непрерывный процент, смягчение, схитрить случайно 0…убыток.
	v121_ok = v121_ok and absf(PROFESSION_EVENT_CHANCE - 0.25) < 0.001 and absf(SERVICE_FEE_SCALE - 0.80) < 0.001
	v121_ok = v121_ok and absf(BUSINESS_CASH_SHARE - 0.60) < 0.001
	players[1]["employer"] = 0
	players[1]["shares"] = {}
	for pid_v121 in player_order:
		players[pid_v121]["points"] = 0
	players[1]["joy"] = 0
	players[1]["money"] = 1000
	pending = {}
	var zero_result := _apply_business(1, 0, 170, 21, true)
	v121_ok = v121_ok and zero_result == 0 and pending.is_empty() and int(players[1]["money"]) == 1000
	var neg50_result := _apply_business(1, -50, 200, 21, true)
	v121_ok = v121_ok and neg50_result < 0 and str(pending.get("kind", "")) == "trial" and int(pending.get("loss", 0)) == -neg50_result
	weights_random_enabled = true
	seed(20261224)
	var cheat_paid_sum := 0
	for cheat_i in range(200):
		players[1]["money"] = 1000
		players[1]["points"] = 50
		pending = {"kind": "trial", "actor": 1, "tile": 21, "loss": 100, "pct": -50, "trial_index": 0, "points_withstand": 2, "points_cheat": 6}
		_host_trial(1, false)
		var paid_now := 1000 - int(players[1]["money"])
		v121_ok = v121_ok and paid_now >= 0 and paid_now <= 100
		cheat_paid_sum += paid_now
	v121_ok = v121_ok and absf(float(cheat_paid_sum) / 200.0 - 50.0) < 8.0
	weights_random_enabled = false
	# Хозяин: отрицательный процент становится положительным, испытания нет.
	players[1]["shares"] = {"21": int(tiles[21]["value"]) / 2 + 1}
	players[1]["money"] = 1000
	players[1]["points"] = 0
	players[1]["joy"] = 0
	pending = {}
	var owner_neg := _apply_business(1, -40, 200, 21, true)
	v121_ok = v121_ok and owner_neg > 0 and pending.is_empty() and int(players[1]["money"]) == 1000 + owner_neg
	players[1]["shares"] = {}
	# 38: геометрия — боковые/верхние клетки крупнее прежней сетки 116×65,
	# центр компактнее прежних 1047×589 и не перекрывает клетки.
	v121_ok = v121_ok and _tile_rect(15).size.x > 36.0  # компактный пассивный периметр
	v121_ok = v121_ok and _tile_rect(25).size.y > 36.0
	for tile_i in tiles.size():
		v121_ok = v121_ok and Rect2(Vector2.ZERO, Vector2(board_w, board_h)).encloses(_tile_rect(tile_i))
		v121_ok = v121_ok and tile_panels[tile_i].mouse_filter == Control.MOUSE_FILTER_STOP
	# 38: журнал одной строкой в центре, полное окно по нажатию.
	phase = "playing"
	_log_key("dice_move", [{"player": 1}, 3, {"tile": 21}])
	_refresh_log()
	v121_ok = v121_ok and centre_log_panel != null and centre_log_panel.visible
	v121_ok = v121_ok and centre_log_view != null and not centre_log_view.fit_content
	v121_ok = v121_ok and centre_log_view.scroll_active and centre_log_view.scroll_following
	v121_ok = v121_ok and absf(centre_log_view.custom_minimum_size.y - _centre_four_line_height(15)) < 1.0
	v121_ok = v121_ok and absf(centre_log_panel.custom_minimum_size.y - (_centre_four_line_height(15) + 20.0)) < 1.0
	v121_ok = v121_ok and centre_log_view.text.contains(_tr("tab_log"))
	v121_ok = v121_ok and centre_info_scroll != null and centre_info_scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED
	v121_ok = v121_ok and absf(centre_info_scroll.custom_minimum_size.y - _centre_four_line_height(18)) < 1.0
	v121_ok = v121_ok and centre_content_box != null and centre_content_box.custom_minimum_size.x <= CENTRE_PANELS_MAX_WIDTH + 1.0
	_open_journal_overlay()
	v121_ok = v121_ok and journal_overlay.visible and log_view.is_inside_tree()
	v121_ok = v121_ok and log_page_label.text.contains(str(_log_max_lap()))
	journal_overlay.visible = false
	# 38: нажатия ВСЕХ клеток, включая верхний ряд 20–30, открывают карточку.
	popup_tab = "overview"
	for tile_i in tiles.size():
		popup_overlay.visible = false
		var tap := InputEventScreenTouch.new()
		tap.pressed = true
		tap.position = _tile_rect(tile_i).get_center()
		_on_tile_gui_input(tap, tile_i)
		v121_ok = v121_ok and popup_overlay.visible and popup_tile_index == tile_i and popup_kind == "tile"
	popup_overlay.visible = false
	# 39: увеличение клетки ~1/3 экрана, не блокирует ввод, выключается настройкой.
	var saved_anim := token_animation_enabled
	token_animation_enabled = true
	_show_tile_zoom(25)
	v121_ok = v121_ok and zoom_active and zoom_panel.visible and zoom_panel.mouse_filter == Control.MOUSE_FILTER_IGNORE
	var zoom_target := _zoom_target_rect(25)
	v121_ok = v121_ok and zoom_target.size.x > board_side / 3.0 and absf(zoom_target.size.y - board_side / 3.0) < 1.0
	_animate_zoom(0.4)
	v121_ok = v121_ok and zoom_panel.size.x > board_side / 4.0
	_animate_zoom(2.0)
	v121_ok = v121_ok and not zoom_active and not zoom_panel.visible
	token_animation_enabled = false
	_show_tile_zoom(25)
	v121_ok = v121_ok and not zoom_active
	token_animation_enabled = saved_anim
	if not v121_ok or not ok_before_v121: print("BOT_TEST_DIAG v121 ok_before=", ok_before_v121, " v121=", v121_ok, " tile15=", _tile_rect(15), " tile25=", _tile_rect(25), " board=", board_w, "x", board_h, "/", board_side, " log=", log_line_button.visible, "/", log_line_button.custom_minimum_size, "/", log_line_button.text, " journal=", journal_overlay.visible, " zoom=", zoom_active, "/", zoom_panel.visible, "/", zoom_panel.size, " target=", _zoom_target_rect(25))
	ok = ok and v121_ok
	checks.append("soft_business_compact_centre_log_line_tile_zoom_v121")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# v1.22 п.40–43.
	var v122_ok := true
	# 40: кнопка отмены хоста сразу после кнопки хоста в той же колонке.
	var modes_box := host_button.get_parent()
	v122_ok = v122_ok and cancel_network_button.get_parent() == modes_box
	v122_ok = v122_ok and cancel_network_button.get_index() == relay_host_button.get_index() + 1 and relay_host_button.get_index() == host_button.get_index() + 1
	v122_ok = v122_ok and cancel_network_button.text.contains(_tr("cancel_host"))
	# 41: тултип обновляется, прячется по отпусканию и новому нажатию,
	# старый таймер не воскрешает плашку.
	var tip_button := _make_button("tip", 18, false, "", "первый текст")
	_set_tooltip(tip_button, "второй текст")
	v122_ok = v122_ok and str(tip_button.get_meta("tooltip_text_value", "")) == "второй текст"
	_show_tooltip_plate("второй текст")
	v122_ok = v122_ok and tooltip_overlay.visible and tooltip_label.text.contains("второй")
	var release_event := InputEventScreenTouch.new()
	release_event.pressed = false
	_on_tooltip_gui_input(release_event, tip_button)
	v122_ok = v122_ok and not tooltip_overlay.visible
	_show_tooltip_plate("второй текст")
	_hide_tooltip()
	v122_ok = v122_ok and not tooltip_overlay.visible
	tip_button.queue_free()
	# 43: профили всех 20 предприятий, рейтинг и совпадение.
	var moral_count := 0
	for tile_i in tiles.size():
		if str(tiles[tile_i].get("type", "")) == "enterprise":
			moral_count += 1
			v122_ok = v122_ok and int(tiles[tile_i].get("moral", 999)) >= -100 and int(tiles[tile_i].get("moral", 999)) <= 100
	v122_ok = v122_ok and moral_count == 20
	# Аптека (id 18, +75) против кафе (id 15, −70): супер-грешный
	# бизнесмен плох для аптеки и хорош для кафе.
	var pharmacy_tile := -1
	var cafe_tile := -1
	for tile_i in tiles.size():
		if int(tiles[tile_i].get("id", -1)) == 18:
			pharmacy_tile = tile_i
		if int(tiles[tile_i].get("id", -1)) == 15:
			cafe_tile = tile_i
	for pid_v122 in player_order:
		players[pid_v122]["points"] = 0
	players[1]["role"] = "businessman"
	players[1]["points"] = -50
	v122_ok = v122_ok and _player_moral_rating(1) < -40
	v122_ok = v122_ok and _negotiation_match(1, pharmacy_tile) < 0
	v122_ok = v122_ok and _negotiation_match(1, cafe_tile) > 45
	players[1]["role"] = "sage"
	players[1]["points"] = 150
	v122_ok = v122_ok and _negotiation_match(1, pharmacy_tile) > 45
	v122_ok = v122_ok and _negotiation_match(1, cafe_tile) < 0
	# Исходы по фиксированным броскам: хорошее совпадение принимает,
	# плохое при высоком броске отказывает, среднее торгуется.
	weights_random_enabled = true
	seed(20261224)
	var good_outcome := _negotiation_outcome(1, pharmacy_tile, 33, 0.01)
	v122_ok = v122_ok and str(good_outcome.get("outcome", "")) == "accept"
	players[1]["role"] = "businessman"
	players[1]["points"] = -50
	var bad_outcome := _negotiation_outcome(1, pharmacy_tile, 33, 0.99)
	v122_ok = v122_ok and str(bad_outcome.get("outcome", "")) == "refuse"
	var counter_found := false
	for roll_i in range(1, 100):
		var oc := _negotiation_outcome(1, cafe_tile, 33, float(roll_i) / 100.0)
		if str(oc.get("outcome", "")) == "counter":
			counter_found = true
			v122_ok = v122_ok and int(oc.get("percent", 0)) >= 1 and int(oc.get("percent", 99)) <= 33
			break
	v122_ok = v122_ok and counter_found
	# Полный цикл: предложение -> контрпредложение -> принять/уйти.
	phase = "playing"
	current_index = 0
	players[1]["money"] = 300000
	players[1]["shares"] = {}
	players[1]["left"] = false
	pending = {"kind": "buy_counter", "actor": 1, "tile": cafe_tile, "percent": 29, "cost": 200, "price_pct": 95, "match": 50, "proposed": 33}
	v122_ok = v122_ok and _host_buy_counter_response(1, true)
	v122_ok = v122_ok and _shares_of(1, cafe_tile) == _buy_nominal(cafe_tile, 29) and int(players[1]["money"]) == 299800
	v122_ok = v122_ok and str(pending.get("kind", "")) == "action"
	pending = {"kind": "buy_counter", "actor": 1, "tile": cafe_tile, "percent": 10, "cost": 100, "price_pct": 120, "match": 0, "proposed": 20}
	v122_ok = v122_ok and _host_buy_counter_response(1, false)
	v122_ok = v122_ok and int(players[1]["money"]) == 299800
	# Предложение через хост не вешает игру ни в одном исходе.
	for attempt in range(30):
		players[1]["money"] = 300000
		players[1]["shares"] = {}
		pending = {"kind": "buy_shares", "actor": 1, "tile": pharmacy_tile}
		v122_ok = v122_ok and _host_buy_shares(1, 20)
		v122_ok = v122_ok and str(pending.get("kind", "")) in ["action", "buy_counter"]
		if str(pending.get("kind", "")) == "buy_counter":
			_host_buy_counter_response(1, attempt % 2 == 0)
	weights_random_enabled = false
	players[1]["role"] = "sage"
	players[1]["points"] = 0
	# 42: карточки ходов собираются, листаются, «Дальше» закрывает.
	turn_cards.clear()
	turn_card_counter = 0
	_turn_card_seen_id = 0
	_turn_card_queue.clear()
	_start_turn_card(bot_id)
	_log_key("dice_move", [{"player": bot_id}, 3, {"tile": cafe_tile}])
	_log_key("shares_not_bought", [{"player": bot_id}, {"tile": cafe_tile}])
	_finalize_turn_card()
	_start_turn_card(1)
	_log_key("dice_move", [{"player": 1}, 3, {"tile": pharmacy_tile}])
	_finalize_turn_card()
	v122_ok = v122_ok and turn_cards.size() == 2
	v122_ok = v122_ok and (turn_cards[0].get("entries", []) as Array).size() == 2
	auto_end_turn = false
	_open_turn_card(int(turn_cards[0].get("id", -1)))
	v122_ok = v122_ok and turn_card_overlay.visible and turn_card_body.text.contains(_display_name(bot_id))
	v122_ok = v122_ok and turn_card_counter_label.text.contains("1")
	_turn_card_page(1)
	v122_ok = v122_ok and _turn_card_index == 1 and turn_card_counter_label.text.contains("2")
	_turn_card_page(-1)
	v122_ok = v122_ok and _turn_card_index == 0
	_close_turn_card()
	v122_ok = v122_ok and not turn_card_overlay.visible
	# Сатира в карточке хода.
	satirical_mode = true
	_open_turn_card(int(turn_cards[0].get("id", -1)))
	v122_ok = v122_ok and turn_card_body.text.length() > 0
	satirical_mode = false
	_close_turn_card()
	ok = ok and v122_ok
	checks.append("host_cancel_tooltip_turn_cards_negotiation_v122")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# v1.23 п.44–48.
	var v123_ok := true
	# 44: границы наказания/награды по рейтингу и случай внутри границы.
	v123_ok = v123_ok and _trial_cheat_boundary(-100) == 2 and _trial_cheat_boundary(0) == 9 and _trial_cheat_boundary(100) == 16
	v123_ok = v123_ok and _trial_withstand_boundary(-100) == 6 and _trial_withstand_boundary(0) == 4 and _trial_withstand_boundary(100) == 2
	weights_random_enabled = true
	seed(20261224)
	for pid_v123 in player_order:
		players[pid_v123]["points"] = 150
	players[1]["role"] = "businessman"
	players[1]["points"] = -60  # супер-грешный относительно остальных
	var sinner_max_cheat := 0
	var sinner_max_withstand := 0
	for roll_i in range(200):
		sinner_max_cheat = maxi(sinner_max_cheat, _roll_trial_cheat_points(1))
		sinner_max_withstand = maxi(sinner_max_withstand, _roll_trial_withstand_points(1))
	v123_ok = v123_ok and sinner_max_cheat <= 6 and sinner_max_withstand >= 4  # относительный рейтинг п.49
	for pid_v123b in player_order:
		players[pid_v123b]["points"] = -50
	players[1]["role"] = "sage"
	players[1]["points"] = 160  # очень праведный относительно остальных
	var righteous_min_cheat := 99
	var righteous_max_withstand := 0
	for roll_i in range(200):
		righteous_min_cheat = mini(righteous_min_cheat, _roll_trial_cheat_points(1))
		righteous_max_withstand = maxi(righteous_max_withstand, _roll_trial_withstand_points(1))
	v123_ok = v123_ok and righteous_min_cheat >= 7 and righteous_max_withstand <= 3
	players[1]["points"] = 0
	weights_random_enabled = false
	# 45: свежее сверху — лог объекта, журнал, карточка хода.
	log_lines = [
		{"lap": 1, "key": "dice_move", "args": [{"player": 1}, 3, {"tile": 1}]},
		{"lap": 1, "key": "dice_move", "args": [{"player": 1}, 3, {"tile": 3}]},
	]
	var object_lines := _object_log_lines(1, -1)
	v123_ok = v123_ok and object_lines.size() == 2 and str(object_lines[0]).contains(_tile_name(3))
	log_follow_latest = true
	_log_signature = ""
	_refresh_log()
	var journal_lines := log_view.text.split("\n")
	v123_ok = v123_ok and journal_lines.size() >= 2 and str(journal_lines[0]).contains(_tile_name(3))
	v123_ok = v123_ok and not log_view.scroll_following
	turn_cards = [{"id": 99, "player": 1, "lap": 1, "entries": [
		{"lap": 1, "key": "dice_move", "args": [{"player": 1}, 3, {"tile": 1}]},
		{"lap": 1, "key": "trial_cheat", "args": [{"trial": 0}, {"player": 1}, 10, 50, 12]},
	]}]
	_turn_card_index = 0
	_refresh_turn_card()
	var card_lines := turn_card_body.text.split("\n")
	v123_ok = v123_ok and card_lines.size() >= 2 and str(card_lines[1]).contains(_tile_name(1))
	# 46: пиктограммы ангел/чёрт/весы по моральному профилю.
	v123_ok = v123_ok and _moral_icon_kind(85) == "angel" and _moral_icon_kind(-70) == "devil" and _moral_icon_kind(0) == "scales"
	v123_ok = v123_ok and turn_card_icon != null and turn_card_icon.icon_kind == "devil"
	_show_tile_popup(1)
	v123_ok = v123_ok and popup_header_icon != null and popup_header_icon.icon_kind in ["angel", "devil", "scales"]
	popup_overlay.visible = false
	# 47: разбор файла версий и сравнение; пустой адрес — тихий no-op.
	var info_json := _parse_version_info("{\"version\": \"9.9\", \"version_code\": 999, \"url\": \"https://example.com/a.apk\"}")
	v123_ok = v123_ok and _version_is_newer(info_json) and str(info_json.get("url", "")) != ""
	var info_text := _parse_version_info("9.9 https://example.com/a.apk")
	v123_ok = v123_ok and _version_is_newer(info_text)
	v123_ok = v123_ok and not _version_is_newer({"version": GAME_VERSION, "version_code": GAME_VERSION_CODE})
	v123_ok = v123_ok and _parse_version_info("").is_empty()
	_check_for_update(false)  # без адреса/сети не падает и не блокирует
	# 48: версия видна в настройках.
	var version_found := false
	var stack: Array = [settings_overlay]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is Label and (node as Label).text.contains(GAME_VERSION):
			version_found = true
		for child in node.get_children():
			stack.append(child)
	v123_ok = v123_ok and version_found
	ok = ok and v123_ok
	checks.append("trial_punishment_scroll_fresh_pictures_update_version_v123")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# v1.24 п.49–51.
	var v124_ok := true
	phase = "playing"
	current_index = 0
	has_rolled = false
	pending = {}
	weights_random_enabled = false
	enterprise_values["21"] = 1000
	for pid_v124 in player_order:
		players[pid_v124]["points"] = 0
		players[pid_v124]["cards"] = {}
		players[pid_v124]["employer"] = 0
		players[pid_v124]["left"] = false
	players[1]["role"] = "sage"
	# 49: все равны -> коэффициент 1.0; лидер выше, отстающий ниже.
	v124_ok = v124_ok and is_equal_approx(_player_coefficient(1), 1.0)
	players[1]["points"] = 100
	v124_ok = v124_ok and _player_coefficient(1) > 1.05 and _player_coefficient(bot_id) < 0.98
	v124_ok = v124_ok and _relative_rank(1) == 1 and _player_moral_rating(1) > 45
	players[1]["role"] = "businessman"
	players[1]["points"] = -50
	players[bot_id]["points"] = 100
	v124_ok = v124_ok and _player_coefficient(1) < 0.95 and _player_moral_rating(1) < -45
	for pid_v124b in player_order:
		players[pid_v124b]["points"] = 0
	# 51: цена пропорциональна капиталу и остатку круга.
	players[1]["money"] = 2000
	players[1]["shares"] = {}
	players[1]["position"] = 0
	var grey_price_low := _card_price(1, "grey_scheme")
	players[1]["money"] = 6000
	var grey_price_high := _card_price(1, "grey_scheme")
	players[1]["position"] = 30
	var grey_price_late := _card_price(1, "grey_scheme")
	v124_ok = v124_ok and grey_price_high > grey_price_low and grey_price_late < grey_price_high
	players[1]["position"] = 0
	players[1]["money"] = 20000
	# Серая схема: убыток -> прибыль, очки падают, второй раз не работает.
	v124_ok = v124_ok and _host_buy_card(1, "grey_scheme")
	v124_ok = v124_ok and not _host_buy_card(1, "grey_scheme")
	var grey_gain := _apply_business(1, -50, 200, 21, true)
	v124_ok = v124_ok and grey_gain > 0 and pending.is_empty() and int(players[1]["points"]) == 0
	v124_ok = v124_ok and not _card_active(1, "grey_scheme")
	_apply_business(1, -50, 200, 21, true)
	v124_ok = v124_ok and str(pending.get("kind", "")) == "trial"
	_host_trial(1, true)
	players[1]["points"] = 0
	players[1]["cards"] = {}
	players[1]["shares"] = {}
	# 50: Благословение Праведника.
	players[1]["role"] = "sage"
	players[1]["money"] = 3000
	v124_ok = v124_ok and _host_buy_card(1, "blessing") and _mode_active(1)
	v124_ok = v124_ok and _apply_business(1, -50, 200, 21, true) > 0 and pending.is_empty()
	var money_before_loss := int(players[1]["money"])
	var blessing_loss := _resolve_loss_tile(1, 6)
	v124_ok = v124_ok and int(blessing_loss.get("paid", -1)) == 0 and int(players[1]["money"]) == money_before_loss
	pending = {"kind": "question", "actor": 1, "tile": 2, "q_index": 0, "confession": _confession_of(1)}
	var wrong_idx := (int(Questions.get_questions()[0]["answer"]) + 1) % (Questions.get_questions()[0]["options"] as Array).size()
	_host_answer(1, wrong_idx)
	v124_ok = v124_ok and int(players[1]["points"]) > 0
	players[1]["points"] = 0
	players[1]["cards"] = {}
	players[1]["shares"] = {}
	# 50: Всё схвачено Бизнесмена — очки не растут.
	players[1]["role"] = "businessman"
	players[1]["money"] = 3000
	v124_ok = v124_ok and _host_buy_card(1, "all_fixed") and int(players[1]["points"]) == 0
	pending = {"kind": "question", "actor": 1, "tile": 2, "q_index": 0, "confession": _confession_of(1)}
	_host_answer(1, int(Questions.get_questions()[0]["answer"]))
	v124_ok = v124_ok and int(players[1]["points"]) == 0
	v124_ok = v124_ok and _apply_business(1, -50, 200, 21, true) > 0 and pending.is_empty()
	players[1]["points"] = 0
	players[1]["cards"] = {}
	players[1]["shares"] = {}
	# Юрист, кредитная линия, знакомый в банке.
	players[1]["money"] = 3000
	v124_ok = v124_ok and _host_buy_card(1, "lawyer")
	money_before_loss = int(players[1]["money"])
	var lawyer_loss := _resolve_loss_tile(1, 6)
	v124_ok = v124_ok and int(lawyer_loss.get("paid", -1)) == 0 and int(players[1]["money"]) == money_before_loss
	v124_ok = v124_ok and _host_buy_card(1, "credit_line")
	players[1]["money"] = 0
	pending = {}
	_after_action(1)
	v124_ok = v124_ok and pending.is_empty()
	players[1]["money"] = 3000
	players[bot_id]["professions"] = ["банкир"]
	v124_ok = v124_ok and _host_buy_card(1, "bank_friend")
	var friend_money_before := int(players[1]["money"])
	v124_ok = v124_ok and int(_banker_commission(bot_id, 1000, "test").get("commission", -1)) == 0
	v124_ok = v124_ok and int(_banker_commission(2, 1000, "test").get("commission", -1)) == 10 and int(players[1]["money"]) == friend_money_before + 5
	players[1]["cards"] = {}
	# Монополист и бухгалтер на расчёте конца круга.
	players[1]["money"] = 3000
	players[1]["laps"] = 0
	players[1]["position"] = 0
	v124_ok = v124_ok and _host_buy_card(1, "monopolist") and _host_buy_card(1, "accountant")
	players[1]["shares"] = {"21": int(tiles[21]["value"]) / 2 + 1}
	enterprise_values["21"] = int(tiles[21]["value"])
	players[1]["laps"] = 1
	players[1]["money"] = 0
	v124_ok = v124_ok and _pay_dividends(1) == int(round(float(int(tiles[21]["value"]) / 2 + 1) * (2600.0 / 18000.0 + 0.02) * 2.0))
	players[1]["laps"] = 0
	players[1]["position"] = 38
	players[1]["money"] = 3000
	players[1]["lap_net_profit"] = 1000
	players[1]["shares"] = {}
	has_rolled = false
	pending = {}
	_host_roll(1)
	v124_ok = v124_ok and str(pending.get("kind", "")) == "tithe" and int(pending.get("amount", -1)) == 50
	_host_tithe(1, true)
	v124_ok = v124_ok and _cards_of(1).is_empty()
	pending = {}
	has_rolled = false
	players[1]["laps"] = 0
	players[1]["position"] = 0
	players[1]["shares"] = {}
	# Лоббист, рейдер, инсайдер.
	players[1]["money"] = 500000
	v124_ok = v124_ok and _host_buy_card(1, "lobbyist")
	weights_random_enabled = true
	seed(20261224)
	pending = {"kind": "buy_shares", "actor": 1, "tile": 21}
	var lobbyist_money := int(players[1]["money"])
	v124_ok = v124_ok and _host_buy_shares(1, 20) and _shares_of(1, 21) == _buy_nominal(21, 20)
	v124_ok = v124_ok and int(players[1]["money"]) == lobbyist_money - _buy_cost(21, 20)
	weights_random_enabled = false
	pending = {}
	players[1]["shares"] = {}
	players[1]["money"] = 500000
	v124_ok = v124_ok and _host_buy_card(1, "raider") and _buy_max_percent(1, 21) > 33
	pending = {"kind": "buy_shares", "actor": 1, "tile": 21}
	v124_ok = v124_ok and _host_buy_shares(1, 51) and _majority_owner(21) == 1 and not _card_active(1, "raider")
	pending = {}
	players[1]["shares"] = {}
	players[1]["money"] = 500000
	v124_ok = v124_ok and _host_buy_card(1, "insider")
	weights_random_enabled = true
	seed(20261225)
	_resolve_landing(1, 21)
	v124_ok = v124_ok and pending.has("insider_roll")
	var insider_preview := _negotiation_outcome(1, 21, 33, float(pending.get("insider_roll", -1.0)), float(pending.get("insider_price_roll", -1.0)), float(pending.get("insider_counter_roll", -1.0)))
	v124_ok = v124_ok and _host_buy_shares(1, 33)
	if str(insider_preview.get("outcome", "")) == "counter":
		v124_ok = v124_ok and str(pending.get("kind", "")) == "buy_counter" and int(pending.get("percent", -1)) == int(insider_preview.get("percent", -2))
		_host_buy_counter_response(1, false)
	else:
		v124_ok = v124_ok and str(pending.get("kind", "")) == "action"
	weights_random_enabled = false
	pending = {}
	# Магазин открывается, карточки Бизнесмена на месте.
	_open_cards_overlay()
	v124_ok = v124_ok and cards_overlay.visible and cards_box.get_child_count() >= 10
	cards_overlay.visible = false
	players[1]["role"] = "sage"
	players[1]["points"] = 0
	players[1]["cards"] = {}
	ok = ok and v124_ok
	checks.append("relative_coeff_lap_mode_businessman_cards_v124")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])


	# v1.25 п.4–10 (новые номера бэклога).
	var v125_ok := true
	phase = "playing"
	current_index = 0
	has_rolled = false
	pending = {}
	weights_random_enabled = false
	for pid_v125 in player_order:
		players[pid_v125]["points"] = 0
		players[pid_v125]["joy"] = 0
		players[pid_v125]["cards"] = {}
		players[pid_v125]["employer"] = 0
		players[pid_v125]["left"] = false
	# 4: CEO дорогой, порог высокий, прибыль ×1.25 поверх +50%, убыток /1.25, дивиденды ×1.25.
	v125_ok = v125_ok and _ability_price("CEO", 1) >= 3 * _ability_price("строитель", 1)
	v125_ok = v125_ok and _ability_threshold("CEO", "profession") >= _ability_threshold("строитель", "profession")
	players[1]["role"] = "businessman"
	players[1]["professions"] = []
	players[1]["money"] = 5000
	players[1]["shares"] = {}
	v125_ok = v125_ok and _apply_business(1, 100, 200, 21, true) > 0
	players[1]["professions"] = ["CEO"]
	players[1]["shares"] = {}
	v125_ok = v125_ok and _apply_business(1, 100, 200, 21, true) > 0
	players[1]["shares"] = {}
	var ceo_loss := _apply_business(1, -100, 250, 21, true)
	v125_ok = v125_ok and ceo_loss < 0 and int(pending.get("loss", 0)) == -ceo_loss  # 250*35%/1.25
	pending = {}
	players[1]["shares"] = {"21": int(tiles[21]["value"])}
	enterprise_values["21"] = int(tiles[21]["value"])
	v125_ok = v125_ok and _pay_dividends(1) == int(round(float(int(tiles[21]["value"])) * (2600.0 / 18000.0 + 0.02) * CEO_COEFF))
	players[1]["professions"] = []
	players[1]["shares"] = {}
	# 5: Цадик вместо Рава, духовный коэффициент 8/6 у наставника своей конфессии.
	v125_ok = v125_ok and _leader_skill("judaism") == "цадик" and "цадик" in SKILLS
	players[1]["role"] = "sage"
	players[1]["confession"] = "judaism"
	players[1]["skills"] = []
	v125_ok = v125_ok and _spiritual_gain(1, 6) == 6
	players[1]["skills"] = ["цадик"]
	v125_ok = v125_ok and _spiritual_gain(1, 6) == 8 and is_equal_approx(_spiritual_coeff(1), 8.0 / 6.0)
	players[1]["points"] = 0
	pending = {"kind": "question", "actor": 1, "tile": 4, "q_index": 0, "confession": "judaism"}
	_host_answer(1, int(Questions.get_questions()[0]["answer"]))
	v125_ok = v125_ok and int(players[1]["points"]) == 1  # raw (6+1)*8/6=9, concept scale 0.15
	players[1]["skills"] = []
	players[1]["points"] = 0
	# 6: единый путь закрытия карточки хода + контраст скроллеров/disabled во всех темах.
	turn_cards = [{"id": 501, "player": 1, "lap": 1, "entries": []}, {"id": 502, "player": bot_id, "lap": 1, "entries": []}]
	_turn_card_queue = [501, 502]
	_turn_card_seen_id = 500
	auto_end_turn = false
	var saved_test_mode := test_mode
	test_mode = ""
	_hide_blocking_overlays()
	_maybe_show_queued_turn_card()
	v125_ok = v125_ok and turn_card_overlay.visible and int(turn_cards[_turn_card_index]["id"]) == 501
	_close_turn_card()  # «Дальше»: показывает следующую из очереди
	v125_ok = v125_ok and turn_card_overlay.visible and int(turn_cards[_turn_card_index]["id"]) == 502
	_close_overlay(turn_card_overlay)  # п.8 v1.27: крестик закрывает совсем
	v125_ok = v125_ok and not turn_card_overlay.visible and _turn_card_queue.is_empty()
	test_mode = saved_test_mode
	var saved_theme_v125 := theme_name
	for theme_key in THEME_ORDER:
		theme_name = str(theme_key)
		var sc := _scrollbar_colours()
		v125_ok = v125_ok and _contrast_ratio(sc[1], sc[0]) >= 3.0
		var dc := _disabled_colours()
		v125_ok = v125_ok and _contrast_ratio(dc[1], dc[0]) >= 4.5
	theme_name = saved_theme_v125
	_apply_theme()
	# 7: имя запоминается.
	_remember_name("ТестИмя")
	v125_ok = v125_ok and saved_name == "ТестИмя" and my_name == "ТестИмя"
	# 8: сохранение/загрузка, недоступный человек заменён ботом.
	players[1]["name"] = "ТестИмя"
	players[1]["money"] = 777
	players[1]["points"] = 42
	players[bot_id]["is_bot"] = false  # имитируем второго человека в сейве
	players[bot_id]["name"] = "Второй"
	pending = {}
	v125_ok = v125_ok and _save_game_to_slot(3)
	players[1]["money"] = 111
	v125_ok = v125_ok and _load_game_from_slot(3)
	v125_ok = v125_ok and int(players[1]["money"]) == 777 and int(players[1]["points"]) == 42
	var second_is_bot := false
	for pid_v125b in player_order:
		if str(players[pid_v125b].get("name", "")) == "Второй":
			second_is_bot = bool(players[pid_v125b].get("is_bot", false))
	v125_ok = v125_ok and second_is_bot and is_bot_game
	# 9/10: центральная карточка клетки, крупные клетки, группа управления.
	players[1]["position"] = 21
	current_index = 0
	pending = {"kind": "action", "actor": 1, "tile": 21}
	_refresh_ui()
	v125_ok = v125_ok and not centre_card_header.visible and centre_card_label.text.contains(_tile_name(21))
	v125_ok = v125_ok and _tile_rect(15).size.x >= 36.0 and _tile_rect(25).size.y >= 36.0  # v4.3: доска в BoardPanel
	v125_ok = v125_ok and controls_save_button != null and controls_load_button != null and controls_leave_button != null
	v125_ok = v125_ok and controls_save_button.get_parent() == controls_load_button.get_parent() and controls_load_button.get_parent() == controls_leave_button.get_parent()
	_open_save_overlay()
	v125_ok = v125_ok and save_overlay.visible and save_box.get_child_count() >= 4
	save_overlay.visible = false
	pending = {}
	ok = ok and v125_ok
	checks.append("ceo_tzadik_close_scroll_name_saveload_centre_controls_v125")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])


	# v1.26: лайт-комический режим, конфессиональные названия, контраст п.6.
	var v126_ok := true
	# Плейсхолдеры комических строк = базовые (количество %s/%d/%%).
	for lang_v126 in I18n.LANGS:
		var li := I18n.lang_index(str(lang_v126))
		for key_v126 in I18n.COMIC[str(lang_v126)].keys():
			var comic_str := str(I18n.COMIC[str(lang_v126)][key_v126])
			var base_str := ""
			if str(key_v126).begins_with("log:"):
				base_str = str(I18n.LOG_TEMPLATES[str(key_v126).substr(4)][li])
			elif I18n.STRINGS.has(key_v126):
				base_str = str(I18n.STRINGS[key_v126][li])
			else:
				continue  # trial/event/worship/rules: плейсхолдеров нет
			v126_ok = v126_ok and comic_str.count("%s") == base_str.count("%s")
			v126_ok = v126_ok and comic_str.count("%d") == base_str.count("%d")
			v126_ok = v126_ok and comic_str.count("%%") == base_str.count("%%")
		v126_ok = v126_ok and I18n.COMIC[str(lang_v126)].size() >= 240
	# Фолбэк: короткая кнопка без комического варианта = обычный перевод.
	v126_ok = v126_ok and I18n.t("short_close", "ru", true) == I18n.t("short_close", "ru", false)
	v126_ok = v126_ok and I18n.t("tip_roll", "ru", true) != I18n.t("tip_roll", "ru", false)
	v126_ok = v126_ok and I18n.log_template("dice_move", "en", true) != I18n.log_template("dice_move", "en", false)
	v126_ok = v126_ok and not I18n.log_template("dice_move", "ru", true).begins_with("[")
	v126_ok = v126_ok and RulesText.rules_for("ru", true) != RulesText.rules_for("ru", false)
	v126_ok = v126_ok and RulesText.rules_for("he", true).contains("מדע")
	v126_ok = v126_ok and RulesText.rules_for("en", false).contains("science")
	# Конфессиональные названия клеток/событий, все 4 пути.
	v126_ok = v126_ok and I18n.tile_name(1, "ru", "Синагога", "islam") == "Мечеть"
	v126_ok = v126_ok and I18n.tile_name(1, "en", "Synagogue", "science") == "University"
	v126_ok = v126_ok and I18n.tile_name(3, "ru", "Кошерн. магазин", "islam") == "Халяль-магазин"
	v126_ok = v126_ok and I18n.tile_name(3, "he", "", "christianity") == "חנות חקלאים"
	v126_ok = v126_ok and I18n.tile_name(3, "en", "", "") == "Kosher shop"
	v126_ok = v126_ok and I18n.event_name(2, "ru", "Урок Торы", "science") == "Открытая лекция"
	v126_ok = v126_ok and I18n.event_name(3, "en", "", "islam") == "Halal inspection"
	v126_ok = v126_ok and I18n.event_name(8, "ru", "", "christianity") == "Крещение младенца"
	v126_ok = v126_ok and I18n.event_name(9, "he", "", "science") == "בדיקת ארכיון"
	v126_ok = v126_ok and I18n.event_name(8, "ru", "", "islam", true).begins_with("Имянаречение (акика)")
	# Контраст всех сочетаний во всех темах (п.6).
	var saved_theme_v126 := theme_name
	for theme_key_v126 in THEME_ORDER:
		theme_name = str(theme_key_v126)
		for surface_v126 in ["bg", "panel", "centre", "tile"]:
			v126_ok = v126_ok and _contrast_ratio(_theme_colour("bg_text") if str(surface_v126) == "bg" and _theme_dict().has("bg_text") else _theme_colour("text"), _theme_colour(str(surface_v126))) >= 4.5
		var pressed_v126 := _theme_colour("accent")
		if _theme_dict().has("accent_pressed"):
			pressed_v126 = _adjust(Color.html(str(_theme_dict()["accent_pressed"])))
		v126_ok = v126_ok and _contrast_ratio(_readable_on(pressed_v126.lightened(0.10)), pressed_v126.lightened(0.10)) >= 4.5
		for pct_hex in ["#2e7d32", "#b91c1c", "#616161"]:
			var pct_c := _contrast_safe(_adjust(Color.html(pct_hex)), _theme_colour("centre"))
			v126_ok = v126_ok and _contrast_ratio(pct_c, _theme_colour("centre")) >= 4.5
		var dc_v126 := _disabled_colours()
		v126_ok = v126_ok and _contrast_ratio(dc_v126[1], dc_v126[0]) >= 4.5
		var sc_v126 := _scrollbar_colours()
		v126_ok = v126_ok and _contrast_ratio(sc_v126[1], sc_v126[0]) >= 3.0
		for tile_v126 in tiles:
			var type_c := _adjust(Color.html(str(tile_v126.get("colour", "#d9d9d9"))))
			for mix_v126 in [0.30, 0.48]:
				var tile_bg_v126 := _theme_colour("tile").lerp(type_c, mix_v126)
				v126_ok = v126_ok and _contrast_ratio(_readable_on(tile_bg_v126), tile_bg_v126) >= 4.5
	theme_name = saved_theme_v126
	_apply_theme()
	ok = ok and v126_ok
	checks.append("comic_mode_confession_names_contrast_v126")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])


	# v1.27 п.6-11: панель игроков, статистика барами, закрытие карточек
	# в тесте, листание по типу, кубики-вопросы, тени игроков в центре.
	var v127_ok := true
	bot_count_option.select(2)
	_on_bot_pressed()
	total_laps = 10
	pending = {}
	players[1]["money"] = 1500
	players[1]["points"] = 90
	players[int(player_order[1])]["money"] = -200
	players[int(player_order[1])]["points"] = 30
	_centre_last_current_id = -999
	_players_signature = ""
	_refresh_ui()
	await get_tree().process_frame
	await get_tree().process_frame
	# 6+11: тени-имени сверху, информация текущего, перенос текста.
	v127_ok = v127_ok and players_tabs.get_child_count() == player_order.size() and players_box.get_child_count() == 1
	v127_ok = v127_ok and _centre_selected_id == _current_player_id()
	var info_btn := players_box.get_child(0) as Button
	v127_ok = v127_ok and info_btn != null and info_btn.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART and not info_btn.clip_text
	v127_ok = v127_ok and (not right_sidebar.visible or players_tabs.get_global_rect().position.y < players_scroll.get_global_rect().position.y)
	# Нажатие на имя другого игрока выбирает его информацию.
	var other_id := int(player_order[1]) if int(player_order[1]) != _current_player_id() else int(player_order[2])
	_on_centre_player_tab(other_id)
	await get_tree().process_frame
	v127_ok = v127_ok and _centre_selected_id == other_id and (players_box.get_child(0) as Button).text.contains(_display_name(other_id))
	# Нажатие на текущего открывает сравнительную статистику.
	_on_centre_player_tab(_current_player_id())
	v127_ok = v127_ok and not stats_overlay.visible and _centre_selected_id == _current_player_id()
	stats_overlay.visible = false
	# 7: график статистики — имена сверху, бары монет/очков со значениями.
	_open_stats_overlay()
	await get_tree().process_frame
	var stats_bars := 0
	var stats_texts: Array[String] = []
	var stack127: Array = [stats_chart_box]
	while not stack127.is_empty():
		var node127: Node = stack127.pop_back()
		if node127 is ProgressBar:
			stats_bars += 1
		if node127 is Label:
			stats_texts.append((node127 as Label).text)
		for ch127 in node127.get_children():
			stack127.append(ch127)
	v127_ok = v127_ok and stats_bars >= player_order.size() * 3  # игроки x монеты/очки/акции
	v127_ok = v127_ok and "1500" in stats_texts and "90" in stats_texts and "-200" in stats_texts
	stats_overlay.visible = false
	# 8: крестик закрывает всю очередь, «Дальше» листает; в тесте — тишина.
	turn_cards = [{"id": 901, "player": 1, "lap": 1, "entries": []}, {"id": 902, "player": 1, "lap": 1, "entries": []}]
	_turn_card_seen_id = 900
	_turn_card_queue = [901, 902]
	_turn_card_muted_test = false
	test_run_active = true
	_open_turn_card(901)
	_close_overlay(turn_card_overlay)
	v127_ok = v127_ok and not turn_card_overlay.visible and _turn_card_queue.is_empty() and _turn_card_seen_id >= 902 and _turn_card_muted_test
	turn_cards.append({"id": 903, "player": 1, "lap": 1, "entries": []})
	_queue_new_turn_cards()
	v127_ok = v127_ok and _turn_card_queue.is_empty() and _turn_card_seen_id >= 903
	test_run_active = false
	var saved_test_mode127 := test_mode
	test_mode = ""
	pending = {}
	_hide_blocking_overlays()
	_turn_card_queue = [902]
	_open_turn_card(901)
	_close_turn_card()
	v127_ok = v127_ok and turn_card_overlay.visible and int(turn_cards[_turn_card_index]["id"]) == 902
	_dismiss_turn_cards()
	v127_ok = v127_ok and not turn_card_overlay.visible and _turn_card_queue.is_empty()
	test_mode = saved_test_mode127
	# 9: листание по типу пропускает клетки другого вида.
	_show_tile_popup(1)
	v127_ok = v127_ok and popup_by_type_button.visible
	popup_by_type_button.set_pressed_no_signal(true)
	var group_before := _tile_type_group(popup_tile_index)
	_popup_page(1)
	v127_ok = v127_ok and _tile_type_group(popup_tile_index) == group_before and popup_tile_index != 2
	_popup_page(-1)
	v127_ok = v127_ok and popup_tile_index == 1
	popup_by_type_button.set_pressed_no_signal(false)
	_popup_page(1)
	v127_ok = v127_ok and popup_tile_index == 2
	# Фильтр владельца: OptionButton рядом с «По типу», совместная
	# фильтрация и disabled при отсутствии другой подходящей клетки.
	var owner_test_peer := int(player_order[1]) if player_order.size() > 1 else 1
	var saved_shares127 := {}
	for share_tile127 in [1, 3, 5]:
		for share_peer127 in [1, owner_test_peer]:
			saved_shares127["%d:%d" % [share_peer127, share_tile127]] = _shares_of(share_peer127, share_tile127)
	_set_shares(1, 1, int(tiles[1].get("value", 0)))
	_set_shares(1, 3, int(tiles[3].get("value", 0)))
	_set_shares(owner_test_peer, 5, int(tiles[5].get("value", 0)))
	_show_tile_popup(1)
	v127_ok = v127_ok and popup_owner_option.visible and popup_owner_option.item_count == player_order.size() + 1
	v127_ok = v127_ok and popup_owner_option.get_item_text(0).contains(_tr("filter_all_players"))
	popup_by_type_button.set_pressed_no_signal(true)
	_on_popup_owner_selected(1)
	_popup_page(1)
	v127_ok = v127_ok and popup_tile_index == 3 and _majority_owner(popup_tile_index) == 1
	var owner_item127 := -1
	for item127 in popup_owner_option.item_count:
		if int(popup_owner_option.get_item_metadata(item127)) == owner_test_peer:
			owner_item127 = item127
	_on_popup_owner_selected(owner_item127)
	v127_ok = v127_ok and popup_tile_index == 5 and popup_prev_button.disabled and popup_next_button.disabled
	_on_popup_owner_selected(0)
	v127_ok = v127_ok and popup_owner_filter_id == -1 and not popup_prev_button.disabled and not popup_next_button.disabled
	popup_by_type_button.set_pressed_no_signal(false)
	for share_tile127 in [1, 3, 5]:
		for share_peer127 in [1, owner_test_peer]:
			_set_shares(share_peer127, share_tile127, int(saved_shares127.get("%d:%d" % [share_peer127, share_tile127], 0)))
	popup_overlay.visible = false
	# 10: кубики до броска — знаки вопроса.
	last_dice = [0, 0]
	_refresh_sidebar()
	v127_ok = v127_ok and dice_face_a.value == 0 and dice_face_b.value == 0 and not dice_label.visible and not dice_face_a.visible
	last_dice = [3, 0]
	_refresh_sidebar()
	v127_ok = v127_ok and dice_face_a.value == 3 and dice_face_b.value == 0
	ok = ok and v127_ok
	checks.append("players_panel_stats_bars_test_close_by_type_dice_question_centre_shadows_v127")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])


	# v2.0 MAJOR: версия, контрпредложение, интернет-код, озвучка,
	# золотые иконки, групповая статистика, конфессии везде.
	var v200_ok := true
	v200_ok = v200_ok and GAME_VERSION == "5.0.6" and GAME_VERSION_CODE == 61
	v200_ok = v200_ok and _version_compatible("5.0") and _version_compatible("5.0.0") and not _version_compatible("4.7")
	v200_ok = v200_ok and not _version_compatible("3.0") and not _version_compatible("2.1") and not _version_compatible("4.2") and not _version_compatible("")
	v200_ok = v200_ok and _parse_host_code("example.ddns.net:7777") == ["example.ddns.net", 7777]
	v200_ok = v200_ok and _parse_host_code("203.0.113.7") == ["203.0.113.7", PORT]
	v200_ok = v200_ok and _parse_host_code("udp://host.example:9000/") == ["host.example", 9000]
	v200_ok = v200_ok and internet_button != null and internet_help_label != null
	weights_random_enabled = true
	for req_pct in [1, 5, 17, 33]:
		for roll_i in range(0, 101, 5):
			for sel_i in range(0, 101, 10):
				var oc := _negotiation_outcome(1, 15, req_pct, float(roll_i) / 100.0, float(sel_i) / 100.0, 0.35 + float(sel_i) / 200.0)
				var out_kind := str(oc.get("outcome", ""))
				var out_pct := int(oc.get("percent", -1))
				var out_price := int(oc.get("price_pct", -1))
				if out_kind == "accept":
					v200_ok = v200_ok and out_pct == req_pct and out_price == 100
				elif out_kind == "refuse":
					v200_ok = v200_ok and out_pct == 0
				elif out_kind == "counter":
					v200_ok = v200_ok and ((out_pct < req_pct and out_price == 100) or (out_pct == req_pct and out_price > 100))
				else:
					v200_ok = false
	weights_random_enabled = false
	for lang200 in I18n.LANGS:
		for key200 in ["narr_question_detail", "narr_answer_correct_detail", "narr_answer_wrong_detail", "narr_event_detail", "narr_service_detail", "narr_roll_detail"]:
			v200_ok = v200_ok and I18n.has_comic(key200, str(lang200))
			var narr_text200 := I18n.t(key200, str(lang200), true)
			v200_ok = v200_ok and not narr_text200.contains("Печать") and not narr_text200.contains("Stamp applied") and not narr_text200.contains("חותמת")
	v200_ok = v200_ok and _log_arg_text({"q_text": ["judaism", 0]}, "ru").length() > 3
	v200_ok = v200_ok and _log_arg_text({"q_chosen": ["judaism", 0, 0]}, "ru").length() > 0
	v200_ok = v200_ok and I18n.tile_name(6, "ru", "", "islam") == "Халяльная пекарня"
	v200_ok = v200_ok and I18n.tile_name(15, "en", "", "christianity") == "Family cafe"
	v200_ok = v200_ok and I18n.tile_name(34, "ru", "", "science") == "Научный отель"
	v200_ok = v200_ok and I18n.event_name(15, "ru", "", "islam") == "Халяльная кухня ресторана"
	v200_ok = v200_ok and I18n.event_name(30, "en", "", "science") == "Archive expertise"
	v200_ok = v200_ok and I18n.service_event_name(3, "ru", "", "science") == "Покупки в эко-маркете"
	v200_ok = v200_ok and I18n.service_event_name(15, "en", "", "islam") == "Banquet at the halal cafe"
	var icon200 := TileIcon.new()
	icon200.set_icon("coin", Color.BLACK)
	v200_ok = v200_ok and icon200._gold() == _board_palette("trim_gold_color") and icon200._gold_dark() == _board_palette("icon_primary_color").darkened(0.25)
	icon200.queue_free()
	# v4.1: те же бары/группы, но по саб-табам статистики.
	var bars200 := 0
	var labels200: Array[String] = []
	for tab200 in ["resources", "points", "enterprises", "penalties"]:
		stats_tab = tab200
		_open_stats_overlay()
		await get_tree().process_frame
		var stack200: Array = [stats_chart_box]
		while not stack200.is_empty():
			var node200: Node = stack200.pop_back()
			if node200 is ProgressBar:
				bars200 += 1
			if node200 is Label:
				labels200.append((node200 as Label).text)
			for ch200 in node200.get_children():
				stack200.append(ch200)
	stats_tab = "resources"
	v200_ok = v200_ok and bars200 > player_order.size() * 3 + 30
	v200_ok = v200_ok and _tr("stats_group_points") in labels200 and _tr("stats_group_ownership") in labels200 and _tr("stats_group_penalties") in labels200
	stats_overlay.visible = false
	ok = ok and v200_ok
	checks.append("major_v200_version_counteroffer_internet_narration_golden_stats_confession")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])

	# v2.1: пять вкладок лобби, явная кнопка присоединения, вход клиентом
	# после своего хоста не оставляет игрока хостом.
	var v21_ok := lobby_tabs != null and lobby_tabs.get_tab_count() == 5 and lobby_join_button != null
	phase = "lobby"
	is_bot_game = false
	_on_host_pressed()
	v21_ok = v21_ok and is_host
	join_ip_edit.text = "127.0.0.1"
	_on_join_pressed()
	v21_ok = v21_ok and not is_host and is_connecting
	_reset_to_lobby()
	ok = ok and v21_ok
	checks.append("v21_lobby_tabs_join_client")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	var v300_ok := GAME_VERSION == "5.0.6" and GAME_VERSION_CODE == 61
	v300_ok = v300_ok and _is_relay_code("ABCD2345") and _is_relay_code("abcd-2345") and not _is_relay_code("ABC234") and not _is_relay_code("192.168.1.20") and not _is_relay_code("host.example:7777")
	v300_ok = v300_ok and relay_host_button != null and _cfg_int("penalty_tile_max", 0) == 4025 and absf(_cfg_float("business_loss_cap_share_of_33pct", 0.0) - 0.2) < 0.001
	for tile300 in tiles:
		if str(tile300.get("type", "")) == "loss":
			v300_ok = v300_ok and int(tile300.get("loss", 0)) >= 200 and int(tile300.get("loss", 0)) <= 4025
	phase = "playing"
	stats_overlay.visible = false
	_on_centre_player_tab(_current_player_id())
	v300_ok = v300_ok and not stats_overlay.visible and _centre_selected_id == _current_player_id()
	_open_rules_overlay()
	v300_ok = v300_ok and rules_section_box.get_child_count() > 10 and rules_scroll != null
	_show_rules_section(2)
	v300_ok = v300_ok and rules_section_index == 2 and rules_body.text.length() > 20
	rules_overlay.visible = false
	ok = ok and v300_ok
	checks.append("major_v300_relay_centre_rules_balance_config")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# v4.0 optimistic model: equal start, municipality, new cards, tiers.
	var v400_ok := true
	weights_random_enabled = false
	if not players.has(1):
		_add_player(1, "Тест", false, "sage")
	if not player_order.has(1):
		player_order.append(1)
	var start_r := _starting_morality_money("sage")
	var start_b := _starting_morality_money("businessman")
	# Concept update: unequal starts (morality, ILS money, joy).
	v400_ok = v400_ok and int(start_r[0]) == 30 and int(start_r[1]) == 2000 and int(start_r[2]) == 6
	v400_ok = v400_ok and int(start_b[0]) == 0 and int(start_b[1]) == 5000 and int(start_b[2]) == 6
	# Joy: clamp -50..100, negative blocks leisure/study, business coeff.
	v400_ok = v400_ok and ConceptRules.clamp_joy(-999) == -50 and ConceptRules.clamp_joy(999) == 100
	v400_ok = v400_ok and ConceptRules.joy_block_reason(-1, 15) == "joy_block_leisure" and ConceptRules.joy_block_reason(-1, 1) == "joy_block_study" and ConceptRules.joy_block_reason(0, 15) == ""
	v400_ok = v400_ok and is_equal_approx(ConceptRules.joy_business_coeff(0), 1.0) and ConceptRules.joy_business_coeff(100) > 1.0 and ConceptRules.joy_business_coeff(-50) < 1.0
	# Spiritual shield 1d6 scaled by morality.
	v400_ok = v400_ok and ConceptRules.shield_threshold(2) == 1 and ConceptRules.shield_threshold(20) == 3 and ConceptRules.shield_threshold(50) == 6
	v400_ok = v400_ok and ConceptRules.shield_blocks(50, 6) and not ConceptRules.shield_blocks(2, 6) and ConceptRules.shield_blocks(2, 1)
	# Israel ILS economy preset + money formatting + enterprise/loss scale.
	var economy := _read_json_dict("res://economy_presets.json")
	var israel: Dictionary = (economy.get("presets", {}) as Dictionary).get("israel_ils", {})
	v400_ok = v400_ok and str(economy.get("default", "")) == "israel_ils" and str(israel.get("symbol", "")) == "₪"
	v400_ok = v400_ok and int(israel.get("salary_min", 0)) == 8500 and int(israel.get("salary_max", 0)) == 8500
	v400_ok = v400_ok and ConceptRules.format_money(80000) == "80 000 ₪" and ConceptRules.format_money(-5000) == "-5 000 ₪"
	for tile_i in tiles.size():
		if str(tiles[tile_i].get("type", "")) == "enterprise":
			v400_ok = v400_ok and int(tiles[tile_i]["value"]) >= 12000 and int(tiles[tile_i]["value"]) <= 30000
		elif str(tiles[tile_i].get("type", "")) == "loss":
			v400_ok = v400_ok and int(tiles[tile_i]["loss"]) >= 200 and int(tiles[tile_i]["loss"]) <= 4025
	v400_ok = v400_ok and ABILITY_CAP == 3 and CARD_DEFS.size() == 15
	v400_ok = v400_ok and _tr("points_short") == "мудрость" and _tr("municipality") == "муниципалитет"
	v400_ok = v400_ok and I18n.skill_name("кантор", "ru", "islam") == "Муэдзин" and I18n.skill_name("софер", "en", "science") == "Archivist / Editor"
	v400_ok = v400_ok and balance_config.has("_game_model") and (balance_config["_game_model"] as Dictionary).get("tiles", []).size() == 40
	players[1]["donation_lap_value"] = 0
	v400_ok = v400_ok and _donate_points_for_value(300, false, 1) == 12
	players[1]["donation_lap_value"] = 300
	v400_ok = v400_ok and _donate_points_for_value(400, false, 1) == 8
	players[1]["donation_lap_value"] = 700
	v400_ok = v400_ok and _donate_points_for_value(100, false, 1) == 1
	players[1]["cards"] = {"generous_hand": {"lap": int(players[1].get("laps", 0)), "used": false}}
	players[1]["donation_lap_value"] = 0
	v400_ok = v400_ok and _donate_points_for_value(100, false, 1) == 4 and _card_active(1, "generous_hand")
	players[1]["role"] = "sage"
	players[1]["money"] = 3000
	players[1]["cards"] = {}
	players[1]["laps"] = 0
	phase = "playing"
	pending = {}
	players[1]["left"] = false
	current_index = player_order.find(1)
	v400_ok = v400_ok and _host_buy_card(1, "intercession")
	var money_v400 := int(players[1]["money"])
	var intercession_loss := _resolve_loss_tile(1, 6)
	v400_ok = v400_ok and int(intercession_loss.get("paid", -1)) == 0 and int(players[1]["money"]) == money_v400 and not _card_active(1, "intercession")
	v400_ok = v400_ok and _host_buy_card(1, "inspiration") and _host_buy_card(1, "good_name")
	ok = ok and v400_ok
	checks.append("major_v400_optimistic_model_morality_municipality")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# v4.1 п.3-10: панель, пресеты, пай профессий, журнал, вкладки,
	# приглашение, ответ вопроса, статистика саб-табами.
	var v410_ok := true
	v410_ok = v410_ok and GAME_VERSION == "5.0.6" and GAME_VERSION_CODE == 61
	for preset_id in ["optimistic", "random", "apocalypse"]:
		v410_ok = v410_ok and not _read_json_dict("res://presets/%s.json" % preset_id).is_empty()
	_on_preset_selected(1)
	v410_ok = v410_ok and model_preset == "optimistic" and _cfg_int("coins_per_morality", 0) == 50
	_on_preset_selected(0)
	v410_ok = v410_ok and model_preset == "classic" and _cfg_int("coins_per_morality", 0) == 15
	relay_room_code = "TEST1234"
	invite_link_android = "https://example.invalid/a.apk"
	v410_ok = v410_ok and _invite_text().contains("TEST1234") and _invite_text().contains("Android:")
	invite_link_android = ""
	relay_room_code = ""
	v410_ok = v410_ok and lobby_tabs != null and lobby_tabs.tab_changed.get_connections().size() >= 1
	players[1]["shares"] = {"21": 300, "15": 200}
	_open_ability_overlay()
	await get_tree().process_frame
	var pie_found := false
	var stack410: Array = [ability_box]
	while not stack410.is_empty():
		var node410: Node = stack410.pop_back()
		if node410 is OwnershipPie:
			pie_found = true
		for ch410 in node410.get_children():
			stack410.append(ch410)
	v410_ok = v410_ok and pie_found and ability_overlay.visible
	ability_overlay.visible = false
	stats_tab = "enterprises"
	_open_stats_overlay()
	await get_tree().process_frame
	v410_ok = v410_ok and stats_tabs_box.get_child_count() == 6 and stats_chart_box.get_child_count() >= 1
	stats_overlay.visible = false
	stats_tab = "resources"
	pending = {"kind": "question", "actor": 1, "tile": 4, "q_index": 0, "confession": _confession_of(1), "key": "v410"}
	_show_question()
	_on_answer_pressed(0)
	v410_ok = v410_ok and question_overlay.visible and question_result_label.visible and question_continue_button.visible and _question_pending_answer == 0
	_on_question_continue_pressed()
	v410_ok = v410_ok and not question_overlay.visible and _question_pending_answer == -1
	pending = {}
	log_lines = [{"lap": 1, "key": "game_started", "args": [2, 10, 2400]}]
	turn_cards = [{"id": 999, "player": 1, "lap": 1, "entries": [log_lines[0]]}]
	log_follow_latest = true
	_log_signature = ""
	_refresh_log()
	v410_ok = v410_ok and log_view.text.contains(_tr("log_last_turn")) and log_view.text.contains("▶")
	ok = ok and v410_ok
	checks.append("minor_v410_panel_presets_pie_log_tabs_invite_question_stats")
	# v4.2: две дизайн-темы + UX (dim 0.65, иерархия кнопок, отступы).
	var v420_ok := GAME_VERSION_CODE >= 35
	v420_ok = v420_ok and THEME_ORDER.has("neo") and THEME_ORDER.has("parchment") and THEMES.size() == 7
	v420_ok = v420_ok and str(THEMES["neo"]["bg"]) == "#121619" and str(THEMES["neo"]["accent"]) == "#2EA043" and str(THEMES["neo"]["accent2"]) == "#D4A72C" and int(THEMES["neo"]["radius"]) == 8
	v420_ok = v420_ok and str(THEMES["parchment"]["bg"]) == "#2B2118" and str(THEMES["parchment"]["panel"]) == "#F5EEDB" and str(THEMES["parchment"]["accent2"]) == "#B8860B"
	var saved_theme_v420 := theme_name
	for tid420 in ["neo", "parchment"]:
		theme_name = tid420
		_apply_theme()
		v420_ok = v420_ok and _contrast_ratio(_theme_colour("text"), _theme_colour("panel")) >= 4.5
		v420_ok = v420_ok and _contrast_ratio(_theme_colour("text"), _theme_colour("bg")) >= 4.5 or tid420 == "parchment"
		var probe := _make_button("15%", 20, true, "shares")
		var sb420 := probe.get_theme_stylebox("normal") as StyleBoxFlat
		v420_ok = v420_ok and sb420 != null and sb420.corner_radius_top_left >= 6 and sb420.corner_radius_top_left <= 10 and (tid420 != "neo" or sb420.corner_radius_top_left <= 8) and sb420.content_margin_top >= 10.0 and sb420.content_margin_left >= 38.0
		probe.queue_free()
		var dim420 := buy_overlay.get_child(0) as ColorRect
		v420_ok = v420_ok and dim420 != null and absf(dim420.color.a - 0.65) < 0.001
	theme_name = saved_theme_v420
	_apply_theme()
	_preview_random_theme()
	v420_ok = v420_ok and theme_name == "custom_preview" and custom_themes.has("custom_preview")
	var custom_id420 := _save_custom_theme("Мой дизайн")
	v420_ok = v420_ok and not custom_themes.has("custom_preview")
	v420_ok = v420_ok and custom_themes.has(custom_id420) and _theme_order().has(custom_id420) and _theme_label(custom_id420) == "Мой дизайн"
	var exported420 := _export_settings_json()
	v420_ok = v420_ok and exported420 != "" and FileAccess.file_exists("user://pravednik_settings_model.json")
	var exported_data420: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://pravednik_settings_model.json"))
	v420_ok = v420_ok and exported_data420 is Dictionary and (exported_data420 as Dictionary).has("balance_config") and (exported_data420 as Dictionary).has("appearance")
	custom_themes.erase(custom_id420)
	theme_name = saved_theme_v420
	_save_settings()
	_refresh_theme_option()
	_apply_theme()
	ok = ok and v420_ok
	checks.append("minor_v420_neo_parchment_ux")
	if not ok and not has_meta("bot_test_first_fail"):
		set_meta("bot_test_first_fail", checks[checks.size()-1])
		print("BOT_TEST_FIRST_FAIL ", checks[checks.size()-1])
	# v4.3 п.3-7: Мудрец/пути/tr_path, layout, ключ комнаты, журнал, YURA.
	var v430_ok := GAME_VERSION == "5.0.6" and GAME_VERSION_CODE == 61
	v430_ok = v430_ok and I18n.tr_path("path_place", "judaism", "ru") == "синагога"
	v430_ok = v430_ok and I18n.tr_path("path_place", "science", "ru").contains("университет")
	v430_ok = v430_ok and (I18n.tr_path("path_action_button", "science", "en") % 5).contains("Research")
	v430_ok = v430_ok and I18n.normalize_path("atheism") == "science" and I18n.normalize_role("righteous") == "sage"
	v430_ok = v430_ok and CONFESSIONS == ["judaism", "islam", "christianity", "science"]
	for path430 in CONFESSIONS:
		var qs430 := _questions_for(str(path430), "ru")
		v430_ok = v430_ok and qs430.size() == 36
		for q430 in qs430:
			v430_ok = v430_ok and str((q430 as Dictionary).get("path", "")) in [str(path430), "all"]
	v430_ok = v430_ok and _normalize_relay_code(" ab-cd 23\n45") == "ABCD2345"
	v430_ok = v430_ok and _is_relay_code("ab-cd 2345") and not _is_relay_code("192.168.1.5") and not _is_relay_code("ABCD1234")
	v430_ok = v430_ok and main_layout.layout_direction == Control.LAYOUT_DIRECTION_LTR
	apply_board_layout(0)
	await get_tree().process_frame
	v430_ok = v430_ok and main_layout.get_child(0) == board_panel and main_layout.get_child_count() == 1 and not right_sidebar.visible
	apply_board_layout(2)
	await get_tree().process_frame
	v430_ok = v430_ok and main_layout.get_child(0) == board_panel and main_layout.get_child_count() == 1
	apply_board_layout(1)
	await get_tree().process_frame
	await get_tree().process_frame
	v430_ok = v430_ok and main_layout.get_child(0) == board_panel and board_w > 200.0
	var saved_name430 := name_edit.text
	name_edit.text = "Guest"
	_refresh_developer_tools()
	v430_ok = v430_ok and not is_developer_mode() and not developer_tools_container.visible and not test_row_ref.visible
	for dev_name in ["YURA", "yura", "yURA"]:
		name_edit.text = dev_name
		_refresh_developer_tools()
		v430_ok = v430_ok and is_developer_mode() and developer_tools_container.visible and test_row_ref.visible and test_button.visible and test_count_spin.visible and test_visual_toggle.visible and test_button.mouse_filter == Control.MOUSE_FILTER_STOP
	name_edit.text = "Shunya"
	v430_ok = v430_ok and not is_developer_mode()
	name_edit.text = saved_name430
	_refresh_developer_tools()
	_logger().log_error("v430 selftest marker", "NET")
	var filtered430: String = _logger().get_filtered_logs(3, 3500)
	v430_ok = v430_ok and filtered430.contains("[ERROR] [NET] v430 selftest marker")
	v430_ok = v430_ok and filtered430.contains(GAME_VERSION)
	v430_ok = v430_ok and not lobby_tabs.clip_tabs and not lobby_tabs.get_tab_bar().scrolling_enabled
	v430_ok = v430_ok and popup_tabs_box is HBoxContainer and stats_tabs_box is HBoxContainer and popup_tabs_row != null and stats_tabs_row != null
	v430_ok = v430_ok and animate_bot_turns_check != null
	var saved_animate430 := animate_bot_turns
	animate_bot_turns = false
	displayed_pos[1] = 0
	if players.has(1001):
		_queue_token_animation(1001, 5)
	else:
		_queue_token_animation(1, 5)
	animate_bot_turns = saved_animate430
	_open_stats_overlay()
	await get_tree().process_frame
	var sig430 := _live_stats_signature
	players[1]["money"] = int(players[1].get("money", 0)) + 777
	_refresh_ui()
	await get_tree().process_frame
	v430_ok = v430_ok and stats_overlay.visible and _live_stats_signature != sig430
	stats_overlay.visible = false
	v430_ok = v430_ok and log_top_button.custom_minimum_size.x >= 36.0 and log_bottom_button.custom_minimum_size.y >= 36.0
	_open_journal_overlay()
	await get_tree().process_frame
	_on_log_scroll_bottom_pressed()
	v430_ok = v430_ok and log_follow_latest and _log_bottom_follow
	_log_last_scroll_value = 100.0
	_on_log_scroll_value_changed(50.0)
	v430_ok = v430_ok and not log_follow_latest
	_on_log_scroll_top_pressed()
	v430_ok = v430_ok and log_view.get_v_scroll_bar().value == 0.0
	journal_overlay.visible = false
	for qi in range(1, 21):
		for qlang in ["ru", "he", "en"]:
			v430_ok = v430_ok and I18n.t("turn_quip_%d" % qi, qlang).length() > 5
	v430_ok = v430_ok and sfx_volume_slider != null and _make_sfx_stream("your_turn").data.size() > 1000
	v430_ok = v430_ok and _make_sfx_stream("dice").data.size() < _make_sfx_stream("event").data.size()
	var match_path430: String = _logger().start_match_log("TEST430")
	_logger().log_error("match log marker", "NET")
	_logger().end_match_log()
	v430_ok = v430_ok and match_path430.contains("match_") and match_path430.contains("TEST430")
	var report430: String = _logger().compile_match_report([match_path430], 3, 3500)
	v430_ok = v430_ok and report430.contains("match log marker") and report430.length() <= 3500
	_logger().delete_match_logs([match_path430])
	if not v430_ok: print("BOT_TEST_BLOCK_FAIL v430_ok")
	ok = ok and v430_ok
	checks.append("minor_v430_sage_layout_roomkey_logger_dev_yura")
	# v4.4 Focus in center: TopHUD + CenterBoardHub + RightSidebar.
	var v440_ok := GAME_VERSION == "5.0.6" and GAME_VERSION_CODE == 61
	v440_ok = v440_ok and top_hud != null and absf(top_hud.size_flags_stretch_ratio - 0.08) < 0.001
	v440_ok = v440_ok and centre_board_hub != null and board_panel.is_ancestor_of(centre_board_hub)
	v440_ok = v440_ok and centre_board_hub.is_ancestor_of(centre_card_header)
	v440_ok = v440_ok and centre_board_hub.is_ancestor_of(action_box)
	v440_ok = v440_ok and top_hud.is_ancestor_of(players_tabs) and hud_resources_label != null
	apply_board_layout(0)
	await get_tree().process_frame
	await get_tree().process_frame
	v440_ok = v440_ok and main_layout.get_child_count() == 1 and not right_sidebar.visible
	apply_board_layout(1)
	await get_tree().process_frame
	_logger().log_debug("v440 lvl debug", "TEST")
	_logger().log_info("v440 lvl info", "TEST")
	_logger().log_warning("v440 lvl warning", "TEST")
	_logger().log_error("v440 lvl error", "TEST")
	var info_up: String = _logger().get_filtered_logs(1, 3500)
	v440_ok = v440_ok and info_up.contains("v440 lvl info") and info_up.contains("v440 lvl warning") and info_up.contains("v440 lvl error") and not info_up.contains("v440 lvl debug")
	var warn_up: String = _logger().get_filtered_logs(2, 3500)
	v440_ok = v440_ok and warn_up.contains("v440 lvl warning") and warn_up.contains("v440 lvl error") and not warn_up.contains("v440 lvl info")
	if not v440_ok: print("BOT_TEST_BLOCK_FAIL v440_ok")
	ok = ok and v440_ok
	checks.append("minor_v440_focus_center_hud_hub_sidebar")
	# v4.4.1 phone screenshot: square board, hub centred, sidebar fits.
	var v441_ok := true
	for layout441 in [0, 2, 1]:
		apply_board_layout(layout441)
		await get_tree().process_frame
		await get_tree().process_frame
		_on_board_panel_resized()
		v441_ok = v441_ok and board_side <= minf(board_w, board_h) + 1.0 and board_side > 400.0
		for ti441 in tiles.size():
			var tr441 := _tile_rect(ti441)
			v441_ok = v441_ok and tr441.size.x > 20.0 and tr441.size.y > 20.0 and _board_square_rect().encloses(tr441)
		v441_ok = v441_ok and _board_square_rect().encloses(_centre_panel_rect())
		v441_ok = v441_ok and _centre_panel_rect().size.x > 100.0 and _centre_panel_rect().size.y > 100.0
		v441_ok = v441_ok and centre_log_panel.size.y <= 160.0 and centre_log_panel.size.y > 60.0
		for qb441 in quick_action_buttons:
			var q441 := qb441 as Button
			v441_ok = v441_ok and q441.text.strip_edges() != ""
			v441_ok = v441_ok and q441.text.strip_edges() != ""
		v441_ok = v441_ok and not right_sidebar.visible and board_cols + board_rows == 22
	_logger().debug("TEST", "v441 session debug")
	_logger().info("TEST", "v441 session info")
	v441_ok = v441_ok and str(_logger().session_log_path()).begins_with("user://logs/game_")
	v441_ok = v441_ok and str(_logger().get_session_log()).contains("[DEBUG] [TEST] v441 session debug")
	v441_ok = v441_ok and str(_logger().get_session_log()).contains("version=" + GAME_VERSION)
	if not v441_ok: print("BOT_TEST_BLOCK_FAIL v441_ok board=",board_w,"x",board_h," side=",board_side," logy=",centre_log_panel.size.y," loglen=",centre_log_view.text.length()," centre=",_centre_panel_rect()," square=",_board_square_rect()," cols=",board_cols,"x",board_rows," quick=",quick_action_buttons.map(func(q): return (q as Button).text)," sess=",_logger().session_log_path()," ver=",str(_logger().get_session_log()).contains("version=" + GAME_VERSION))
	ok = ok and v441_ok
	checks.append("patch_v441_square_board_sidebar_fit_session_logger")
	# v4.5 relay reliability: strict code, invite extraction, masking, timeouts.
	var v450_ok := GAME_VERSION == "5.0.6" and GAME_VERSION_CODE == 61
	v450_ok = v450_ok and RelayPeer.is_valid_room_code("ABCD2345") and not RelayPeer.is_valid_room_code("ABCD1234") and not RelayPeer.is_valid_room_code("ABCD234") and not RelayPeer.is_valid_room_code("ABCD23456")
	v450_ok = v450_ok and _normalize_relay_code("Код комнаты: ABCD2345. Android: https://example.invalid/a.apk") == "ABCD2345"
	v450_ok = v450_ok and RelayPeer.mask_room_code("ABCD2345") == "AB***45"
	v450_ok = v450_ok and RelayPeer.WELCOME_TIMEOUT_MSEC == 70000 and RelayPeer.RECONNECT_WINDOW_MSEC == 120000 and RelayPeer.HOST_HELLO_INTERVAL_MSEC == 5000
	var gen450 := RelayPeer.generate_room_code()
	v450_ok = v450_ok and RelayPeer.is_valid_room_code(gen450)
	_logger().log_error("v450 room=ABCD2345 host_ready:ABCD2345", "NET")
	var masked450: String = _logger().get_filtered_logs(3, 3500)
	v450_ok = v450_ok and not masked450.contains("ABCD2345") and masked450.contains("AB***45")
	if not v450_ok: print("BOT_TEST_BLOCK_FAIL v450_ok")
	ok = ok and v450_ok
	checks.append("minor_v450_relay_reliability")
	# v4.5.1: одна транзакция события, passive/good_deeds, TTS, UI скриншотов.
	var v451_ok := GAME_VERSION == "5.0.6" and GAME_VERSION_CODE == 61
	var src451 := FileAccess.get_file_as_string("res://scripts/main.gd")
	v451_ok = v451_ok and src451.count("_add_money(payer, -") == 2
	v451_ok = v451_ok and src451.count("mitzvah" + "_events") == 0
	v451_ok = v451_ok and src451.contains('"passive_income_in"') and src451.contains('"good_deeds_events"')
	v451_ok = v451_ok and _tts_clean("money_business_in player=1001 coeff delta +5 -3 2130 -> 2149 Книжный маг.").find("money_") < 0
	v451_ok = v451_ok and _tts_clean("Книжный маг. +5").contains("Книжный магазин")
	var examples451 := _tts_example_phrases()
	for ex451 in examples451:
		print("TTS_EXAMPLE ", ex451)
		v451_ok = v451_ok and ex451 != "" and not ex451.contains("+") and not ex451.contains("coeff")
	v451_ok = v451_ok and examples451.size() == 5
	v451_ok = v451_ok and test_status_label.autowrap_mode == TextServer.AUTOWRAP_OFF
	v451_ok = v451_ok and players_tabs_row.custom_minimum_size.x >= 200.0
	v451_ok = v451_ok and board_bg.anchor_right == 0.0 and board_bg.anchor_bottom == 0.0
	apply_board_layout(0)
	await get_tree().process_frame
	await get_tree().process_frame
	_set_active_tile(-1, false)
	_on_board_panel_resized()
	_refresh_board()
	v451_ok = v451_ok and board_bg.visible and centre_board_hub.visible
	var tiles451 := 0
	for tp451 in tile_panels:
		if (tp451 as Control).visible and Rect2(Vector2.ZERO, Vector2(board_w, board_h)).encloses((tp451 as Control).get_rect()):
			tiles451 += 1
		v451_ok = v451_ok and (tp451 as Control).visible and Rect2(Vector2.ZERO, Vector2(board_w, board_h)).encloses((tp451 as Control).get_rect())
	var saved_test451 := test_run_active
	test_run_active = true
	popup_overlay.visible = true
	var dim451 := InputEventMouseButton.new()
	dim451.pressed = true
	dim451.button_index = MOUSE_BUTTON_LEFT
	_on_overlay_dim_input(dim451, popup_overlay)
	v451_ok = v451_ok and popup_overlay.visible and bool(popup_overlay.get_meta("exclusive", false))
	_hide_blocking_overlays()
	v451_ok = v451_ok and popup_overlay.visible
	_close_overlay(popup_overlay)
	v451_ok = v451_ok and not popup_overlay.visible
	test_run_active = saved_test451
	if not v451_ok: print("BOT_TEST_BLOCK_FAIL v451_ok examples=", examples451, "status_wrap=", test_status_label.autowrap_mode, "tabs_min=", players_tabs.custom_minimum_size, "anchors=", board_bg.anchor_right, ",", board_bg.anchor_bottom, "board=", _board_square_rect(), "bgvis=", board_bg.visible, "hubvis=", centre_board_hub.visible, "tiles451=", tiles451, "tile0=", (tile_panels[0] as Control).get_rect(), "tile39=", (tile_panels[39] as Control).get_rect())
	ok = ok and v451_ok
	checks.append("patch_v451_economy_tts_ui")
	# Регрессия утечки при смене языка: двойная перестройка UI не должна
	# оставлять в tile_icons освобождённые узлы или дубли.
	language = "ru"
	_on_language_selected(1)
	_on_language_selected(0)
	var lang_leak_ok := tile_icons.size() == 40
	for icon_node in tile_icons:
		lang_leak_ok = lang_leak_ok and is_instance_valid(icon_node)
	if not lang_leak_ok: print("BOT_TEST_BLOCK_FAIL lang_leak tile_icons=", tile_icons.size())
	ok = ok and lang_leak_ok
	checks.append("fix_lang_leak_double_switch")
	# Чистка артефактов автозамены «очки» -> «мудрость» во всех словарях.
	var i18n_clean_ok := true
	var scan_stack: Array = [I18n.STRINGS, I18n.COMIC, RulesText.RULES]
	while not scan_stack.is_empty():
		var scan_node: Variant = scan_stack.pop_back()
		if scan_node is Dictionary:
			for scan_value in (scan_node as Dictionary).values():
				scan_stack.append(scan_value)
		elif scan_node is Array:
			for scan_value in scan_node as Array:
				scan_stack.append(scan_value)
		elif scan_node is String:
			for bad_sub in ["חוכמה החוכמה", "חוכמהי", "мудростьный", "мудреци"]:
				if (scan_node as String).contains(bad_sub):
					i18n_clean_ok = false
	if not i18n_clean_ok: print("BOT_TEST_BLOCK_FAIL i18n_cleanup_duplicates")
	ok = ok and i18n_clean_ok
	checks.append("chore_i18n_cleanup_duplicates")
	var perf_style_a := _panel_style(Color.RED, Color.BLUE, 1, 8)
	var perf_style_b := _panel_style(Color.RED, Color.BLUE, 1, 8)
	var perf_ok := perf_style_a == perf_style_b
	perf_ok = perf_ok and _panel_style(Color.RED, Color.BLUE, 1, 8, 38.0) != _panel_style(Color.RED, Color.BLUE, 1, 8)
	if _logger() != null:
		_logger().disable_file_logging = true
		perf_ok = perf_ok and _logger().start_match_log("PERF") == ""
		_logger().disable_file_logging = false
	if not perf_ok: print("BOT_TEST_BLOCK_FAIL perf_stylebox_cache")
	ok = ok and perf_ok
	checks.append("perf_fast_simulations_stylebox_cache")
	phase = "lobby"
	is_host = true
	relay_room_code = "ABCD2345"
	var collision_ok := _handle_relay_room_collision() and relay_room_code != "" and relay_room_code != "ABCD2345" and RelayPeer.is_valid_room_code(relay_room_code)
	_reset_to_lobby()
	if not collision_ok: print("BOT_TEST_BLOCK_FAIL relay_room_collision")
	ok = ok and collision_ok
	checks.append("fix_relay_room_collision")
	var bot_ai_ok := BotAI.accepts_counter(100, 130, 1000, true, false, 0) and not BotAI.accepts_counter(100, 131, 1000, true, false, 0)
	bot_ai_ok = bot_ai_ok and BotAI.trade_accepts(105.0, 100.0, false, false) and not BotAI.trade_accepts(104.0, 100.0, false, false)
	bot_ai_ok = bot_ai_ok and BotAI.withstand_probability("sage", 0, 6) == 0.85 and BotAI.needed_percent(1000, 0) == 55
	if not bot_ai_ok: print("BOT_TEST_BLOCK_FAIL bot_ai_extract")
	ok = ok and bot_ai_ok
	checks.append("refactor_bot_ai_extract")
	# Центральные кнопки, динамические клетки, верхние табы не исчезают.
	var ui_ok := top_tab_buttons.size() == 9 and top_tab_group != null and _top_tabs_ready
	var top_tab_ids: Array = top_tab_buttons.map(func(b): return b.get_instance_id())
	for click_i in 10:
		(top_tab_buttons[click_i % top_tab_buttons.size()] as Button).pressed.emit()
		await get_tree().process_frame
		ui_ok = ui_ok and top_tab_buttons.map(func(b): return b.get_instance_id()) == top_tab_ids
		var side0 := (top_tab_buttons[0] as Button).custom_minimum_size
		for tab_check in top_tab_buttons:
			var tb := tab_check as Button
			ui_ok = ui_ok and is_instance_valid(tb) and tb.visible and tb.custom_minimum_size == side0 and absf(side0.x - side0.y) < 0.01
			ui_ok = ui_ok and tb.toggle_mode and tb.button_group == top_tab_group and tb.modulate == Color.WHITE and tb.self_modulate == Color.WHITE
			for state_name in ["normal", "hover", "pressed", "focus", "disabled"]:
				var state_style := tb.get_theme_stylebox(state_name) as StyleBoxFlat
				ui_ok = ui_ok and state_style != null and state_style.bg_color.a > 0.9
		_hide_blocking_overlays(true)
	print("TOP_TABS_10_CLICKS count=", top_tab_buttons.size(), " ids_same=", top_tab_buttons.map(func(b): return b.get_instance_id()) == top_tab_ids, " size=", (top_tab_buttons[0] as Button).custom_minimum_size, " all_visible=", top_tab_buttons.all(func(b): return b.visible))
	_set_active_tile(-1, false)
	var passive_rect := _tile_rect(15)
	_set_active_tile(15, false)
	_refresh_board()
	await get_tree().process_frame
	var active_rect := _tile_rect(15)
	ui_ok = ui_ok and absf(active_rect.size.x - passive_rect.size.x) < 0.6 and absf(active_rect.size.y - passive_rect.size.y) < 0.6 and absf(active_rect.size.x - active_rect.size.y) < 0.6  # все рядовые клетки квадратные
	ui_ok = ui_ok and tile_labels[25].autowrap_mode == TextServer.AUTOWRAP_WORD_SMART
	ui_ok = ui_ok and not tile_labels[15].text.contains("\n") and not tile_labels[25].text.contains("\n")
	ui_ok = ui_ok and tile_detail_labels.size() == 40 and tile_detail_labels[15].text != "" and tile_detail_labels[15].modulate.a > 0.95 and tile_detail_labels[25].modulate.a < 0.05
	ui_ok = ui_ok and tile_panels[15].z_index == 25 and tile_panels[25].z_index == 0 and token_layer.z_index > tile_panels[15].z_index
	var active_tile_style := tile_panels[15].get_theme_stylebox("panel") as StyleBoxFlat
	ui_ok = ui_ok and active_tile_style != null and active_tile_style.border_color == Color.html("#B89F6D") and active_tile_style.get_border_width(SIDE_LEFT) >= 2  # пергаментная карточка
	# Анимация шага: промежуточное состояние fade/геометрии и завершение без зависания.
	_set_active_tile(16, true)
	await get_tree().create_timer(0.09).timeout
	var mid_amount := float(_tile_expand_amounts.get(16, 0.0))
	ui_ok = ui_ok and mid_amount > 0.05 and tile_detail_labels[16].modulate.a > 0.0
	await get_tree().create_timer(0.25).timeout
	ui_ok = ui_ok and float(_tile_expand_amounts.get(16, 0.0)) >= 0.99 and float(_tile_expand_amounts.get(15, 1.0)) <= 0.01
	for ti_mid in tiles.size():
		for tj_mid in range(ti_mid + 1, tiles.size()):
			ui_ok = ui_ok and not _tile_rect(ti_mid).grow(-1.0).intersects(_tile_rect(tj_mid).grow(-1.0))
	_set_active_tile(15, false)
	_refresh_board()
	for ti_ui in tiles.size():
		for tj_ui in range(ti_ui + 1, tiles.size()):
			ui_ok = ui_ok and not _tile_rect(ti_ui).grow(-1.0).intersects(_tile_rect(tj_ui).grow(-1.0))
	var central_probe := _make_button("Заповедь +4–6", 20, true, "angel", "")
	central_probe.set_meta("central_action", true)
	_action_row([central_probe])
	await get_tree().process_frame
	ui_ok = ui_ok and central_probe.custom_minimum_size.x >= 118.0 and central_probe.custom_minimum_size.x <= 190.0 and central_probe.custom_minimum_size.y >= 44.0 and central_probe.custom_minimum_size.y <= 60.0
	ui_ok = ui_ok and central_probe.size_flags_vertical != Control.SIZE_EXPAND_FILL
	var central_style := central_probe.get_theme_stylebox("normal") as StyleBoxFlat
	ui_ok = ui_ok and central_style != null and central_style.bg_color == (_theme_colour("accent_pressed") if _theme_dict().has("accent_pressed") else _theme_colour("accent")) and central_style.border_color == _board_palette("trim_gold_color")
	ui_ok = ui_ok and central_style.get_border_width(SIDE_LEFT) == 2 and central_style.get_corner_radius(CORNER_TOP_LEFT) == 8 and central_style.shadow_size == 4
	central_probe.queue_free()
	if not ui_ok: print("BOT_TEST_BLOCK_FAIL central_tile_tabs active=", active_rect, " passive=", passive_rect, " tabs=", top_tab_buttons.size(), " detail15=", tile_detail_labels[15].modulate.a, "/", tile_detail_labels[15].text, " detail25=", tile_detail_labels[25].modulate.a, " z=", tile_panels[15].z_index, "/", tile_panels[25].z_index, "/", token_layer.z_index, " amounts=", _tile_expand_amounts, " central=", central_probe.custom_minimum_size, "/", central_probe.size_flags_vertical, " mid=", mid_amount, " label25=", tile_labels[25].autowrap_mode, "/", tile_labels[25].text_overrun_behavior, " style=", active_tile_style.border_color, "/", active_tile_style.get_border_width(SIDE_LEFT))
	ok = ok and ui_ok
	checks.append("fix_central_buttons_tile_scale_top_tabs")
	checks.append("fix_dynamic_tiles_step_animation")
	var saved_energy_test_mode := test_mode
	test_mode = ""
	var energy_ok := bool(ProjectSettings.get_setting("application/run/low_processor_usage_mode", false)) and int(ProjectSettings.get_setting("application/run/low_processor_usage_mode_sleep_usec", 0)) == 33000
	_energy_wake()
	energy_ok = energy_ok and _energy_fps == 60 and Engine.max_fps == 60 and _energy_dim != null and not _energy_dim.visible
	_energy_last_activity_msec = Time.get_ticks_msec() - 11000
	_update_energy_mode()
	energy_ok = energy_ok and _energy_fps == 15 and _energy_dim.visible and absf(_energy_dim.color.a - 0.18) < 0.01
	_energy_last_activity_msec = Time.get_ticks_msec() - 61000
	_update_energy_mode()
	energy_ok = energy_ok and _energy_fps == 5 and absf(_energy_dim.color.a - 0.35) < 0.01
	_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	energy_ok = energy_ok and _energy_fps == 1
	_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	energy_ok = energy_ok and _energy_fps == 60 and not _energy_dim.visible
	test_mode = saved_energy_test_mode
	if not energy_ok: print("BOT_TEST_BLOCK_FAIL energy_saving fps=", _energy_fps)
	ok = ok and energy_ok
	checks.append("energy_saving_adaptive_fps")
	# v4.5.4: модальный CanvasLayer выше поля; 6 табов статистики в один
	# ряд и не пропадают при переключении в обычном и тестовом режимах.
	var modal_ok := board_layer != null and modal_layer != null and board_layer.layer == 1 and modal_layer.layer == 10
	modal_ok = modal_ok and stats_overlay.get_parent() == modal_layer and game_box.get_parent() == board_layer
	modal_ok = modal_ok and popup_overlay.get_parent() == modal_layer and settings_overlay.get_parent() == modal_layer
	_set_active_tile(15, false)
	_open_stats_overlay()
	await get_tree().process_frame
	await get_tree().process_frame
	modal_ok = modal_ok and stats_overlay.visible and stats_tabs_box.get_child_count() == 6 and stats_tab_buttons.size() == 6
	var first_tab_y := -1.0
	for tab_button in stats_tab_buttons:
		modal_ok = modal_ok and is_instance_valid(tab_button) and tab_button.visible and not tab_button.disabled
		modal_ok = modal_ok and tab_button.size_flags_horizontal == Control.SIZE_EXPAND_FILL and tab_button.clip_text
		modal_ok = modal_ok and not tab_button.text.contains("▶")
		if first_tab_y < 0.0:
			first_tab_y = tab_button.position.y
		else:
			modal_ok = modal_ok and absf(tab_button.position.y - first_tab_y) < 1.0
	for cycle in range(2):
		for tab_id2 in ["resources", "points", "money", "enterprises", "penalties", "details"]:
			stats_tab = tab_id2
			_open_stats_overlay()
			await get_tree().process_frame
			modal_ok = modal_ok and stats_tabs_box.get_child_count() == 6
			for tab_button2 in stats_tab_buttons:
				modal_ok = modal_ok and is_instance_valid(tab_button2) and tab_button2.visible and tab_button2.modulate.a == 1.0
	# AdaptiveTabRow: скролл без скроллбара, стрелки только при переполнении,
	# выбранная вкладка докручивается в видимую зону.
	var adapt_ok := stats_tabs_row != null and popup_tabs_row != null and lobby_tabs_row != null and players_tabs_row != null
	adapt_ok = adapt_ok and stats_tabs_row.scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_SHOW_NEVER
	adapt_ok = adapt_ok and stats_tabs_row.scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED
	adapt_ok = adapt_ok and not lobby_tabs.tabs_visible and lobby_tab_buttons.size() == 5
	stats_tab = "details"
	_open_stats_overlay()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(0.35).timeout
	var last_tab := stats_tab_buttons[5]
	adapt_ok = adapt_ok and last_tab.position.x + last_tab.size.x <= float(stats_tabs_row.scroll.scroll_horizontal) + stats_tabs_row.scroll.size.x + 2.0
	stats_tabs_row.scroll_to(0)
	await get_tree().create_timer(0.35).timeout
	adapt_ok = adapt_ok and not stats_tabs_row.left_button.visible
	if stats_tabs_row.overflows():
		adapt_ok = adapt_ok and stats_tabs_row.right_button.visible
		stats_tabs_row.scroll_by(1)
		await get_tree().create_timer(0.35).timeout
		adapt_ok = adapt_ok and stats_tabs_row.scroll.scroll_horizontal > 0 and stats_tabs_row.left_button.visible
	stats_tab = "resources"
	_open_stats_overlay()
	await get_tree().process_frame
	if not adapt_ok: print("BOT_TEST_BLOCK_FAIL adaptive_tab_rows over=", stats_tabs_row.overflows() if stats_tabs_row != null else "?", " scroll=", stats_tabs_row.scroll.scroll_horizontal if stats_tabs_row != null else -1, " max=", stats_tabs_row.max_scroll() if stats_tabs_row != null else -1)
	modal_ok = modal_ok and adapt_ok
	for aspect_rect in [Rect2(0, 0, 1280, 720), Rect2(0, 0, 1600, 720), Rect2(0, 0, 960, 720)]:
		_layout_stats_overlay(aspect_rect)
		var stats_panel := stats_overlay.get_child(1) as Panel
		modal_ok = modal_ok and absf(stats_panel.size.x / aspect_rect.size.x - 0.84) < 0.01 and absf(stats_panel.size.y / aspect_rect.size.y - 0.86) < 0.01
		modal_ok = modal_ok and absf(stats_panel.anchor_left - 0.08) < 0.001 and absf(stats_panel.anchor_right - 0.92) < 0.001
		modal_ok = modal_ok and absf(stats_panel.anchor_top - 0.07) < 0.001 and absf(stats_panel.anchor_bottom - 0.93) < 0.001
	_layout_stats_overlay()
	stats_overlay.visible = false
	var skin_ok := true
	for skin_id in ["accordion", "floating_cards", "stained_track", "focus_lens"]:
		_apply_board_skin(skin_id)
		await get_tree().process_frame
		skin_ok = skin_ok and board_skin == skin_id
		if skin_id in ["floating_cards", "stained_track"]:
			skin_ok = skin_ok and skin_card != null and skin_card.z_index == 25 and modal_layer.layer == 10
	apply_board_layout(0)
	skin_ok = skin_ok and absf(board_panel.size_flags_stretch_ratio - 1.0) < 0.001 and not right_sidebar.visible and main_layout.get_child_count() == 1 and board_cols + board_rows == 22 and ResourceLoader.exists("res://assets/ui_ref/bank.svg")
	var ordinary_rect := _tile_rect(15)
	var corner_rect := _tile_rect(0)
	skin_ok = skin_ok and absf(ordinary_rect.size.x - ordinary_rect.size.y) < 0.6 and absf(corner_rect.size.x / ordinary_rect.size.x - 1.0) < 0.03
	_apply_board_skin("accordion")
	if not skin_ok: print("BOT_TEST_BLOCK_FAIL board_skins ratio=", board_panel.size_flags_stretch_ratio, "/", right_sidebar.size_flags_stretch_ratio, " vis=", right_sidebar.visible, " children=", main_layout.get_child_count(), " ordinary=", _tile_rect(15).size, " corner=", _tile_rect(0).size)
	modal_ok = modal_ok and skin_ok
	if not modal_ok: print("BOT_TEST_BLOCK_FAIL modal_layer_stats_tabs layers=", board_layer.layer if board_layer != null else -99, "/", modal_layer.layer if modal_layer != null else -99, " tabs=", stats_tabs_box.get_child_count() if stats_tabs_box != null else -1, " y=", first_tab_y)
	ok = ok and modal_ok
	checks.append("fix_modal_layer_stats_tabs_one_row+adaptive_tab_rows+board_skins")
	var board_theme_ok := _board_themes().size() == 4 and _heading_font() != null and ResourceLoader.exists("res://assets/ui_ref/dice_pair.svg")
	var classic_parchment := _board_palette("bg_parchment")
	_apply_board_theme("night_sapphire")
	board_theme_ok = board_theme_ok and board_theme == "night_sapphire" and _board_palette("bg_parchment") != classic_parchment
	board_theme_ok = board_theme_ok and TileIcon.palette_primary == _board_palette("icon_primary_color")
	var theme_icon := _make_icon("bank", 32.0)
	board_theme_ok = board_theme_ok and theme_icon.self_modulate == TileIcon.palette_primary
	theme_icon.queue_free()
	var square_roll := _make_button(_tr("short_throw"), 15, true, "dice_pair", _tr("tip_roll"))
	square_roll.set_meta("square_dice", true)
	_style_button(square_roll)
	board_theme_ok = board_theme_ok and square_roll.custom_minimum_size == Vector2(104, 104)
	board_theme_ok = board_theme_ok and absf(97.0 / 60.0 - 1.618) < 0.01  # golden-ratio action buttons
	square_roll.queue_free()
	_apply_board_theme("classic_parchment")
	if not board_theme_ok: print("BOT_TEST_BLOCK_FAIL board_theme_square_dice_manuscript")
	ok = ok and board_theme_ok
	checks.append("board_theme_square_dice_manuscript")
	# Android UI fix: кубики в центре, предложение поверх клеток, компактные кнопки.
	var android_ui_ok := not dice_label.visible and not dice_face_a.visible and not dice_face_b.visible
	android_ui_ok = android_ui_ok and trade_banner.z_as_relative == false and trade_banner.z_index > 25
	android_ui_ok = android_ui_ok and centre_board_hub.z_index > 25
	android_ui_ok = android_ui_ok and test_row_ref.get_parent() == developer_layer and developer_layer.layer == 5
	var result_button := _make_central_dice_result()
	var result_ok := bool(result_button.get_meta("dice_result", false)) and result_button.custom_minimum_size == Vector2(104, 104) and result_button.get_child_count() >= 3
	android_ui_ok = android_ui_ok and result_ok
	result_button.queue_free()
	_set_active_tile(15, false)
	await get_tree().process_frame
	var base_rect := _tile_rect(15)
	android_ui_ok = android_ui_ok and tile_panels[15].size.x <= base_rect.size.x * 1.16 and tile_panels[15].size.y <= base_rect.size.y * 1.16
	if token_nodes.has(1):
		var ring0 := token_nodes[1].get_node_or_null("ActiveRing0") as Panel
		var ring1 := token_nodes[1].get_node_or_null("ActiveRing1") as Panel
		android_ui_ok = android_ui_ok and ring0 != null and ring1 != null
	if not android_ui_ok: print("BOT_TEST_BLOCK_FAIL android_ui_dice_trade_buttons dicevis=", dice_label.visible, "/", dice_face_a.visible, " tradez=", trade_banner.z_index, "/", trade_banner.z_as_relative, " hubz=", centre_board_hub.z_index, " testparent=", test_row_ref.get_parent().name if test_row_ref.get_parent() != null else "null", " tile=", tile_panels[15].size, " base=", base_rect.size, " token1=", token_nodes.has(1), " result_ok=", result_ok)
	ok = ok and android_ui_ok
	checks.append("android_ui_dice_trade_buttons")
	var startup_ok := StartupDiagnosticsScript.renderer_modes().has("angle") and StartupDiagnosticsScript.next_fallback_mode("opengl") == "angle" and StartupDiagnosticsScript.next_fallback_mode("vulkan") == "d3d12" and StartupDiagnosticsScript.next_fallback_mode("d3d12") == ""
	if not startup_ok: print("BOT_TEST_BLOCK_FAIL windows_startup_diagnostics")
	ok = ok and startup_ok
	checks.append("windows_startup_diagnostics_renderer_fallback")
	# Adaptive rectangle + 1d6 three choices.
	var geo_wide := BoardGeometry.choose(Vector2(1280, 656))
	var geo_43 := BoardGeometry.choose(Vector2(1280, 896))
	var geo_ok := int(geo_wide["cols"]) == 15 and int(geo_wide["rows"]) == 7 and int(geo_43["cols"]) == 13 and int(geo_43["rows"]) == 9
	geo_ok = geo_ok and board_cols + board_rows == 22 and 2 * (board_cols + board_rows) - 4 == 40
	var first_tile := _tile_rect(0).size
	for ti_geo in 40:
		geo_ok = geo_ok and _tile_rect(ti_geo).size.is_equal_approx(first_tile) and absf(first_tile.x - first_tile.y) < 0.01
	geo_ok = geo_ok and _board_rect().encloses(_centre_panel_rect())
	geo_ok = geo_ok and ConceptRules.action_business_money("enterprise") == 1725 and ConceptRules.action_study_morality("mitzvah", 1) == 2
	geo_ok = geo_ok and not ConceptRules.action_can_work(0) and ConceptRules.action_can_work(1)
	geo_ok = geo_ok and ConceptRules.action_relax(0) == [0, 15] and ConceptRules.action_relax(1200) == [1200, 25]
	geo_ok = geo_ok and BotAI.post_landing_choice(15, "businessman", "enterprise", false) == "relax" and BotAI.post_landing_reason(15, "enterprise", false) == "low_joy_relax" and BotAI.buy_reserve(5, false, 0, 18000, false) == 3000 and ConceptRules.ACTION_STUDY_JOY == -6
	geo_ok = geo_ok and BotAI.post_landing_choice(16, "businessman", "enterprise", false) == "business"
	geo_ok = geo_ok and BotAI.post_landing_choice(16, "sage", "mitzvah", true) == "study"
	geo_ok = geo_ok and ConceptRules.action_availability("enterprise", 1) == {"business": true, "study": true, "relax": true}
	geo_ok = geo_ok and ConceptRules.action_availability("loss", 1) == {"business": false, "study": true, "relax": false}
	geo_ok = geo_ok and ConceptRules.action_availability("mitzvah", 0) == {"business": false, "study": false, "relax": true}
	geo_ok = geo_ok and ConceptRules.action_roll_outcome("business", 4, 0) == [1725, 0, 6, true]
	geo_ok = geo_ok and ConceptRules.action_roll_outcome("business", 3, 0) == [-575, 0, -6, false]
	geo_ok = geo_ok and ConceptRules.action_roll_outcome("relax", 6, 1200) == [-625, 0, 25, true]
	geo_ok = geo_ok and ConceptRules.action_roll_outcome("relax", 1, 1200) == [-1200, 0, -2, false]
	geo_ok = geo_ok and _detect_question_language("How is the tithe calculated?") == "en"
	geo_ok = geo_ok and _translate_rules_question("How is the tithe calculated?", "ru").contains("десятина")
	geo_ok = geo_ok and _translate_rules_question("איך מחשבים מעשר?", "en").contains("tithe")
	geo_ok = geo_ok and _translate_rules_question("Как считается десятина?", "he").contains("מעשר")
	geo_ok = geo_ok and BotAI.post_landing_choice(90, "businessman", "mitzvah", false) != "relax" and BotAI.post_landing_choice(95, "sage", "enterprise", false) == "business"
	if players.has(1):
		var debt_saved_money := int(players[1].get("money", 0))
		var debt_saved_points := int(players[1].get("points", 0))
		var debt_saved_shares := _shares_of(1, 15)
		players[1]["money"] = -1000
		players[1]["points"] = 20
		_set_shares(1, 15, 10000)
		_settle_negative_balance_at_start(1)
		geo_ok = geo_ok and int(players[1]["money"]) >= 0 and int(players[1]["points"]) == 18 and _shares_of(1, 15) < 10000
		players[1]["money"] = -5000
		_set_shares(1, 15, 0)
		_settle_negative_balance_at_start(1)
		geo_ok = geo_ok and int(players[1]["money"]) == -5000 and int(players[1]["points"]) == 13
		players[1]["money"] = debt_saved_money
		players[1]["points"] = debt_saved_points
		_set_shares(1, 15, debt_saved_shares)
	if not geo_ok: print("BOT_TEST_BLOCK_FAIL adaptive_board_1d6_three_choices wide=", geo_wide, " 43=", geo_43, " board=", board_cols, "x", board_rows, " tile=", first_tile)
	ok = ok and geo_ok
	checks.append("adaptive_board_1d6_three_choices")
	# HUD: клик по имени игрока открывает его карточку; каркас из трёх
	# кнопок действий постоянный (тот же пул, геометрия, всегда видим).
	var hud_ok := fixed_action_row != null and fixed_action_buttons.size() == 3
	var fixed_ids: Array = []
	for choice_hud in ["business", "study", "relax"]:
		var fb := fixed_action_buttons.get(choice_hud) as Button
		hud_ok = hud_ok and fb != null and fb.visible and fb.get_parent() == fixed_action_row
		hud_ok = hud_ok and fb.custom_minimum_size == Vector2(0, 56)
		hud_ok = hud_ok and fb.size_flags_horizontal == Control.SIZE_EXPAND_FILL and fb.size_flags_stretch_ratio == 1.0
		hud_ok = hud_ok and fb.size_flags_vertical == Control.SIZE_SHRINK_CENTER and fb.clip_text
		if fb != null:
			fixed_ids.append(fb.get_instance_id())
	_action_signature = ""
	_rebuild_action_buttons(_my_id(), _current_player_id())
	await get_tree().process_frame
	var fixed_ids_after: Array = []
	for choice_hud2 in ["business", "study", "relax"]:
		var fb2 := fixed_action_buttons.get(choice_hud2) as Button
		if fb2 != null:
			fixed_ids_after.append(fb2.get_instance_id())
			hud_ok = hud_ok and fb2.visible
	hud_ok = hud_ok and fixed_ids == fixed_ids_after
	if players_tabs.get_child_count() > 0:
		var name_tab := players_tabs.get_child(0) as Button
		hud_ok = hud_ok and name_tab != null and not name_tab.disabled and name_tab.mouse_filter == Control.MOUSE_FILTER_STOP
		hud_ok = hud_ok and hud_resources_label.mouse_filter == Control.MOUSE_FILTER_IGNORE
		hud_ok = hud_ok and players_tabs_row.size_flags_horizontal == Control.SIZE_SHRINK_BEGIN and players_tabs_row.custom_minimum_size.x >= 340.0
		hud_ok = hud_ok and game_box.anchor_right == 1.0 and game_margin.anchor_right == 1.0 and board_container.anchor_right == 1.0
		hud_ok = hud_ok and centre_log_view.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART and not centre_log_view.fit_content
		popup_overlay.visible = false
		name_tab.pressed.emit()
		await get_tree().process_frame
		hud_ok = hud_ok and popup_overlay.visible and popup_player_id == int(name_tab.get_meta("peer_id", -1))
		popup_overlay.visible = false
	if not hud_ok: print("BOT_TEST_BLOCK_FAIL hud_player_click_fixed_actions row=", fixed_action_row != null and fixed_action_row.visible, " ids=", fixed_ids, "/", fixed_ids_after, " tabs=", players_tabs.get_child_count(), " popup=", popup_overlay.visible, "/", popup_player_id)
	ok = ok and hud_ok
	checks.append("hud_player_click_fixed_actions")
	# Связи/Защита, цены профессий, кайф и усиленная Учёба.
	_on_bot_pressed()
	pending = {}
	var conn_ok := _tr("short_cards") == "Связи/Защита" and _tr("cards_title").contains("Связи/Защита")
	conn_ok = conn_ok and _ability_price("CEO", 1) > _ability_price("строитель", 1) and _ability_price("строитель", 1) > _ability_price("водитель", 1)
	conn_ok = conn_ok and int(CARD_DEFS["all_fixed"]["base"]) > int(CARD_DEFS["bank_friend"]["base"])
	var conn_actor := -1
	for conn_pid in player_order:
		if players.has(int(conn_pid)):
			conn_actor = int(conn_pid)
			break
	if players.has(conn_actor):
		players[conn_actor]["professions"] = ["водитель"]
		players[conn_actor]["profession_lap"] = int(players[conn_actor].get("laps", 0))
		conn_ok = conn_ok and _profession_lap_active(conn_actor) and _study_gain_for(conn_actor, "enterprise", 15) == 2 and _study_joy_for(conn_actor) == -3
		players[conn_actor]["professions"] = []
		players[conn_actor]["profession_lap"] = -1
	if not conn_ok: print("BOT_TEST_BLOCK_FAIL connections_professions_study")
	ok = ok and conn_ok
	checks.append("connections_professions_study")
	# Дар в фазе выбора, фильтры журнала, подсветка и переговоры.
	var gift_ok := log_player_filter != null and log_tile_type_filter != null
	gift_ok = gift_ok and stats_body is RichTextLabel and popup_body is RichTextLabel and buy_cost_label is RichTextLabel
	gift_ok = gift_ok and buy_badge_labels.size() == 4 and buy_percent_slider != null and buy_title.autowrap_mode == TextServer.AUTOWRAP_OFF
	var saved_phase := phase
	var saved_pending := pending.duplicate(true)
	var saved_current := current_index
	phase = "playing"
	var gift_actor := -1
	for gift_pid in player_order:
		if players.has(int(gift_pid)):
			gift_actor = int(gift_pid)
			break
	gift_ok = gift_ok and gift_actor > 0
	current_index = maxi(player_order.find(gift_actor), 0)
	players[gift_actor]["laps"] = 0
	players[gift_actor]["donation_lap_value"] = 0
	pending = {"kind": "action", "actor": gift_actor, "tile": 15}
	_open_donate_overlay()
	gift_ok = gift_ok and donate_overlay.visible and _donate_unavailable_key() == ""
	donate_overlay.visible = false
	log_filter_player_id = gift_actor
	log_filter_tile_type = "enterprise"
	gift_ok = gift_ok and _log_entry_matches_filters({"args": [{"player": gift_actor}, {"tile": 15}]})
	gift_ok = gift_ok and not _log_entry_matches_filters({"args": [{"player": gift_actor}, {"tile": 14}]})
	log_filter_player_id = -1
	log_filter_tile_type = "all"
	pending = {"kind": "buy_shares", "actor": gift_actor, "tile": 15}
	buy_percent = 10
	_open_buy_overlay()
	gift_ok = gift_ok and buy_overlay.visible and buy_overlay.get_parent() == modal_layer
	gift_ok = gift_ok and buy_confirm_button.custom_minimum_size.y >= 64.0 and buy_cost_label.text.contains("[color=")
	buy_overlay.visible = false
	phase = saved_phase
	pending = saved_pending
	current_index = saved_current
	if not gift_ok: print("BOT_TEST_BLOCK_FAIL gift_journal_highlight_negotiation donate=", donate_overlay.visible, " filters=", log_player_filter != null, "/", log_tile_type_filter != null, " badges=", buy_badge_labels.size(), " slider=", buy_percent_slider != null)
	ok = ok and gift_ok
	checks.append("gift_journal_filters_highlight_negotiation")
	# Log bundle newest-first + autosave ZIP, single Test controls,
	# automatic highlight contrast on every theme surface.
	var bundle_ok := test_count_spin != null and int(test_count_spin.value) == 1
	bundle_ok = bundle_ok and test_visual_toggle != null and test_visual_toggle.toggle_mode and test_visual_toggle.button_pressed
	bundle_ok = bundle_ok and test_button != null and test_button.text.contains(_tr("short_test"))
	_logger().info("TEST", "bundle-order-old-marker")
	_logger().info("TEST", "bundle-order-new-marker")
	var ordered_log := str(_logger().get_filtered_logs(1, 100000))
	bundle_ok = bundle_ok and ordered_log.find("bundle-order-new-marker") < ordered_log.find("bundle-order-old-marker")
	var match_list: Array = _logger().list_match_logs()
	for i in range(1, match_list.size()):
		bundle_ok = bundle_ok and int(match_list[i - 1]["mtime"]) >= int(match_list[i]["mtime"])
	# One unzipped text file, no ZIP and no chunks.
	var log_file_path := _write_log_file("telemetry.ndjson", _telemetry_ndjson(1))
	bundle_ok = bundle_ok and log_file_path.ends_with(".ndjson") and FileAccess.file_exists(log_file_path)
	var downloads_copy := _copy_log_to_downloads(log_file_path)
	bundle_ok = bundle_ok and downloads_copy != "" and FileAccess.file_exists(downloads_copy)
	if downloads_copy != "":
		DirAccess.remove_absolute(downloads_copy)
	# Developers config: default Yuri Aronov, placeholder phone means
	# manual contact choice (no jid) until a real number is saved.
	bundle_ok = bundle_ok and not developers.is_empty()
	bundle_ok = bundle_ok and str(developers[0].get("name", "")) == "Юрий Аронов"
	bundle_ok = bundle_ok and log_recipient_option != null and log_recipient_option.item_count == developers.size() + 1
	var saved_selected := developer_selected
	developer_selected = -1
	bundle_ok = bundle_ok and _selected_developer_phone() == ""
	developer_selected = saved_selected
	bundle_ok = bundle_ok and _normalize_phone("+972-50 123 4567") == "972501234567"
	# Lobby logs/debug entry and right-edge safe area.
	bundle_ok = bundle_ok and lobby_hub != null and lobby_hub.get("logs_button") != null
	var saved_sim_insets := simulated_safe_insets
	simulated_safe_insets = Vector4.ZERO
	var computed_insets := _compute_safe_insets()
	simulated_safe_insets = saved_sim_insets
	bundle_ok = bundle_ok and (not OS.has_feature("android") or computed_insets.z >= 48.0)
	sim_stop_requested = true
	bundle_ok = bundle_ok and sim_stop_requested
	sim_stop_requested = false
	var telemetry_text := _telemetry_ndjson(1)
	var telemetry_lines := telemetry_text.split("\n")
	bundle_ok = bundle_ok and telemetry_lines.size() > 1
	var schema_parsed: Variant = JSON.parse_string(telemetry_lines[0]) if not telemetry_lines.is_empty() else null
	bundle_ok = bundle_ok and schema_parsed is Dictionary and str(schema_parsed.get("s", "")) == "mudrets.telemetry"
	bundle_ok = bundle_ok and not telemetry_text.contains("[AUTOSAVE_CLEAN]")
	var clean_snapshot := build_clean_autosave_snapshot()
	var full_payload := "[AUTOSAVE_CLEAN]\n%s\n[TELEMETRY_NDJSON]\n%s" % [JSON.stringify(clean_snapshot), telemetry_text]
	bundle_ok = bundle_ok and full_payload.find("[AUTOSAVE_CLEAN]") < full_payload.find("[TELEMETRY_NDJSON]")
	bundle_ok = bundle_ok and not JSON.stringify(clean_snapshot).contains("identity_token")
	var payload_file := "user://exports/bot-test-telemetry.ndjson"
	var payload_writer := FileAccess.open(payload_file, FileAccess.WRITE)
	if payload_writer != null:
		payload_writer.store_string(telemetry_text)
		payload_writer.close()
	var payload_downloads := _copy_log_to_downloads(payload_file)
	bundle_ok = bundle_ok and payload_downloads != "" and FileAccess.file_exists(payload_downloads)
	if payload_downloads != "":
		DirAccess.remove_absolute(payload_downloads)
	bundle_ok = bundle_ok and logs_overlay != null and logs_top_button != null
	bundle_ok = bundle_ok and logs_top_button.get_parent() == controls_save_button.get_parent()
	bundle_ok = bundle_ok and developer_tools_container.get_parent() != settings_overlay
	var saved_dev_name := name_edit.text if name_edit != null else ""
	if name_edit != null:
		name_edit.text = "YURA"
	_open_logs_overlay()
	bundle_ok = bundle_ok and logs_overlay.visible and test_row_ref.get_parent() == logs_test_slot
	logs_overlay.visible = false
	if name_edit != null:
		name_edit.text = saved_dev_name
	_move_test_row_to_board()
	bundle_ok = bundle_ok and test_row_ref.get_parent() == developer_layer
	var saved_theme_name := theme_name
	for theme_id in _theme_order():
		theme_name = str(theme_id)
		for surface_key in ["bg", "panel", "centre", "tile", "secondary"]:
			var surface := _theme_colour(surface_key)
			bundle_ok = bundle_ok and _contrast_ratio(_readable_on(surface), surface) >= 4.5
			for kind in ["gain", "loss", "neutral", "enterprise", "spiritual"]:
				bundle_ok = bundle_ok and _contrast_ratio(Color.html(_highlight_colour(kind, surface)), surface) >= 4.5
	theme_name = saved_theme_name
	_apply_theme()
	if not bundle_ok: print("BOT_TEST_BLOCK_FAIL log_bundle_test_controls_contrast log_file=", log_file_path, " spin=", test_count_spin.value if test_count_spin != null else -1, " telemetry_lines=", telemetry_lines.size(), " schema=", schema_parsed, " developers=", developers.size(), " payload_downloads=", payload_downloads, " downloads_copy=", downloads_copy, " logs_parent=", logs_top_button.get_parent() == controls_save_button.get_parent(), " dev_parent=", developer_tools_container.get_parent().name if developer_tools_container.get_parent() != null else "null", " test_parent=", test_row_ref.get_parent().name if test_row_ref.get_parent() != null else "null")
	ok = ok and bundle_ok
	checks.append("log_bundle_test_controls_contrast_audit")
	var profiles_ok := CharacterProfiles.count() == 10 and ConceptRules.BASE_SALARY == 8500 and ConceptRules.MAX_WISDOM == 60
	profiles_ok = profiles_ok and CharacterProfiles.lap_income(CharacterProfiles.by_index(0), ConceptRules.BASE_SALARY) == 25500
	profiles_ok = profiles_ok and CharacterProfiles.lap_income(CharacterProfiles.by_index(4), ConceptRules.BASE_SALARY) == 14000
	profiles_ok = profiles_ok and CharacterProfiles.lap_income(CharacterProfiles.by_index(7), ConceptRules.BASE_SALARY) == 25500
	profiles_ok = profiles_ok and _profile_summary_text(8).contains("30500")
	var lubavitch := CharacterProfiles.by_index(0)
	profiles_ok = profiles_ok and int(lubavitch.get("wisdom", 0)) == 120 and int(lubavitch.get("cash", 0)) >= 100000 and CharacterProfiles.wisdom_cap(lubavitch, ConceptRules.MAX_WISDOM) == 120
	for profile_variant in CharacterProfiles.PROFILES:
		profiles_ok = profiles_ok and CharacterProfiles.inclinations(profile_variant).size() == 2
	players[1]["profile_id"] = "rockefeller_son"
	profiles_ok = profiles_ok and _ability_price("банкир", 1, 1) == int(round(float(_ability_price("банкир", 1)) * 0.7)) and _profession_learning_laps("банкир", 1) == 1 and _profession_learning_laps("торговец", 1) == 1
	players[1]["profile_id"] = "tel_aviv_startuper"
	profiles_ok = profiles_ok and _profession_learning_laps("торговец", 1) == 0
	players[1]["assets"] = [{"tile": 1, "income": 5500, "value": 18000}]
	players[1]["points"] = 60
	players[1]["joy"] = 10
	profiles_ok = profiles_ok and _maybe_bankruptcy_crisis(1, 6, true) and _assets_of(1).size() == 1
	players[1]["points"] = 0
	profiles_ok = profiles_ok and _maybe_bankruptcy_crisis(1, 6, true) and _assets_of(1).is_empty() and int(players[1]["joy"]) == 8
	var money_before_fine := int(players[1]["money"])
	profiles_ok = profiles_ok and _maybe_bankruptcy_crisis(1, 6, true) and int(players[1]["money"]) == money_before_fine - 1500
	players[1]["points"] = 10
	players[1]["joy"] = 10
	var money_before_spiritual := int(players[1]["money"])
	profiles_ok = profiles_ok and _maybe_spiritual_negative(1, 0, true)
	profiles_ok = profiles_ok and (int(players[1]["points"]) < 10 or int(players[1]["money"]) == money_before_spiritual - 1000)
	_add_points(1, 100, "test_cap")
	profiles_ok = profiles_ok and int(players[1]["points"]) == 60
	var cfg_tmp := "user://config_package_test"
	var unpack1 := _unpack_config_package(ProjectSettings.globalize_path(cfg_tmp))
	var marker_path := ProjectSettings.globalize_path(cfg_tmp).path_join("balance_config.json")
	var marker := FileAccess.open(marker_path, FileAccess.WRITE)
	if marker != null:
		marker.store_string("{\"marker\": 1}")
		marker.close()
	var unpack2 := _unpack_config_package(ProjectSettings.globalize_path(cfg_tmp))
	profiles_ok = profiles_ok and int(unpack1.get("copied", 0)) > 0 and int(unpack2.get("copied", 0)) == 0 and FileAccess.get_file_as_string(marker_path).contains("marker")
	for preview_index in CharacterProfiles.count():
		var preview_text := _profile_preview_text(preview_index)
		profiles_ok = profiles_ok and preview_text.contains(_tr("profile_preview_skills").split("%s")[0]) and (preview_text.contains(_tr("profile_preview_assets").split("%d")[0]) or preview_text.contains(_tr("profile_preview_no_assets").split("%d")[0]))
	npc_background_count = 24
	_reset_npc_calc()
	profiles_ok = profiles_ok and _npc_demand_bonus_for(17000) > 1000 and _npc_service_available("CEO") and _npc_service_available("учитель")
	var npc_payment := _pay_service_holder(1, 15, "CEO", 100)
	profiles_ok = profiles_ok and int(npc_payment.get("recipient", 0)) == NPC_EMPLOYER and str(npc_payment.get("reason", "")) == "npc"
	var saved_phase_npc := phase
	var saved_pending_npc := pending.duplicate(true)
	var saved_bot_game_npc := is_bot_game
	phase = "playing"
	is_bot_game = true
	players[1]["is_bot"] = false
	pending = {"kind": "action", "actor": 1, "tile": 15}
	_maybe_start_npc_calc()
	await get_tree().process_frame
	await get_tree().process_frame
	profiles_ok = profiles_ok and npc_calc_slices >= 1 and (npc_calc_cursor > 0 or not npc_calc_result.is_empty()) and npc_calc_last_slice_ms <= 50
	pending = saved_pending_npc
	phase = saved_phase_npc
	is_bot_game = saved_bot_game_npc
	players[1]["consultation_lap"] = -1
	players[1]["laps"] = 0
	var consult_text := _consultation_text(1)
	profiles_ok = profiles_ok and consultation_overlay != null and consultation_button != null and consult_text.contains(_tr("consult_next")) and consult_text.contains(_tr("consult_goals").split("\n")[0]) and consult_text.contains(_tr("consult_tools").split("\n")[0])
	var saved_phase_consult := phase
	phase = "playing"
	profiles_ok = profiles_ok and _host_use_consultation(1) and not _host_use_consultation(1)
	players[1]["laps"] = 1
	profiles_ok = profiles_ok and _consultation_available(1)
	phase = saved_phase_consult
	consultation_cache_text = consult_text + "x".repeat(5000)
	consultation_cache_lap = int(players[1].get("laps", 0))
	var export_text := _consultation_export_text()
	profiles_ok = profiles_ok and export_text.length() <= AdvisorExporter.MAX_CHARS and consultation_copy_button != null and consultation_share_button != null
	consultation_cache_text = ""
	consultation_cache_lap = -999
	if not profiles_ok: print("BOT_TEST_BLOCK_FAIL salary8500_profiles_bankruptcy_spiritual")
	ok = ok and profiles_ok
	checks.append("salary8500_profiles_bankruptcy_spiritual")
	print("BOT_TEST_%s elapsed_ms=%d checks=%s steps=%d stats=%s standings=%s" % ["OK" if ok else "FAIL", Time.get_ticks_msec() - test_t0, ",".join(checks), steps, str(stats), str(standings)])
	get_tree().quit(0 if ok else 1)


func _dice_stats(counts: Array) -> Dictionary:
	return GameMath.dice_stats(counts)


func _run_dice_audit() -> void:
	# п.27: 600 000 бросков тем же randi_range(1,6), что и в игре,
	# фиксированный seed — воспроизводимо. Отдельно 100k пар движения.
	seed(20261224)
	var counts := [0, 0, 0, 0, 0, 0]
	for i in range(600000):
		counts[randi_range(1, 6) - 1] += 1
	var pairs := [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
	for i in range(100000):
		pairs[randi_range(1, 6) + randi_range(1, 6) - 2] += 1
	print("DICE_AUDIT single=%s pair_sums_2_12=%s" % [str(_dice_stats(counts)), str(pairs)])
	test_mode = ""
	get_tree().quit(0)


func _run_simulations(game_count: int, base_seed: int) -> void:
	# Балансные симуляции: N партий по 10 кругов, 4 бота (2 Праведника +
	# 2 Бизнесмена), реальные правила и эвристики ботов, без задержек UI.
	# godot --headless --path . -- --simulate 20 [--simulate-seed 123]
	# [--simulate-strategy extreme]  # Праведник только «Заповедь», Бизнесмен только «Бизнес»
	suppress_bot_auto = true
	sim_fast = true
	sim_stop_requested = false
	if _logger() != null:
		_logger().disable_file_logging = true
	dice_audit_move = [0, 0, 0, 0, 0, 0]
	dice_audit_business = [0, 0, 0]
	business_pct_sum = 0
	sim_ability_stats = {}
	var ability_holders := {}
	is_bot_game = true
	is_host = true
	var role_games := {"sage": 0, "ordinary": 0, "businessman": 0}
	var role_wins := {"sage": 0, "ordinary": 0, "businessman": 0}
	var role_tiebreak := {"sage": 0, "ordinary": 0, "businessman": 0}
	var role_money := {"sage": 0, "ordinary": 0, "businessman": 0}
	var role_points := {"sage": 0, "ordinary": 0, "businessman": 0}
	var role_shares := {"sage": 0, "ordinary": 0, "businessman": 0}
	var role_skills := {"sage": 0, "ordinary": 0, "businessman": 0}
	var role_professions := {"sage": 0, "ordinary": 0, "businessman": 0}
	var role_points_sources := {"sage": {}, "ordinary": {}, "businessman": {}}
	var role_assets := {"sage": 0, "ordinary": 0, "businessman": 0}
	var role_asset_income := {"sage": 0, "ordinary": 0, "businessman": 0}
	var total_events := 0
	var total_event_payments := 0
	var total_event_to_players := 0
	var total_event_owner_share := 0
	var total_event_performer_share := 0
	var total_event_bank_share := 0
	var total_tithe_profit := 0
	var total_tithe_amount := 0
	var total_tithe_paid := 0
	var total_tithe_skipped := 0
	var total_tithe_none := 0
	var total_skills := 0
	var total_professions := 0
	var total_profession_events := 0
	var total_profession_payments := 0
	var total_profession_to_players := 0
	var total_revaluations := 0
	var total_donations := 0
	var total_donation_value := 0
	var total_donation_points := 0
	var negative_games := 0
	var negative_players_total := 0
	var game_min_money_sum := 0
	var overall_min_money := 999999
	var total_trials := 0
	var total_trial_withstand := 0
	var total_trial_cheat_points := 0
	var total_trial_withstand_points := 0
	var role_trials := {"sage": 0, "ordinary": 0, "businessman": 0}
	var role_trial_withstand := {"sage": 0, "ordinary": 0, "businessman": 0}
	var zero_sum_violations := 0
	var base_enterprise_total := 0
	for tile in tiles:
		if str(tile.get("type", "")) == "enterprise":
			base_enterprise_total += int(tile.get("value", 0))
	var total_dividends := 0
	var total_contracts := 0
	var total_prison := 0
	var total_loss := 0
	var total_trades := 0
	var total_share_purchases := 0
	var total_negotiations := 0
	var total_cards := 0
	var total_card_spend := 0
	var total_card_uses := 0
	var total_neg_accepted := 0
	var total_neg_counter := 0
	var total_neg_refused := 0
	var total_neg_counter_accepted := 0
	var total_neg_price_pct := 0
	var total_share_purchase_spend := 0
	var total_penalty_events := 0
	var total_penalty_payments := 0
	var total_penalty_to_players := 0
	var majority_players := 0
	var majority_games := 0
	var finished_games := 0
	var t0 := Time.get_ticks_msec()
	var sim_slice_start := Time.get_ticks_msec()
	for game_index in game_count:
		if sim_stop_requested:
			print("SIM_STOPPED games_done=%d" % game_index)
			break
		seed(base_seed + game_index * 100003)
		players.clear()
		player_order.clear()
		for bot_i in sim_player_count:
			var sim_profile := CharacterProfiles.by_index([0, 4, 7, 6, 3, 9, 5, 8][bot_i % 8])
			_add_player(bot_i + 1, "Бот %d" % (bot_i + 1), true, str(sim_profile.get("archetype", "sage")), str(sim_profile.get("path", "judaism")), str(sim_profile.get("id", "")))
		total_laps = 10
		_begin_game()
		var steps := 0
		var sim_snapshot_lap := 0
		var game_min_money := START_MONEY
		var game_negative := {}
		while phase == "playing" and steps < 20000 and not sim_stop_requested:
			# Async time slice: never block the main loop longer than
			# ~250 ms; the stop flag is honoured between slices.
			if Time.get_ticks_msec() - sim_slice_start >= 250:
				await get_tree().process_frame
				sim_slice_start = Time.get_ticks_msec()
			var actor := _pending_actor()
			if actor <= 0 or not players.has(actor):
				actor = _current_player_id()
			_perform_bot_step(actor)
			steps += 1
			var sim_min_laps := 9999
			for snap_pid in player_order:
				if players.has(snap_pid):
					sim_min_laps = mini(sim_min_laps, int(players[snap_pid].get("laps", 0)))
			if sim_min_laps > sim_snapshot_lap and sim_min_laps <= total_laps:
				sim_snapshot_lap = sim_min_laps
				for snap_pid in player_order:
					if players.has(snap_pid):
						print("SIM_LAP game=%d lap=%d player=%d profile=%s archetype=%s capital=%d cash=%d assets=%d asset_income=%d wisdom=%d joy=%d" % [game_index + 1, sim_snapshot_lap, int(snap_pid), str(players[snap_pid].get("profile_id", "")), str(players[snap_pid].get("role", "")), _tiebreak_value(int(snap_pid)), int(players[snap_pid].get("money", 0)), _assets_of(int(snap_pid)).size(), _asset_income_of(int(snap_pid)), int(players[snap_pid].get("points", 0)), int(players[snap_pid].get("joy", 0))])
			for pid in player_order:
				if players.has(pid):
					var m := int(players[pid].get("money", 0))
					game_min_money = mini(game_min_money, m)
					if m <= 0:
						game_negative[int(pid)] = true
		if phase != "finished":
			print("SIM_GAME %d UNFINISHED steps=%d phase=%s pending=%s" % [game_index + 1, steps, phase, str(pending)])
			continue
		finished_games += 1
		if not game_negative.is_empty():
			negative_games += 1
		negative_players_total += game_negative.size()
		game_min_money_sum += game_min_money
		overall_min_money = mini(overall_min_money, game_min_money)
		var winner_role := str(standings[0].get("role", "")) if not standings.is_empty() else ""
		if role_wins.has(winner_role):
			role_wins[winner_role] = int(role_wins[winner_role]) + 1
		for entry in standings:
			var role := str(entry.get("role", ""))
			if not role_games.has(role):
				continue
			role_games[role] = int(role_games[role]) + 1
			role_tiebreak[role] = int(role_tiebreak[role]) + int(entry.get("tiebreak", 0))
			role_money[role] = int(role_money[role]) + int(entry.get("money", 0))
			role_points[role] = int(role_points[role]) + int(entry.get("points", 0))
			role_shares[role] = int(role_shares[role]) + int(entry.get("shares", 0))
			role_assets[role] = int(role_assets[role]) + int(entry.get("asset_value", 0))
			role_asset_income[role] = int(role_asset_income[role]) + int(entry.get("asset_income", 0))
			role_skills[role] = int(role_skills[role]) + (entry.get("skills", []) as Array).size()
			role_professions[role] = int(role_professions[role]) + (entry.get("professions", []) as Array).size()
		for entry in standings:
			var erole := str(entry.get("role", ""))
			var owned: Array = entry.get("professions", []) if erole == "businessman" else entry.get("skills", [])
			var universe: Array = PROFESSIONS if erole == "businessman" else SKILLS
			var is_winner := not standings.is_empty() and int(entry.get("id", -1)) == int(standings[0].get("id", -2))
			for ability_variant in universe:
				var ability := str(ability_variant)
				var hb: Dictionary = ability_holders.get(ability, {})
				if ability in owned:
					hb["holders"] = int(hb.get("holders", 0)) + 1
					var levels_dict: Dictionary = entry.get("profession_levels", {}) if erole == "businessman" else entry.get("skill_levels", {})
					hb["level_sum"] = int(hb.get("level_sum", 0)) + int(levels_dict.get(ability, 1))
					hb["holder_wins"] = int(hb.get("holder_wins", 0)) + (1 if is_winner else 0)
					hb["holder_points"] = int(hb.get("holder_points", 0)) + int(entry.get("points", 0))
					hb["holder_money"] = int(hb.get("holder_money", 0)) + int(entry.get("money", 0))
					hb["holder_shares"] = int(hb.get("holder_shares", 0)) + int(entry.get("shares", 0))
				else:
					hb["nonholders"] = int(hb.get("nonholders", 0)) + 1
					hb["nonholder_wins"] = int(hb.get("nonholder_wins", 0)) + (1 if is_winner else 0)
				ability_holders[ability] = hb
		for pid_variant in player_order:
			var pid := int(pid_variant)
			if not players.has(pid):
				continue
			var prole := str(players[pid].get("role", ""))
			if not role_points_sources.has(prole):
				continue
			var pstats := _stat_player(pid)
			var bucket: Dictionary = role_points_sources[prole]
			for key in ["points_questions", "points_good_deeds_events", "points_service_events", "points_tithe", "points_donations", "points_trials", "points_performer", "questions", "questions_correct", "business_profit_count", "business_loss_count"]:
				bucket[key] = int(bucket.get(key, 0)) + int(pstats.get(key, 0))
			role_points_sources[prole] = bucket
		total_donations += int(stats.get("donations", 0))
		total_donation_value += int(stats.get("donation_value", 0))
		total_donation_points += int(stats.get("donation_points", 0))
		total_dividends += int(stats["dividends"])
		total_contracts += int(stats["contracts"])
		total_prison += int(stats["prison"])
		total_loss += int(stats["loss_money"])
		total_trades += int(stats["trades"])
		total_share_purchases += int(stats.get("share_purchases", 0))
		total_negotiations += int(stats.get("negotiations", 0))
		total_cards += int(stats.get("cards_bought", 0))
		total_card_spend += int(stats.get("card_spend", 0))
		total_card_uses += int(stats.get("card_uses", 0))
		total_neg_accepted += int(stats.get("neg_accepted", 0))
		total_neg_counter += int(stats.get("neg_counter", 0))
		total_neg_refused += int(stats.get("neg_refused", 0))
		total_neg_counter_accepted += int(stats.get("neg_counter_accepted", 0))
		total_neg_price_pct += int(stats.get("neg_price_pct_sum", 0))
		total_share_purchase_spend += int(stats.get("share_purchase_spend", 0))
		total_penalty_events += int(stats.get("penalty_events", 0))
		total_penalty_payments += int(stats.get("penalty_payments", 0))
		total_penalty_to_players += int(stats.get("penalty_to_players", 0))
		total_events += int(stats["events"])
		total_event_payments += int(stats["event_payments"])
		total_event_to_players += int(stats["event_to_players"])
		total_event_owner_share += int(stats.get("event_owner_share_total", 0))
		total_event_performer_share += int(stats.get("event_performer_share_total", 0))
		total_event_bank_share += int(stats.get("event_bank_share_total", 0))
		total_tithe_profit += int(stats.get("tithe_profit_total", 0))
		total_tithe_amount += int(stats.get("tithe_amount_total", 0))
		total_tithe_paid += int(stats.get("tithe_paid", 0))
		total_tithe_skipped += int(stats.get("tithe_skipped", 0))
		total_tithe_none += int(stats.get("tithe_none", 0))
		total_skills += int(stats["skills"])
		total_professions += int(stats.get("professions", 0))
		total_profession_events += int(stats.get("profession_events", 0))
		total_profession_payments += int(stats.get("profession_payments", 0))
		total_profession_to_players += int(stats.get("profession_to_players", 0))
		total_revaluations += int(stats["revaluations"])
		total_trials += int(stats["trials"])
		total_trial_withstand += int(stats["trial_withstand"])
		total_trial_cheat_points += int(stats.get("trial_cheat_points_total", 0))
		total_trial_withstand_points += int(stats.get("trial_withstand_points_total", 0))
		for role_name in ["sage", "ordinary", "businessman"]:
			role_trials[role_name] = int(role_trials[role_name]) + int(stats.get("trials_" + role_name, 0))
			role_trial_withstand[role_name] = int(role_trial_withstand[role_name]) + int(stats.get("trial_withstand_" + role_name, 0))
		if _enterprise_total_value() != base_enterprise_total:
			zero_sum_violations += 1
		var majority: Dictionary = stats.get("majority", {})
		var majority_peers := {}
		for key in majority.keys():
			majority_peers[str(key).split(":")[0]] = true
		majority_players += majority_peers.size()
		if not majority_peers.is_empty():
			majority_games += 1
		print("SIM_GAME %d winner=%s steps=%d standings=%s dividends=%d contracts=%d prison=%d trades=%d majority_players=%d donations=%d donation_points=%d negative_players=%d min_money=%d" % [
			game_index + 1, winner_role, steps, str(standings), int(stats["dividends"]),
			int(stats["contracts"]), int(stats["prison"]), int(stats["trades"]), majority_peers.size(),
			int(stats.get("donations", 0)), int(stats.get("donation_points", 0)), game_negative.size(), game_min_money])
		if Time.get_ticks_msec() - sim_slice_start >= 250:
			await get_tree().process_frame
			sim_slice_start = Time.get_ticks_msec()
	if _logger() != null:
		_logger().disable_file_logging = false
	var summary := {}
	for role in ["sage", "ordinary", "businessman"]:
		var n := maxi(int(role_games[role]), 1)
		summary[role] = {
			"win_rate_pct": snappedf(100.0 * float(role_wins[role]) / float(maxi(finished_games, 1)), 0.1),
			"avg_tiebreak": int(round(float(role_tiebreak[role]) / float(n))),
			"avg_money": int(round(float(role_money[role]) / float(n))),
			"avg_points": snappedf(float(role_points[role]) / float(n), 0.1),
			"avg_shares": int(round(float(role_shares[role]) / float(n))),
			"avg_asset_value": int(round(float(role_assets[role]) / float(n))),
			"avg_asset_income": int(round(float(role_asset_income[role]) / float(n))),
			"avg_skills": snappedf(float(role_skills[role]) / float(n), 0.01),
			"avg_professions": snappedf(float(role_professions[role]) / float(n), 0.01),
		}
		var bucket: Dictionary = role_points_sources[role]
		var avg_sources := {}
		for key in bucket.keys():
			avg_sources[key] = snappedf(float(bucket[key]) / float(n), 0.1)
		(summary[role] as Dictionary)["avg_points_sources"] = avg_sources
	summary["games"] = finished_games
	summary["players_per_game"] = sim_player_count
	summary["strategy"] = sim_strategy if sim_strategy != "" else "default"
	summary["base_seed"] = base_seed
	summary["wins"] = role_wins.duplicate()
	summary["avg_dividends_per_game"] = int(round(float(total_dividends) / float(maxi(finished_games, 1))))
	summary["avg_contracts_per_game"] = snappedf(float(total_contracts) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_prison_per_game"] = snappedf(float(total_prison) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_loss_money_per_game"] = int(round(float(total_loss) / float(maxi(finished_games, 1))))
	summary["avg_share_purchases_per_game"] = snappedf(float(total_share_purchases) / float(maxi(finished_games, 1)), 0.01)
	summary["negotiations"] = {"per_game": snappedf(float(total_negotiations) / float(maxi(finished_games, 1)), 0.01), "accepted_pct": snappedf(100.0 * float(total_neg_accepted) / float(maxi(total_negotiations, 1)), 0.1), "counter_pct": snappedf(100.0 * float(total_neg_counter) / float(maxi(total_negotiations, 1)), 0.1), "refused_pct": snappedf(100.0 * float(total_neg_refused) / float(maxi(total_negotiations, 1)), 0.1), "counter_accepted": total_neg_counter_accepted, "avg_price_pct": snappedf(float(total_neg_price_pct) / float(maxi(total_negotiations, 1)), 0.1)}
	summary["cards"] = {"per_game": snappedf(float(total_cards) / float(maxi(finished_games, 1)), 0.01), "spend_per_game": int(round(float(total_card_spend) / float(maxi(finished_games, 1)))), "uses_per_game": snappedf(float(total_card_uses) / float(maxi(finished_games, 1)), 0.01)}
	summary["avg_share_purchase_spend_per_game"] = int(round(float(total_share_purchase_spend) / float(maxi(finished_games, 1))))
	summary["avg_penalty_events_per_game"] = snappedf(float(total_penalty_events) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_penalty_payments_per_game"] = int(round(float(total_penalty_payments) / float(maxi(finished_games, 1))))
	summary["avg_penalty_income_to_players_per_game"] = int(round(float(total_penalty_to_players) / float(maxi(finished_games, 1))))
	summary["avg_trades_per_game"] = snappedf(float(total_trades) / float(maxi(finished_games, 1)), 0.01)
	summary["majority_games_pct"] = snappedf(100.0 * float(majority_games) / float(maxi(finished_games, 1)), 0.1)
	summary["avg_majority_players_per_game"] = snappedf(float(majority_players) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_events_per_game"] = snappedf(float(total_events) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_event_payments_per_game"] = int(round(float(total_event_payments) / float(maxi(finished_games, 1))))
	summary["avg_event_to_players_per_game"] = int(round(float(total_event_to_players) / float(maxi(finished_games, 1))))
	summary["avg_event_owner_share_per_game"] = int(round(float(total_event_owner_share) / float(maxi(finished_games, 1))))
	summary["avg_event_performer_share_per_game"] = int(round(float(total_event_performer_share) / float(maxi(finished_games, 1))))
	summary["avg_event_bank_share_per_game"] = int(round(float(total_event_bank_share) / float(maxi(finished_games, 1))))
	summary["avg_tithe_profit_per_game"] = int(round(float(total_tithe_profit) / float(maxi(finished_games, 1))))
	summary["avg_tithe_amount_per_game"] = int(round(float(total_tithe_amount) / float(maxi(finished_games, 1))))
	summary["avg_tithe_paid_per_game"] = snappedf(float(total_tithe_paid) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_tithe_skipped_per_game"] = snappedf(float(total_tithe_skipped) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_tithe_none_per_game"] = snappedf(float(total_tithe_none) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_skills_per_game"] = snappedf(float(total_skills) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_professions_per_game"] = snappedf(float(total_professions) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_profession_events_per_game"] = snappedf(float(total_profession_events) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_profession_payments_per_game"] = int(round(float(total_profession_payments) / float(maxi(finished_games, 1))))
	summary["avg_profession_to_players_per_game"] = int(round(float(total_profession_to_players) / float(maxi(finished_games, 1))))
	summary["avg_revaluations_per_game"] = snappedf(float(total_revaluations) / float(maxi(finished_games, 1)), 0.01)
	summary["zero_sum_violations"] = zero_sum_violations
	summary["avg_trials_per_game"] = snappedf(float(total_trials) / float(maxi(finished_games, 1)), 0.01)
	summary["trial_withstand_rate_pct"] = snappedf(100.0 * float(total_trial_withstand) / float(maxi(total_trials, 1)), 0.1)
	summary["trial_withstand_rate_righteous_pct"] = snappedf(100.0 * float(role_trial_withstand["sage"]) / float(maxi(int(role_trials["sage"]), 1)), 0.1)
	summary["trial_withstand_rate_businessman_pct"] = snappedf(100.0 * float(role_trial_withstand["businessman"]) / float(maxi(int(role_trials["businessman"]), 1)), 0.1)
	summary["avg_trial_cheat_points"] = snappedf(float(total_trial_cheat_points) / float(maxi(total_trials - total_trial_withstand, 1)), 0.01)
	summary["avg_trial_withstand_points"] = snappedf(float(total_trial_withstand_points) / float(maxi(total_trial_withstand, 1)), 0.01)
	summary["avg_donations_per_game"] = snappedf(float(total_donations) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_donation_value_per_game"] = int(round(float(total_donation_value) / float(maxi(finished_games, 1))))
	summary["avg_donation_points_per_game"] = snappedf(float(total_donation_points) / float(maxi(finished_games, 1)), 0.1)
	summary["negative_games_pct"] = snappedf(100.0 * float(negative_games) / float(maxi(finished_games, 1)), 0.1)
	summary["avg_negative_players_per_game"] = snappedf(float(negative_players_total) / float(maxi(finished_games, 1)), 0.01)
	summary["avg_game_min_money"] = int(round(float(game_min_money_sum) / float(maxi(finished_games, 1))))
	summary["overall_min_money"] = overall_min_money
	var ability_breakdown := {}
	for ability_variant in PROFESSIONS + SKILLS:
		var ability := str(ability_variant)
		var ab: Dictionary = sim_ability_stats.get(ability, {})
		var hb2: Dictionary = ability_holders.get(ability, {})
		var holders_n := maxi(int(hb2.get("holders", 0)), 1)
		var chosen_n := maxi(int(ab.get("chosen", 0)), 1)
		var total_income := int(ab.get("service_income", 0)) + int(ab.get("penalty_income", 0)) + int(ab.get("mitzvah_income", 0)) + int(ab.get("commission_income", 0))
		ability_breakdown[ability] = {
			"chosen_total": int(ab.get("chosen", 0)),
			"chosen_per_game": snappedf(float(ab.get("chosen", 0)) / float(maxi(finished_games, 1)), 0.01),
			"holder_pct_of_role": snappedf(100.0 * float(hb2.get("holders", 0)) / float(maxi(int(hb2.get("holders", 0)) + int(hb2.get("nonholders", 0)), 1)), 0.1),
			"avg_acquisition_lap": snappedf(float(ab.get("lap_sum", 0)) / float(chosen_n), 0.1),
			"service_income_per_game": snappedf(float(ab.get("service_income", 0)) / float(maxi(finished_games, 1)), 0.1),
			"penalty_income_per_game": snappedf(float(ab.get("penalty_income", 0)) / float(maxi(finished_games, 1)), 0.1),
			"mitzvah_income_per_game": snappedf(float(ab.get("mitzvah_income", 0)) / float(maxi(finished_games, 1)), 0.1),
			"commission_income_per_game": snappedf(float(ab.get("commission_income", 0)) / float(maxi(finished_games, 1)), 0.1),
			"total_income_per_game": snappedf(float(total_income) / float(maxi(finished_games, 1)), 0.1),
			"total_income_per_holder": snappedf(float(total_income) / float(holders_n), 0.1),
			"promoted_total": int(ab.get("promoted", 0)),
			"spend_per_game": snappedf(float(ab.get("spend", 0)) / float(maxi(finished_games, 1)), 0.1),
			"spend_per_holder": snappedf(float(ab.get("spend", 0)) / float(holders_n), 0.1),
			"net_income_per_holder": snappedf(float(total_income - int(ab.get("spend", 0))) / float(holders_n), 0.1),
			"avg_final_level": snappedf(float(hb2.get("level_sum", 0)) / float(holders_n), 0.01),
			"prices": ABILITY_PRICES.get(ability, []),
			"performer_points_per_game": snappedf(float(ab.get("performer_points", 0)) / float(maxi(finished_games, 1)), 0.1),
			"performer_points_per_holder": snappedf(float(ab.get("performer_points", 0)) / float(holders_n), 0.1),
			"paid_events_per_game": snappedf(float(int(ab.get("service_paid_count", 0)) + int(ab.get("penalty_paid_count", 0)) + int(ab.get("mitzvah_paid_count", 0))) / float(maxi(finished_games, 1)), 0.01),
			"holders": int(hb2.get("holders", 0)),
			"holder_win_rate_pct": snappedf(100.0 * float(hb2.get("holder_wins", 0)) / float(holders_n), 0.1),
			"nonholder_win_rate_pct": snappedf(100.0 * float(hb2.get("nonholder_wins", 0)) / float(maxi(int(hb2.get("nonholders", 0)), 1)), 0.1),
			"holder_avg_points": snappedf(float(hb2.get("holder_points", 0)) / float(holders_n), 0.1),
			"holder_avg_money": int(round(float(hb2.get("holder_money", 0)) / float(holders_n))),
			"holder_avg_shares": int(round(float(hb2.get("holder_shares", 0)) / float(holders_n))),
		}
	summary["ability_breakdown"] = ability_breakdown
	summary["dice_move"] = _dice_stats(dice_audit_move)
	summary["business_pct"] = {"negative": dice_audit_business[0], "zero": dice_audit_business[1], "positive": dice_audit_business[2], "mean_pct": snappedf(float(business_pct_sum) / float(maxi(dice_audit_business[0] + dice_audit_business[1] + dice_audit_business[2], 1)), 0.01)}
	summary["weights"] = {"winner": "mitzvah_points", "donate_points_per_100": DONATE_POINTS_PER_100, "start_money": START_MONEY, "dividend_rate": DIVIDEND_RATE, "mitzvah": MITZVAH_POINTS, "mitzvah_only": MITZVAH_ONLY_POINTS, "event_chance": EVENT_CHANCE, "event_points": EVENT_POINTS, "skill_thresholds": SKILL_THRESHOLDS, "skill_slot_thresholds": SKILL_SLOT_THRESHOLDS, "profession_thresholds": PROFESSION_THRESHOLDS, "profession_slot_thresholds": PROFESSION_SLOT_THRESHOLDS, "banker_commission_rate": BANKER_COMMISSION_RATE, "profession_event_chance": PROFESSION_EVENT_CHANCE, "profession_event_points": PROFESSION_EVENT_POINTS, "penalty_profession_share": PENALTY_PROFESSION_SHARE, "professions": PROFESSIONS, "ability_prices": ABILITY_PRICES, "ability_level_mult": ABILITY_LEVEL_MULT, "ability_cap": ABILITY_CAP}
	print("SIM_SUMMARY %s elapsed_ms=%d" % [str(summary), Time.get_ticks_msec() - t0])
	get_tree().quit(0 if finished_games == game_count else 1)


func _run_skin_preview(skin: String) -> void:
	# Dev-превью скина поля для чата: одинаковый ракурс/игроки для 4 скинов.
	bot_count_option.select(2)  # 3 бота, всего 4 игрока
	suppress_bot_auto = true
	_on_bot_pressed()
	total_laps = 10
	apply_board_layout(0)
	_apply_board_skin(skin)
	var positions := [15, 21, 7, 27]
	for idx in player_order.size():
		var pid := int(player_order[idx])
		players[pid]["position"] = positions[idx % positions.size()]
		displayed_pos[pid] = positions[idx % positions.size()]
		players[pid]["points"] = 196 - idx * 40
	players[1]["shares"] = {"21": 300, "15": 140}
	enterprise_changes["15"] = 37
	current_index = 0
	_refresh_ui()
	_set_active_tile(15, false)
	_refresh_board()
	await get_tree().create_timer(0.5).timeout
	_refresh_board()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://skin-preview-%s.png" % skin)
	print("SKIN_PREVIEW skin=", board_skin, " board_ratio=", board_panel.size_flags_stretch_ratio, " side_ratio=", right_sidebar.size_flags_stretch_ratio, " card=", skin_card.visible if skin_card != null else false, " active=", _tile_rect(15).size, " passive=", _tile_rect(16).size, " corner=", _tile_rect(20).size)
	get_tree().quit(0)


func _run_board_theme_preview(theme_id: String) -> void:
	# Dev-превью темы поля для чата: витражный трек + квадратные кубики.
	get_window().content_scale_size = Vector2i(1280, 720)
	get_window().size = Vector2i(1280, 720)
	language = "ru"
	bot_count_option.select(2)
	suppress_bot_auto = true
	_on_bot_pressed()
	total_laps = 10
	apply_board_layout(0)
	_apply_board_skin("stained_track")
	_apply_board_theme(theme_id)
	var positions := [15, 21, 7, 27]
	for idx in player_order.size():
		var pid := int(player_order[idx])
		players[pid]["position"] = positions[idx % positions.size()]
		displayed_pos[pid] = positions[idx % positions.size()]
		players[pid]["points"] = 196 - idx * 40
	players[1]["shares"] = {"21": 300, "15": 140}
	enterprise_changes["15"] = 37
	current_index = 0
	pending = {}
	has_rolled = false
	_action_signature = ""
	_refresh_ui()
	_set_active_tile(15, false)
	_refresh_board()
	await get_tree().create_timer(0.5).timeout
	_refresh_board()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://board-theme-preview-%s.png" % board_theme)
	print("BOARD_THEME_PREVIEW theme=", board_theme, " parchment=", _board_palette("bg_parchment"), " icon_primary=", TileIcon.palette_primary)
	get_tree().quit(0)


func _run_stats_preview(narrow: bool) -> void:
	# Dev-превью статистики для чата: узкий 960x720 (стрелки прокрутки
	# вкладок видны) и широкий 1600x720 (все вкладки помещаются, стрелок нет).
	var size := Vector2i(960, 720) if narrow else Vector2i(1600, 720)
	get_window().content_scale_size = size
	get_window().size = size
	bot_count_option.select(2)
	suppress_bot_auto = true
	_on_bot_pressed()
	await get_tree().create_timer(0.4).timeout
	stats_tab = "resources"
	_open_stats_overlay()
	_layout_stats_overlay(Rect2(Vector2.ZERO, Vector2(size)))
	await get_tree().create_timer(0.4).timeout
	_layout_stats_overlay(Rect2(Vector2.ZERO, Vector2(size)))
	if stats_tabs_row != null:
		stats_tabs_row.refresh(stats_tab_buttons[0])
	await get_tree().create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://stats-preview-%s.png" % ("narrow" if narrow else "wide"))
	print("STATS_PREVIEW over=", stats_tabs_row.overflows(), " left=", stats_tabs_row.left_button.visible, " right=", stats_tabs_row.right_button.visible, " content=", stats_tabs_row.content_min_width(), " row=", stats_tabs_row.size.x)
	get_tree().quit(0)


func _run_screenshot() -> void:
	for spec in [["--lobby-16x9", Vector2i(1280, 720)], ["--lobby-20x9", Vector2i(1600, 720)], ["--lobby-4x3", Vector2i(960, 720)]]:
		if spec[0] in OS.get_cmdline_user_args():
			get_window().content_scale_size = spec[1]
			get_window().size = spec[1]
	if "--lobby-host" in OS.get_cmdline_user_args() and lobby_hub != null:
		lobby_hub.show_screen("host")
	elif "--lobby-join" in OS.get_cmdline_user_args() and lobby_hub != null:
		lobby_hub.show_screen("join")
	if "--screenshot-ref" in OS.get_cmdline_user_args():
		var portrait := "--ref-portrait" in OS.get_cmdline_user_args()
		get_window().content_scale_size = Vector2i(1080, 2400) if portrait else Vector2i(1280, 720)
		get_window().size = Vector2i(1080, 2400) if portrait else Vector2i(1280, 720)
	# Dev hook: xvfb-run godot --path . -- --screenshot [--screenshot-he|--screenshot-en] [--screenshot-blue]
	if "--screenshot-comic" in OS.get_cmdline_user_args():
		satirical_mode = true
	for theme_arg in ["blue", "neo", "parchment", "classic", "dark", "light", "colorblind"]:
		if "--screenshot-" + theme_arg in OS.get_cmdline_user_args():
			theme_name = theme_arg
			_apply_theme()
			settings_overlay.visible = false
	if "--screenshot-he" not in OS.get_cmdline_user_args() and "--screenshot-en" not in OS.get_cmdline_user_args() and language != "ru":
		_on_language_selected(0)
		settings_overlay.visible = false
	if "--screenshot-he" in OS.get_cmdline_user_args():
		_on_language_selected(1)
		settings_overlay.visible = false
	elif "--screenshot-en" in OS.get_cmdline_user_args():
		_on_language_selected(2)
		settings_overlay.visible = false
	bot_count_option.select(6)
	lobby_bot_option.select(3)
	if "--screenshot-safe-area" in OS.get_cmdline_user_args():
		simulated_safe_insets = Vector4(48, 36, 64, 24)
		_apply_safe_area()
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	var lobby_img := get_viewport().get_texture().get_image()
	lobby_img.save_png("user://screenshot-lobby.png")
	for tab_i in lobby_tabs.get_tab_count():
		lobby_tabs.current_tab = tab_i
		await get_tree().create_timer(0.15).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("user://screenshot-lobby-tab-%d.png" % tab_i)
	lobby_tabs.current_tab = 1
	name_edit.text = "יורי" if language == "he" else ("Yuri" if language == "en" else "Юрий")
	# Хост-лобби с кнопкой «Отменить и вернуться», затем отмена и боты.
	_on_host_pressed()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var host_img := get_viewport().get_texture().get_image()
	host_img.save_png("user://screenshot-lobby-host.png")
	_on_cancel_network_pressed()
	bot_count_option.select(6)  # 7 ботов, всего 8 игроков
	suppress_bot_auto = true
	_on_bot_pressed()
	total_laps = 10
	_refresh_ui()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var game8_img := get_viewport().get_texture().get_image()
	game8_img.save_png("user://screenshot-game-8players.png")
	bot_count_option.select(2)  # 3 бота, всего 4 игрока
	suppress_bot_auto = true
	_on_bot_pressed()
	total_laps = 10
	# Акционеры на банке и ещё паре предприятий, чтобы на скриншоте были
	# видны доли на клетках и кнопка «Обмен акциями».
	players[1]["shares"] = {"21": 300, "7": 140}
	var first_bot := int(player_order[1])
	players[first_bot]["shares"] = {"21": 100, "25": 220}
	players[1]["position"] = 15
	displayed_pos[1] = 15
	# У всех четырёх игроков по несколько навыков: панель игроков должна
	# остаться фиксированного размера и прокручиваться, не закрывая поле.
	for pid_variant in player_order:
		var pid := int(pid_variant)
		players[pid]["skills"] = ["шохет", "цадик"]
		players[pid]["skill_levels"] = {"шохет": 2, "цадик": 1}
		players[pid]["skills_claimed"] = 2
		players[pid]["professions"] = ["повар", "банкир"]
		players[pid]["profession_levels"] = {"повар": 1, "банкир": 2}
		players[pid]["professions_claimed"] = 2
		players[pid]["points"] = 180
	pending = {}
	players[1]["points"] = 196
	enterprise_values["21"] = 1100
	enterprise_values["25"] = 1000
	enterprise_changes["21"] = 10
	enterprise_changes["25"] = -9
	_log_key("revaluation", [1, 16800, {"reval_changes": [[21, 1000, 1100, 100, 10], [25, 1100, 1000, -100, -9]], "unchanged": 18}])
	_log_key("tithe_paid", [{"player": 1}, 2100, 210, TITHE_POINTS_GAIN])
	_log_key("dividends", [{"player": 1}, 44, 10, 440])
	_log_key("dice_move", [{"player": 1001}, 3, {"tile": 15}])
	_log_key("banker_commission", [{"player": 1002}, 12, {"operation": "dividends"}, 1200, {"template": "", "args": []}])
	last_dice = [3, 0]
	last_business_pct = 37
	last_business_shown = true
	_refresh_ui()
	await get_tree().create_timer(0.4).timeout
	question_overlay.visible = false
	await RenderingServer.frame_post_draw
	var game_img := get_viewport().get_texture().get_image()
	game_img.save_png("user://screenshot-game.png")
	if "--screenshot-ref" in OS.get_cmdline_user_args():
		_apply_board_skin("stained_track")
		has_rolled = true
		last_dice = [5, 0]
		pending = {"kind": "action", "actor": 1, "tile": 15}
		players[1]["joy"] = 0
		trade_offers = [{"id": 999, "proposer": int(player_order[1]), "recipient": 1, "give_tile": 21, "give_amount": 100, "get_tile": 15, "get_amount": 100, "cash": 50}]
		_action_signature = ""
		_players_signature = ""
		_refresh_ui()
		_set_active_tile(15, false)
		_refresh_board()
		_on_board_panel_resized()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		game_img = get_viewport().get_texture().get_image()
		game_img.save_png("user://screenshot-ref-%s.png" % ("portrait" if "--ref-portrait" in OS.get_cmdline_user_args() else "landscape"))
		_open_cards_overlay()
		await get_tree().create_timer(0.3).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("user://screenshot-cards.png")
		cards_overlay.visible = false
		players[1]["role"] = "businessman"
		_open_cards_overlay()
		await get_tree().create_timer(0.3).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("user://screenshot-cards-business.png")
		cards_overlay.visible = false
		players[1]["role"] = "sage"
		print("REF_CHILDREN ", centre_board_hub.get_child(0).get_children().map(func(c): return [c.name,c.size,c.visible,c.get_combined_minimum_size()]))
		print("REF_SCREENSHOT ", game_img.get_size(), " board=", board_w, "x", board_h, " sidebar_visible=", right_sidebar.visible, " hub=", centre_board_hub.size, " hubmin=", centre_board_hub.get_combined_minimum_size(), " boxmin=", centre_board_hub.get_child(0).get_combined_minimum_size(), " centre_rect=", _centre_panel_rect())
		get_tree().quit()
		return
	for layout_i in [0, 2, 1]:
		apply_board_layout(layout_i)
		await get_tree().create_timer(0.35).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("user://screenshot-layout-%d.png" % layout_i)
	# п.10: кубики до броска — знаки вопроса; п.11: тени-имени в центре.
	last_dice = [0, 0]
	last_business_shown = false
	_refresh_ui()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-dice-question.png")
	last_dice = [3, 0]
	last_business_shown = true
	_refresh_ui()
	_open_rules_overlay()
	rules_question_edit.text = "Как считается десятина?" if language == "ru" else ("How is the tithe calculated?" if language == "en" else "איך מחשבים מעשר?")
	_on_typed_question_pressed()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var rules_img := get_viewport().get_texture().get_image()
	rules_img.save_png("user://screenshot-rules.png")
	rules_overlay.visible = false
	_open_chart_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var chart_img := get_viewport().get_texture().get_image()
	chart_img.save_png("user://screenshot-standings-chart.png")
	chart_overlay.visible = false
	_stat_p(1, "points_questions", 42)
	_stat_p(1, "money_dividends_in", 440)
	_stat_e(22, "landings", 5)
	_stat_e(22, "dividends_paid", 440)
	_open_stats_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var stats_img := get_viewport().get_texture().get_image()
	stats_img.save_png("user://screenshot-stats.png")
	stats_overlay.visible = false
	pending = {"kind": "buy_shares", "actor": 1, "tile": 15}
	buy_percent = 20
	_open_buy_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var buy_img := get_viewport().get_texture().get_image()
	buy_img.save_png("user://screenshot-buy-shares.png")
	buy_overlay.visible = false
	pending = {}
	_show_tile_popup(21)
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var popup_img := get_viewport().get_texture().get_image()
	popup_img.save_png("user://screenshot-popup.png")
	popup_overlay.visible = false
	settings_overlay.visible = true
	await get_tree().create_timer(0.3).timeout
	if settings_scroll != null:
		settings_scroll.scroll_vertical = 10000
	await get_tree().create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	var settings_img := get_viewport().get_texture().get_image()
	settings_img.save_png("user://screenshot-settings.png")
	settings_overlay.visible = false
	if name_edit != null:
		name_edit.text = "YURA"
	_open_logs_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-logs-category.png")
	logs_overlay.visible = false
	_move_test_row_to_board()
	_open_donate_overlay()
	donate_cash_amount = 200
	for i in donate_ent_option.item_count:
		if donate_ent_option.get_item_id(i) == 22:
			donate_ent_option.select(i)
	donate_share_amount = 100
	_refresh_donate_summary()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var donate_img := get_viewport().get_texture().get_image()
	donate_img.save_png("user://screenshot-donate.png")
	donate_overlay.visible = false
	pending = {"kind": "event_notice", "actor": 1, "tile": 15, "text_key": "event_self", "text_args": [{"event": 15, "confession": _confession_of(1)}, {"tile": 15}, {"ability": "шохет"}, EVENT_POINTS, {"template": "", "args": []}]}
	_action_signature = ""
	_refresh_ui()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var event_img := get_viewport().get_texture().get_image()
	event_img.save_png("user://screenshot-event.png")
	players[1]["role"] = "businessman"
	players[1]["money"] = 3000
	players[1]["peak_shares"] = 1800
	players[1]["shares"] = {"21": 900, "15": 500}
	players[1]["professions"] = ["банкир"]
	players[1]["profession_levels"] = {"банкир": 2}
	players[1]["professions_claimed"] = 1
	pending = {}
	current_index = 0
	_open_ability_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var profession_img := get_viewport().get_texture().get_image()
	profession_img.save_png("user://screenshot-profession-choice.png")
	ability_overlay.visible = false
	players[1]["role"] = "sage"
	pending = {"kind": "event_notice", "actor": 1, "tile": 15, "text_key": "service_owner", "text_args": [{"service_event": 15}, {"tile": 15}, {"ability": "повар"}, {"player": 1002}, 100, {"player": 1001}, PROFESSION_EVENT_POINTS, EVENT_HOLDER_POINTS, {"template": "", "args": []}]}
	_action_signature = ""
	_refresh_ui()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var priority_img := get_viewport().get_texture().get_image()
	priority_img.save_png("user://screenshot-priority-event.png")
	pending = {}
	_action_signature = ""
	_refresh_ui()
	_open_trade_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var trade_img := get_viewport().get_texture().get_image()
	trade_img.save_png("user://screenshot-trade.png")
	# П.22: остальные окна — карточка игрока, вопрос, испытание, десятина,
	# контракт, финал, вход по IP, тултип, закрытые навыки.
	trade_overlay.visible = false
	_show_player_popup(1)
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-player-card.png")
	popup_overlay.visible = false
	pending = {"kind": "question", "actor": 1, "tile": 15, "q_index": 0, "confession": _confession_of(1)}
	_action_signature = ""
	_refresh_ui()
	_show_question()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-question.png")
	question_overlay.visible = false
	pending = {"kind": "trial", "actor": 1, "tile": 15, "loss": 120, "trial_index": 0, "title": "", "text": ""}
	_action_signature = ""
	_refresh_ui()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-trial.png")
	pending = {"kind": "tithe", "actor": 1, "amount": 210, "profit": 2100, "next_tile": 1}
	_action_signature = ""
	_refresh_ui()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-tithe.png")
	players[int(player_order[1])]["role"] = "businessman"
	pending = {"kind": "contract_employer", "actor": 1, "declined": []}
	_action_signature = ""
	_refresh_ui()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-contract.png")
	pending = {}
	_show_tooltip_plate(_tr("tip_shares"))
	await get_tree().create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-tooltip.png")
	tooltip_overlay.visible = false
	pending = {}
	_action_signature = ""
	_refresh_ui()
	join_overlay.visible = true
	_raise_overlay(join_overlay)
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-join.png")
	join_overlay.visible = false
	players[1]["role"] = "sage"
	players[1]["points"] = 35
	players[1]["peak_points"] = 35
	players[1]["skills"] = []
	players[1]["skill_levels"] = {}
	players[1]["skills_claimed"] = 0
	current_index = 0
	_open_ability_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-skill-choice.png")
	ability_overlay.visible = false
	# П.30/32/35/36: вкладки игрока, журнал объекта, баннер обмена, сатира.
	players[1]["shares"] = {"21": 300, "15": 200, "7": 140}
	popup_tab = "shares"
	_show_player_popup(1)
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-player-shares.png")
	popup_tab = "log"
	_show_player_popup(1)
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-player-log.png")
	popup_tab = "log"
	_show_tile_popup(21)
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-tile-log.png")
	popup_overlay.visible = false
	popup_tab = "resources"
	trade_offers = [{"id": 999, "proposer": int(player_order[1]), "recipient": 1, "give_tile": 21, "give_amount": 100, "get_tile": 15, "get_amount": 100, "cash": 50}]
	_action_signature = ""
	_refresh_ui()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-trade-banner.png")
	trade_offers.clear()
	satirical_mode = true
	_log_signature = ""
	_refresh_ui()
	_open_rules_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-rules-satire.png")
	rules_overlay.visible = false
	satirical_mode = "--screenshot-comic" in OS.get_cmdline_user_args()
	_log_signature = ""
	_refresh_ui()
	# п.38/39: окно журнала и увеличенная клетка на фоне.
	_open_journal_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-journal.png")
	journal_overlay.visible = false
	token_animation_enabled = true
	_show_tile_zoom(25)
	await get_tree().create_timer(0.55).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-tile-zoom.png")
	zoom_active = false
	zoom_panel.visible = false
	# п.42/43: переговоры, контрпредложение, карточка итога хода.
	pending = {"kind": "buy_shares", "actor": 1, "tile": 15}
	buy_percent = 33
	players[1]["money"] = 2100
	_open_buy_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-negotiation.png")
	buy_overlay.visible = false
	pending = {"kind": "buy_counter", "actor": 1, "tile": 15, "percent": 29, "cost": 251, "price_pct": 108, "match": 10, "proposed": 33}
	_action_signature = ""
	_refresh_ui()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-buy-counter.png")
	pending = {}
	# п.49–51: магазин карточек Бизнесмена и карточка игрока с режимом.
	players[1]["role"] = "businessman"
	players[1]["money"] = 2600
	players[1]["points"] = 40
	players[1]["cards"] = {"grey_scheme": {"lap": int(players[1].get("laps", 0)), "used": false}}
	_open_cards_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-cards-shop.png")
	cards_overlay.visible = false
	players[1]["role"] = "sage"
	players[1]["points"] = 150
	players[1]["cards"] = {"blessing": {"lap": int(players[1].get("laps", 0)), "used": false}}
	popup_tab = "resources"
	_show_player_popup(1)
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-player-relative-mode.png")
	popup_overlay.visible = false
	turn_cards = [
		{"id": 9001, "player": int(player_order[1]), "lap": 2, "entries": [
			{"lap": 2, "key": "dice_move", "args": [{"player": int(player_order[1])}, 3, 4, {"tile": 15}]},
			{"lap": 2, "key": "shares_counter_offer", "args": [{"tile": 15}, {"player": int(player_order[1])}, 33, 29, 251, 108]},
			{"lap": 2, "key": "shares_bought", "args": [{"player": int(player_order[1])}, 29, {"tile": 15}, 251, 29, {"template": "", "args": []}]},
		]},
		{"id": 9002, "player": 1, "lap": 2, "entries": [
			{"lap": 2, "key": "dice_move", "args": [{"player": 1}, 3, {"tile": 21}]},
		]},
	]
	auto_end_turn = false
	_open_turn_card(9001)
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-turn-card.png")
	_close_turn_card()
	turn_cards.clear()
	_finish_game()
	_action_signature = ""
	_refresh_ui()
	_open_chart_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-final.png")
	chart_overlay.visible = false
	phase = "playing"
	# После остановки теста клетка обязана открываться нажатием.
	pending = {}
	_action_signature = ""
	_refresh_ui()
	_start_test_run(false)
	for manual_step in 3:
		if test_run_active:
			_test_run_step_and_check()
	_on_test_stop_pressed()
	await get_tree().create_timer(0.3).timeout
	var tile_touch := InputEventScreenTouch.new()
	tile_touch.pressed = true
	_on_tile_gui_input(tile_touch, 21)
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var after_test_img := get_viewport().get_texture().get_image()
	after_test_img.save_png("user://screenshot-after-test-tile.png")
	# п.8/9/10: окно сохранения/загрузки и центральная карточка клетки.
	popup_overlay.visible = false
	_save_game_to_slot(1)
	_open_save_overlay()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-save-load.png")
	save_overlay.visible = false
	players[1]["position"] = 21
	current_index = 0
	pending = {"kind": "action", "actor": 1, "tile": 21}
	_action_signature = ""
	_refresh_ui()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://screenshot-centre-card.png")
	pending = {}
	print("SCREENSHOT_OK dir=%s" % ProjectSettings.globalize_path("user://"))
	get_tree().quit(0)

func _test_tick() -> void:
	if test_mode in ["bot", "screenshot", "simulate", ""]:
		return
	if test_mode == "host_lobby":
		if Time.get_ticks_msec() > test_deadline_msec:
			print("HOST_LOBBY_TEST_OK players=%d" % player_order.size())
			get_tree().quit(0)
		return
	if test_mode == "discovery":
		if auto_filled_host_ip != "" and join_ip_edit.text == auto_filled_host_ip:
			print("DISCOVERY_TEST_OK ip=%s hosts=%d" % [auto_filled_host_ip, discovered_hosts.size()])
			get_tree().quit(0)
		elif Time.get_ticks_msec() > test_deadline_msec:
			print("DISCOVERY_TEST_FAIL hosts=%d" % discovered_hosts.size())
			get_tree().quit(1)
		return
	if test_mode == "join_done":
		if Time.get_ticks_msec() > test_deadline_msec - 1000:
			print("JOIN_TEST_OK log_lines=%d" % log_lines.size())
			get_tree().quit(0)
		return
	if Time.get_ticks_msec() > test_deadline_msec:
		print("%s_TEST_FAIL timeout phase=%s players=%d pending=%s" % [test_mode.to_upper(), phase, player_order.size(), str(pending)])
		get_tree().quit(1)
		return
	if test_mode == "host" and phase == "lobby" and player_order.size() >= 2 and not test_started:
		test_started = true
		print("HOST_TEST starting game with %d players" % player_order.size())
		_on_start_pressed()
		return
	if phase != "playing":
		return
	var my_id := multiplayer.get_unique_id()
	if test_mode == "host" and test_acted and _current_player_id() == my_id and not has_rolled and pending.is_empty():
		print("HOST_TEST_OK turn returned, log_lines=%d" % log_lines.size())
		get_tree().quit(0)
		return
	var actor := _pending_actor()
	if actor <= 0 or not players.has(actor):
		actor = _current_player_id()
	if actor != my_id:
		if test_mode == "join" and test_acted:
			test_deadline_msec = Time.get_ticks_msec() + 1500
			test_mode = "join_done"
		return
	test_acted = true
	# В сетевом тесте действуем через те же кнопки/RPC, что и человек.
	var kind := str(pending.get("kind", ""))
	match kind:
		"buy_shares":
			_on_buy_pressed(10)
		"buy_counter":
			_on_buy_counter_pressed(true)
		"action":
			_on_action_choice_pressed("business")
		"question":
			_on_answer_pressed(0)
		"tithe":
			_on_tithe_pressed(true)
		"contract_employer":
			_on_contract_employer_pressed(BANK_EMPLOYER)
		"contract_duration":
			_on_contract_duration_pressed(1)
		"contract_consent":
			_on_contract_consent_pressed(true)
		"contract_end_offer":
			_on_contract_end_response_pressed(true)
		"event_notice":
			_on_event_ack_pressed()
		"trial":
			_on_trial_pressed(true)
		"":
			if not has_rolled:
				_on_roll_pressed()
			else:
				_on_end_turn_pressed()
