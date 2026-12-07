extends Node

# Defilade 繁體中文（台灣用語）執行期本地化模組
# 職責：
#   1. 自動掛載繁體中文字型後備（優先 fonts/ 自訂字型，否則使用 Windows 微軟正黑體 SystemFont）
#   2. 依字典與正規表達式樣板即時翻譯遊戲 UI 節點、清單項目與特定客製化節點
#   3. 自動採集尚未翻譯的英文文本至 untranslated.json 與 untranslated_context.json
#   4. 支援 F7 熱重載與 F9 Mod Menu 即時開關（關閉或卸載時還原原文）

const TRANSLATIONS_FILE := "translations_zh_tw.json"
const PATTERNS_FILE := "patterns_zh_tw.json"
const UNTRANSLATED_FILE := "untranslated.json"
const UNTRANSLATED_CTX_FILE := "untranslated_context.json"
const MATCH_UI_DUMP_FILE := "match_ui_dump.json"
const RTS_CATALOG_DUMP_FILE := "rts_catalog_dump.json"
const UIGUIDE_LAYOUT_SAMPLE_FILE := "uiguide_layout_sample.json"
const UI_TEXT_TABLES_DUMP_FILE := "ui_text_tables_dump.json"
const UIGUIDE_CONTROLS_SAMPLE_FILE := "uiguide_controls_layout_sample.json"
const TUTORIAL_DUMP_FILE := "tutorial_text_dump.json"
const DOSSIER_DUMP_FILE := "dossier_live_dump.json"
const FONTS_DIR := "fonts"

const META_ORIG_PREFIX := "_zh_tw_orig_"
const META_LAST_PREFIX := "_zh_tw_last_"

const EXCLUDED_DUMP_NODES := ["PerfOverlay", "DevPanel", "UiPanel", "ExplosionPanel"]
const SKIP_DICT_KEYS := ["key", "id", "kind", "type", "font", "align", "icon", "style", "path", "color", "ink", "state", "fig", "script", "name_id", "tool"]
const DOSSIER_SKIP_KEYS := ["key", "id", "kind", "type", "font", "align", "icon", "style", "path", "color", "ink", "state", "fig", "script", "name_id", "tool", "role", "code", "callsign", "surname", "last", "rank_code", "glyph", "hotkey", "hotkey_label", "bind", "key_label"]
const ROLE_CODES_KEEP := ["DMR", "AR", "LMG", "MMG", "HMG", "SUP", "RPG", "SNP", "MED", "GL", "MG", "AT", "AA", "ATGM", "MANPADS", "SL", "TL", "RFL", "CRB", "ENG", "SAP", "UAV", "FPV", "UGV", "DRV", "GNR", "CMD", "LDR"]
const CJK_NO_LINE_START := ["。", "，", "、", "？", "！", "；", "：", "」", "』", "）", "》", "】", ".", ",", "?", "!"]
const CJK_NO_LINE_END := ["「", "『", "（", "《", "【", "("]
const CJK_BREAK_AFTER := ["。", "？", "！", "，", "；", "：", "、", "」", "』", "）", "》", "】", " "]

const FONT_PRESET_AUTO := "自動（fonts/ 自訂優先，否則微軟正黑體）"
const FONT_PRESET_JHENGHEI_UI := "微軟正黑體 UI (Microsoft JhengHei UI)"
const FONT_PRESET_JHENGHEI := "微軟正黑體 (Microsoft JhengHei)"
const FONT_PRESET_NOTO := "思源黑體 (Noto Sans TC / 需已安裝)"
const FONT_PRESET_TAIPEI := "台北黑體 / 源樣黑體 (需已安裝)"
const FONT_PRESET_YAHEI := "微軟雅黑 UI (Microsoft YaHei UI)"
const FONT_PRESET_PMINGLIU := "新細明體 (PMingLiU)"
const FONT_PRESET_KAI := "標楷體 (DFKai-SB)"

const WEIGHT_NORMAL := "標準 (400)"
const WEIGHT_SEMIBOLD := "微粗 (400 + 輕度加粗)"
const WEIGHT_BOLD := "粗體 (700 推薦預設)"
const WEIGHT_EXTRABOLD := "特粗 (700 + 加粗)"

var _api = null
var _se_node: Node = null

var _cjk_font: FontVariation = null
var _patched_fonts: Dictionary = {}
var _patched_themes: Dictionary = {}
var _checked_font_nodes: Dictionary = {}
var _patched_scripts: Dictionary = {}

var _dict_exact: Dictionary = {}
var _dict_lower: Dictionary = {}
var _patterns: Array = []
var _tr_cache: Dictionary = {}

var _untranslated: Dictionary = {}
var _untranslated_ctx: Dictionary = {}
var _untranslated_dirty: bool = false

var _pending_nodes: Array = []
var _hot_nodes: Dictionary = {}
var _scan_timer: float = 0.0
var _flush_timer: float = 0.0
var _catalog_dumped: bool = false
var _uiguide_sample_dumped: bool = false
var _text_tables_dumped: bool = false
var _uiguide_controls_sample_dumped: bool = false
var _tutorial_dumped: bool = false
var _dossier_scripts_dumped: bool = false
var _dossier_squad_dumped: bool = false
var _dossier_roll_dumped: bool = false
var _dossier_card_dumped: bool = false
var _dossier_dump_cache: Dictionary = {}
var _town_banner_fit_zero_args: int = -1
var _trench_note_argc: int = -1

var _rx_has_latin: RegEx = null
var _rx_has_cjk: RegEx = null
var _rx_bbcode_tag: RegEx = null
var _rx_path_or_log: RegEx = null
var _rx_fps_only: RegEx = null
var _rx_ver_only: RegEx = null
var _rx_hc_code: RegEx = null

# ---------------------------------------------------------------------------
# DefiladeSE 生命週期
# ---------------------------------------------------------------------------

func _mod_init(api) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 10000
	_api = api
	_se_node = api.get_se()

	_compile_helper_regexes()
	_register_mcm_settings()
	_api.register_hotkey("reload_zh_tw", KEY_F7, "重新載入繁體中文翻譯 (Reload ZH-TW)", _hot_reload)

	_init_cjk_font()
	_load_translations()
	_load_existing_untranslated()

	_api.on("node_added", _on_node_added)
	_api.on("match_started", _on_match_started)

	_api.log_info("繁體中文（台灣）本地化模組已初始化：詞條 %d 筆，樣板 %d 條。" % [_dict_exact.size(), _patterns.size()])

func _mod_ready(_api_arg) -> void:
	_patch_global_fonts()
	_scan_entire_tree(false)
	var tree: SceneTree = get_tree()
	if tree != null and not tree.process_frame.is_connected(_on_frame_pre_draw):
		tree.process_frame.connect(_on_frame_pre_draw)
	if not RenderingServer.frame_pre_draw.is_connected(_on_frame_pre_draw):
		RenderingServer.frame_pre_draw.connect(_on_frame_pre_draw)
	call_deferred("_flush_untranslated_if_dirty")

func _process(delta: float) -> void:
	if _api == null:
		return

	if not _pending_nodes.is_empty():
		var batch := _pending_nodes.duplicate()
		_pending_nodes.clear()
		var active := bool(_api.get_setting("enabled", true))
		for n in batch:
			if is_instance_valid(n):
				_process_node_and_children(n, not active)

	_refresh_hot_nodes()

	var interval: float = clampf(float(_api.get_setting("scan_interval", 0.35)), 0.1, 2.0)
	_scan_timer += delta
	if _scan_timer >= interval:
		_scan_timer = 0.0
		var active := bool(_api.get_setting("enabled", true))
		var dump_on := bool(_api.get_setting("dump_untranslated", true))
		if active or dump_on:
			_scan_entire_tree(not active)

	if _untranslated_dirty:
		_flush_timer += delta
		if _flush_timer >= 3.0:
			_flush_timer = 0.0
			_flush_untranslated_if_dirty()

func _mod_unload() -> void:
	var tree: SceneTree = get_tree()
	if tree != null and tree.process_frame.is_connected(_on_frame_pre_draw):
		tree.process_frame.disconnect(_on_frame_pre_draw)
	if RenderingServer.frame_pre_draw.is_connected(_on_frame_pre_draw):
		RenderingServer.frame_pre_draw.disconnect(_on_frame_pre_draw)
	_hot_nodes.clear()
	_tr_cache.clear()
	_flush_untranslated_if_dirty()
	_restore_all_nodes()
	if _api:
		_api.log_info("繁體中文（台灣）本地化模組已卸載並還原介面文本。")

# ---------------------------------------------------------------------------
# MCM 設定與熱重載
# ---------------------------------------------------------------------------

func _register_mcm_settings() -> void:
	_api.register_setting("enabled", {
		"type": "bool",
		"label": "啟用繁體中文翻譯",
		"description": "即時將遊戲介面翻譯為繁體中文（台灣用語）；關閉時會還原為英文原文。",
		"default": true,
		"callback": _on_enabled_changed,
	})

	_api.register_setting("hide_bug_report_guide", {
		"type": "bool",
		"label": "隱藏「發現錯誤？按 L」提示面板",
		"description": "隱藏戰場中常駐顯示的 FOUND A BUG? PRESS L 錯誤回報提示面板。",
		"default": true,
		"callback": _on_hide_bug_report_changed,
	})

	_api.register_setting("dump_untranslated", {
		"type": "bool",
		"label": "自動採集未翻譯文本 (untranslated.json)",
		"description": "自動記錄尚未收錄進字典的英文介面文字，方便後續補齊翻譯。",
		"default": true,
	})

	_api.register_setting("translate_bbcode_lines", {
		"type": "bool",
		"label": "支援多行與 BBCode 文本翻譯",
		"description": "逐行翻譯多行文本與 RichTextLabel 中的 BBCode 標籤內文。",
		"default": true,
		"callback": _on_bbcode_changed,
	})

	_api.register_setting("scan_interval", {
		"type": "float",
		"label": "介面掃描間隔（秒）",
		"description": "週期性掃描動態更新文字（如 HUD 讀數與狀態列）的間隔時間。",
		"default": 0.35,
		"min": 0.1,
		"max": 2.0,
		"step": 0.05,
	})

	_api.register_setting("font_preset", {
		"type": "choice",
		"label": "繁體中文字型選擇",
		"description": "即時切換繁體中文字型（若選擇思源黑體／台北黑體需先於 Windows 安裝，或將 .ttf/.otf 放入 fonts/ 資料夾並選自動）。",
		"default": FONT_PRESET_AUTO,
		"options": [
			FONT_PRESET_AUTO,
			FONT_PRESET_JHENGHEI_UI,
			FONT_PRESET_JHENGHEI,
			FONT_PRESET_NOTO,
			FONT_PRESET_TAIPEI,
			FONT_PRESET_YAHEI,
			FONT_PRESET_PMINGLIU,
			FONT_PRESET_KAI,
		],
		"callback": _on_font_setting_changed,
	})

	_api.register_setting("font_weight", {
		"type": "choice",
		"label": "字體粗細",
		"description": "調整中文字型粗細（預設為粗體 700，較接近戰術介面風格）。",
		"default": WEIGHT_BOLD,
		"options": [
			WEIGHT_NORMAL,
			WEIGHT_SEMIBOLD,
			WEIGHT_BOLD,
			WEIGHT_EXTRABOLD,
		],
		"callback": _on_font_setting_changed,
	})

	_api.register_setting("font_embolden", {
		"type": "float",
		"label": "額外字體描粗微調 (Embolden)",
		"description": "手動微調字元筆畫粗細（建議 0.0～0.35；設為 0 表示依上方字體粗細設定）。",
		"default": 0.0,
		"min": 0.0,
		"max": 0.6,
		"step": 0.05,
		"callback": _on_font_setting_changed,
	})

	_api.register_setting("reload_now", {
		"type": "action",
		"label": "立即重新載入翻譯檔與字型 (F7)",
		"callback": _on_reload_action,
	})

	_api.register_setting("flush_dump", {
		"type": "action",
		"label": "立即掃描並匯出未翻譯文本",
		"callback": _on_flush_action,
	})

	_api.register_setting("dump_match_ui", {
		"type": "action",
		"label": "匯出戰場 UI 結構 (match_ui_dump.json)",
		"description": "在對戰中點擊，匯出建築／單位選單與懸浮視窗的客製化節點結構與屬性名稱，供後續支援翻譯。",
		"callback": _on_dump_match_ui_action,
	})

	_api.register_setting("clear_dump", {
		"type": "action",
		"label": "清空未翻譯採集紀錄",
		"callback": _on_clear_action,
	})

func _on_match_started(_game) -> void:
	_scan_entire_tree(false)

func _on_enabled_changed(v) -> void:
	if bool(v):
		_patch_global_fonts()
		_scan_entire_tree(false)
	else:
		_restore_all_nodes()

func _on_bbcode_changed(_v) -> void:
	_tr_cache.clear()
	if bool(_api.get_setting("enabled", true)):
		_retranslate_from_originals()

func _on_hide_bug_report_changed(_v) -> void:
	_apply_bug_report_guide_visibility_all()

func _on_font_setting_changed(_v) -> void:
	_init_cjk_font()
	_patch_global_fonts()
	_queue_redraw_ui()

func _on_reload_action(_v) -> void:
	_hot_reload()

func _on_flush_action(_v) -> void:
	_scan_and_flush_now()

func _on_dump_match_ui_action(_v) -> void:
	_dump_match_ui_structure()

func _on_clear_action(_v) -> void:
	_clear_untranslated()

func _hot_reload() -> void:
	_patched_fonts.clear()
	_patched_themes.clear()
	_checked_font_nodes.clear()
	_patched_scripts.clear()
	_tr_cache.clear()
	_catalog_dumped = false
	_uiguide_sample_dumped = false
	_text_tables_dumped = false
	_uiguide_controls_sample_dumped = false
	_tutorial_dumped = false
	_dossier_scripts_dumped = false
	_dossier_squad_dumped = false
	_dossier_roll_dumped = false
	_dossier_card_dumped = false
	_dossier_dump_cache.clear()
	_init_cjk_font()
	_patch_global_fonts()
	_load_translations()
	_prune_translated_from_untranslated()
	_retranslate_from_originals()
	_flush_untranslated_if_dirty()
	_queue_redraw_ui()
	_api.log_info("已熱重載繁體中文翻譯：詞條 %d 筆，樣板 %d 條。" % [_dict_exact.size(), _patterns.size()])

func _retranslate_from_originals() -> void:
	_restore_all_nodes()
	if bool(_api.get_setting("enabled", true)):
		_scan_entire_tree(false)

func _scan_and_flush_now() -> void:
	var active := bool(_api.get_setting("enabled", true))
	_scan_entire_tree(not active)
	_flush_untranslated_if_dirty()
	_api.log_info("已完成掃描並匯出未翻譯文本，目前待翻譯項目共 %d 筆。" % _untranslated.size())

func _clear_untranslated() -> void:
	_untranslated.clear()
	_untranslated_ctx.clear()
	_untranslated_dirty = true
	_flush_untranslated_if_dirty()
	_api.log_info("已清空未翻譯採集紀錄。")

# ---------------------------------------------------------------------------
# 正規表達式初始化
# ---------------------------------------------------------------------------

func _compile_helper_regexes() -> void:
	_rx_has_latin = RegEx.new()
	_rx_has_latin.compile("[A-Za-z]")

	_rx_has_cjk = RegEx.new()
	_rx_has_cjk.compile("[\\x{4e00}-\\x{9fff}]")

	_rx_bbcode_tag = RegEx.new()
	_rx_bbcode_tag.compile("\\[[^\\]]+\\]")

	_rx_path_or_log = RegEx.new()
	_rx_path_or_log.compile("^(?:res://|user://|[A-Za-z]:[/\\\\]|\\[\\d{2}:\\d{2}:\\d{2}\\])")

	_rx_fps_only = RegEx.new()
	_rx_fps_only.compile("^(?i)\\d+\\s*fps$")

	_rx_ver_only = RegEx.new()
	_rx_ver_only.compile("^(?i)v\\d+(?:\\.\\d+)+$")

	_rx_hc_code = RegEx.new()
	_rx_hc_code.compile("^HC\\d+$")

# ---------------------------------------------------------------------------
# 字型後備（CJK Font Fallback）
# ---------------------------------------------------------------------------

func _init_cjk_font() -> void:
	if _cjk_font == null:
		_cjk_font = FontVariation.new()

	var preset: String = str(_api.get_setting("font_preset", FONT_PRESET_AUTO))
	var weight_choice: String = str(_api.get_setting("font_weight", WEIGHT_BOLD))
	var extra_embolden: float = float(_api.get_setting("font_embolden", 0.0))

	var weight: int = 700
	var preset_embolden: float = 0.0
	if weight_choice == WEIGHT_NORMAL:
		weight = 400
		preset_embolden = 0.0
	elif weight_choice == WEIGHT_SEMIBOLD:
		weight = 400
		preset_embolden = 0.25
	elif weight_choice == WEIGHT_BOLD:
		weight = 700
		preset_embolden = 0.0
	elif weight_choice == WEIGHT_EXTRABOLD:
		weight = 700
		preset_embolden = 0.25

	var total_embolden: float = clampf(preset_embolden + extra_embolden, 0.0, 0.8)
	var base_f: Font = null
	var source_desc := ""

	if preset == FONT_PRESET_AUTO:
		var custom_path := _find_first_custom_font()
		if custom_path != "":
			var ff := FontFile.new()
			var err := ff.load_dynamic_font(custom_path)
			if err == OK:
				base_f = ff
				source_desc = "自訂字型：" + custom_path.get_file()
			else:
				_api.log_warn("自訂字型載入失敗（錯誤碼 %d），改用系統字型：%s" % [err, custom_path])

	if base_f == null:
		var names := PackedStringArray([
			"Microsoft JhengHei UI",
			"Microsoft JhengHei",
			"Noto Sans TC",
			"PingFang TC",
			"PMingLiU",
			"MingLiU",
		])
		if preset == FONT_PRESET_JHENGHEI_UI:
			names = PackedStringArray(["Microsoft JhengHei UI", "Microsoft JhengHei", "PMingLiU"])
			source_desc = "微軟正黑體 UI"
		elif preset == FONT_PRESET_JHENGHEI:
			names = PackedStringArray(["Microsoft JhengHei", "Microsoft JhengHei UI", "PMingLiU"])
			source_desc = "微軟正黑體"
		elif preset == FONT_PRESET_NOTO:
			names = PackedStringArray(["Noto Sans TC", "Noto Sans CJK TC", "Source Han Sans TC", "Microsoft JhengHei UI"])
			source_desc = "思源黑體"
		elif preset == FONT_PRESET_TAIPEI:
			names = PackedStringArray(["Taipei Sans TC Beta", "Taipei Sans TC", "GenYoGothic TW", "GenSenRounded TW", "Noto Sans TC", "Microsoft JhengHei UI"])
			source_desc = "台北黑體 / 源樣黑體"
		elif preset == FONT_PRESET_YAHEI:
			names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Microsoft JhengHei UI"])
			source_desc = "微軟雅黑 UI"
		elif preset == FONT_PRESET_PMINGLIU:
			names = PackedStringArray(["PMingLiU", "MingLiU", "Microsoft JhengHei UI"])
			source_desc = "新細明體"
		elif preset == FONT_PRESET_KAI:
			names = PackedStringArray(["DFKai-SB", "BiauKai", "Microsoft JhengHei UI"])
			source_desc = "標楷體"
		else:
			source_desc = "微軟正黑體（預設）"

		var sf := SystemFont.new()
		sf.font_names = names
		sf.font_weight = weight
		sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		base_f = sf

	_cjk_font.base_font = base_f
	_cjk_font.variation_embolden = total_embolden
	_cjk_font.emit_changed()
	_api.log_info("已套用繁體中文字型：%s（字重 %d，描粗 %.2f）" % [source_desc, weight, total_embolden])

func _queue_redraw_ui() -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	_queue_redraw_walk(tree.root)

func _queue_redraw_walk(node: Node) -> void:
	if not is_instance_valid(node):
		return
	if node is CanvasItem:
		var ci := node as CanvasItem
		if ci.is_visible_in_tree():
			ci.queue_redraw()
	for child in node.get_children():
		_queue_redraw_walk(child)

func _find_first_custom_font() -> String:
	var dir_path: String = _api.resolve_path(FONTS_DIR)
	if not DirAccess.dir_exists_absolute(dir_path):
		return ""
	var d := DirAccess.open(dir_path)
	if d == null:
		return ""
	var files: Array[String] = []
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if not d.current_is_dir():
			var ext := entry.get_extension().to_lower()
			if ext in ["ttf", "otf", "ttc"]:
				files.append(entry)
		entry = d.get_next()
	d.list_dir_end()
	files.sort()
	if files.is_empty():
		return ""
	return dir_path.path_join(files[0])

func _patch_global_fonts() -> void:
	if _cjk_font == null:
		return
	if ThemeDB.fallback_font != null:
		_patch_font_resource(ThemeDB.fallback_font)
	var def_theme: Theme = ThemeDB.get_default_theme()
	if def_theme != null:
		_patch_theme_fonts(def_theme)
	var proj_theme: Theme = ThemeDB.get_project_theme()
	if proj_theme != null:
		_patch_theme_fonts(proj_theme)

func _patch_theme_fonts(t: Theme) -> void:
	if t == null or not is_instance_valid(t):
		return
	var tid := t.get_instance_id()
	if _patched_themes.has(tid):
		return
	_patched_themes[tid] = true

	if t.default_font != null:
		_patch_font_resource(t.default_font)
	for type_name in t.get_font_type_list():
		for font_name in t.get_font_list(type_name):
			var f := t.get_font(font_name, type_name)
			if f != null:
				_patch_font_resource(f)

func _patch_font_resource(font: Font, depth: int = 0) -> void:
	if font == null or _cjk_font == null or font == _cjk_font or depth > 4:
		return
	var fid := font.get_instance_id()
	if _patched_fonts.has(fid):
		return
	_patched_fonts[fid] = true

	if font is FontVariation:
		var fv := font as FontVariation
		if fv.base_font != null:
			_patch_font_resource(fv.base_font, depth + 1)
		if fv.base_font == null or not fv.fallbacks.is_empty():
			var next_fb: Array[Font] = []
			for fb in fv.fallbacks:
				if fb != null:
					next_fb.append(fb)
			if not (_cjk_font in next_fb):
				next_fb.append(_cjk_font)
				fv.fallbacks = next_fb
	elif font is FontFile or font is SystemFont:
		var raw_fb = font.get("fallbacks")
		var existing: Array = raw_fb if raw_fb is Array else []
		var next_fb: Array[Font] = []
		for fb in existing:
			if fb is Font:
				next_fb.append(fb)
		if not (_cjk_font in next_fb):
			next_fb.append(_cjk_font)
			font.set("fallbacks", next_fb)

func _patch_control_fonts(node: Node) -> void:
	if _cjk_font == null or node == null or not is_instance_valid(node):
		return
	if not (node is CanvasItem or node is CanvasLayer or node is Window):
		return
	var nid := node.get_instance_id()
	if _checked_font_nodes.has(nid):
		return
	_checked_font_nodes[nid] = true

	if node is Control:
		var ctrl := node as Control
		if ctrl.theme != null:
			_patch_theme_fonts(ctrl.theme)
		var f := ctrl.get_theme_font("font")
		if f != null:
			_patch_font_resource(f)
		if ctrl is RichTextLabel:
			for k in ["normal_font", "bold_font", "italics_font", "bold_italics_font", "mono_font"]:
				var rf := ctrl.get_theme_font(k)
				if rf != null:
					_patch_font_resource(rf)
	elif node is Window:
		var win := node as Window
		if win.theme != null:
			_patch_theme_fonts(win.theme)
		var tf := win.get_theme_font("title_font")
		if tf != null:
			_patch_font_resource(tf)

	if node.get_script() != null:
		_patch_script_fonts(node.get_script(), 0)
		if _api.has_prop(node, "_font"):
			var custom_f = node.get("_font")
			if custom_f is Font:
				_patch_font_resource(custom_f)
		if node.has_method("_right_font"):
			var right_f = node.call("_right_font")
			if right_f is Font:
				_patch_font_resource(right_f)
		if _api.has_prop(node, "_look"):
			var lk: Variant = node.get("_look")
			if lk is Object:
				_patch_object_fonts(lk as Object)
		if _api.has_prop(node, "look"):
			var lk2: Variant = node.get("look")
			if lk2 is Object:
				_patch_object_fonts(lk2 as Object)

func _patch_object_fonts(obj: Object) -> void:
	if obj == null or _cjk_font == null or not is_instance_valid(obj):
		return
	var oid := obj.get_instance_id()
	if _checked_font_nodes.has(oid):
		return
	_checked_font_nodes[oid] = true

	for p in obj.get_property_list():
		var pn := str(p.get("name", ""))
		if pn == "" or pn.ends_with(".gd") or pn.ends_with(".gdc"):
			continue
		var v: Variant = obj.get(pn)
		if v is Font:
			_patch_font_resource(v as Font)
		elif v is Dictionary:
			var d := v as Dictionary
			for dv in d.values():
				if dv is Font:
					_patch_font_resource(dv as Font)

func _patch_script_fonts(scr: Script, depth: int = 0) -> void:
	if scr == null or _cjk_font == null or depth > 3:
		return
	var sid: int = scr.get_instance_id()
	if _patched_scripts.has(sid):
		return
	_patched_scripts[sid] = true

	var cmap: Dictionary = scr.get_script_constant_map()
	for k in cmap.keys():
		var v: Variant = cmap[k]
		if v is Font:
			_patch_font_resource(v as Font)
		elif v is Script:
			_patch_script_fonts(v as Script, depth + 1)
		elif v is Dictionary:
			var cd: Dictionary = v as Dictionary
			for dv in cd.values():
				if dv is Font:
					_patch_font_resource(dv as Font)

# ---------------------------------------------------------------------------
# 字典與樣板載入
# ---------------------------------------------------------------------------

func _load_translations() -> void:
	_dict_exact.clear()
	_dict_lower.clear()
	_patterns.clear()

	var raw_dict = _api.load_json(TRANSLATIONS_FILE, {})
	if raw_dict is Dictionary:
		for k in raw_dict.keys():
			var key_s := str(k).strip_edges()
			var val_s := str(raw_dict[k])
			if key_s != "" and val_s != "":
				_dict_exact[key_s] = val_s
				var kl := key_s.to_lower()
				if not _dict_lower.has(kl):
					_dict_lower[kl] = val_s

	var raw_pats = _api.load_json(PATTERNS_FILE, [])
	if raw_pats is Array:
		for entry in raw_pats:
			if not (entry is Dictionary):
				continue
			var pat_s := str(entry.get("pattern", ""))
			var rep_s := str(entry.get("replace", ""))
			if pat_s == "":
				continue
			var rx := RegEx.new()
			if rx.compile(pat_s) == OK:
				_patterns.append({ "rx": rx, "replace": rep_s })
			else:
				_api.log_warn("樣板正規表達式編譯失敗：" + pat_s)

func _load_existing_untranslated() -> void:
	var existing = _api.load_json(UNTRANSLATED_FILE, {})
	if existing is Dictionary:
		for k in existing.keys():
			var ks := str(k)
			if not _dict_exact.has(ks) and not _dict_lower.has(ks.to_lower()):
				_untranslated[ks] = str(existing[k])

	var ctx = _api.load_json(UNTRANSLATED_CTX_FILE, {})
	if ctx is Dictionary:
		for k in ctx.keys():
			var ks := str(k)
			if _untranslated.has(ks) and ctx[k] is Dictionary:
				_untranslated_ctx[ks] = ctx[k]

	_prune_translated_from_untranslated()

func _prune_translated_from_untranslated() -> void:
	var to_remove: Array = []
	for k in _untranslated.keys():
		var ks := str(k)
		if _translate_text(ks) != ks or (_rx_fps_only != null and _rx_fps_only.search(ks) != null) or (_rx_ver_only != null and _rx_ver_only.search(ks) != null) or (_rx_hc_code != null and _rx_hc_code.search(ks) != null):
			to_remove.append(k)
	for k in to_remove:
		_untranslated.erase(k)
		_untranslated_ctx.erase(k)
	if not to_remove.is_empty():
		_untranslated_dirty = true

# ---------------------------------------------------------------------------
# 翻譯邏輯
# ---------------------------------------------------------------------------

func _split_ws(s: String) -> Array:
	var n := s.length()
	var start := 0
	while start < n and s[start] in [" ", "\t", "\r", "\n"]:
		start += 1
	var end := n
	while end > start and s[end - 1] in [" ", "\t", "\r", "\n"]:
		end -= 1
	return [s.substr(0, start), s.substr(start, end - start), s.substr(end)]

func _translate_single_segment(core: String) -> String:
	if core == "":
		return core
	if _dict_exact.has(core):
		return _dict_exact[core]
	var low := core.to_lower()
	if _dict_lower.has(low):
		return _dict_lower[low]
	for p in _patterns:
		var rx: RegEx = p["rx"]
		var m := rx.search(core)
		if m != null:
			var rep: String = str(p["replace"])
			var out: String = rx.sub(core, rep, false)
			if out != core:
				return out
	return core

func _translate_bbcode_line(line: String) -> String:
	var matches := _rx_bbcode_tag.search_all(line)
	if matches.is_empty():
		var parts := _split_ws(line)
		var tr_seg: String = _translate_single_segment(str(parts[1]))
		return str(parts[0]) + tr_seg + str(parts[2])

	var out := ""
	var cursor := 0
	for m in matches:
		var seg := line.substr(cursor, m.get_start() - cursor)
		if seg != "":
			var parts := _split_ws(seg)
			var tr_seg: String = _translate_single_segment(str(parts[1]))
			out += str(parts[0]) + tr_seg + str(parts[2])
		out += m.get_string()
		cursor = m.get_end()
	if cursor < line.length():
		var tail := line.substr(cursor)
		var parts := _split_ws(tail)
		var tr_seg: String = _translate_single_segment(str(parts[1]))
		out += str(parts[0]) + tr_seg + str(parts[2])
	return out

func _translate_text(raw: String) -> String:
	if raw == "":
		return raw
	if _tr_cache.has(raw):
		return str(_tr_cache[raw])

	var res := raw
	var parts := _split_ws(raw)
	var core: String = str(parts[1])
	if core != "":
		var direct := _translate_single_segment(core)
		if direct != core:
			res = str(parts[0]) + direct + str(parts[2])
		elif bool(_api.get_setting("translate_bbcode_lines", true)) and ("\n" in raw or ("[" in raw and "]" in raw)):
			var lines := raw.split("\n", true)
			var out_lines := PackedStringArray()
			var changed := false
			for line in lines:
				var tr_line := _translate_bbcode_line(line)
				if tr_line != line:
					changed = true
				out_lines.append(tr_line)
			if changed:
				res = "\n".join(out_lines)

	if _tr_cache.size() > 4000:
		_tr_cache.clear()
	_tr_cache[raw] = res
	return res

# ---------------------------------------------------------------------------
# 節點掃描、文字套用與還原
# ---------------------------------------------------------------------------

func _on_node_added(node: Node) -> void:
	if node != null and is_instance_valid(node):
		_pending_nodes.append(node)

func _on_frame_pre_draw() -> void:
	_refresh_hot_nodes()

func _refresh_hot_nodes() -> void:
	if _api == null or not bool(_api.get_setting("enabled", true)):
		return
	if _hot_nodes.is_empty():
		return
	var stale: Array = []
	for nid in _hot_nodes.keys():
		var entry: Dictionary = _hot_nodes[nid]
		var n: Node = entry.get("node")
		if n == null or not is_instance_valid(n):
			stale.append(nid)
			continue
		if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
			continue
		var skip_dump: bool = bool(entry.get("skip_dump", false))
		_process_single_node(n, false, false, skip_dump)
	for nid in stale:
		_hot_nodes.erase(nid)

func _is_under_defiladese(node: Node) -> bool:
	if _se_node == null or not is_instance_valid(node):
		return false
	return node == _se_node or _se_node.is_ancestor_of(node)

func _is_dump_excluded(node: Node) -> bool:
	var cur: Node = node
	while cur != null:
		if str(cur.name) in EXCLUDED_DUMP_NODES:
			return true
		cur = cur.get_parent()
	return false

func _scan_entire_tree(dump_only: bool) -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	_walk_tree(tree.root, dump_only, false, false)

func _walk_tree(node: Node, dump_only: bool, inside_se: bool = false, skip_dump: bool = false) -> void:
	if not is_instance_valid(node):
		return
	if node.name == &"FX":
		return
	var next_inside_se := inside_se or (_se_node != null and node == _se_node)
	var next_skip_dump := skip_dump or (str(node.name) in EXCLUDED_DUMP_NODES)
	_process_single_node(node, dump_only, next_inside_se, next_skip_dump)
	for child in node.get_children():
		_walk_tree(child, dump_only, next_inside_se, next_skip_dump)

func _process_node_and_children(node: Node, dump_only: bool) -> void:
	var inside_se := _is_under_defiladese(node)
	var skip_dump := _is_dump_excluded(node)
	_walk_tree(node, dump_only, inside_se, skip_dump)

func _process_single_node(node: Node, dump_only: bool, inside_se: bool = false, skip_dump: bool = false) -> void:
	_patch_control_fonts(node)
	if inside_se:
		return

	if node is Label:
		var lbl := node as Label
		_apply_prop_translation(lbl, "text", lbl.text, func(v): lbl.text = v, dump_only, skip_dump)
	elif node is RichTextLabel:
		var rtl := node as RichTextLabel
		if rtl.text != "":
			_apply_prop_translation(rtl, "text", rtl.text, func(v): rtl.text = v, dump_only, skip_dump)
	elif node is OptionButton:
		var ob := node as OptionButton
		_process_indexed_items(ob, ob.item_count,
			func(i): return ob.get_item_text(i),
			func(i, v): ob.set_item_text(i, v),
			func(i): return ob.get_item_tooltip(i),
			func(i, v): ob.set_item_tooltip(i, v),
			dump_only, skip_dump)
	elif node is MenuButton:
		var mb := node as MenuButton
		_apply_prop_translation(mb, "text", mb.text, func(v): mb.text = v, dump_only, skip_dump)
		var popup := mb.get_popup()
		if popup != null:
			_process_single_node(popup, dump_only, inside_se, skip_dump)
	elif node is Button:
		var btn := node as Button
		_apply_prop_translation(btn, "text", btn.text, func(v): btn.text = v, dump_only, skip_dump)
	elif node is LinkButton:
		var lbtn := node as LinkButton
		_apply_prop_translation(lbtn, "text", lbtn.text, func(v): lbtn.text = v, dump_only, skip_dump)
	elif node is PopupMenu:
		var pm := node as PopupMenu
		_process_indexed_items(pm, pm.item_count,
			func(i): return pm.get_item_text(i),
			func(i, v): pm.set_item_text(i, v),
			func(i): return pm.get_item_tooltip(i),
			func(i, v): pm.set_item_tooltip(i, v),
			dump_only, skip_dump)
	elif node is TabBar:
		var tb := node as TabBar
		_process_indexed_items(tb, tb.tab_count,
			func(i): return tb.get_tab_title(i),
			func(i, v): tb.set_tab_title(i, v),
			func(i): return tb.get_tab_tooltip(i),
			func(i, v): tb.set_tab_tooltip(i, v),
			dump_only, skip_dump)
	elif node is TabContainer:
		var tc := node as TabContainer
		_process_indexed_items(tc, tc.get_tab_count(),
			func(i): return tc.get_tab_title(i),
			func(i, v): tc.set_tab_title(i, v),
			func(i): return tc.get_tab_tooltip(i),
			func(i, v): tc.set_tab_tooltip(i, v),
			dump_only, skip_dump)
	elif node is ItemList:
		var il := node as ItemList
		_process_indexed_items(il, il.item_count,
			func(i): return il.get_item_text(i),
			func(i, v): il.set_item_text(i, v),
			func(i): return il.get_item_tooltip(i),
			func(i, v): il.set_item_tooltip(i, v),
			dump_only, skip_dump)
	elif node is LineEdit:
		var le := node as LineEdit
		_apply_prop_translation(le, "placeholder_text", le.placeholder_text, func(v): le.placeholder_text = v, dump_only, skip_dump)
	elif node is TextEdit:
		var te := node as TextEdit
		_apply_prop_translation(te, "placeholder_text", te.placeholder_text, func(v): te.placeholder_text = v, dump_only, skip_dump)

	if node is Control:
		var ctrl := node as Control
		if ctrl.tooltip_text != "":
			_apply_prop_translation(ctrl, "tooltip_text", ctrl.tooltip_text, func(v): ctrl.tooltip_text = v, dump_only, skip_dump)

	_process_custom_game_node(node, dump_only, skip_dump)

func _process_custom_game_node(node: Node, dump_only: bool, skip_dump: bool) -> void:
	if node is Button and node.has_method("_paint_face") and _api.has_prop(node, "label"):
		_process_production_card(node, dump_only, skip_dump)
		return
	if node.name == &"Stock" and node.has_method("set_stock"):
		_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
		_patch_object_fonts(node)
		var lk_s: Variant = node.get("look")
		if lk_s is Object:
			_patch_object_fonts(lk_s as Object)
		var st_changed := false
		for prop in ["income", "net_all", "net_words"]:
			var cur: Variant = node.get(prop)
			if cur is String and str(cur) != "":
				if _apply_prop_translation(node, prop, str(cur), func(v): node.set(prop, v), dump_only, skip_dump):
					st_changed = true
		if st_changed and node is CanvasItem:
			var ci := node as CanvasItem
			ci.queue_redraw()
		return

	var scr: Script = node.get_script()
	if scr == null:
		return
	var sp := scr.resource_path
	if "town_banner.gd" in sp:
		_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
		_patch_control_fonts(node)
		_patch_object_fonts(node)
		_sync_single_dossier_overlay(node, "_ZhTwTownOverlay", _draw_town_banner_overlay, dump_only, false)
	elif "radio_chip.gd" in sp:
		_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
		var changed := false
		for prop in ["net", "said"]:
			var cur = node.get(prop)
			if cur is String and cur != "":
				if _apply_prop_translation(node, prop, cur, func(v): node.set(prop, v), dump_only, skip_dump):
					changed = true
		if changed and node is CanvasItem:
			var ci := node as CanvasItem
			ci.queue_redraw()
	elif "rts_sidebar.gd" in sp:
		_process_rts_sidebar(node, dump_only, skip_dump)
	elif "ui_guide.gd" in sp:
		_process_ui_guide(node, dump_only, skip_dump)
	elif "hover_plate.gd" in sp:
		_process_hover_plate(node, dump_only, skip_dump)
	elif "hq_caption.gd" in sp:
		_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
		var hq_changed := false
		for prop in ["words", "line", "_shown"]:
			var cur: Variant = node.get(prop)
			if cur is String and str(cur) != "":
				if _apply_prop_translation(node, prop, str(cur), func(v): node.set(prop, v), dump_only, skip_dump):
					hq_changed = true
		if hq_changed and node is CanvasItem:
			var ci := node as CanvasItem
			ci.queue_redraw()
	elif "high_command_alerts.gd" in sp:
		_process_high_command_alerts(node, dump_only, skip_dump)
	elif "report_guide.gd" in sp:
		_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
		_apply_report_guide_visibility(node, bool(_api.get_setting("hide_bug_report_guide", true)))
	elif "coach.gd" in sp:
		_process_coach(node, dump_only, skip_dump)
	elif "dossier.gd" in sp:
		_process_dossier(node, dump_only, skip_dump)
	elif "trench_bar.gd" in sp:
		_process_trench_bar(node, dump_only, skip_dump)
	elif "first_battle.gd" in sp:
		if not _tutorial_dumped:
			_dump_tutorial_texts(node)

func _apply_report_guide_visibility(node: Node, hide_on: bool) -> void:
	if node == null or not is_instance_valid(node):
		return
	if hide_on:
		if str(node.get("mode")) == "first" and node.has_method("put_away"):
			node.call("put_away")
		if node is CanvasLayer:
			var cl := node as CanvasLayer
			if cl.visible:
				cl.visible = false
		var card_v: Variant = node.get("card")
		if card_v is CanvasItem and is_instance_valid(card_v):
			var ci := card_v as CanvasItem
			if ci.visible:
				ci.visible = false
		node.set_meta("_zh_tw_hidden_guide", true)
	else:
		if node.has_meta("_zh_tw_hidden_guide"):
			if node is CanvasLayer:
				var cl := node as CanvasLayer
				cl.visible = true
			var card_v: Variant = node.get("card")
			if card_v is CanvasItem and is_instance_valid(card_v):
				var ci := card_v as CanvasItem
				ci.visible = true
			node.remove_meta("_zh_tw_hidden_guide")

func _apply_bug_report_guide_visibility_all() -> void:
	if _api == null:
		return
	var hide_on := bool(_api.get_setting("hide_bug_report_guide", true))
	var found: Array = _api.find_nodes_by_script("report_guide.gd")
	for n in found:
		if n is Node and is_instance_valid(n):
			_apply_report_guide_visibility(n as Node, hide_on)

func _process_rts_sidebar(node: Node, dump_only: bool, skip_dump: bool) -> void:
	_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
	var lk: Variant = node.get("_look")
	if lk is Object:
		_patch_object_fonts(lk as Object)

	var items_v: Variant = node.get("_items")
	if items_v is Array:
		var items := items_v as Array
		if not _catalog_dumped and items.size() > 0:
			_catalog_dumped = true
			var cat_rows: Array = []
			for it in items:
				if it is Dictionary:
					var idict := it as Dictionary
					cat_rows.append({
						"tool": idict.get("tool", -1),
						"cat": idict.get("cat", -1),
						"cost": idict.get("cost", 0),
						"name": str(idict.get("name", "")),
						"note": str(idict.get("note", "")),
						"why": str(idict.get("why", "")),
						"roll": str(idict.get("roll", "")),
					})
			_save_sorted_json(RTS_CATALOG_DUMP_FILE, {
				"dumped_at": Time.get_datetime_string_from_system(),
				"count": cat_rows.size(),
				"items": cat_rows,
			})
			_api.log_info("已匯出完整生產選單目錄（共 %d 項）至：%s" % [cat_rows.size(), _api.resolve_path(RTS_CATALOG_DUMP_FILE)])

		for it in items:
			if it is Dictionary:
				var idict := it as Dictionary
				for k in ["name", "note", "why", "roll"]:
					if idict.has(k) and idict[k] is String:
						var cur: String = str(idict[k])
						if cur != "" and _rx_has_cjk.search(cur) == null:
							if dump_only:
								_record_untranslated(cur, node, skip_dump)
							else:
								var tr_s := _translate_text(cur)
								if tr_s != cur:
									idict[k] = tr_s
								else:
									_record_untranslated(cur, node, skip_dump)

	var cards_v: Variant = node.get("_cards")
	if cards_v is Dictionary:
		var cards := cards_v as Dictionary
		for cv in cards.values():
			if cv is Node and is_instance_valid(cv):
				_process_production_card(cv as Node, dump_only, skip_dump)

	var tabs_v: Variant = node.get("_tab_buttons")
	if tabs_v is Dictionary:
		var tabs := tabs_v as Dictionary
		for tv in tabs.values():
			if tv is Button and is_instance_valid(tv):
				var btn := tv as Button
				if btn.text != "":
					if _apply_prop_translation(btn, "text", btn.text, func(v): btn.set("text", v), dump_only, skip_dump):
						btn.queue_redraw()
						for c in btn.get_children():
							if c is CanvasItem:
								var cci := c as CanvasItem
								cci.queue_redraw()

func _process_production_card(node: Node, dump_only: bool, skip_dump: bool) -> void:
	_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
	var lk: Variant = node.get("_look")
	if lk is Object:
		_patch_object_fonts(lk as Object)

	var changed := false
	for prop in ["label", "why", "roll", "men_line", "current_words"]:
		var cur: Variant = node.get(prop)
		if cur is String and str(cur) != "":
			if _apply_prop_translation(node, prop, str(cur), func(v): node.set(prop, v), dump_only, skip_dump):
				changed = true

	if changed:
		var face_v: Variant = node.get("_face")
		if face_v is CanvasItem and is_instance_valid(face_v):
			var fci := face_v as CanvasItem
			fci.queue_redraw()
		if node is CanvasItem:
			var nci := node as CanvasItem
			nci.queue_redraw()

func _process_ui_guide(node: Node, dump_only: bool, skip_dump: bool) -> void:
	_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
	_patch_object_fonts(node)
	var card_v: Variant = node.get("_card")
	if card_v is Node and is_instance_valid(card_v):
		_patch_control_fonts(card_v as Node)
	if not _text_tables_dumped:
		_text_tables_dumped = true
		_dump_ui_text_tables(node)

	var lay_v: Variant = node.get("_layout")
	if lay_v is Dictionary:
		var lay := lay_v as Dictionary
		if not lay.is_empty():
			var card_key_s: String = str(node.get("_card_key"))
			var is_controls_layout: bool = (not lay.has("say")) or ("controls" in card_key_s.to_lower())
			if is_controls_layout and not _uiguide_controls_sample_dumped:
				_uiguide_controls_sample_dumped = true
				var ctrl_payload: Dictionary = {
					"card_key": card_key_s,
					"layout": _serialize_text_value(lay, 0),
				}
				_save_sorted_json(UIGUIDE_CONTROLS_SAMPLE_FILE, ctrl_payload)
				_api.log_info("已匯出操作說明表結構範例至：" + _api.resolve_path(UIGUIDE_CONTROLS_SAMPLE_FILE))
			elif not is_controls_layout and not _uiguide_sample_dumped:
				_uiguide_sample_dumped = true
				var sample_payload := {
					"card_key": card_key_s,
					"layout": _serialize_sample(lay, 0, {}),
				}
				_save_sorted_json(UIGUIDE_LAYOUT_SAMPLE_FILE, sample_payload)
				_api.log_info("已匯出懸浮說明卡片結構範例至：" + _api.resolve_path(UIGUIDE_LAYOUT_SAMPLE_FILE))

			var old_say_n: int = (lay["say"] as PackedStringArray).size() if (lay.has("say") and lay["say"] is PackedStringArray) else 0
			var old_note_n: int = (lay["note"] as PackedStringArray).size() if (lay.has("note") and lay["note"] is PackedStringArray) else 0
			var row_wrap: int = 34 if is_controls_layout else 24
			var lay_changed: bool = _translate_dynamic_dict(lay, node, dump_only, skip_dump, 0, row_wrap)
			if not is_controls_layout and lay_changed:
				var new_say_n: int = (lay["say"] as PackedStringArray).size() if (lay.has("say") and lay["say"] is PackedStringArray) else old_say_n
				var new_note_n: int = (lay["note"] as PackedStringArray).size() if (lay.has("note") and lay["note"] is PackedStringArray) else old_note_n
				var extra_lines: int = maxi(0, new_say_n - old_say_n) + maxi(0, new_note_n - old_note_n)
				if extra_lines > 0 and lay.has("size") and lay["size"] is Vector2:
					var old_sz: Vector2 = lay["size"]
					lay["size"] = Vector2(old_sz.x, old_sz.y + float(extra_lines) * 18.0)
			if lay_changed and card_v is CanvasItem and is_instance_valid(card_v):
				var cci := card_v as CanvasItem
				cci.queue_redraw()

func _process_hover_plate(node: Node, dump_only: bool, skip_dump: bool) -> void:
	_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
	_patch_object_fonts(node)
	var pnl_v: Variant = node.get("_panel")
	if pnl_v is Node and is_instance_valid(pnl_v):
		_patch_control_fonts(pnl_v as Node)

	var changed := false
	for prop in ["title", "tag"]:
		var cur: Variant = node.get(prop)
		if cur is String and str(cur) != "":
			if _apply_prop_translation(node, prop, str(cur), func(v): node.set(prop, v), dump_only, skip_dump):
				changed = true

	var rows_v: Variant = node.get("rows")
	if rows_v is Array:
		var rows := rows_v as Array
		if not rows.is_empty():
			if _translate_dynamic_array(rows, node, dump_only, skip_dump, 0):
				changed = true

	if changed and pnl_v is CanvasItem and is_instance_valid(pnl_v):
		var pci := pnl_v as CanvasItem
		pci.queue_redraw()

func _process_high_command_alerts(node: Node, dump_only: bool, skip_dump: bool) -> void:
	_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
	_patch_object_fonts(node)
	if node.has_method("_look"):
		var lk_v: Variant = node.call("_look")
		if lk_v is Object:
			_patch_object_fonts(lk_v as Object)

	var plates_v: Variant = node.get("_plates")
	if not (plates_v is Dictionary):
		return
	var plates_d: Dictionary = plates_v as Dictionary
	for pv in plates_d.values():
		if not (pv is Node):
			continue
		var plate: Node = pv as Node
		if not is_instance_valid(plate):
			continue
		_patch_control_fonts(plate)
		var p_changed: bool = false
		for prop in ["title", "sub"]:
			var cur: Variant = plate.get(prop)
			if cur is String and str(cur) != "":
				if _apply_prop_translation(plate, prop, str(cur), func(v): plate.set(prop, v), dump_only, skip_dump):
					p_changed = true
		var ev: Variant = plate.get("e")
		if ev is Dictionary:
			var ed: Dictionary = ev as Dictionary
			for ek in ["title", "sub"]:
				if ed.has(ek) and ed[ek] is String:
					var es: String = str(ed[ek])
					if es != "" and _rx_has_cjk.search(es) == null:
						if dump_only:
							_record_untranslated(es, plate, skip_dump)
						else:
							var tr_e: String = _translate_text(es)
							if tr_e != es:
								ed[ek] = tr_e
								p_changed = true
							else:
								_record_untranslated(es, plate, skip_dump)
		if p_changed and plate is CanvasItem:
			var p_ci: CanvasItem = plate as CanvasItem
			p_ci.queue_redraw()

func _process_coach(node: Node, dump_only: bool, skip_dump: bool) -> void:
	_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
	_patch_object_fonts(node)
	for prop in ["_card", "_cap", "_end", "_front", "_world"]:
		var cv: Variant = node.get(prop)
		if cv is Node and is_instance_valid(cv):
			_patch_control_fonts(cv as Node)
	if node.has_method("_cap_font"):
		var cf: Variant = node.call("_cap_font")
		if cf is Font:
			_patch_font_resource(cf as Font)

	if not _tutorial_dumped:
		_dump_tutorial_texts(node)

	var changed: bool = false
	var card_v: Variant = node.get("card")
	if card_v is Dictionary:
		var card_d: Dictionary = card_v as Dictionary
		if card_d.has("line") and card_d["line"] is String:
			var cur_line: String = str(card_d["line"])
			if cur_line != "" and _rx_has_cjk.search(cur_line) == null:
				if dump_only:
					_record_untranslated(cur_line, node, skip_dump)
				else:
					var tr_line: String = _translate_text(cur_line)
					if tr_line != cur_line:
						card_d["line"] = tr_line
						changed = true
					else:
						_record_untranslated(cur_line, node, skip_dump)
		if card_d.has("ticks") and card_d["ticks"] is Array:
			var ticks_arr: Array = card_d["ticks"] as Array
			if not ticks_arr.is_empty():
				if _translate_dynamic_array(ticks_arr, node, dump_only, skip_dump, 0, 24, false, 24):
					changed = true

	var card_lay_v: Variant = node.get("_card_lay")
	if card_lay_v is Dictionary:
		var card_lay: Dictionary = card_lay_v as Dictionary
		if not card_lay.is_empty():
			var old_lines_n: int = 0
			var lines_v: Variant = card_lay.get("lines")
			if lines_v is Array:
				old_lines_n = (lines_v as Array).size()
				if _translate_dynamic_array(lines_v as Array, node, dump_only, skip_dump, 0, 44, true, 44):
					changed = true
					var new_lines_n: int = (lines_v as Array).size()
					if new_lines_n > old_lines_n and card_lay.has("size") and card_lay["size"] is Vector2:
						var old_sz: Vector2 = card_lay["size"]
						card_lay["size"] = Vector2(old_sz.x, old_sz.y + float(new_lines_n - old_lines_n) * 26.0)
			elif lines_v is PackedStringArray:
				var l_psa: PackedStringArray = lines_v
				old_lines_n = l_psa.size()
				var arr_l: Array = []
				for s_item in l_psa:
					arr_l.append(s_item)
				if _translate_dynamic_array(arr_l, node, dump_only, skip_dump, 0, 44, true, 44):
					var new_psa: PackedStringArray = PackedStringArray()
					for wl in arr_l:
						new_psa.append(str(wl))
					card_lay["lines"] = new_psa
					changed = true
					if new_psa.size() > old_lines_n and card_lay.has("size") and card_lay["size"] is Vector2:
						var old_sz2: Vector2 = card_lay["size"]
						card_lay["size"] = Vector2(old_sz2.x, old_sz2.y + float(new_psa.size() - old_lines_n) * 26.0)

	var end_lay_v: Variant = node.get("_end_lay")
	if end_lay_v is Dictionary:
		var end_lay: Dictionary = end_lay_v as Dictionary
		if not end_lay.is_empty():
			if _translate_dynamic_dict(end_lay, node, dump_only, skip_dump, 0, 36):
				changed = true

	var flashes_v: Variant = node.get("_flashes")
	if flashes_v is Array:
		var flashes_arr: Array = flashes_v as Array
		if not flashes_arr.is_empty():
			if _translate_dynamic_array(flashes_arr, node, dump_only, skip_dump, 0, 36, false, 36):
				changed = true

	var items_v: Variant = node.get("items")
	if items_v is Array:
		var items_arr: Array = items_v as Array
		if not items_arr.is_empty():
			if _translate_dynamic_array(items_arr, node, dump_only, skip_dump, 0, 30, false, 30):
				changed = true

	if _translate_coach_captions(node, dump_only, skip_dump):
		changed = true

	_sync_coach_end_overlay(node, dump_only)

	if changed:
		for prop in ["_card", "_cap", "_end", "_front", "_world"]:
			var cv2: Variant = node.get(prop)
			if cv2 is CanvasItem and is_instance_valid(cv2):
				var ci2: CanvasItem = cv2 as CanvasItem
				ci2.queue_redraw()

func _translate_coach_captions(node: Node, dump_only: bool, skip_dump: bool) -> bool:
	var cw_v: Variant = node.get("cap_words")
	var cc_v: Variant = node.get("cap_chunks")
	if not (cw_v is Array) or not (cc_v is Array):
		return false
	var cap_words: Array = cw_v as Array
	var cap_chunks: Array = cc_v as Array
	if cap_words.is_empty() or cap_chunks.is_empty():
		return false

	var any_cjk: bool = false
	for wv in cap_words:
		if wv is Dictionary:
			var wd: Dictionary = wv as Dictionary
			var ws: String = str(wd.get("w", ""))
			if _rx_has_cjk.search(ws) != null:
				any_cjk = true
				break

	if any_cjk:
		var cap_lay_v: Variant = node.get("_cap_layout")
		if cap_lay_v is Dictionary:
			var cap_lay: Dictionary = cap_lay_v as Dictionary
			var lines_v: Variant = cap_lay.get("lines")
			if lines_v is Array and not (lines_v as Array).is_empty():
				var lay_has_cjk: bool = false
				for lv in (lines_v as Array):
					if lv is Dictionary:
						var lw_v: Variant = (lv as Dictionary).get("words")
						if lw_v is Array:
							for lwe in (lw_v as Array):
								if lwe is Dictionary and _rx_has_cjk.search(str((lwe as Dictionary).get("text", ""))) != null:
									lay_has_cjk = true
									break
					if lay_has_cjk:
						break
				if not lay_has_cjk:
					node.set("_cap_layout", {})
					return true
		return false

	var full_parts: PackedStringArray = PackedStringArray()
	var chunk_indices_list: Array = []
	var chunk_texts: Array[String] = []
	var chunk_weights: Array[int] = []
	for ch_v in cap_chunks:
		if not (ch_v is Array):
			continue
		var chunk: Array = ch_v as Array
		var word_indices: Array[int] = []
		var parts: PackedStringArray = PackedStringArray()
		for idx_v in chunk:
			var wi: int = int(idx_v)
			if wi < 0 or wi >= cap_words.size():
				continue
			var w_entry_v: Variant = cap_words[wi]
			if not (w_entry_v is Dictionary):
				continue
			var w_dict: Dictionary = w_entry_v as Dictionary
			word_indices.append(wi)
			var wt: String = str(w_dict.get("w", "")).strip_edges()
			if wt != "":
				parts.append(wt)
				full_parts.append(wt)
		if not word_indices.is_empty():
			chunk_indices_list.append(word_indices)
			chunk_texts.append(" ".join(parts).strip_edges())
			chunk_weights.append(maxi(1, parts.size()))

	if full_parts.is_empty() or chunk_indices_list.is_empty():
		return false

	var full_joined: String = " ".join(full_parts).strip_edges()
	if full_joined == "":
		return false
	if dump_only:
		_record_untranslated(full_joined, node, skip_dump)
		return false

	var full_tr: String = _translate_text(full_joined)
	if full_tr != full_joined:
		var split_parts: Array[String] = _split_cjk_into_parts(full_tr, chunk_weights)
		for ci in range(chunk_indices_list.size()):
			var w_idxs: Array = chunk_indices_list[ci]
			var seg_txt: String = split_parts[ci] if ci < split_parts.size() else ""
			_apply_cjk_text_to_chunk(cap_words, w_idxs, seg_txt)
		node.set("_cap_layout", {})
		return true

	var any_chunk_changed: bool = false
	for ci in range(chunk_indices_list.size()):
		var c_raw: String = chunk_texts[ci]
		if c_raw == "":
			continue
		var c_tr: String = _translate_text(c_raw)
		if c_tr != c_raw:
			var w_idxs: Array = chunk_indices_list[ci]
			_apply_cjk_text_to_chunk(cap_words, w_idxs, c_tr)
			any_chunk_changed = true
	if any_chunk_changed:
		node.set("_cap_layout", {})
		return true

	_record_untranslated(full_joined, node, skip_dump)
	return false

func _split_cjk_into_parts(text: String, weights: Array[int]) -> Array[String]:
	var n_parts: int = weights.size()
	var out: Array[String] = []
	if n_parts <= 0:
		return out
	if n_parts == 1:
		out.append(text.strip_edges())
		return out

	var total_w: int = 0
	for w in weights:
		total_w += maxi(1, w)
	if total_w <= 0:
		total_w = n_parts

	var total_len: int = text.length()
	var cursor: int = 0
	var acc_w: int = 0
	var punc: Array[String] = ["。", "？", "！", "，", "；", "：", ".", "?", "!", ","]
	for p_i in range(n_parts - 1):
		acc_w += maxi(1, weights[p_i])
		var target: int = clampi(int(round(float(total_len) * float(acc_w) / float(total_w))), cursor, total_len)
		var best_pos: int = target
		var best_dist: int = 999999
		var search_min: int = maxi(cursor + 1, target - 12)
		var search_max: int = mini(total_len - 1, target + 12)
		for pos in range(search_min, search_max + 1):
			var ch: String = text[pos - 1]
			if ch in punc:
				var dist: int = absi(pos - target)
				if dist < best_dist:
					best_dist = dist
					best_pos = pos
		out.append(text.substr(cursor, best_pos - cursor).strip_edges())
		cursor = best_pos
	out.append(text.substr(cursor).strip_edges())
	return out

func _apply_cjk_text_to_chunk(cap_words: Array, word_indices: Array, text: String) -> void:
	var n_slots: int = word_indices.size()
	if n_slots <= 0:
		return
	var clean: String = text.strip_edges()
	var tokens: Array[String] = []
	if clean != "":
		var cur: String = ""
		var punc: Array[String] = ["。", "？", "！", "，", "；", "：", "—", ".", "?", "!", ","]
		for i in range(clean.length()):
			var ch: String = clean[i]
			cur += ch
			if cur.length() >= 8 and (ch in punc or cur.length() >= 18):
				tokens.append(cur.strip_edges())
				cur = ""
		if cur.strip_edges() != "":
			tokens.append(cur.strip_edges())
		if tokens.size() > n_slots:
			while tokens.size() > n_slots and tokens.size() >= 2:
				var last_tok: String = tokens.pop_back()
				tokens[tokens.size() - 1] = tokens[tokens.size() - 1] + last_tok

	for i in range(n_slots):
		var wi: int = int(word_indices[i])
		var wd_v: Variant = cap_words[wi]
		if wd_v is Dictionary:
			var wd: Dictionary = wd_v as Dictionary
			wd["w"] = tokens[i] if i < tokens.size() else ""

func _sync_coach_end_overlay(coach_node: Node, dump_only: bool) -> void:
	var end_v: Variant = coach_node.get("_end")
	if not (end_v is Control) or not is_instance_valid(end_v):
		return
	var end_ctrl: Control = end_v as Control
	var ov: Control = end_ctrl.get_node_or_null("_ZhTwEndOverlay") as Control
	var show_ov: bool = (not dump_only) and bool(coach_node.get("end_up"))
	if not show_ov:
		if ov != null:
			ov.visible = false
		return
	if ov == null:
		ov = Control.new()
		ov.name = "_ZhTwEndOverlay"
		ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ov.set_anchors_preset(Control.PRESET_FULL_RECT)
		ov.z_index = 10
		end_ctrl.add_child(ov)
		ov.draw.connect(_draw_coach_end_overlay.bind(ov, coach_node))
	ov.visible = true
	ov.size = end_ctrl.size
	ov.queue_redraw()

func _draw_coach_end_overlay(overlay: Control, coach_node: Node) -> void:
	if _cjk_font == null or coach_node == null or not is_instance_valid(coach_node) or not bool(coach_node.get("end_up")):
		return
	var rects_v: Variant = coach_node.get("_end_rects")
	if not (rects_v is Dictionary):
		return
	var rects_d: Dictionary = rects_v as Dictionary
	var hover_key: String = str(coach_node.get("_end_hover"))
	var labels: Dictionary = { "keep": "繼續遊玩", "skirmish": "試玩遭遇戰", "menu": "主選單" }
	for k in labels.keys():
		if not rects_d.has(k):
			continue
		var rv: Variant = rects_d[k]
		if not (rv is Rect2):
			continue
		var r: Rect2 = rv
		var inner: Rect2 = r.grow(-2.5)
		var is_primary: bool = (str(k) == "keep")
		var is_hover: bool = (str(k) == hover_key)
		var bg_col: Color = Color(0.14, 0.12, 0.08, 0.98) if (is_primary or is_hover) else Color(0.09, 0.09, 0.10, 0.98)
		var txt_col: Color = Color(0.95, 0.84, 0.56, 1.0) if (is_primary or is_hover) else Color(0.92, 0.92, 0.92, 1.0)
		overlay.draw_rect(inner, bg_col, true)
		var txt: String = str(labels[k])
		var fsize: int = 14
		var tsize: Vector2 = _cjk_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
		var ascent: float = _cjk_font.get_ascent(fsize)
		var tx: float = r.position.x + (r.size.x - tsize.x) * 0.5
		var ty: float = r.position.y + (r.size.y - tsize.y) * 0.5 + ascent
		overlay.draw_string(_cjk_font, Vector2(tx, ty), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, txt_col)

func _process_dossier(node: Node, dump_only: bool, skip_dump: bool) -> void:
	_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
	_patch_object_fonts(node)
	var d_scr: Script = node.get_script()
	if d_scr != null:
		_patch_script_fonts(d_scr, 0)

	var sub_names: Array[String] = [
		"_foot", "_pips", "_squad", "_orders", "_direct",
		"_card", "_hull_card", "_roster", "_tab", "_roll",
		"_sheet", "_create", "_smoke_chip", "_fire_chip", "_air_chip", "_detonate"
	]
	for sn in sub_names:
		var sv: Variant = node.get(sn)
		if sv is Node and is_instance_valid(sv):
			var sub_n: Node = sv as Node
			_patch_control_fonts(sub_n)
			_patch_object_fonts(sub_n)
			if sn == "_roll":
				var rlist_v: Variant = sub_n.get("list")
				if rlist_v is Node and is_instance_valid(rlist_v):
					_patch_control_fonts(rlist_v as Node)
					_patch_object_fonts(rlist_v as Node)

	_maybe_dump_dossier_live(node)

	var rows_st_v: Variant = node.get("_rows_st")
	if rows_st_v is Dictionary and not (rows_st_v as Dictionary).is_empty():
		_translate_dossier_dict(rows_st_v as Dictionary, node, dump_only, skip_dump, 0)

	_translate_dossier_sub(node.get("_foot"), ["st", "pv", "_plays", "_throws"], dump_only, skip_dump)
	_translate_dossier_sub(node.get("_pips"), ["vm", "rows_st", "_teams", "_ord", "_rparts"], dump_only, skip_dump)
	_translate_dossier_sub(node.get("_squad"), ["vm", "_heads"], dump_only, skip_dump)
	_translate_dossier_sub(node.get("_orders"), ["st", "_parts"], dump_only, skip_dump)
	_translate_dossier_sub(node.get("_direct"), ["state"], dump_only, skip_dump)
	_translate_dossier_sub(node.get("_card"), ["vm", "_chips"], dump_only, skip_dump)
	_translate_dossier_sub(node.get("_hull_card"), ["vm", "_chips"], dump_only, skip_dump)
	_translate_dossier_sub(node.get("_roster"), ["head", "said", "rows"], dump_only, skip_dump)
	_translate_dossier_sub(node.get("_sheet"), ["vm", "parts"], dump_only, skip_dump)
	for chip_k in ["_smoke_chip", "_fire_chip", "_air_chip", "_detonate"]:
		_translate_dossier_sub(node.get(chip_k), ["state"], dump_only, skip_dump)

	var roll_v: Variant = node.get("_roll")
	if roll_v is Node and is_instance_valid(roll_v):
		var roll_n: Node = roll_v as Node
		_translate_dossier_sub(roll_n, ["sums"], dump_only, skip_dump)
		var list_v: Variant = roll_n.get("list")
		if list_v is Node and is_instance_valid(list_v):
			_translate_dossier_sub(list_v, ["rows"], dump_only, skip_dump)

	_sync_dossier_overlays(node, dump_only)

func _sync_dossier_overlays(dossier_node: Node, dump_only: bool) -> void:
	_sync_single_dossier_overlay(dossier_node.get("_foot"), "_ZhTwFootOverlay", _draw_dossier_foot_overlay, dump_only, false)
	_sync_single_dossier_overlay(dossier_node.get("_pips"), "_ZhTwPipsOverlay", _draw_dossier_pips_overlay, dump_only, true)
	_sync_single_dossier_overlay(dossier_node.get("_orders"), "_ZhTwOrdersOverlay", _draw_dossier_orders_overlay, dump_only, true)
	_sync_single_dossier_overlay(dossier_node.get("_tab"), "_ZhTwTabOverlay", _draw_dossier_tab_overlay, dump_only, true)
	_sync_dossier_card_overlay(dossier_node.get("_card"), dump_only)

func _sync_dossier_card_overlay(card_v: Variant, dump_only: bool) -> void:
	if not (card_v is Control) or not is_instance_valid(card_v):
		return
	var card: Control = card_v as Control
	var face_v: Variant = card.get("_face")
	if not (face_v is Control) or not is_instance_valid(face_v):
		return
	var face: Control = face_v as Control
	var ov: Control = face.get_node_or_null("_ZhTwCardFaceOverlay") as Control
	var vm_v: Variant = card.get("vm")
	var has_vm: bool = (vm_v is Dictionary and not (vm_v as Dictionary).is_empty())
	var show_ov: bool = (not dump_only) and card.is_visible_in_tree() and has_vm
	if not show_ov:
		if face.self_modulate.a < 0.99:
			face.self_modulate = Color(1, 1, 1, 1)
		if ov != null:
			ov.visible = false
		return
	if face.self_modulate.a > 0.01:
		face.self_modulate = Color(1, 1, 1, 0)
	if ov == null:
		ov = Control.new()
		ov.name = "_ZhTwCardFaceOverlay"
		ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ov.clip_contents = false
		ov.z_index = 2
		face.add_child(ov)
		ov.draw.connect(_draw_dossier_card_face_overlay.bind(ov, card))
	ov.visible = true
	ov.position = Vector2.ZERO
	ov.size = face.size if face.size.x > 10.0 else card.size
	ov.queue_redraw()

func _sync_single_dossier_overlay(ctrl_v: Variant, ov_name: String, draw_fn: Callable, dump_only: bool, clip: bool) -> void:
	if not (ctrl_v is Control) or not is_instance_valid(ctrl_v):
		return
	var ctrl: Control = ctrl_v as Control
	var ov: Control = ctrl.get_node_or_null(ov_name) as Control
	var show_ov: bool = (not dump_only) and ctrl.is_visible_in_tree()
	if not show_ov:
		if ctrl.self_modulate.a < 0.99:
			ctrl.self_modulate = Color(1, 1, 1, 1)
		if ov != null:
			ov.visible = false
		return
	if ctrl.self_modulate.a > 0.01:
		ctrl.self_modulate = Color(1, 1, 1, 0)
	if ov == null:
		ov = Control.new()
		ov.name = ov_name
		ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ov.clip_contents = clip
		ov.z_index = 1
		ctrl.add_child(ov)
		ov.draw.connect(draw_fn.bind(ov, ctrl))
	ov.visible = true
	ov.position = Vector2.ZERO
	ov.size = ctrl.size
	ov.queue_redraw()

func _make_glass_style(bg: Color, border: Color, radius: int = 5, border_w: int = 1) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb

func _draw_glass_box(overlay: Control, rect: Rect2, bg: Color, border: Color, radius: int = 5, border_w: int = 1) -> void:
	overlay.draw_style_box(_make_glass_style(bg, border, radius, border_w), rect)

func _draw_hotkey_badge(overlay: Control, right_x: float, cy: float, key_txt: String, lit: bool) -> void:
	var sz: float = 16.0
	var r: Rect2 = Rect2(right_x - sz, cy - sz * 0.5, sz, sz)
	var bcol: Color = Color(0.88, 0.76, 0.48, 0.85) if lit else Color(0.70, 0.70, 0.74, 0.55)
	var tcol: Color = Color(0.95, 0.84, 0.56, 1.0) if lit else Color(0.85, 0.85, 0.88, 0.90)
	_draw_glass_box(overlay, r, Color(0.06, 0.06, 0.07, 0.45), bcol, 3, 1)
	_draw_centered_zh(overlay, r, key_txt, 10, tcol, Color(0, 0, 0, 0))

func _draw_throw_icon(overlay: Control, code: int, cx: float, cy: float, col: Color) -> void:
	if code == 11:
		# Smoke cloud
		overlay.draw_arc(Vector2(cx - 3.5, cy + 1.0), 3.2, 0.0, TAU, 12, col, 1.4, true)
		overlay.draw_arc(Vector2(cx + 0.5, cy - 1.5), 3.8, 0.0, TAU, 12, col, 1.4, true)
		overlay.draw_arc(Vector2(cx + 4.2, cy + 1.0), 3.0, 0.0, TAU, 12, col, 1.4, true)
		overlay.draw_line(Vector2(cx - 4.0, cy + 4.0), Vector2(cx + 4.5, cy + 4.0), col, 1.4, true)
	elif code == 12:
		# Grenade
		overlay.draw_arc(Vector2(cx, cy + 1.5), 4.5, 0.0, TAU, 14, col, 1.4, true)
		overlay.draw_line(Vector2(cx, cy - 3.0), Vector2(cx, cy - 5.5), col, 1.4, true)
		overlay.draw_line(Vector2(cx - 2.0, cy - 5.5), Vector2(cx + 2.5, cy - 5.5), col, 1.4, true)
		overlay.draw_line(Vector2(cx + 2.5, cy - 5.5), Vector2(cx + 4.5, cy - 2.5), col, 1.3, true)
	elif code == 90:
		# Rocket
		overlay.draw_line(Vector2(cx - 6.0, cy), Vector2(cx + 5.5, cy), col, 1.6, true)
		overlay.draw_line(Vector2(cx + 2.0, cy - 2.8), Vector2(cx + 6.0, cy), col, 1.5, true)
		overlay.draw_line(Vector2(cx + 2.0, cy + 2.8), Vector2(cx + 6.0, cy), col, 1.5, true)
		overlay.draw_line(Vector2(cx - 6.0, cy - 2.5), Vector2(cx - 3.5, cy), col, 1.3, true)
		overlay.draw_line(Vector2(cx - 6.0, cy + 2.5), Vector2(cx - 3.5, cy), col, 1.3, true)

func _draw_pips_btn_icon(overlay: Control, code: int, cx: float, cy: float, col: Color) -> void:
	if code == 15:
		# Auto "A"
		overlay.draw_line(Vector2(cx - 4.0, cy + 5.0), Vector2(cx, cy - 5.0), col, 1.5, true)
		overlay.draw_line(Vector2(cx + 4.0, cy + 5.0), Vector2(cx, cy - 5.0), col, 1.5, true)
		overlay.draw_line(Vector2(cx - 2.5, cy + 1.2), Vector2(cx + 2.5, cy + 1.2), col, 1.4, true)
	elif code == 17:
		# Crouch
		overlay.draw_circle(Vector2(cx + 1.0, cy - 4.5), 1.8, col)
		overlay.draw_line(Vector2(cx + 1.0, cy - 2.5), Vector2(cx - 1.0, cy + 1.5), col, 1.6, true)
		overlay.draw_line(Vector2(cx - 1.0, cy + 1.5), Vector2(cx + 2.5, cy + 1.5), col, 1.5, true)
		overlay.draw_line(Vector2(cx + 2.5, cy + 1.5), Vector2(cx + 1.5, cy + 5.0), col, 1.5, true)
		overlay.draw_line(Vector2(cx - 1.0, cy + 1.5), Vector2(cx - 3.0, cy + 5.0), col, 1.5, true)
	elif code == 18:
		# Prone
		overlay.draw_circle(Vector2(cx + 4.5, cy - 1.0), 1.6, col)
		overlay.draw_line(Vector2(cx - 6.0, cy + 2.5), Vector2(cx + 3.0, cy + 1.0), col, 1.8, true)
		overlay.draw_line(Vector2(cx - 6.5, cy + 4.2), Vector2(cx + 6.5, cy + 4.2), Color(col.r, col.g, col.b, 0.55), 1.1, true)
	elif code == 24:
		# Clear building (door + arrow)
		overlay.draw_rect(Rect2(cx - 4.5, cy - 5.0, 9.0, 10.0), col, false, 1.3)
		overlay.draw_line(Vector2(cx - 1.5, cy), Vector2(cx + 2.5, cy), col, 1.4, true)
		overlay.draw_line(Vector2(cx + 0.5, cy - 2.2), Vector2(cx + 2.5, cy), col, 1.4, true)
		overlay.draw_line(Vector2(cx + 0.5, cy + 2.2), Vector2(cx + 2.5, cy), col, 1.4, true)
	elif code == 25:
		# Blow wall (breach)
		overlay.draw_line(Vector2(cx - 5.0, cy - 5.0), Vector2(cx - 5.0, cy + 5.0), col, 1.4, true)
		overlay.draw_line(Vector2(cx + 5.0, cy - 5.0), Vector2(cx + 5.0, cy + 5.0), col, 1.4, true)
		overlay.draw_line(Vector2(cx - 2.8, cy - 2.8), Vector2(cx + 2.8, cy + 2.8), col, 1.3, true)
		overlay.draw_line(Vector2(cx + 2.8, cy - 2.8), Vector2(cx - 2.8, cy + 2.8), col, 1.3, true)
		overlay.draw_line(Vector2(cx, cy - 3.6), Vector2(cx, cy + 3.6), col, 1.3, true)
	elif code == 1:
		# Secure (shield)
		var pts: PackedVector2Array = PackedVector2Array([
			Vector2(cx, cy - 5.2), Vector2(cx + 4.5, cy - 2.8),
			Vector2(cx + 4.0, cy + 2.2), Vector2(cx, cy + 5.5),
			Vector2(cx - 4.0, cy + 2.2), Vector2(cx - 4.5, cy - 2.8),
			Vector2(cx, cy - 5.2)
		])
		overlay.draw_polyline(pts, col, 1.4, true)
		overlay.draw_line(Vector2(cx, cy - 2.5), Vector2(cx, cy + 2.5), col, 1.3, true)
	elif code == 26:
		# Bound (two arcs)
		overlay.draw_arc(Vector2(cx - 2.8, cy + 2.5), 3.0, PI, TAU, 10, col, 1.4, true)
		overlay.draw_arc(Vector2(cx + 2.8, cy + 2.5), 3.0, PI, TAU, 10, col, 1.4, true)
		overlay.draw_line(Vector2(cx - 6.0, cy + 3.5), Vector2(cx + 6.0, cy + 3.5), Color(col.r, col.g, col.b, 0.55), 1.1, true)
	elif code == 19 or code == 20 or code == 21:
		# Crosshair (fire rule)
		overlay.draw_arc(Vector2(cx, cy), 4.2, 0.0, TAU, 14, col, 1.4, true)
		overlay.draw_line(Vector2(cx - 6.2, cy), Vector2(cx - 2.2, cy), col, 1.3, true)
		overlay.draw_line(Vector2(cx + 2.2, cy), Vector2(cx + 6.2, cy), col, 1.3, true)
		overlay.draw_line(Vector2(cx, cy - 6.2), Vector2(cx, cy - 2.2), col, 1.3, true)
		overlay.draw_line(Vector2(cx, cy + 2.2), Vector2(cx, cy + 6.2), col, 1.3, true)
		overlay.draw_circle(Vector2(cx, cy), 1.2, col)

func _draw_play_icon(overlay: Control, idx: int, r: Rect2, col: Color) -> void:
	var c: Vector2 = r.get_center()
	if idx == 0:
		# Default assault: thick upward double-shaft arrow
		overlay.draw_line(Vector2(c.x - 2.0, c.y + 8.0), Vector2(c.x - 2.0, c.y - 2.0), col, 1.6, true)
		overlay.draw_line(Vector2(c.x + 2.0, c.y + 8.0), Vector2(c.x + 2.0, c.y - 2.0), col, 1.6, true)
		overlay.draw_line(Vector2(c.x - 6.5, c.y - 0.5), Vector2(c.x, c.y - 8.5), col, 1.8, true)
		overlay.draw_line(Vector2(c.x + 6.5, c.y - 0.5), Vector2(c.x, c.y - 8.5), col, 1.8, true)
	elif idx == 2:
		# Squad assault: arrow + curved flank
		overlay.draw_line(Vector2(c.x - 3.0, c.y + 8.0), Vector2(c.x - 3.0, c.y - 4.0), col, 1.6, true)
		overlay.draw_line(Vector2(c.x - 6.5, c.y - 1.0), Vector2(c.x - 3.0, c.y - 6.0), col, 1.5, true)
		overlay.draw_line(Vector2(c.x + 0.5, c.y - 1.0), Vector2(c.x - 3.0, c.y - 6.0), col, 1.5, true)
		overlay.draw_arc(Vector2(c.x + 1.0, c.y + 1.0), 6.8, -PI * 0.45, PI * 0.45, 12, col, 1.5, true)
	elif idx == 3:
		# Pincer: two curved arrows meeting at top
		overlay.draw_arc(Vector2(c.x - 1.0, c.y + 2.0), 7.0, PI * 0.65, PI * 1.4, 10, col, 1.5, true)
		overlay.draw_arc(Vector2(c.x + 1.0, c.y + 2.0), 7.0, -PI * 0.4, PI * 0.35, 10, col, 1.5, true)
		overlay.draw_circle(Vector2(c.x, c.y - 7.0), 1.8, col)
	elif idx == 4:
		# Frontal assault: 3 upward arrows under line
		overlay.draw_line(Vector2(c.x - 9.0, c.y - 7.5), Vector2(c.x + 9.0, c.y - 7.5), col, 1.5, true)
		for dx in [-6.0, 0.0, 6.0]:
			overlay.draw_line(Vector2(c.x + dx, c.y + 8.0), Vector2(c.x + dx, c.y - 4.0), col, 1.5, true)
			overlay.draw_line(Vector2(c.x + dx - 2.3, c.y - 1.5), Vector2(c.x + dx, c.y - 4.5), col, 1.4, true)
			overlay.draw_line(Vector2(c.x + dx + 2.3, c.y - 1.5), Vector2(c.x + dx, c.y - 4.5), col, 1.4, true)
	elif idx == 5:
		# Smoke assault: center arrow + wavy smoke lines
		overlay.draw_line(Vector2(c.x - 6.0, c.y - 7.5), Vector2(c.x + 6.0, c.y - 7.5), col, 1.5, true)
		overlay.draw_line(Vector2(c.x, c.y + 8.0), Vector2(c.x, c.y - 4.0), col, 1.6, true)
		overlay.draw_line(Vector2(c.x - 2.8, c.y - 1.2), Vector2(c.x, c.y - 4.8), col, 1.5, true)
		overlay.draw_line(Vector2(c.x + 2.8, c.y - 1.2), Vector2(c.x, c.y - 4.8), col, 1.5, true)
		for sx in [-6.5, 6.5]:
			overlay.draw_line(Vector2(c.x + sx, c.y - 2.0), Vector2(c.x + sx, c.y + 6.0), Color(col.r, col.g, col.b, 0.7), 1.4, true)
	elif idx == 6:
		# Trench assault: crenellated trench line + arrow
		var pts: PackedVector2Array = PackedVector2Array([
			Vector2(c.x - 8.5, c.y + 7.5), Vector2(c.x - 8.5, c.y - 2.0),
			Vector2(c.x - 3.5, c.y - 2.0), Vector2(c.x - 3.5, c.y - 6.0),
			Vector2(c.x + 1.0, c.y - 6.0), Vector2(c.x + 1.0, c.y - 2.0),
			Vector2(c.x + 5.5, c.y - 2.0), Vector2(c.x + 5.5, c.y - 6.0),
			Vector2(c.x + 9.0, c.y - 6.0)
		])
		overlay.draw_polyline(pts, col, 1.5, true)
	elif idx == 7:
		# House assault: house outline + arrow inside
		var hpts: PackedVector2Array = PackedVector2Array([
			Vector2(c.x - 7.5, c.y - 1.0), Vector2(c.x, c.y - 8.0), Vector2(c.x + 7.5, c.y - 1.0),
			Vector2(c.x + 5.5, c.y - 1.0), Vector2(c.x + 5.5, c.y + 7.0),
			Vector2(c.x - 5.5, c.y + 7.0), Vector2(c.x - 5.5, c.y - 1.0)
		])
		overlay.draw_polyline(hpts, col, 1.4, true)
		overlay.draw_line(Vector2(c.x, c.y + 7.5), Vector2(c.x, c.y - 2.5), col, 1.6, true)
		overlay.draw_line(Vector2(c.x - 2.8, c.y + 0.3), Vector2(c.x, c.y - 3.0), col, 1.5, true)
		overlay.draw_line(Vector2(c.x + 2.8, c.y + 0.3), Vector2(c.x, c.y - 3.0), col, 1.5, true)
	elif idx == 8:
		# Bunker assault: box + flank arc
		overlay.draw_rect(Rect2(c.x - 4.5, c.y - 7.5, 6.0, 5.0), col, false, 1.4)
		overlay.draw_arc(Vector2(c.x + 0.5, c.y + 1.0), 7.5, -PI * 0.45, PI * 0.55, 12, col, 1.5, true)
		overlay.draw_line(Vector2(c.x + 2.5, c.y - 6.0), Vector2(c.x + 6.0, c.y - 5.5), col, 1.4, true)
	elif idx == 9:
		# Infiltrate: dashed upward arrow
		overlay.draw_line(Vector2(c.x, c.y + 8.0), Vector2(c.x, c.y + 4.5), col, 1.6, true)
		overlay.draw_line(Vector2(c.x, c.y + 2.0), Vector2(c.x, c.y - 1.5), col, 1.6, true)
		overlay.draw_line(Vector2(c.x, c.y - 4.0), Vector2(c.x, c.y - 7.5), col, 1.6, true)
		overlay.draw_line(Vector2(c.x - 3.2, c.y - 4.2), Vector2(c.x, c.y - 8.0), col, 1.6, true)
		overlay.draw_line(Vector2(c.x + 3.2, c.y - 4.2), Vector2(c.x, c.y - 8.0), col, 1.6, true)
	elif idx == 10:
		# Assault through: arrow piercing horizontal bar
		overlay.draw_line(Vector2(c.x - 8.5, c.y + 1.0), Vector2(c.x - 3.0, c.y + 1.0), col, 1.4, true)
		overlay.draw_line(Vector2(c.x + 3.0, c.y + 1.0), Vector2(c.x + 8.5, c.y + 1.0), col, 1.4, true)
		overlay.draw_line(Vector2(c.x, c.y + 8.5), Vector2(c.x, c.y - 7.5), col, 1.7, true)
		overlay.draw_line(Vector2(c.x - 3.5, c.y - 4.0), Vector2(c.x, c.y - 8.0), col, 1.6, true)
		overlay.draw_line(Vector2(c.x + 3.5, c.y - 4.0), Vector2(c.x, c.y - 8.0), col, 1.6, true)
	else:
		# Support by fire: diverging arrows from base
		overlay.draw_line(Vector2(c.x - 4.5, c.y + 2.5), Vector2(c.x + 4.5, c.y + 2.5), col, 1.5, true)
		overlay.draw_line(Vector2(c.x - 4.5, c.y + 2.5), Vector2(c.x - 8.5, c.y - 5.5), col, 1.5, true)
		overlay.draw_line(Vector2(c.x + 4.5, c.y + 2.5), Vector2(c.x + 8.5, c.y - 5.5), col, 1.5, true)
		overlay.draw_line(Vector2(c.x - 4.5, c.y + 2.5), Vector2(c.x - 8.0, c.y + 7.5), col, 1.4, true)
		overlay.draw_line(Vector2(c.x + 4.5, c.y + 2.5), Vector2(c.x + 8.0, c.y + 7.5), col, 1.4, true)

func _dict_has_code(d: Dictionary, code: int) -> bool:
	return d.has(code) or d.has(str(code))

func _dict_get_code_int(d: Dictionary, code: int, fallback: int = 0) -> int:
	if d.has(code):
		return int(d[code])
	var ks: String = str(code)
	if d.has(ks):
		return int(d[ks])
	return fallback

func _draw_centered_zh(overlay: Control, rect: Rect2, txt: String, fsize: int, col: Color, bg_col: Color) -> void:
	if bg_col.a > 0.0:
		overlay.draw_rect(rect, bg_col, true)
	var tsize: Vector2 = _cjk_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var ascent: float = _cjk_font.get_ascent(fsize)
	var tx: float = rect.position.x + (rect.size.x - tsize.x) * 0.5
	var ty: float = rect.position.y + (rect.size.y - tsize.y) * 0.5 + ascent
	overlay.draw_string(_cjk_font, Vector2(tx, ty), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)

func _draw_left_zh(overlay: Control, rect: Rect2, txt: String, fsize: int, col: Color, bg_col: Color, pad_x: float = 2.0) -> void:
	if bg_col.a > 0.0:
		overlay.draw_rect(rect, bg_col, true)
	var tsize: Vector2 = _cjk_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var ascent: float = _cjk_font.get_ascent(fsize)
	var tx: float = rect.position.x + pad_x
	var ty: float = rect.position.y + (rect.size.y - tsize.y) * 0.5 + ascent
	overlay.draw_string(_cjk_font, Vector2(tx, ty), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)

func _draw_dossier_foot_overlay(overlay: Control, foot: Control) -> void:
	if _cjk_font == null or foot == null or not is_instance_valid(foot):
		return
	# Native translucent glass outer panel
	_draw_glass_box(overlay, Rect2(Vector2.ZERO, foot.size), Color(0.08, 0.08, 0.09, 0.54), Color(1.0, 1.0, 1.0, 0.16), 6, 1)

	var st_v: Variant = foot.get("st")
	var st: Dictionary = st_v as Dictionary if st_v is Dictionary else {}
	var left_d: Dictionary = st.get("left") as Dictionary if st.get("left") is Dictionary else {}
	var lit_d: Dictionary = st.get("lit") as Dictionary if st.get("lit") is Dictionary else {}
	var off_d: Dictionary = st.get("off") as Dictionary if st.get("off") is Dictionary else {}
	var mpos: Vector2 = foot.get_local_mouse_position()

	var throw_names: Dictionary = { 11: "煙霧彈", 12: "手榴彈", 90: "火箭筒" }
	var throw_keys: Dictionary = { 11: "X", 12: "C", 90: "G" }
	var throws_v: Variant = foot.get("_throws")
	if throws_v is Array:
		for item in (throws_v as Array):
			if item is Array and (item as Array).size() >= 2:
				var it: Array = item as Array
				var code: int = int(it[0])
				if not throw_names.has(code) or not (it[1] is Rect2):
					continue
				var r: Rect2 = it[1]
				var cnt: int = _dict_get_code_int(left_d, code, 0)
				var is_lit: bool = _dict_has_code(lit_d, code)
				var is_off: bool = _dict_has_code(off_d, code) or cnt <= 0
				var is_hov: bool = r.has_point(mpos) and not is_off
				var bg: Color = Color(0.24, 0.20, 0.12, 0.55) if is_lit else (Color(0.16, 0.16, 0.18, 0.52) if is_hov else Color(0.06, 0.06, 0.07, 0.42))
				var bdr: Color = Color(0.92, 0.80, 0.50, 0.90) if is_lit else (Color(0.85, 0.85, 0.88, 0.35) if is_hov else Color(1.0, 1.0, 1.0, 0.14))
				var col: Color = Color(0.95, 0.84, 0.56, 1.0) if is_lit else (Color(0.58, 0.58, 0.62, 0.72) if is_off else Color(0.94, 0.94, 0.95, 1.0))
				_draw_glass_box(overlay, r, bg, bdr, 5, 1)
				_draw_throw_icon(overlay, code, r.position.x + 15.0, r.get_center().y, col)
				var label_txt: String = "%s  %d" % [str(throw_names[code]), cnt] if cnt > 0 else str(throw_names[code])
				var text_r: Rect2 = Rect2(r.position.x + 28.0, r.position.y, maxf(20.0, r.size.x - 54.0), r.size.y)
				_draw_left_zh(overlay, text_r, label_txt, 12, col, Color(0, 0, 0, 0), 2.0)
				if cnt > 0 and throw_keys.has(code):
					_draw_hotkey_badge(overlay, r.end.x - 6.0, r.get_center().y, str(throw_keys[code]), is_lit)

	var plays_v: Variant = foot.get("_plays")
	if plays_v is Array and not (plays_v as Array).is_empty():
		var plays: Array = plays_v as Array
		var pv_v: Variant = foot.get("pv")
		var pv: Dictionary = pv_v as Dictionary if pv_v is Dictionary else {}
		var pick_i: int = int(pv.get("pick", 0))
		if plays[0] is Rect2:
			var p0: Rect2 = plays[0]
			var assault_r: Rect2 = Rect2(6.0, p0.position.y, maxf(54.0, p0.position.x - 12.0), p0.size.y)
			_draw_centered_zh(overlay, assault_r, "突擊戰術", 11, Color(0.78, 0.78, 0.82, 0.90), Color(0, 0, 0, 0))

		var hov_idx: int = -1
		for i in range(plays.size()):
			if not (plays[i] is Rect2):
				continue
			var pr: Rect2 = plays[i]
			var is_sel: bool = (i == pick_i)
			var is_hov: bool = pr.has_point(mpos)
			if is_hov:
				hov_idx = i
			var bg_p: Color = Color(0.24, 0.20, 0.12, 0.52) if is_sel else (Color(0.18, 0.18, 0.20, 0.52) if is_hov else Color(0.06, 0.06, 0.07, 0.40))
			var bdr_p: Color = Color(0.92, 0.80, 0.50, 0.92) if is_sel else (Color(0.85, 0.85, 0.88, 0.55) if is_hov else Color(1.0, 1.0, 1.0, 0.15))
			var col_p: Color = Color(0.95, 0.84, 0.56, 1.0) if is_sel else Color(0.92, 0.92, 0.94, 0.95)
			_draw_glass_box(overlay, pr, bg_p, bdr_p, 5, 1)
			if i == 1:
				_draw_centered_zh(overlay, pr, "自動", 11, col_p, Color(0, 0, 0, 0))
			else:
				_draw_play_icon(overlay, i, pr, col_p)

		var play_names: Array[String] = [
			"預設突擊", "自動戰術", "小隊突擊", "雙翼包抄",
			"正面強攻", "煙幕突擊", "壕溝肅清", "建築攻堅",
			"碉堡攻堅", "滲透潛行", "貫穿突擊", "火力支援",
			"小隊突擊（左翼）", "小隊突擊（右翼）"
		]
		if hov_idx >= 0 and hov_idx < play_names.size():
			var pill_txt: String = play_names[hov_idx]
			var tsz: Vector2 = _cjk_font.get_string_size(pill_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var pw: float = maxf(96.0, tsz.x + 28.0)
			var ph: float = 26.0
			var cx: float = (plays[hov_idx] as Rect2).get_center().x
			var px: float = clampf(cx - pw * 0.5, 0.0, maxf(0.0, foot.size.x - pw))
			var pill_r: Rect2 = Rect2(px, -33.0, pw, ph)
			_draw_glass_box(overlay, pill_r, Color(0.08, 0.08, 0.09, 0.72), Color(1.0, 1.0, 1.0, 0.24), 6, 1)
			_draw_centered_zh(overlay, pill_r, pill_txt, 12, Color(0.96, 0.96, 0.96, 1.0), Color(0, 0, 0, 0))

func _draw_dossier_pips_overlay(overlay: Control, pips: Control) -> void:
	if _cjk_font == null or pips == null or not is_instance_valid(pips):
		return
	# Native translucent glass panel
	_draw_glass_box(overlay, Rect2(Vector2.ZERO, pips.size), Color(0.08, 0.08, 0.09, 0.54), Color(1.0, 1.0, 1.0, 0.16), 6, 1)

	var vm_v: Variant = pips.get("vm")
	var vm: Dictionary = vm_v as Dictionary if vm_v is Dictionary else {}
	var rst_v: Variant = pips.get("rows_st")
	var rst: Dictionary = rst_v as Dictionary if rst_v is Dictionary else {}
	var lit_d: Dictionary = rst.get("lit") as Dictionary if rst.get("lit") is Dictionary else {}
	var off_d: Dictionary = rst.get("off") as Dictionary if rst.get("off") is Dictionary else {}
	var mpos: Vector2 = pips.get_local_mouse_position()

	# Fire-team headers (A 組 / B 組) + thin divider line
	var teams_v: Variant = pips.get("_teams")
	if teams_v is Array and (teams_v as Array).size() >= 2:
		var team_names: Array[String] = ["A 組", "B 組", "C 組", "D 組"]
		var tx1_v: Variant = pips.get("_team_x1")
		var tx1_arr: Array = []
		if tx1_v is PackedFloat32Array:
			for f_v in (tx1_v as PackedFloat32Array):
				tx1_arr.append(float(f_v))
		elif tx1_v is Array:
			tx1_arr = tx1_v as Array
		for t_i in range((teams_v as Array).size()):
			var t_item: Variant = (teams_v as Array)[t_i]
			if t_item is Array and (t_item as Array).size() >= 2:
				var ta: Array = t_item as Array
				var ti: int = int(ta[0])
				if ti >= 0 and ti < team_names.size() and ta[1] is Rect2:
					var tr: Rect2 = ta[1]
					_draw_left_zh(overlay, tr, team_names[ti], 10, Color(0.93, 0.80, 0.48, 0.95), Color(0, 0, 0, 0), 2.0)
					if t_i < tx1_arr.size():
						var line_x0: float = tr.position.x + 28.0
						var line_x1: float = float(tx1_arr[t_i])
						if line_x1 > line_x0 + 4.0:
							overlay.draw_line(Vector2(line_x0, tr.get_center().y), Vector2(line_x1, tr.get_center().y), Color(1.0, 1.0, 1.0, 0.16), 1.0)

	# Soldier pips (HP bar + ammo bar + untranslated weapon/role tag DMR/LMG/AR/SUP/RPG)
	var pip_rects_v: Variant = pips.get("_pips")
	var pip_data_v: Variant = vm.get("pips")
	if pip_rects_v is Array and pip_data_v is Array:
		var pr_arr: Array = pip_rects_v as Array
		var pd_arr: Array = pip_data_v as Array
		var n_pips: int = mini(pr_arr.size(), pd_arr.size())
		for i in range(n_pips):
			if not (pr_arr[i] is Rect2) or not (pd_arr[i] is Dictionary):
				continue
			var pr: Rect2 = pr_arr[i]
			var pd: Dictionary = pd_arr[i] as Dictionary
			var hp: float = clampf(float(pd.get("hp", 1.0)), 0.0, 1.0)
			var load_f: float = clampf(float(pd.get("load", 1.0)), 0.0, 1.0)
			var is_down: bool = bool(pd.get("down", false))
			var is_lead: bool = bool(pd.get("leads", false))
			var tag_s: String = str(pd.get("tag", ""))

			var bar_h: float = 24.0
			var bar_y: float = pr.position.y + 3.0
			var hp_x: float = pr.position.x + 5.0
			overlay.draw_rect(Rect2(hp_x, bar_y, 5.0, bar_h), Color(0.18, 0.18, 0.20, 0.65), true)
			if not is_down and hp > 0.0:
				var hp_h: float = bar_h * hp
				var hp_col: Color = Color(0.95, 0.95, 0.95, 0.96) if hp > 0.45 else Color(0.92, 0.42, 0.36, 0.96)
				overlay.draw_rect(Rect2(hp_x, bar_y + (bar_h - hp_h), 5.0, hp_h), hp_col, true)

			var am_x: float = hp_x + 7.0
			overlay.draw_rect(Rect2(am_x, bar_y, 2.0, bar_h), Color(0.18, 0.18, 0.20, 0.55), true)
			if not is_down and load_f > 0.0:
				var am_h: float = bar_h * load_f
				overlay.draw_rect(Rect2(am_x, bar_y + (bar_h - am_h), 2.0, am_h), Color(0.92, 0.80, 0.48, 0.92), true)

			if tag_s != "":
				var tag_col: Color = Color(0.55, 0.55, 0.58, 0.70) if is_down else (Color(0.94, 0.82, 0.50, 0.98) if is_lead else Color(0.90, 0.90, 0.92, 0.92))
				var tag_r: Rect2 = Rect2(pr.position.x - 2.0, bar_y + bar_h + 2.0, pr.size.x + 4.0, 14.0)
				_draw_left_zh(overlay, tag_r, tag_s, 10, tag_col, Color(0, 0, 0, 0), 3.0)

	# Ammo bar row
	var ammo_y: float = float(pips.get("_ammo_y"))
	if ammo_y >= 0.0:
		var ammo_d: Dictionary = vm.get("ammo") as Dictionary if vm.get("ammo") is Dictionary else {}
		var band: int = int(ammo_d.get("band", 0))
		var full_n: int = int(ammo_d.get("full", 0))
		var tot_n: int = int(ammo_d.get("n", 0))
		var frac_f: float = float(ammo_d.get("frac", 0.0))
		var ratio: float = clampf(float(full_n) / float(tot_n), 0.0, 1.0) if tot_n > 0 else (1.0 - clampf(frac_f, 0.0, 1.0))
		var pct_i: int = int(round(ratio * 100.0))

		_draw_left_zh(overlay, Rect2(6.0, ammo_y, 40.0, 16.0), "彈藥", 10, Color(0.82, 0.82, 0.86, 0.92), Color(0, 0, 0, 0), 0.0)
		var bar_rect: Rect2 = Rect2(46.0, ammo_y + 6.0, 98.0, 4.0)
		overlay.draw_rect(bar_rect, Color(1.0, 1.0, 1.0, 0.16), true)
		if ratio > 0.0:
			var fill_col: Color = Color(0.95, 0.95, 0.96, 0.95) if band < 3 else Color(0.92, 0.56, 0.36, 0.95)
			overlay.draw_rect(Rect2(bar_rect.position.x, bar_rect.position.y, bar_rect.size.x * ratio, bar_rect.size.y), fill_col, true)
		_draw_left_zh(overlay, Rect2(150.0, ammo_y - 1.0, 46.0, 17.0), "%d%%" % pct_i, 12, Color(0.95, 0.95, 0.96, 0.98), Color(0, 0, 0, 0), 0.0)

		var ammo_words: Array[String] = ["自由開火", "穩定射擊", "節約彈藥", "單發點射", "彈藥耗盡"]
		var aw: String = ammo_words[clampi(band, 0, ammo_words.size() - 1)]
		var aw_col: Color = Color(0.92, 0.50, 0.45, 0.95) if band >= 4 else Color(0.84, 0.84, 0.88, 0.92)
		_draw_left_zh(overlay, Rect2(198.0, ammo_y, maxf(80.0, pips.size.x - 202.0), 16.0), aw, 10, aw_col, Color(0, 0, 0, 0), 0.0)

	# Auto re-arm / Preserve ammo toggles (directly on translucent glass)
	var ord_v: Variant = pips.get("_ord")
	var orders_d: Dictionary = vm.get("orders") as Dictionary if vm.get("orders") is Dictionary else {}
	if ord_v is Array:
		var ords: Array = ord_v as Array
		if ords.size() >= 1 and ords[0] is Rect2:
			var r0: Rect2 = ords[0]
			var auto_on: bool = bool(orders_d.get("auto", false))
			var col0: Color = Color(0.94, 0.94, 0.95, 0.96) if auto_on else Color(0.65, 0.65, 0.70, 0.80)
			_draw_left_zh(overlay, r0, "自動補彈：開" if auto_on else "自動補彈：關", 10, col0, Color(0, 0, 0, 0), 2.0)
		if ords.size() >= 2 and ords[1] is Rect2:
			var r1: Rect2 = ords[1]
			var save_on: bool = bool(orders_d.get("save", false))
			var col1: Color = Color(0.94, 0.94, 0.95, 0.96) if save_on else Color(0.65, 0.65, 0.70, 0.80)
			_draw_left_zh(overlay, r1, "節約彈藥：開" if save_on else "節約彈藥：關", 10, col1, Color(0, 0, 0, 0), 2.0)

	# Action buttons (_rparts)
	var rule_words: Array[String] = ["自由開火", "遭擊還擊", "停火待命"]
	var rule_i: int = clampi(int(rst.get("rule", 0)), 0, rule_words.size() - 1)
	var btn_names: Dictionary = {
		15: "自動",
		16: "站姿",
		17: "蹲姿",
		18: "臥倒",
		24: "肅清建築",
		25: "爆破牆壁",
		1: "肅清",
		26: "躍進",
		19: rule_words[rule_i],
		20: "遭擊還擊",
		21: "停火待命",
		0: "攻擊移動",
		9: "伏擊",
		13: "直接控制",
	}
	var rparts_v: Variant = pips.get("_rparts")
	if rparts_v is Array:
		for item in (rparts_v as Array):
			if item is Array and (item as Array).size() >= 2:
				var it: Array = item as Array
				var code: int = int(it[0])
				if not btn_names.has(code) or not (it[1] is Rect2):
					continue
				var r: Rect2 = it[1]
				var is_lit: bool = _dict_has_code(lit_d, code)
				var is_off: bool = _dict_has_code(off_d, code)
				var is_hov: bool = r.has_point(mpos) and not is_off
				var bg: Color = Color(0.24, 0.20, 0.12, 0.52) if is_lit else (Color(0.18, 0.18, 0.20, 0.52) if is_hov else Color(0.06, 0.06, 0.07, 0.42))
				var bdr: Color = Color(0.92, 0.80, 0.50, 0.90) if is_lit else (Color(0.85, 0.85, 0.88, 0.40) if is_hov else Color(1.0, 1.0, 1.0, 0.15))
				var col: Color = Color(0.95, 0.84, 0.56, 1.0) if is_lit else (Color(0.55, 0.55, 0.58, 0.72) if is_off else Color(0.94, 0.94, 0.95, 1.0))
				_draw_glass_box(overlay, r, bg, bdr, 5, 1)
				_draw_pips_btn_icon(overlay, code, r.position.x + 13.0, r.get_center().y, col)
				var left_pad: float = 24.0 if r.size.x >= 80.0 else 21.0
				var right_pad: float = 26.0 if (code == 15 or code == 19) else 4.0
				var text_r: Rect2 = Rect2(r.position.x + left_pad, r.position.y, maxf(18.0, r.size.x - left_pad - right_pad), r.size.y)
				var fsz: int = 11 if r.size.x >= 80.0 else 10
				_draw_centered_zh(overlay, text_r, str(btn_names[code]), fsz, col, Color(0, 0, 0, 0))
				if code == 15:
					_draw_hotkey_badge(overlay, r.end.x - 5.0, r.get_center().y, "Z", is_lit)
				elif code == 19:
					_draw_hotkey_badge(overlay, r.end.x - 5.0, r.get_center().y, "V", is_lit)

	# Disband button
	var dis_v: Variant = pips.get("_disband")
	if dis_v is Rect2:
		var dr: Rect2 = dis_v
		if dr.size.x > 10.0 and dr.size.y > 8.0:
			var is_dhov: bool = dr.has_point(mpos)
			var dbg: Color = Color(0.22, 0.12, 0.12, 0.55) if is_dhov else Color(0.06, 0.06, 0.07, 0.42)
			var dbdr: Color = Color(0.90, 0.52, 0.48, 0.65) if is_dhov else Color(1.0, 1.0, 1.0, 0.15)
			_draw_glass_box(overlay, dr, dbg, dbdr, 5, 1)
			_draw_centered_zh(overlay, dr, "解散小隊", 11, Color(0.90, 0.90, 0.92, 0.95), Color(0, 0, 0, 0))

func _draw_dossier_orders_overlay(overlay: Control, orders: Control) -> void:
	if _cjk_font == null or orders == null or not is_instance_valid(orders):
		return
	_draw_glass_box(overlay, Rect2(Vector2.ZERO, orders.size), Color(0.08, 0.08, 0.09, 0.54), Color(1.0, 1.0, 1.0, 0.16), 6, 1)

	var st_v: Variant = orders.get("st")
	var st: Dictionary = st_v as Dictionary if st_v is Dictionary else {}
	var lit_d: Dictionary = st.get("lit") as Dictionary if st.get("lit") is Dictionary else {}
	var off_d: Dictionary = st.get("off") as Dictionary if st.get("off") is Dictionary else {}
	var mpos: Vector2 = orders.get_local_mouse_position()

	var rule_words: Array[String] = ["自由開火", "遭擊還擊", "停火待命"]
	var rule_i: int = clampi(int(st.get("rule", 0)), 0, rule_words.size() - 1)
	var btn_names: Dictionary = {
		15: "自動",
		16: "站姿",
		17: "蹲姿",
		18: "臥倒",
		24: "肅清建築",
		25: "爆破牆壁",
		1: "肅清",
		26: "躍進",
		19: rule_words[rule_i],
		20: "遭擊還擊",
		21: "停火待命",
		0: "攻擊移動",
		9: "伏擊",
		13: "直接控制",
	}
	var icon_codes: Array[int] = [15, 16, 17, 18, 19, 20, 21]
	var parts_v: Variant = orders.get("_parts")
	if parts_v is Array:
		for item in (parts_v as Array):
			if item is Array and (item as Array).size() >= 2:
				var it: Array = item as Array
				var code: int = int(it[0])
				if not btn_names.has(code) or not (it[1] is Rect2):
					continue
				var r: Rect2 = it[1]
				var is_lit: bool = _dict_has_code(lit_d, code)
				var is_off: bool = _dict_has_code(off_d, code)
				var is_hov: bool = r.has_point(mpos) and not is_off
				var bg: Color = Color(0.24, 0.20, 0.12, 0.52) if is_lit else (Color(0.18, 0.18, 0.20, 0.52) if is_hov else Color(0.06, 0.06, 0.07, 0.42))
				var bdr: Color = Color(0.92, 0.80, 0.50, 0.90) if is_lit else (Color(0.85, 0.85, 0.88, 0.40) if is_hov else Color(1.0, 1.0, 1.0, 0.15))
				var col: Color = Color(0.95, 0.84, 0.56, 1.0) if is_lit else (Color(0.55, 0.55, 0.58, 0.72) if is_off else Color(0.94, 0.94, 0.95, 1.0))
				_draw_glass_box(overlay, r, bg, bdr, 5, 1)
				var has_icon: bool = code in icon_codes
				if has_icon:
					_draw_pips_btn_icon(overlay, code, r.position.x + 13.0, r.get_center().y, col)
				var left_pad: float = 24.0 if has_icon else 4.0
				var right_pad: float = 26.0 if (code == 15 or code == 19) else 4.0
				var text_r: Rect2 = Rect2(r.position.x + left_pad, r.position.y, maxf(18.0, r.size.x - left_pad - right_pad), r.size.y)
				var fsz: int = 11 if r.size.x >= 72.0 else 10
				_draw_centered_zh(overlay, text_r, str(btn_names[code]), fsz, col, Color(0, 0, 0, 0))
				if code == 15:
					_draw_hotkey_badge(overlay, r.end.x - 5.0, r.get_center().y, "Z", is_lit)
				elif code == 19:
					_draw_hotkey_badge(overlay, r.end.x - 5.0, r.get_center().y, "V", is_lit)

func _draw_dossier_tab_overlay(overlay: Control, tab: Control) -> void:
	if _cjk_font == null or tab == null or not is_instance_valid(tab):
		return
	var cnt: int = int(tab.get("count"))
	var is_open: bool = bool(tab.get("open"))
	var is_hov: bool = Rect2(Vector2.ZERO, tab.size).has_point(tab.get_local_mouse_position())
	var bg: Color = Color(0.24, 0.20, 0.12, 0.58) if is_open else (Color(0.14, 0.14, 0.16, 0.58) if is_hov else Color(0.08, 0.08, 0.09, 0.54))
	var bdr: Color = Color(0.92, 0.80, 0.50, 0.85) if is_open else (Color(1.0, 1.0, 1.0, 0.35) if is_hov else Color(1.0, 1.0, 1.0, 0.18))
	var col: Color = Color(0.95, 0.84, 0.56, 1.0) if is_open else Color(0.94, 0.94, 0.95, 0.98)
	_draw_glass_box(overlay, Rect2(Vector2.ZERO, tab.size), bg, bdr, 5, 1)
	# 3-person silhouette icon on left
	var icx: float = 16.0
	var icy: float = tab.size.y * 0.5
	var dim_c: Color = Color(col.r, col.g, col.b, 0.55)
	overlay.draw_circle(Vector2(icx - 5.0, icy - 2.0), 2.0, dim_c)
	overlay.draw_arc(Vector2(icx - 5.0, icy + 4.5), 3.6, PI, TAU, 10, dim_c, 1.5, true)
	overlay.draw_circle(Vector2(icx + 5.0, icy - 2.0), 2.0, dim_c)
	overlay.draw_arc(Vector2(icx + 5.0, icy + 4.5), 3.6, PI, TAU, 10, dim_c, 1.5, true)
	overlay.draw_circle(Vector2(icx, icy - 3.0), 2.5, col)
	overlay.draw_arc(Vector2(icx, icy + 5.5), 4.8, PI, TAU, 12, col, 1.8, true)
	var txt_r: Rect2 = Rect2(28.0, 0.0, maxf(24.0, tab.size.x - 32.0), tab.size.y)
	_draw_centered_zh(overlay, txt_r, "兵力 %d" % cnt, 12, col, Color(0, 0, 0, 0))

func _draw_right_zh(overlay: Control, right_x: float, y: float, h: float, txt: String, fsize: int, col: Color) -> float:
	var tsize: Vector2 = _cjk_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var ascent: float = _cjk_font.get_ascent(fsize)
	var tx: float = right_x - tsize.x
	var ty: float = y + (h - tsize.y) * 0.5 + ascent
	overlay.draw_string(_cjk_font, Vector2(tx, ty), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)
	return tsize.x

func _draw_toggle_pill(overlay: Control, right_x: float, cy: float, on: bool) -> void:
	var pw: float = 24.0
	var ph: float = 12.0
	var r: Rect2 = Rect2(right_x - pw, cy - ph * 0.5, pw, ph)
	var bg: Color = Color(0.55, 0.55, 0.60, 0.45) if on else Color(0.25, 0.25, 0.28, 0.45)
	var bdr: Color = Color(0.88, 0.88, 0.92, 0.55) if on else Color(0.75, 0.75, 0.80, 0.30)
	_draw_glass_box(overlay, r, bg, bdr, 6, 1)
	var kx: float = (r.end.x - 6.0) if on else (r.position.x + 6.0)
	var kcol: Color = Color(0.96, 0.96, 0.98, 0.98) if on else Color(0.72, 0.72, 0.76, 0.85)
	overlay.draw_circle(Vector2(kx, cy), 4.0, kcol)

func _draw_dossier_card_face_overlay(overlay: Control, card: Control) -> void:
	if _cjk_font == null or card == null or not is_instance_valid(card):
		return
	var vm_v: Variant = card.get("vm")
	if not (vm_v is Dictionary) or (vm_v as Dictionary).is_empty():
		return
	var vm: Dictionary = vm_v as Dictionary
	var w: float = card.size.x
	var mpos: Vector2 = card.get_local_mouse_position()

	# Top-left diamond emblem
	var dc: Vector2 = Vector2(24.0, 36.0)
	var dpts: PackedVector2Array = PackedVector2Array([
		Vector2(dc.x, dc.y - 5.5), Vector2(dc.x + 5.5, dc.y),
		Vector2(dc.x, dc.y + 5.5), Vector2(dc.x - 5.5, dc.y),
		Vector2(dc.x, dc.y - 5.5)
	])
	overlay.draw_polyline(dpts, Color(0.70, 0.70, 0.74, 0.65), 1.2, true)

	# Kicker (role | squad)
	var kicker_v: Variant = vm.get("kicker")
	var kicker_parts: PackedStringArray = PackedStringArray()
	if kicker_v is Array:
		for kp in (kicker_v as Array):
			var ks: String = str(kp).strip_edges()
			if ks != "":
				kicker_parts.append(_translate_text(ks))
	if not kicker_parts.is_empty():
		var k_txt: String = "  |  ".join(kicker_parts)
		_draw_left_zh(overlay, Rect2(46.0, 12.0, w - 58.0, 14.0), k_txt, 10, Color(0.78, 0.78, 0.82, 0.90), Color(0, 0, 0, 0), 0.0)

	# Soldier name (kept in original English)
	var name_v: Variant = vm.get("name")
	var nx: float = 46.0
	if name_v is Array:
		for seg in (name_v as Array):
			if seg is Array and (seg as Array).size() >= 1:
				var sa: Array = seg as Array
				var seg_s: String = str(sa[0])
				var is_bold: bool = bool(sa[1]) if sa.size() >= 2 else false
				var ncol: Color = Color(0.98, 0.98, 0.99, 1.0) if is_bold else Color(0.84, 0.84, 0.88, 0.92)
				var nsz: Vector2 = _cjk_font.get_string_size(seg_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
				var nasc: float = _cjk_font.get_ascent(18)
				overlay.draw_string(_cjk_font, Vector2(nx, 27.0 + nasc), seg_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, ncol)
				nx += nsz.x + 7.0
	elif name_v is String and str(name_v) != "":
		_draw_left_zh(overlay, Rect2(46.0, 26.0, w - 60.0, 22.0), str(name_v), 18, Color(0.98, 0.98, 0.99, 1.0), Color(0, 0, 0, 0), 0.0)

	# Rank + XP
	var rank_s: String = _translate_text(str(vm.get("rank", "")))
	var xp_s: String = _translate_text(str(vm.get("xp", "")))
	var rx_cur: float = 46.0
	if rank_s != "":
		var rsz: Vector2 = _cjk_font.get_string_size(rank_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
		_draw_left_zh(overlay, Rect2(rx_cur, 50.0, rsz.x + 4.0, 14.0), rank_s, 10, Color(0.82, 0.82, 0.86, 0.92), Color(0, 0, 0, 0), 0.0)
		rx_cur += rsz.x + 10.0
	if xp_s != "":
		_draw_left_zh(overlay, Rect2(rx_cur, 50.0, w - rx_cur - 12.0, 14.0), xp_s, 10, Color(0.70, 0.70, 0.75, 0.86), Color(0, 0, 0, 0), 0.0)

	# Rank ladder (PVT / PFC / CPL / SGT / SSG)
	var lad_v: Variant = vm.get("ladder")
	if lad_v is Array and not (lad_v as Array).is_empty():
		var lad: Array = lad_v as Array
		var grade_i: int = int(vm.get("grade", 0))
		var ly: float = 75.0
		var x0: float = 18.0
		var x1: float = w - 18.0
		overlay.draw_line(Vector2(x0, ly), Vector2(x1, ly), Color(1.0, 1.0, 1.0, 0.22), 1.0)
		var count_l: int = lad.size()
		for i in range(count_l):
			var lx: float = lerpf(x0, x1, float(i) / float(maxi(1, count_l - 1)))
			var is_cur: bool = (i <= grade_i)
			var dr: float = 4.2 if i == grade_i else 3.2
			var dp: PackedVector2Array = PackedVector2Array([
				Vector2(lx, ly - dr), Vector2(lx + dr, ly),
				Vector2(lx, ly + dr), Vector2(lx - dr, ly)
			])
			if is_cur:
				overlay.draw_colored_polygon(dp, Color(0.96, 0.96, 0.98, 0.98))
			else:
				overlay.draw_colored_polygon(dp, Color(0.08, 0.08, 0.10, 0.85))
				var dpl: PackedVector2Array = PackedVector2Array([dp[0], dp[1], dp[2], dp[3], dp[0]])
				overlay.draw_polyline(dpl, Color(0.76, 0.76, 0.80, 0.65), 1.1, true)
			var lbl: String = str(lad[i])
			var lcol: Color = Color(0.95, 0.95, 0.97, 0.96) if is_cur else Color(0.68, 0.68, 0.72, 0.78)
			var lr: Rect2 = Rect2(lx - 20.0, ly + 7.0, 40.0, 14.0)
			if i == 0:
				_draw_left_zh(overlay, Rect2(14.0, ly + 7.0, 40.0, 14.0), lbl, 10, lcol, Color(0, 0, 0, 0), 0.0)
			elif i == count_l - 1:
				_draw_right_zh(overlay, w - 14.0, ly + 7.0, 14.0, lbl, 10, lcol)
			else:
				_draw_centered_zh(overlay, lr, lbl, 10, lcol, Color(0, 0, 0, 0))

	# Stats (left: kills / downs) & Temper (right)
	var stats_v: Variant = vm.get("stats")
	if stats_v is Array:
		var sx: float = 16.0
		for st_item in (stats_v as Array):
			if st_item is Array and (st_item as Array).size() >= 2:
				var sa: Array = st_item as Array
				var val_s: String = str(sa[0])
				var lbl_s: String = _translate_text(str(sa[1]))
				_draw_left_zh(overlay, Rect2(sx, 102.0, 68.0, 22.0), val_s, 18, Color(0.96, 0.96, 0.98, 0.98), Color(0, 0, 0, 0), 0.0)
				_draw_left_zh(overlay, Rect2(sx, 124.0, 68.0, 14.0), lbl_s, 10, Color(0.70, 0.70, 0.75, 0.85), Color(0, 0, 0, 0), 0.0)
				sx += 68.0

	var temper_s: String = _translate_text(str(vm.get("temper", "")))
	if temper_s != "":
		_draw_right_zh(overlay, w - 16.0, 108.0, 16.0, temper_s, 12, Color(0.95, 0.95, 0.97, 0.96))
		_draw_right_zh(overlay, w - 16.0, 124.0, 14.0, "心態", 10, Color(0.70, 0.70, 0.75, 0.85))

	# Deeds (if any)
	var deeds_v: Variant = vm.get("deeds")
	if deeds_v is Array and not (deeds_v as Array).is_empty():
		var dy: float = float(card.call("_deeds_top")) if card.has_method("_deeds_top") else 146.0
		for d_el in (deeds_v as Array):
			var ds: String = _translate_text(str(d_el))
			if ds != "":
				_draw_left_zh(overlay, Rect2(16.0, dy, w - 32.0, 14.0), ds, 10, Color(0.88, 0.80, 0.56, 0.92), Color(0, 0, 0, 0), 0.0)
				dy += 14.0

	# Ammo bar pips + ammo word + rounds
	var ammo_base: float = float(card.call("_ammo_base")) if card.has_method("_ammo_base") else 160.0
	var ammo_v: Variant = vm.get("ammo")
	if ammo_v is Dictionary and not (ammo_v as Dictionary).is_empty():
		var ad: Dictionary = ammo_v as Dictionary
		var n_pips: int = clampi(int(ad.get("n", 0)), 0, 16)
		var full_pips: int = int(ad.get("full", 0))
		var band_i: int = int(ad.get("band", 0))
		var near_b: bool = bool(ad.get("near", false))
		var rounds_n: int = int(ad.get("rounds", 0))
		var aw_s: String = _translate_text(str(ad.get("word", "")))
		var pip_y: float = ammo_base - 14.0
		var px_cur: float = 16.0
		var pip_w: float = 4.5 if n_pips <= 12 else 3.5
		var pip_gap: float = 2.5 if n_pips <= 12 else 2.0
		for pi in range(n_pips):
			var pr: Rect2 = Rect2(px_cur, pip_y, pip_w, 12.0)
			if pi < full_pips:
				var pcol: Color = Color(0.94, 0.94, 0.96, 0.96) if band_i < 3 else Color(0.92, 0.56, 0.36, 0.96)
				overlay.draw_rect(pr, pcol, true)
			else:
				overlay.draw_rect(pr, Color(1.0, 1.0, 1.0, 0.16), true)
			px_cur += pip_w + pip_gap
		if aw_s != "":
			var aw_col: Color = Color(0.92, 0.82, 0.52, 0.96) if near_b else (Color(0.92, 0.50, 0.45, 0.96) if band_i >= 4 else Color(0.82, 0.82, 0.86, 0.90))
			_draw_left_zh(overlay, Rect2(px_cur + 6.0, pip_y - 1.0, 100.0, 15.0), aw_s, 10, aw_col, Color(0, 0, 0, 0), 0.0)
		var unit_w: float = _draw_right_zh(overlay, w - 16.0, pip_y, 14.0, "發", 10, Color(0.72, 0.72, 0.76, 0.88))
		_draw_right_zh(overlay, w - 16.0 - unit_w - 4.0, pip_y - 1.0, 15.0, str(rounds_n), 12, Color(0.95, 0.95, 0.97, 0.98))

	# Status dot + word + STATS / WATCH buttons
	var status_base: float = float(card.call("_status_base")) if card.has_method("_status_base") else 182.0
	var sy: float = status_base - 13.0
	var tone_i: int = int(vm.get("tone", 0))
	var dot_col: Color = Color(0.38, 0.84, 0.54, 1.0) if tone_i == 0 else (Color(0.94, 0.76, 0.36, 1.0) if tone_i == 1 else Color(0.92, 0.38, 0.36, 1.0))
	overlay.draw_circle(Vector2(20.0, sy + 7.0), 3.6, dot_col)
	var word_s: String = _translate_text(str(vm.get("word", "")))
	if word_s != "":
		_draw_left_zh(overlay, Rect2(30.0, sy, 132.0, 15.0), word_s, 11, Color(0.88, 0.88, 0.92, 0.95), Color(0, 0, 0, 0), 0.0)

	var stats_btn_v: Variant = card.get("_stats_btn")
	if stats_btn_v is Rect2 and (stats_btn_v as Rect2).size.x > 4.0:
		var sbr: Rect2 = stats_btn_v
		var s_open: bool = bool(vm.get("sheet_open", false))
		var s_hov: bool = sbr.has_point(mpos)
		var scol: Color = Color(0.96, 0.86, 0.56, 1.0) if s_open else (Color(0.98, 0.98, 1.0, 1.0) if s_hov else Color(0.84, 0.84, 0.88, 0.92))
		var bx: float = sbr.position.x + 6.0
		var by: float = sbr.get_center().y + 4.0
		overlay.draw_rect(Rect2(bx, by - 4.0, 2.0, 4.0), scol, true)
		overlay.draw_rect(Rect2(bx + 4.0, by - 7.0, 2.0, 7.0), scol, true)
		overlay.draw_rect(Rect2(bx + 8.0, by - 10.0, 2.0, 10.0), scol, true)
		_draw_left_zh(overlay, Rect2(bx + 14.0, sbr.position.y, sbr.size.x - 18.0, sbr.size.y), "詳情", 11, scol, Color(0, 0, 0, 0), 0.0)
		if s_open or s_hov:
			overlay.draw_line(Vector2(bx + 14.0, sbr.end.y - 3.0), Vector2(sbr.end.x - 6.0, sbr.end.y - 3.0), scol, 1.2)

	var watch_v: Variant = card.get("_watch")
	if watch_v is Rect2 and (watch_v as Rect2).size.x > 4.0:
		var wr: Rect2 = watch_v
		var is_w: bool = bool(vm.get("watching", false))
		var w_hov: bool = wr.has_point(mpos)
		var wcol: Color = Color(0.96, 0.86, 0.56, 1.0) if is_w else (Color(0.98, 0.98, 1.0, 1.0) if w_hov else Color(0.84, 0.84, 0.88, 0.92))
		var ex: float = wr.position.x + 11.0
		var ey: float = wr.get_center().y
		overlay.draw_arc(Vector2(ex, ey + 2.5), 6.5, PI * 1.18, PI * 1.82, 10, wcol, 1.3, true)
		overlay.draw_arc(Vector2(ex, ey - 2.5), 6.5, PI * 0.18, PI * 0.82, 10, wcol, 1.3, true)
		overlay.draw_circle(Vector2(ex, ey), 2.0, wcol)
		_draw_left_zh(overlay, Rect2(ex + 10.0, wr.position.y, wr.size.x - 20.0, wr.size.y), "追蹤中" if is_w else "觀察", 11, wcol, Color(0, 0, 0, 0), 0.0)

	# Bottom ammo chips (AUTO RE-ARM / PRESERVE AMMO)
	var chips_v: Variant = card.get("_chips")
	var orders_d: Dictionary = vm.get("orders") as Dictionary if vm.get("orders") is Dictionary else {}
	if chips_v is Array:
		var chips: Array = chips_v as Array
		var chip_labels: Array[String] = ["自動補彈", "節約彈藥"]
		var chip_states: Array[bool] = [bool(orders_d.get("auto", false)), bool(orders_d.get("save", false))]
		for ci in range(mini(chips.size(), 2)):
			if not (chips[ci] is Rect2):
				continue
			var cr: Rect2 = chips[ci]
			var is_on: bool = chip_states[ci]
			var is_chov: bool = cr.has_point(mpos)
			var cbg: Color = Color(0.14, 0.14, 0.16, 0.52) if is_chov else Color(0.06, 0.06, 0.07, 0.42)
			var cbdr: Color = Color(0.85, 0.85, 0.90, 0.36) if is_chov else Color(1.0, 1.0, 1.0, 0.16)
			var ccol: Color = Color(0.95, 0.95, 0.97, 0.96) if is_on else Color(0.72, 0.72, 0.76, 0.88)
			_draw_glass_box(overlay, cr, cbg, cbdr, 5, 1)
			_draw_left_zh(overlay, Rect2(cr.position.x + 8.0, cr.position.y, cr.size.x - 40.0, cr.size.y), chip_labels[ci], 11, ccol, Color(0, 0, 0, 0), 0.0)
			_draw_toggle_pill(overlay, cr.end.x - 8.0, cr.get_center().y, is_on)

	# Special unit action buttons (ATGM / Recon / Scope) if present
	for sp_pair in [["_atgm_btn", "部署飛彈"], ["_recon_btn", "偵察無人機"], ["_scope_btn", "望遠鏡"]]:
		var sp_v: Variant = card.get(str(sp_pair[0]))
		if sp_v is Rect2 and (sp_v as Rect2).size.x > 6.0 and (sp_v as Rect2).size.y > 6.0:
			var spr: Rect2 = sp_v
			var is_shov: bool = spr.has_point(mpos)
			_draw_glass_box(overlay, spr, Color(0.18, 0.18, 0.20, 0.52) if is_shov else Color(0.06, 0.06, 0.07, 0.44), Color(1.0, 1.0, 1.0, 0.22), 5, 1)
			_draw_centered_zh(overlay, spr, str(sp_pair[1]), 11, Color(0.94, 0.94, 0.96, 0.96), Color(0, 0, 0, 0))

func _draw_town_banner_overlay(overlay: Control, town: Control) -> void:
	if _cjk_font == null or town == null or not is_instance_valid(town):
		return
	var clock_s: String = str(town.get("_clock")).strip_edges()
	var title_raw: String = str(town.get("_title")).strip_edges()
	var right_raw: String = str(town.get("_right")).strip_edges()
	var event_raw: String = str(town.get("_event")).strip_edges()
	var title_s: String = _translate_text(title_raw) if title_raw != "" else ""
	var right_s: String = _translate_text(right_raw) if right_raw != "" else ""
	var event_s: String = _translate_text(event_raw) if event_raw != "" else ""

	var accent_v: Variant = town.get("_accent")
	var accent: Color = accent_v as Color if accent_v is Color else Color(0.91, 0.78, 0.52, 1.0)
	var right_col_v: Variant = town.get("_right_col")
	var right_col: Color = right_col_v as Color if right_col_v is Color else Color(0.80, 0.82, 0.85, 0.95)
	var event_col_v: Variant = town.get("_event_col")
	var event_col: Color = event_col_v as Color if event_col_v is Color else accent
	var filled: bool = bool(town.get("_filled"))

	var fsz_clock: int = 14
	var fsz_title: int = 13
	var fsz_right: int = 13
	var clock_w: float = _cjk_font.get_string_size(clock_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz_clock).x if clock_s != "" else 0.0
	var title_w: float = _cjk_font.get_string_size(title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz_title).x if title_s != "" else 0.0
	var right_w: float = _cjk_font.get_string_size(right_s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz_right).x if right_s != "" else 0.0

	var pad_x: float = 16.0
	var total_w: float = pad_x * 2.0
	if clock_w > 0.0:
		total_w += clock_w + 18.0
	if title_w > 0.0:
		total_w += 18.0 + title_w
	if right_w > 0.0:
		total_w += 14.0 + right_w
	total_w = maxf(total_w, 120.0)

	var ph: float = clampf(town.size.y, 26.0, 34.0)
	var px: float = (town.size.x - total_w) * 0.5
	var pill_r: Rect2 = Rect2(px, 0.0, total_w, ph)
	_draw_glass_box(overlay, pill_r, Color(0.08, 0.08, 0.09, 0.56), Color(1.0, 1.0, 1.0, 0.18), int(ph * 0.5), 1)

	var x: float = px + pad_x
	var cy: float = ph * 0.5
	if clock_w > 0.0:
		_draw_left_zh(overlay, Rect2(x, 0.0, clock_w + 4.0, ph), clock_s, fsz_clock, Color(0.95, 0.95, 0.97, 0.98), Color(0, 0, 0, 0), 0.0)
		x += clock_w + 9.0
		overlay.draw_line(Vector2(x, 6.0), Vector2(x, ph - 6.0), Color(1.0, 1.0, 1.0, 0.24), 1.0)
		x += 9.0

	if title_w > 0.0:
		# Flag pole + pennant
		var pole_x: float = x + 2.0
		overlay.draw_line(Vector2(pole_x, cy - 6.5), Vector2(pole_x, cy + 7.0), Color(0.85, 0.85, 0.88, 0.92), 1.4, true)
		var fpts: PackedVector2Array = PackedVector2Array([
			Vector2(pole_x + 0.5, cy - 6.5),
			Vector2(pole_x + 11.0, cy - 2.5),
			Vector2(pole_x + 0.5, cy + 1.0)
		])
		if filled:
			overlay.draw_colored_polygon(fpts, accent)
		else:
			var fpl: PackedVector2Array = PackedVector2Array([fpts[0], fpts[1], fpts[2], fpts[0]])
			overlay.draw_polyline(fpl, accent, 1.4, true)
		x += 18.0
		_draw_left_zh(overlay, Rect2(x, 0.0, title_w + 4.0, ph), title_s, fsz_title, Color(0.94, 0.94, 0.96, 0.96), Color(0, 0, 0, 0), 0.0)
		x += title_w

	if right_w > 0.0:
		x += 14.0
		_draw_left_zh(overlay, Rect2(x, 0.0, right_w + 4.0, ph), right_s, fsz_right, right_col, Color(0, 0, 0, 0), 0.0)

	if event_s != "":
		var esz: Vector2 = _cjk_font.get_string_size(event_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		var ew: float = esz.x + 24.0
		var er: Rect2 = Rect2((town.size.x - ew) * 0.5, ph + 5.0, ew, 24.0)
		_draw_glass_box(overlay, er, Color(0.08, 0.08, 0.09, 0.68), Color(event_col.r, event_col.g, event_col.b, 0.45), 12, 1)
		_draw_centered_zh(overlay, er, event_s, 12, event_col, Color(0, 0, 0, 0))

func _process_trench_bar(node: Node, dump_only: bool, skip_dump: bool) -> void:
	_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
	_patch_control_fonts(node)
	_patch_object_fonts(node)
	if _trench_note_argc == -1:
		_trench_note_argc = -2
		var scr: Script = node.get_script()
		if scr != null:
			for m in scr.get_script_method_list():
				if m is Dictionary:
					var md: Dictionary = m as Dictionary
					if str(md.get("name", "")) == "_note":
						var args_v: Variant = md.get("args")
						if args_v is Array:
							_trench_note_argc = (args_v as Array).size()
						break
	_sync_single_dossier_overlay(node, "_ZhTwTrenchOverlay", _draw_trench_bar_overlay, dump_only, false)

func _draw_trench_style_glyph(overlay: Control, col_idx: int, rect: Rect2, col: Color, lw: float) -> void:
	var cx: float = rect.get_center().x
	var cy: float = rect.position.y + rect.size.y * 0.38
	var hw: float = minf(28.0, rect.size.x * 0.36)
	var hh: float = 7.5
	if col_idx == 0:
		# ZIG-ZAG
		var pts: PackedVector2Array = PackedVector2Array([
			Vector2(cx - hw, cy + hh), Vector2(cx - hw * 0.62, cy + hh),
			Vector2(cx - hw * 0.42, cy - hh), Vector2(cx + hw * 0.22, cy - hh),
			Vector2(cx + hw * 0.42, cy + hh), Vector2(cx + hw * 0.80, cy + hh),
			Vector2(cx + hw, cy - hh)
		])
		overlay.draw_polyline(pts, col, lw, true)
	elif col_idx == 1:
		# SAWTOOTH
		var pts: PackedVector2Array = PackedVector2Array([
			Vector2(cx - hw, cy + hh), Vector2(cx - hw * 0.5, cy - hh),
			Vector2(cx, cy + hh), Vector2(cx + hw * 0.5, cy - hh),
			Vector2(cx + hw, cy + hh)
		])
		overlay.draw_polyline(pts, col, lw, true)
	elif col_idx == 2:
		# SQUARE
		var pts: PackedVector2Array = PackedVector2Array([
			Vector2(cx - hw, cy + hh), Vector2(cx - hw * 0.62, cy + hh),
			Vector2(cx - hw * 0.62, cy - hh), Vector2(cx - hw * 0.14, cy - hh),
			Vector2(cx - hw * 0.14, cy + hh), Vector2(cx + hw * 0.14, cy + hh),
			Vector2(cx + hw * 0.14, cy - hh), Vector2(cx + hw * 0.62, cy - hh),
			Vector2(cx + hw * 0.62, cy + hh), Vector2(cx + hw, cy + hh)
		])
		overlay.draw_polyline(pts, col, lw, true)
	elif col_idx == 3:
		# SNAKE (sine wave)
		var pts: PackedVector2Array = PackedVector2Array()
		for i in range(17):
			var t: float = float(i) / 16.0
			var px: float = lerpf(cx - hw, cx + hw, t)
			var py: float = cy - sin(t * TAU * 1.25) * hh
			pts.append(Vector2(px, py))
		overlay.draw_polyline(pts, col, lw, true)
	elif col_idx == 4:
		# BAYS
		var pts: PackedVector2Array = PackedVector2Array([
			Vector2(cx - hw, cy + hh), Vector2(cx - hw * 0.62, cy + hh),
			Vector2(cx - hw * 0.48, cy - hh), Vector2(cx - hw * 0.16, cy - hh),
			Vector2(cx - hw * 0.04, cy + hh), Vector2(cx + hw * 0.24, cy + hh),
			Vector2(cx + hw * 0.36, cy - hh), Vector2(cx + hw * 0.68, cy - hh),
			Vector2(cx + hw * 0.80, cy + hh), Vector2(cx + hw, cy + hh)
		])
		overlay.draw_polyline(pts, col, lw, true)
	elif col_idx == 5:
		# AS DRAWN (free curve)
		var pts: PackedVector2Array = PackedVector2Array()
		for i in range(17):
			var t: float = float(i) / 16.0
			var px: float = lerpf(cx - hw, cx + hw, t)
			var py: float = cy - sin(t * PI * 1.8 + 0.4) * (hh * 0.85) + (t - 0.5) * 4.0
			pts.append(Vector2(px, py))
		overlay.draw_polyline(pts, col, lw, true)
	elif col_idx == 6:
		# STRAIGHT
		overlay.draw_line(Vector2(cx - hw, cy), Vector2(cx + hw, cy), col, lw, true)
	else:
		# RING
		overlay.draw_arc(Vector2(cx, cy), 11.0, 0.0, TAU, 24, col, lw, true)

func _draw_trench_bar_overlay(overlay: Control, bar: Control) -> void:
	if _cjk_font == null or bar == null or not is_instance_valid(bar):
		return
	_draw_glass_box(overlay, Rect2(Vector2.ZERO, bar.size), Color(0.08, 0.08, 0.09, 0.56), Color(1.0, 1.0, 1.0, 0.18), 6, 1)

	var cmd_v: Variant = bar.get("cmd")
	var active_style: int = 0
	var active_kind: int = 0
	if cmd_v is Object and is_instance_valid(cmd_v):
		var cmd_obj: Object = cmd_v as Object
		active_style = int(cmd_obj.get("_brush_style"))
		active_kind = int(cmd_obj.get("_brush_kind"))
	var mpos: Vector2 = bar.get_local_mouse_position()

	# Visual order matches TrenchBar columns 0..7 -> command.gd BRUSH_STYLE_NAME IDs
	var col_to_style: Array[int] = [0, 4, 5, 1, 2, 3, 6, 7]
	var style_labels: Array[String] = ["之字形", "鋸齒形", "方形齒", "蛇形", "掩體灣", "手繪", "直線", "環形"]
	var divider_y: float = bar.size.y * 0.62
	for ci in range(8):
		var rv: Variant = bar.call("_cell_rect", ci)
		if not (rv is Rect2):
			continue
		var r: Rect2 = rv
		divider_y = maxf(divider_y, r.end.y + 4.0)
		var is_sel: bool = (col_to_style[ci] == active_style)
		var is_hov: bool = r.has_point(mpos)
		if is_hov and not is_sel:
			overlay.draw_rect(r, Color(1.0, 1.0, 1.0, 0.08), true)
		var col: Color = Color(0.97, 0.97, 0.98, 1.0) if is_sel else (Color(0.90, 0.90, 0.93, 0.95) if is_hov else Color(0.72, 0.72, 0.76, 0.85))
		_draw_trench_style_glyph(overlay, ci, r, col, 2.2 if is_sel else 1.5)
		var lbl_r: Rect2 = Rect2(r.position.x, r.position.y + r.size.y * 0.60, r.size.x, r.size.y * 0.36)
		_draw_centered_zh(overlay, lbl_r, style_labels[ci], 11, col, Color(0, 0, 0, 0))
		if is_sel:
			overlay.draw_line(Vector2(r.position.x + 8.0, r.end.y - 1.0), Vector2(r.end.x - 8.0, r.end.y - 1.0), Color(0.97, 0.97, 0.98, 0.95), 2.0)

	overlay.draw_line(Vector2(14.0, divider_y), Vector2(bar.size.x - 14.0, divider_y), Color(1.0, 1.0, 1.0, 0.14), 1.0)

	# 5 trench kinds
	var kind_labels: Array[String] = ["射擊壕", "交通壕", "迫近壕", "掩體坑", "掩蔽部"]
	for ki in range(5):
		var kv: Variant = bar.call("_kind_rect", ki)
		if not (kv is Rect2):
			continue
		var kr: Rect2 = kv
		var is_ksel: bool = (ki == active_kind)
		var is_khov: bool = kr.has_point(mpos)
		if is_khov:
			overlay.draw_rect(kr, Color(1.0, 1.0, 1.0, 0.10), true)
		var kcol: Color = Color(0.97, 0.97, 0.98, 1.0) if (is_ksel or is_khov) else Color(0.70, 0.70, 0.75, 0.85)
		_draw_centered_zh(overlay, kr, kind_labels[ki], 11, kcol, Color(0, 0, 0, 0))
		if is_ksel:
			overlay.draw_line(Vector2(kr.position.x + 4.0, kr.end.y - 3.0), Vector2(kr.end.x - 4.0, kr.end.y - 3.0), Color(0.97, 0.97, 0.98, 0.95), 1.8)

	# FACING + arrow
	var fv: Variant = bar.call("_face_rect")
	if fv is Rect2:
		var fr: Rect2 = fv
		var is_fhov: bool = fr.has_point(mpos)
		if is_fhov:
			overlay.draw_rect(fr, Color(1.0, 1.0, 1.0, 0.08), true)
		var fcol: Color = Color(0.95, 0.95, 0.97, 1.0) if is_fhov else Color(0.75, 0.75, 0.80, 0.90)
		var ftxt_r: Rect2 = Rect2(fr.position.x, fr.position.y, maxf(32.0, fr.size.x - 24.0), fr.size.y)
		_draw_centered_zh(overlay, ftxt_r, "朝向", 11, fcol, Color(0, 0, 0, 0))
		var arr_v: Variant = bar.get("_arrow")
		var dir: Vector2 = (arr_v as Vector2).normalized() if (arr_v is Vector2 and (arr_v as Vector2).length() > 0.01) else Vector2(0.0, -1.0)
		var ac: Vector2 = Vector2(fr.end.x - 13.0, fr.get_center().y)
		var p0: Vector2 = ac - dir * 6.5
		var p1: Vector2 = ac + dir * 6.5
		var perp: Vector2 = Vector2(-dir.y, dir.x)
		overlay.draw_line(p0, p1, fcol, 1.8, true)
		overlay.draw_line(p1, p1 - dir * 4.5 + perp * 3.8, fcol, 1.6, true)
		overlay.draw_line(p1, p1 - dir * 4.5 - perp * 3.8, fcol, 1.6, true)

	# UNDO
	var uv: Variant = bar.call("_undo_rect")
	if uv is Rect2:
		var ur: Rect2 = uv
		var can_undo: bool = bool(bar.get("_can_undo"))
		var is_uhov: bool = can_undo and ur.has_point(mpos)
		if is_uhov:
			overlay.draw_rect(ur, Color(1.0, 1.0, 1.0, 0.08), true)
		var ucol: Color = Color(0.96, 0.96, 0.98, 1.0) if is_uhov else (Color(0.82, 0.82, 0.86, 0.92) if can_undo else Color(0.50, 0.50, 0.54, 0.62))
		_draw_centered_zh(overlay, ur, "復原", 11, ucol, Color(0, 0, 0, 0))

	# Floating hover tooltip above TrenchBar
	var hov_key: String = str(bar.get("_hover"))
	if hov_key != "":
		var note_en: String = ""
		if _trench_note_argc == 0:
			note_en = str(bar.call("_note"))
		elif _trench_note_argc == 1:
			note_en = str(bar.call("_note", hov_key))
		note_en = note_en.strip_edges()
		if note_en != "":
			var note_zh: String = _translate_text(note_en)
			if note_zh == note_en:
				_record_untranslated(note_en, bar, false)
			var nsz: Vector2 = _cjk_font.get_string_size(note_zh, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var nw: float = maxf(140.0, nsz.x + 28.0)
			var nh: float = 26.0
			var nr: Rect2 = Rect2((bar.size.x - nw) * 0.5, -34.0, nw, nh)
			_draw_glass_box(overlay, nr, Color(0.08, 0.08, 0.09, 0.82), Color(1.0, 1.0, 1.0, 0.22), 5, 1)
			_draw_centered_zh(overlay, nr, note_zh, 12, Color(0.96, 0.96, 0.96, 1.0), Color(0, 0, 0, 0))

func _translate_dossier_sub(sub_v: Variant, props: Array, dump_only: bool, skip_dump: bool) -> void:
	if not (sub_v is Node) or not is_instance_valid(sub_v):
		return
	var sub: Node = sub_v as Node
	if sub is CanvasItem and not (sub as CanvasItem).is_visible_in_tree():
		return
	var changed: bool = false
	for p in props:
		var prop: String = str(p)
		var v: Variant = sub.get(prop)
		if v is String:
			var s: String = str(v)
			var tr_s: String = _translate_dossier_string(s, sub, dump_only, skip_dump)
			if tr_s != s:
				sub.set(prop, tr_s)
				changed = true
		elif v is Dictionary:
			var vd: Dictionary = v as Dictionary
			if not vd.is_empty():
				if _translate_dossier_dict(vd, sub, dump_only, skip_dump, 0):
					changed = true
		elif v is Array:
			var va: Array = v as Array
			if not va.is_empty():
				if _translate_dossier_array(va, sub, dump_only, skip_dump, 0):
					changed = true
	if changed and sub is CanvasItem:
		(sub as CanvasItem).queue_redraw()
		for ch in sub.get_children():
			if ch is CanvasItem and is_instance_valid(ch):
				(ch as CanvasItem).queue_redraw()

func _translate_dossier_string(s: String, node: Node, dump_only: bool, skip_dump: bool) -> String:
	if s == "" or _rx_has_cjk.search(s) != null:
		return s
	var upper: String = s.strip_edges().to_upper()
	if upper in ROLE_CODES_KEEP:
		return s
	if dump_only:
		_record_untranslated(s, node, skip_dump)
		return s
	var tr_s: String = _translate_text(s)
	if tr_s != s:
		return tr_s
	_record_untranslated(s, node, skip_dump)
	return s

func _translate_dossier_dict(d: Dictionary, node: Node, dump_only: bool, skip_dump: bool, depth: int) -> bool:
	if depth > 6:
		return false
	var changed: bool = false
	var is_soldier_row: bool = d.has("rank") or d.has("surname") or d.has("soldier") or d.has("man")
	for k in d.keys():
		var ks: String = str(k).to_lower()
		if ks in DOSSIER_SKIP_KEYS:
			continue
		if is_soldier_row and (ks == "name" or ks == "who"):
			continue
		if ks == "pips":
			continue
		var v: Variant = d[k]
		if v is String:
			var s: String = str(v)
			var tr_s: String = _translate_dossier_string(s, node, dump_only, skip_dump)
			if tr_s != s:
				d[k] = tr_s
				changed = true
		elif v is Dictionary:
			if _translate_dossier_dict(v as Dictionary, node, dump_only, skip_dump, depth + 1):
				changed = true
		elif v is Array:
			if _translate_dossier_array(v as Array, node, dump_only, skip_dump, depth + 1):
				changed = true
		elif v is PackedStringArray:
			var psa: PackedStringArray = v
			var p_changed: bool = false
			for i in range(psa.size()):
				var ps: String = str(psa[i])
				var ptr: String = _translate_dossier_string(ps, node, dump_only, skip_dump)
				if ptr != ps:
					psa[i] = ptr
					p_changed = true
			if p_changed:
				d[k] = psa
				changed = true
	return changed

func _translate_dossier_array(arr: Array, node: Node, dump_only: bool, skip_dump: bool, depth: int) -> bool:
	if depth > 6 or arr.is_empty():
		return false
	var changed: bool = false
	for i in range(arr.size()):
		var el: Variant = arr[i]
		if el is String:
			var s: String = str(el)
			var tr_s: String = _translate_dossier_string(s, node, dump_only, skip_dump)
			if tr_s != s:
				arr[i] = tr_s
				changed = true
		elif el is Dictionary:
			if _translate_dossier_dict(el as Dictionary, node, dump_only, skip_dump, depth + 1):
				changed = true
		elif el is Array:
			if _translate_dossier_array(el as Array, node, dump_only, skip_dump, depth + 1):
				changed = true
	return changed

func _maybe_dump_dossier_live(node: Node) -> void:
	if _api == null:
		return
	var dirty: bool = false

	if not _dossier_scripts_dumped:
		_dossier_scripts_dumped = true
		var seen: Dictionary = {}
		var scripts_out: Dictionary = {}
		var d_scr: Script = node.get_script()
		if d_scr != null:
			_collect_script_text_constants(d_scr, scripts_out, seen, 0)
		for sn in ["_foot", "_pips", "_squad", "_orders", "_direct", "_card", "_hull_card", "_roster", "_tab", "_roll", "_sheet", "_create", "_smoke_chip", "_detonate"]:
			var sv: Variant = node.get(sn)
			if sv is Object and is_instance_valid(sv):
				var s_obj: Script = (sv as Object).get_script()
				if s_obj != null:
					_collect_script_text_constants(s_obj, scripts_out, seen, 0)
		_dossier_dump_cache["scripts"] = scripts_out
		dirty = true

	var foot_v: Variant = node.get("_foot")
	var pips_v: Variant = node.get("_pips")
	var foot_vis: bool = (foot_v is CanvasItem and is_instance_valid(foot_v) and (foot_v as CanvasItem).is_visible_in_tree())
	var pips_vis: bool = (pips_v is CanvasItem and is_instance_valid(pips_v) and (pips_v as CanvasItem).is_visible_in_tree())
	if (foot_vis or pips_vis) and not _dossier_squad_dumped:
		_dossier_squad_dumped = true
		var sq_snap: Dictionary = {}
		if foot_v is Control and is_instance_valid(foot_v):
			var fc: Control = foot_v as Control
			sq_snap["foot"] = {
				"size": str(fc.size),
				"st": _serialize_text_value(fc.get("st"), 0),
				"pv": _serialize_text_value(fc.get("pv"), 0),
				"_plays": _serialize_text_value(fc.get("_plays"), 0),
				"_throws": _serialize_text_value(fc.get("_throws"), 0),
			}
		if pips_v is Control and is_instance_valid(pips_v):
			var pc: Control = pips_v as Control
			sq_snap["pips"] = {
				"size": str(pc.size),
				"vm": _serialize_text_value(pc.get("vm"), 0),
				"rows_st": _serialize_text_value(pc.get("rows_st"), 0),
				"_teams": _serialize_text_value(pc.get("_teams"), 0),
				"_pips": _serialize_text_value(pc.get("_pips"), 0),
				"_ord": _serialize_text_value(pc.get("_ord"), 0),
				"_rparts": _serialize_text_value(pc.get("_rparts"), 0),
				"_disband": str(pc.get("_disband")),
				"_ammo_y": str(pc.get("_ammo_y")),
				"_rows_y": str(pc.get("_rows_y")),
			}
		var tab_v: Variant = node.get("_tab")
		if tab_v is Control and is_instance_valid(tab_v):
			var tc: Control = tab_v as Control
			sq_snap["tab"] = {
				"size": str(tc.size),
				"count": str(tc.get("count")),
				"open": str(tc.get("open")),
			}
		_dossier_dump_cache["squad_live"] = sq_snap
		dirty = true

	var roll_v: Variant = node.get("_roll")
	var roll_vis: bool = (roll_v is CanvasItem and is_instance_valid(roll_v) and (roll_v as CanvasItem).is_visible_in_tree())
	if roll_vis and not _dossier_roll_dumped:
		_dossier_roll_dumped = true
		var rc: Control = roll_v as Control
		var roll_snap: Dictionary = {
			"size": str(rc.size),
			"sums": _serialize_text_value(rc.get("sums"), 0),
		}
		var list_v: Variant = rc.get("list")
		if list_v is Control and is_instance_valid(list_v):
			var lc: Control = list_v as Control
			roll_snap["list"] = {
				"size": str(lc.size),
				"rank_w": str(lc.get("rank_w")),
				"rows": _serialize_text_value(lc.get("rows"), 0),
			}
		_dossier_dump_cache["roll_live"] = roll_snap
		dirty = true

	var card_v: Variant = node.get("_card")
	var card_vis: bool = (card_v is CanvasItem and is_instance_valid(card_v) and (card_v as CanvasItem).is_visible_in_tree())
	if card_vis and not _dossier_card_dumped:
		_dossier_card_dumped = true
		var cc: Control = card_v as Control
		_dossier_dump_cache["card_live"] = {
			"size": str(cc.size),
			"vm": _serialize_text_value(cc.get("vm"), 0),
			"_chips": _serialize_text_value(cc.get("_chips"), 0),
			"_stats_btn": str(cc.get("_stats_btn")),
			"_watch": str(cc.get("_watch")),
			"_atgm_btn": str(cc.get("_atgm_btn")),
			"_recon_btn": str(cc.get("_recon_btn")),
			"_scope_btn": str(cc.get("_scope_btn")),
			"deeds_top": str(cc.call("_deeds_top")) if cc.has_method("_deeds_top") else "",
			"ammo_base": str(cc.call("_ammo_base")) if cc.has_method("_ammo_base") else "",
			"status_base": str(cc.call("_status_base")) if cc.has_method("_status_base") else "",
		}
		dirty = true

	if dirty:
		_dossier_dump_cache["dumped_at"] = Time.get_datetime_string_from_system()
		_save_sorted_json(DOSSIER_DUMP_FILE, _dossier_dump_cache)
		_api.log_info("已匯出 Dossier 小隊／總覽即時結構至：" + _api.resolve_path(DOSSIER_DUMP_FILE))

func _str_units(s: String) -> int:
	var total: int = 0
	for i in range(s.length()):
		total += 1 if s[i].unicode_at(0) < 128 else 2
	return total

func _wrap_cjk_lines(text: String, max_units: int = 38) -> Array:
	var out: Array = []
	for para in text.split("\n", true):
		var line: String = ""
		var units: int = 0
		var last_break_idx: int = -1
		var last_break_units: int = 0
		for i in range(para.length()):
			var ch: String = para[i]
			var u: int = 1 if ch.unicode_at(0) < 128 else 2
			if units > 0 and units + u > max_units and not (ch in CJK_NO_LINE_START):
				if last_break_idx > 0 and last_break_units >= int(float(max_units) * 0.55) and last_break_idx < line.length():
					out.append(line.substr(0, last_break_idx).strip_edges())
					line = (line.substr(last_break_idx) + ch).lstrip(" ")
					units = _str_units(line)
				elif line.length() >= 2 and (line[line.length() - 1] in CJK_NO_LINE_END):
					out.append(line.substr(0, line.length() - 1))
					line = line[line.length() - 1] + ch
					units = _str_units(line)
				else:
					out.append(line)
					line = "" if ch == " " else ch
					units = 0 if ch == " " else u
				last_break_idx = -1
				last_break_units = 0
				for j in range(line.length()):
					if line[j] in CJK_BREAK_AFTER:
						last_break_idx = j + 1
						last_break_units = _str_units(line.substr(0, last_break_idx))
			else:
				line += ch
				units += u
				if ch in CJK_BREAK_AFTER:
					last_break_idx = line.length()
					last_break_units = units
		if line != "" or out.is_empty():
			out.append(line)
	return out

func _translate_dynamic_dict(d: Dictionary, node: Node, dump_only: bool, skip_dump: bool, depth: int, row_wrap: int = 22) -> bool:
	if depth > 7:
		return false
	var changed := false
	for k in d.keys():
		var ks := str(k)
		if ks.to_lower() in SKIP_DICT_KEYS:
			continue
		var v: Variant = d[k]
		if v is String:
			var s := str(v)
			if s != "" and _rx_has_cjk.search(s) == null:
				if dump_only:
					_record_untranslated(s, node, skip_dump)
				else:
					var tr_s := _translate_text(s)
					if tr_s != s:
						d[k] = tr_s
						changed = true
					else:
						_record_untranslated(s, node, skip_dump)
		elif v is Array:
			if _translate_dynamic_array(v as Array, node, dump_only, skip_dump, depth + 1, 36, false, row_wrap):
				changed = true
		elif v is PackedStringArray:
			var psa: PackedStringArray = v
			if not psa.is_empty():
				var arr_tmp: Array = []
				for s_item in psa:
					arr_tmp.append(s_item)
				var psa_wrap: int = row_wrap if depth >= 1 else (42 if ks == "note" else 38)
				if _translate_dynamic_array(arr_tmp, node, dump_only, skip_dump, depth + 1, psa_wrap, true, row_wrap):
					var new_psa := PackedStringArray()
					for wl in arr_tmp:
						new_psa.append(str(wl))
					d[k] = new_psa
					changed = true
		elif v is Dictionary:
			if _translate_dynamic_dict(v as Dictionary, node, dump_only, skip_dump, depth + 1, row_wrap):
				changed = true
	return changed

func _translate_dynamic_array(arr: Array, node: Node, dump_only: bool, skip_dump: bool, depth: int, wrap_units: int = 36, is_paragraph: bool = false, row_wrap: int = 22) -> bool:
	if depth > 7 or arr.is_empty():
		return false

	var all_strings := true
	var any_cjk := false
	for el in arr:
		if not (el is String):
			all_strings = false
			break
		if _rx_has_cjk.search(str(el)) != null:
			any_cjk = true

	if all_strings:
		if any_cjk:
			return false
		if is_paragraph:
			var parts := PackedStringArray()
			for el in arr:
				parts.append(str(el).strip_edges())
			var joined := " ".join(parts).strip_edges()
			if joined == "":
				return false
			if dump_only:
				_record_untranslated(joined, node, skip_dump)
				return false
			var tr_joined := _translate_text(joined)
			if tr_joined != joined:
				var wrapped := _wrap_cjk_lines(tr_joined, wrap_units)
				arr.clear()
				for wl in wrapped:
					arr.append(wl)
				return true
			_record_untranslated(joined, node, skip_dump)
			return false

		if arr.size() >= 2:
			var parts := PackedStringArray()
			for el in arr:
				parts.append(str(el).strip_edges())
			var joined := " ".join(parts).strip_edges()
			if joined != "":
				if not dump_only:
					var tr_joined := _translate_text(joined)
					if tr_joined != joined:
						var wrapped := _wrap_cjk_lines(tr_joined, wrap_units)
						arr.clear()
						for wl in wrapped:
							arr.append(wl)
						return true
		var item_changed := false
		for i in range(arr.size()):
			var s := str(arr[i])
			if s != "" and _rx_has_cjk.search(s) == null:
				if dump_only:
					_record_untranslated(s, node, skip_dump)
				else:
					var tr_s := _translate_text(s)
					if tr_s != s:
						arr[i] = tr_s
						item_changed = true
					else:
						_record_untranslated(s, node, skip_dump)
		return item_changed

	var changed := false
	for i in range(arr.size()):
		var el: Variant = arr[i]
		if el is String:
			var s := str(el)
			if s != "" and _rx_has_cjk.search(s) == null:
				if dump_only:
					_record_untranslated(s, node, skip_dump)
				else:
					var tr_s := _translate_text(s)
					if tr_s != s:
						arr[i] = tr_s
						changed = true
					else:
						_record_untranslated(s, node, skip_dump)
		elif el is Dictionary:
			if _translate_dynamic_dict(el as Dictionary, node, dump_only, skip_dump, depth + 1, row_wrap):
				changed = true
		elif el is Array:
			var next_wrap: int = row_wrap if depth >= 1 else wrap_units
			if _translate_dynamic_array(el as Array, node, dump_only, skip_dump, depth + 1, next_wrap, false, row_wrap):
				changed = true
		elif el is PackedStringArray:
			var psa: PackedStringArray = el
			if not psa.is_empty():
				var arr_tmp: Array = []
				for s_item in psa:
					arr_tmp.append(s_item)
				var sub_wrap: int = row_wrap if depth >= 1 else wrap_units
				if _translate_dynamic_array(arr_tmp, node, dump_only, skip_dump, depth + 1, sub_wrap, true, row_wrap):
					var new_psa := PackedStringArray()
					for wl in arr_tmp:
						new_psa.append(str(wl))
					arr[i] = new_psa
					changed = true
	return changed

func _apply_prop_translation(node: Node, slot: String, current: String, setter: Callable, dump_only: bool, skip_dump: bool) -> bool:
	if current == "":
		return false

	var last_key := META_LAST_PREFIX + slot
	var orig_key := META_ORIG_PREFIX + slot

	if node.has_meta(last_key) and str(node.get_meta(last_key)) == current:
		return false

	node.set_meta(orig_key, current)

	if dump_only:
		_record_untranslated(current, node, skip_dump)
		return false

	var translated := _translate_text(current)
	if translated != current:
		_hot_nodes[node.get_instance_id()] = { "node": node, "skip_dump": skip_dump }
		node.set_meta(last_key, translated)
		setter.call(translated)
		if "\n" in translated:
			_record_untranslated(translated, node, skip_dump)
		return true

	_record_untranslated(current, node, skip_dump)
	return false

func _process_indexed_items(
	node: Node,
	count: int,
	get_text: Callable,
	set_text: Callable,
	get_tip: Callable,
	set_tip: Callable,
	dump_only: bool,
	skip_dump: bool
) -> void:
	for i in range(count):
		var txt := str(get_text.call(i))
		if txt != "":
			_apply_prop_translation(node, "item_%d_text" % i, txt, func(v): set_text.call(i, v), dump_only, skip_dump)
		var tip := str(get_tip.call(i))
		if tip != "":
			_apply_prop_translation(node, "item_%d_tip" % i, tip, func(v): set_tip.call(i, v), dump_only, skip_dump)

# ---------------------------------------------------------------------------
# 還原原文（停用或卸載時）
# ---------------------------------------------------------------------------

func _restore_all_nodes() -> void:
	_hot_nodes.clear()
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	_restore_walk(tree.root)

func _restore_walk(node: Node) -> void:
	if not is_instance_valid(node):
		return
	if not _is_under_defiladese(node):
		_restore_single_node(node)
	for child in node.get_children():
		_restore_walk(child)

func _restore_single_node(node: Node) -> void:
	var restored := false

	if node is Label:
		restored = _restore_prop(node, "text", func(v): node.set("text", v)) or restored
	elif node is RichTextLabel:
		restored = _restore_prop(node, "text", func(v): node.set("text", v)) or restored
	elif node is OptionButton:
		var ob := node as OptionButton
		for i in range(ob.item_count):
			restored = _restore_prop(ob, "item_%d_text" % i, func(v): ob.set_item_text(i, v)) or restored
			restored = _restore_prop(ob, "item_%d_tip" % i, func(v): ob.set_item_tooltip(i, v)) or restored
	elif node is MenuButton:
		var mb := node as MenuButton
		restored = _restore_prop(mb, "text", func(v): mb.set("text", v)) or restored
		var popup: PopupMenu = mb.get_popup()
		if popup != null:
			_restore_single_node(popup)
	elif node is Button:
		restored = _restore_prop(node, "text", func(v): node.set("text", v)) or restored
	elif node is LinkButton:
		restored = _restore_prop(node, "text", func(v): node.set("text", v)) or restored
	elif node is PopupMenu:
		var pm := node as PopupMenu
		for i in range(pm.item_count):
			restored = _restore_prop(pm, "item_%d_text" % i, func(v): pm.set_item_text(i, v)) or restored
			restored = _restore_prop(pm, "item_%d_tip" % i, func(v): pm.set_item_tooltip(i, v)) or restored
	elif node is TabBar:
		var tb := node as TabBar
		for i in range(tb.tab_count):
			restored = _restore_prop(tb, "item_%d_text" % i, func(v): tb.set_tab_title(i, v)) or restored
			restored = _restore_prop(tb, "item_%d_tip" % i, func(v): tb.set_tab_tooltip(i, v)) or restored
	elif node is TabContainer:
		var tc := node as TabContainer
		for i in range(tc.get_tab_count()):
			restored = _restore_prop(tc, "item_%d_text" % i, func(v): tc.set_tab_title(i, v)) or restored
			restored = _restore_prop(tc, "item_%d_tip" % i, func(v): tc.set_tab_tooltip(i, v)) or restored
	elif node is ItemList:
		var il := node as ItemList
		for i in range(il.item_count):
			restored = _restore_prop(il, "item_%d_text" % i, func(v): il.set_item_text(i, v)) or restored
			restored = _restore_prop(il, "item_%d_tip" % i, func(v): il.set_item_tooltip(i, v)) or restored
	elif node is LineEdit:
		restored = _restore_prop(node, "placeholder_text", func(v): node.set("placeholder_text", v)) or restored
	elif node is TextEdit:
		restored = _restore_prop(node, "placeholder_text", func(v): node.set("placeholder_text", v)) or restored

	if node is Control:
		restored = _restore_prop(node, "tooltip_text", func(v): node.set("tooltip_text", v)) or restored

	if node is Button and node.has_method("_paint_face") and _api.has_prop(node, "label"):
		for prop in ["label", "why", "roll", "men_line", "current_words"]:
			restored = _restore_prop(node, prop, func(v): node.set(prop, v)) or restored
		if restored:
			var face_v: Variant = node.get("_face")
			if face_v is CanvasItem and is_instance_valid(face_v):
				var fci := face_v as CanvasItem
				fci.queue_redraw()
	elif node.name == &"Stock" and node.has_method("set_stock"):
		for prop in ["income", "net_all", "net_words"]:
			restored = _restore_prop(node, prop, func(v): node.set(prop, v)) or restored

	var scr: Script = node.get_script()
	if scr != null:
		var sp := scr.resource_path
		if "town_banner.gd" in sp:
			if node is Control:
				var tb_c: Control = node as Control
				tb_c.self_modulate = Color(1, 1, 1, 1)
				var tb_ov: Node = tb_c.get_node_or_null("_ZhTwTownOverlay")
				if tb_ov != null and is_instance_valid(tb_ov):
					tb_ov.queue_free()
			for prop in ["_title", "_sub", "_big", "_big_sub", "_event", "_right"]:
				restored = _restore_prop(node, prop, func(v): node.set(prop, v)) or restored
		elif "radio_chip.gd" in sp:
			for prop in ["net", "said"]:
				restored = _restore_prop(node, prop, func(v): node.set(prop, v)) or restored
		elif "hover_plate.gd" in sp:
			for prop in ["title", "tag"]:
				restored = _restore_prop(node, prop, func(v): node.set(prop, v)) or restored
			if restored:
				var pnl_v: Variant = node.get("_panel")
				if pnl_v is CanvasItem and is_instance_valid(pnl_v):
					var pci := pnl_v as CanvasItem
					pci.queue_redraw()
		elif "hq_caption.gd" in sp:
			for prop in ["words", "line", "_shown"]:
				restored = _restore_prop(node, prop, func(v): node.set(prop, v)) or restored
		elif "report_guide.gd" in sp:
			_apply_report_guide_visibility(node, false)
		elif "coach.gd" in sp:
			var end_v: Variant = node.get("_end")
			if end_v is Control and is_instance_valid(end_v):
				var ov: Node = (end_v as Control).get_node_or_null("_ZhTwEndOverlay")
				if ov != null and is_instance_valid(ov):
					ov.queue_free()
		elif "dossier.gd" in sp:
			for pair in [["_foot", "_ZhTwFootOverlay"], ["_pips", "_ZhTwPipsOverlay"], ["_orders", "_ZhTwOrdersOverlay"], ["_tab", "_ZhTwTabOverlay"]]:
				var sub_v: Variant = node.get(str(pair[0]))
				if sub_v is Control and is_instance_valid(sub_v):
					var sub_c: Control = sub_v as Control
					sub_c.self_modulate = Color(1, 1, 1, 1)
					var ov: Node = sub_c.get_node_or_null(str(pair[1]))
					if ov != null and is_instance_valid(ov):
						ov.queue_free()
			var card_v: Variant = node.get("_card")
			if card_v is Control and is_instance_valid(card_v):
				var face_v: Variant = (card_v as Control).get("_face")
				if face_v is Control and is_instance_valid(face_v):
					var fc: Control = face_v as Control
					fc.self_modulate = Color(1, 1, 1, 1)
					var cov: Node = fc.get_node_or_null("_ZhTwCardFaceOverlay")
					if cov != null and is_instance_valid(cov):
						cov.queue_free()
		elif "trench_bar.gd" in sp:
			if node is Control:
				var tc: Control = node as Control
				tc.self_modulate = Color(1, 1, 1, 1)
				var tov: Node = tc.get_node_or_null("_ZhTwTrenchOverlay")
				if tov != null and is_instance_valid(tov):
					tov.queue_free()

	if restored and node is CanvasItem:
		var ci := node as CanvasItem
		ci.queue_redraw()

func _restore_prop(node: Node, slot: String, setter: Callable) -> bool:
	var orig_key := META_ORIG_PREFIX + slot
	var last_key := META_LAST_PREFIX + slot
	var changed := false
	if node.has_meta(orig_key):
		var orig := str(node.get_meta(orig_key))
		if node.has_meta(last_key):
			setter.call(orig)
			changed = true
		node.remove_meta(orig_key)
	if node.has_meta(last_key):
		node.remove_meta(last_key)
	return changed

# ---------------------------------------------------------------------------
# 未翻譯文本採集與匯出
# ---------------------------------------------------------------------------

func _record_untranslated(raw: String, node: Node, skip_dump: bool) -> void:
	if skip_dump or not bool(_api.get_setting("dump_untranslated", true)):
		return

	if "\n" in raw or ("[" in raw and "]" in raw):
		for line in raw.split("\n", false):
			var stripped := _rx_bbcode_tag.sub(line, "", true)
			_record_clean_candidate(stripped, node)
	else:
		_record_clean_candidate(raw, node)

func _record_clean_candidate(raw_line: String, node: Node) -> void:
	var clean := raw_line.strip_edges()
	var length := clean.length()
	if length < 2 or length > 300:
		return
	if _rx_has_latin.search(clean) == null:
		return
	if _rx_has_cjk.search(clean) != null:
		return
	if _rx_path_or_log.search(clean) != null:
		return
	if _rx_fps_only.search(clean) != null:
		return
	if _rx_ver_only.search(clean) != null:
		return
	if _rx_hc_code.search(clean) != null:
		return
	if _dict_exact.has(clean) or _dict_lower.has(clean.to_lower()):
		return

	var was_new := not _untranslated.has(clean)
	if was_new:
		_untranslated[clean] = ""
		_untranslated_dirty = true

	var prev_count := 0
	if _untranslated_ctx.has(clean) and _untranslated_ctx[clean] is Dictionary:
		prev_count = int(_untranslated_ctx[clean].get("count", 0))
	_untranslated_ctx[clean] = {
		"class": node.get_class(),
		"path": str(node.get_path()),
		"count": prev_count + 1,
	}
	if prev_count == 0:
		_untranslated_dirty = true

func _flush_untranslated_if_dirty() -> void:
	if not _untranslated_dirty:
		return
	_untranslated_dirty = false
	_save_sorted_json(UNTRANSLATED_FILE, _untranslated)
	_save_sorted_json(UNTRANSLATED_CTX_FILE, _untranslated_ctx)

func _save_sorted_json(rel_path: String, data: Dictionary) -> void:
	var p: String = _api.resolve_path(rel_path)
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		_api.log_warn("無法寫入檔案：" + p)
		return
	f.store_string(JSON.stringify(data, "\t", true))
	f.close()

# ---------------------------------------------------------------------------
# 戰場 UI 結構匯出（供分析自繪建築／單位選單與懸浮視窗）
# ---------------------------------------------------------------------------

const MATCH_UI_SKIP_CLASSES := [
	"MeshInstance3D",
	"MultiMeshInstance3D",
	"AudioStreamPlayer",
	"AudioStreamPlayer3D",
	"DirectionalLight3D",
	"WorldEnvironment",
	"Camera3D",
	"CollisionShape3D",
]
const MATCH_UI_PATH_HINTS := [
	"/Command/",
	"/Supply/",
	"/PauseMenu/",
	"/UiGuide/",
	"/LoadoutMenu/",
	"/ForceMenu/",
	"/ArmyMenu/",
]
const MATCH_UI_SCRIPT_HINTS := [
	"/ui/",
	"/rts/",
	"/command/",
	"/guide/",
	"/menu/",
	"/hud/",
	"/card",
	"/tip",
	"/shop",
	"/build",
	"/supply",
]

func _dump_match_ui_structure() -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	var start_node: Node = tree.root
	if tree.root.has_node("Main"):
		start_node = tree.root.get_node("Main")

	var nodes: Array = []
	var seen_objs: Dictionary = {}
	_collect_match_ui_nodes(start_node, nodes, seen_objs)

	var payload := {
		"dumped_at": Time.get_datetime_string_from_system(),
		"node_count": nodes.size(),
		"nodes": nodes,
	}
	_save_sorted_json(MATCH_UI_DUMP_FILE, payload)
	_api.log_info("已匯出戰場 UI 結構（共 %d 個腳本節點）至：%s" % [nodes.size(), _api.resolve_path(MATCH_UI_DUMP_FILE)])
	_dump_ui_text_tables(null)
	_dump_tutorial_texts(null)

func _collect_match_ui_nodes(node: Node, out: Array, seen_objs: Dictionary) -> void:
	if node == null or not is_instance_valid(node) or out.size() >= 400:
		return
	if node == _se_node or node.name == &"FX":
		return
	var cls := node.get_class()
	if cls in MATCH_UI_SKIP_CLASSES:
		return

	var scr: Script = node.get_script()
	if scr != null:
		var path_s := str(node.get_path())
		var sp := scr.resource_path.to_lower()
		var keep := (node is CanvasItem or node is CanvasLayer)
		if not keep:
			for h in MATCH_UI_PATH_HINTS:
				if h in path_s:
					keep = true
					break
		if not keep:
			for sh in MATCH_UI_SCRIPT_HINTS:
				if sh in sp:
					keep = true
					break
		if keep:
			var props_out: Dictionary = {}
			for p in scr.get_script_property_list():
				var pn := str(p.get("name", ""))
				if pn == "" or pn.ends_with(".gd") or pn.ends_with(".gdc"):
					continue
				var val: Variant = node.get(pn)
				props_out[pn] = _serialize_sample(val, 0, seen_objs)

			var methods_out: Array = []
			for m in scr.get_script_method_list():
				methods_out.append(str(m.get("name", "")))

			var vis := true
			if node is CanvasItem:
				vis = (node as CanvasItem).is_visible_in_tree()

			out.append({
				"name": str(node.name),
				"class": cls,
				"path": path_s,
				"script": scr.resource_path,
				"visible": vis,
				"child_count": node.get_child_count(),
				"methods": methods_out,
				"properties": props_out,
			})

	for child in node.get_children():
		if out.size() >= 400:
			break
		_collect_match_ui_nodes(child, out, seen_objs)

func _serialize_sample(val: Variant, depth: int, seen_objs: Dictionary) -> Variant:
	if val == null or val is bool or val is int or val is float:
		return val
	if val is String or val is StringName:
		var s := str(val)
		return s.substr(0, 300)
	if depth >= 2:
		if val is Array:
			return "Array[%d]" % (val as Array).size()
		if val is Dictionary:
			return "Dict[%d]" % (val as Dictionary).size()
		if val is Object:
			var o := val as Object
			return "<%s>" % o.get_class() if is_instance_valid(o) else "<Freed>"
		return str(val).substr(0, 120)

	if val is Array:
		var arr := val as Array
		var res_arr: Array = []
		var limit := mini(arr.size(), 8)
		for i in range(limit):
			res_arr.append(_serialize_sample(arr[i], depth + 1, seen_objs))
		if arr.size() > 8:
			res_arr.append("...+%d" % (arr.size() - 8))
		return res_arr

	if val is Dictionary:
		var d := val as Dictionary
		var res_d: Dictionary = {}
		var count := 0
		for k in d.keys():
			if count >= 20:
				res_d["__truncated__"] = d.size() - 20
				break
			res_d[str(k)] = _serialize_sample(d[k], depth + 1, seen_objs)
			count += 1
		return res_d

	if val is Object:
		var obj := val as Object
		if not is_instance_valid(obj):
			return "<Freed>"
		var oid := obj.get_instance_id()
		var oscr: Script = obj.get_script()
		if oscr != null and not seen_objs.has(oid) and not (obj is Node):
			seen_objs[oid] = true
			var obj_props: Dictionary = {}
			for p in oscr.get_script_property_list():
				var pn := str(p.get("name", ""))
				if pn == "" or pn.ends_with(".gd") or pn.ends_with(".gdc"):
					continue
				var pv: Variant = obj.get(pn)
				obj_props[pn] = _serialize_sample(pv, depth + 1, seen_objs)
			return {
				"_class": obj.get_class(),
				"_script": oscr.resource_path,
				"_props": obj_props,
			}
		return "<%s:%s>" % [obj.get_class(), oscr.resource_path if oscr != null else ""]

	return str(val).substr(0, 120)

# ---------------------------------------------------------------------------
# UI 腳本靜態文字表匯出（供一次萃取完整單位／建築懸浮說明）
# ---------------------------------------------------------------------------

func _dump_ui_text_tables(ui_guide_hint: Node) -> void:
	if _api == null:
		return
	var objs: Array = []
	if ui_guide_hint != null and is_instance_valid(ui_guide_hint):
		objs.append(ui_guide_hint)
	for script_name in ["ui_guide.gd", "rts_sidebar.gd", "hover_plate.gd", "report_guide.gd", "dossier.gd", "foot_bar.gd", "squad_deck.gd", "squad_card.gd", "command_strip.gd", "direct_strip.gd", "hull_card.gd", "stats_sheet.gd", "fire_mission_chip.gd", "detonate_chip.gd", "trench_bar.gd"]:
		var found: Array = _api.find_nodes_by_script(script_name)
		for fn in found:
			if fn is Object and is_instance_valid(fn) and not (fn in objs):
				objs.append(fn)

	var seen_scripts: Dictionary = {}
	var scripts_out: Dictionary = {}
	var ug_node: Node = null
	var idx: int = 0
	while idx < objs.size():
		var obj_v: Variant = objs[idx]
		idx += 1
		if not (obj_v is Object):
			continue
		var obj: Object = obj_v as Object
		if not is_instance_valid(obj):
			continue
		var scr: Script = obj.get_script()
		if scr != null:
			_collect_script_text_constants(scr, scripts_out, seen_scripts, 0)
			if ug_node == null and obj is Node and "ui_guide.gd" in scr.resource_path:
				ug_node = obj as Node
		for ref_prop in ["command", "game", "_look"]:
			var ref_v: Variant = obj.get(ref_prop)
			if ref_v is Object and is_instance_valid(ref_v) and not (ref_v in objs):
				objs.append(ref_v)

	var ug_info: Dictionary = {}
	if ug_node != null and is_instance_valid(ug_node):
		var ug_scr: Script = ug_node.get_script()
		if ug_scr != null:
			var methods: Array = ug_scr.get_script_method_list()
			for m in methods:
				if m is Dictionary:
					var md: Dictionary = m as Dictionary
					if str(md.get("name", "")) == "card_entry":
						ug_info["card_entry_signature"] = _serialize_text_value(md, 0)
						break
		ug_info["spots"] = _serialize_text_value(ug_node.get("_spots"), 0)
		ug_info["live"] = _serialize_text_value(ug_node.get("_live"), 0)

	var payload: Dictionary = {
		"dumped_at": Time.get_datetime_string_from_system(),
		"script_count": scripts_out.size(),
		"scripts": scripts_out,
		"ui_guide": ug_info,
	}
	_save_sorted_json(UI_TEXT_TABLES_DUMP_FILE, payload)
	_api.log_info("已匯出 UI 腳本文字表（共 %d 個腳本）至：%s" % [scripts_out.size(), _api.resolve_path(UI_TEXT_TABLES_DUMP_FILE)])

func _collect_script_text_constants(scr: Script, out_scripts: Dictionary, seen_scripts: Dictionary, depth: int) -> void:
	if scr == null or depth > 3:
		return
	var sp: String = scr.resource_path
	if sp == "":
		sp = "script_%d" % scr.get_instance_id()
	if seen_scripts.has(sp):
		return
	seen_scripts[sp] = true

	var cmap: Dictionary = scr.get_script_constant_map()
	var const_out: Dictionary = {}
	for k in cmap.keys():
		var ks: String = str(k)
		var v: Variant = cmap[k]
		if v is Script:
			var sub_scr: Script = v as Script
			_collect_script_text_constants(sub_scr, out_scripts, seen_scripts, depth + 1)
			const_out[ks] = "<Script:%s>" % sub_scr.resource_path
		elif v is String or v is StringName or v is Dictionary or v is Array or v is PackedStringArray:
			var ser: Variant = _serialize_text_value(v, 0)
			if _value_has_latin_text(ser, 0):
				const_out[ks] = ser
	if not const_out.is_empty():
		out_scripts[sp] = const_out

func _serialize_text_value(val: Variant, depth: int) -> Variant:
	if val == null or val is bool or val is int or val is float:
		return val
	if val is String or val is StringName:
		return str(val).substr(0, 2000)
	if val is PackedStringArray:
		var psa: PackedStringArray = val
		var out_psa: Array = []
		var limit_psa: int = mini(psa.size(), 400)
		for i in range(limit_psa):
			out_psa.append(str(psa[i]).substr(0, 2000))
		if psa.size() > 400:
			out_psa.append("...+%d" % (psa.size() - 400))
		return out_psa
	if depth >= 6:
		if val is Array:
			return "Array[%d]" % (val as Array).size()
		if val is Dictionary:
			return "Dict[%d]" % (val as Dictionary).size()
		return "<Obj>"
	if val is Array:
		var arr: Array = val as Array
		var res_arr: Array = []
		var limit_arr: int = mini(arr.size(), 400)
		for i in range(limit_arr):
			res_arr.append(_serialize_text_value(arr[i], depth + 1))
		if arr.size() > 400:
			res_arr.append("...+%d" % (arr.size() - 400))
		return res_arr
	if val is Dictionary:
		var d: Dictionary = val as Dictionary
		var res_d: Dictionary = {}
		var count: int = 0
		for k in d.keys():
			if count >= 400:
				res_d["__truncated__"] = d.size() - 400
				break
			res_d[str(k)] = _serialize_text_value(d[k], depth + 1)
			count += 1
		return res_d
	if val is Script:
		var s_obj: Script = val as Script
		return "<Script:%s>" % s_obj.resource_path
	if val is Object:
		var o: Object = val as Object
		return "<%s>" % o.get_class() if is_instance_valid(o) else "<Freed>"
	return str(val).substr(0, 200)

func _value_has_latin_text(val: Variant, depth: int) -> bool:
	if depth > 6 or val == null:
		return false
	if val is String:
		var s: String = str(val)
		return s.length() >= 2 and _rx_has_latin.search(s) != null and not s.begins_with("<")
	if val is Array:
		var arr: Array = val as Array
		for el in arr:
			if _value_has_latin_text(el, depth + 1):
				return true
		return false
	if val is Dictionary:
		var d: Dictionary = val as Dictionary
		for v in d.values():
			if _value_has_latin_text(v, depth + 1):
				return true
		return false
	return false

# ---------------------------------------------------------------------------
# 教學模式腳本與語音字幕資料匯出（供一次萃取完整教學模式文本）
# ---------------------------------------------------------------------------

func _dump_tutorial_texts(hint: Node) -> void:
	if _api == null:
		return
	_tutorial_dumped = true

	var objs: Array = []
	if hint != null and is_instance_valid(hint):
		objs.append(hint)
	for script_name in ["first_battle.gd", "coach.gd", "coach_voice.gd", "coach_screen.gd"]:
		var found: Array = _api.find_nodes_by_script(script_name)
		for fn in found:
			if fn is Object and is_instance_valid(fn) and not (fn in objs):
				objs.append(fn)

	if objs.is_empty():
		_tutorial_dumped = false
		return

	var seen_scripts: Dictionary = {}
	var scripts_out: Dictionary = {}
	var coach_node: Node = null
	var voice_node: Node = null
	var idx: int = 0
	while idx < objs.size():
		var obj_v: Variant = objs[idx]
		idx += 1
		if not (obj_v is Object):
			continue
		var obj: Object = obj_v as Object
		if not is_instance_valid(obj):
			continue
		var scr: Script = obj.get_script()
		if scr != null:
			_collect_script_text_constants(scr, scripts_out, seen_scripts, 0)
			if coach_node == null and obj is Node and "coach.gd" in scr.resource_path:
				coach_node = obj as Node
			if voice_node == null and obj is Node and "coach_voice.gd" in scr.resource_path:
				voice_node = obj as Node
			if obj is Node and "first_battle.gd" in scr.resource_path:
				for ch in (obj as Node).get_children():
					if is_instance_valid(ch) and not (ch in objs):
						objs.append(ch)
		for ref_prop in ["mission", "acts", "voice", "coach", "_voice"]:
			var ref_v: Variant = obj.get(ref_prop)
			if ref_v is Object and is_instance_valid(ref_v) and not (ref_v in objs):
				objs.append(ref_v)

	var json_paths: Dictionary = {}
	_collect_res_json_paths(scripts_out, json_paths, 0)
	var json_files_out: Dictionary = {}
	for jp_k in json_paths.keys():
		var jp: String = str(jp_k)
		if FileAccess.file_exists(jp):
			var rf: FileAccess = FileAccess.open(jp, FileAccess.READ)
			if rf != null:
				var txt: String = rf.get_as_text()
				rf.close()
				var parsed: Variant = JSON.parse_string(txt)
				if parsed != null:
					json_files_out[jp] = _serialize_text_value(parsed, 0)

	var voice_info: Dictionary = {}
	var voice_entries: Dictionary = {}
	if voice_node != null and is_instance_valid(voice_node):
		var v_scr: Script = voice_node.get_script()
		var rec_args: int = -1
		var ent_args: int = -1
		var v_methods: Dictionary = {}
		if v_scr != null:
			var m_list: Array = v_scr.get_script_method_list()
			for m in m_list:
				if m is Dictionary:
					var md: Dictionary = m as Dictionary
					var mn: String = str(md.get("name", ""))
					if mn == "recorded" or mn == "entry":
						v_methods[mn] = _serialize_text_value(md, 0)
						var m_args_v: Variant = md.get("args")
						var n_args: int = (m_args_v as Array).size() if m_args_v is Array else -1
						if mn == "recorded":
							rec_args = n_args
						elif mn == "entry":
							ent_args = n_args
		voice_info["methods"] = v_methods
		voice_info["line"] = _serialize_text_value(voice_node.get("line"), 0)
		voice_info["said"] = _serialize_text_value(voice_node.get("said"), 0)
		voice_info["words"] = _serialize_text_value(voice_node.get("words"), 0)
		voice_info["chunks"] = _serialize_text_value(voice_node.get("chunks"), 0)
		voice_info["_baked"] = _serialize_text_value(voice_node.get("_baked"), 0)
		if rec_args == 0:
			var rec_v: Variant = voice_node.call("recorded")
			voice_info["recorded"] = _serialize_text_value(rec_v, 0)
			if ent_args == 1 and (rec_v is Array or rec_v is PackedStringArray):
				var rec_arr: Array = []
				if rec_v is PackedStringArray:
					var r_psa: PackedStringArray = rec_v
					for s_id in r_psa:
						rec_arr.append(s_id)
				else:
					rec_arr = rec_v as Array
				var ent_limit: int = mini(rec_arr.size(), 500)
				for i in range(ent_limit):
					var id_v: Variant = rec_arr[i]
					var ent_v: Variant = voice_node.call("entry", id_v)
					voice_entries[str(id_v)] = _serialize_text_value(ent_v, 0)
		voice_info["entries"] = voice_entries

	var coach_info: Dictionary = {}
	if coach_node != null and is_instance_valid(coach_node):
		for cp in ["card", "_card_lay", "_cap_layout", "_end_lay", "cap_words", "cap_chunks", "items"]:
			coach_info[cp] = _serialize_text_value(coach_node.get(cp), 0)

	var payload: Dictionary = {
		"dumped_at": Time.get_datetime_string_from_system(),
		"script_count": scripts_out.size(),
		"scripts": scripts_out,
		"json_files": json_files_out,
		"voice": voice_info,
		"coach": coach_info,
	}
	_save_sorted_json(TUTORIAL_DUMP_FILE, payload)
	_api.log_info("已匯出教學模式腳本與語音字幕資料（共 %d 個腳本，%d 筆語音）至：%s" % [scripts_out.size(), voice_entries.size(), _api.resolve_path(TUTORIAL_DUMP_FILE)])

func _collect_res_json_paths(val: Variant, out_paths: Dictionary, depth: int) -> void:
	if depth > 6 or val == null:
		return
	if val is String:
		var s: String = str(val).strip_edges()
		if s.begins_with("res://") and s.to_lower().ends_with(".json"):
			out_paths[s] = true
	elif val is Array:
		for el in (val as Array):
			_collect_res_json_paths(el, out_paths, depth + 1)
	elif val is Dictionary:
		for dv in (val as Dictionary).values():
			_collect_res_json_paths(dv, out_paths, depth + 1)
