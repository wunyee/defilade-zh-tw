#!/usr/bin/env python3
"""Build and strictly verify a clean, pure-localization release zip for Defilade.

Strips all dev-only text scanning, untranslated logging, and UI/script dump code
from main.gd, validates GDScript indentation/typing/JSON/regexes/ZIP CRC, and
produces dist/defilade-zh-tw-localization-v<version>.zip with
mods/zh_tw_localization/... at the archive root.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST_DIR = ROOT / "dist"


def remove_func(text: str, fname: str) -> str:
    pat = re.compile(r"\nfunc " + re.escape(fname) + r"\(.*?(?=\nfunc |\n# ---|\Z)", re.S)
    new_text, count = pat.subn("", text)
    if count != 1:
        raise RuntimeError(f"Expected 1 removal for function '{fname}', got {count}")
    return new_text


def strip_dev_features(src: str) -> str:
    # 1. Remove tail section starting from _record_untranslated
    idx_tail = src.find("\nfunc _record_untranslated(")
    if idx_tail == -1:
        raise RuntimeError("Could not find 'func _record_untranslated(' in main.gd")
    banner_pos = src.rfind("\n# ---", 0, idx_tail)
    if banner_pos != -1 and idx_tail - banner_pos < 200:
        src = src[:banner_pos] + "\n"
    else:
        src = src[:idx_tail] + "\n"

    # 2. Remove dev-only helper functions
    for fn in [
        "_on_flush_action",
        "_on_dump_match_ui_action",
        "_on_clear_action",
        "_scan_and_flush_now",
        "_clear_untranslated",
        "_load_existing_untranslated",
        "_prune_translated_from_untranslated",
        "_is_dump_excluded",
        "_maybe_dump_dossier_live",
    ]:
        src = remove_func(src, fn)

    # 3. Clean header comment
    src = src.replace(
        "#   3. 自動採集尚未翻譯的英文文本至 untranslated.json 與 untranslated_context.json\n",
        "",
    ).replace(
        "#   4. 支援 F7 熱重載與 F9 Mod Menu 即時開關（關閉或卸載時還原原文）",
        "#   3. 支援 F7 熱重載與 F9 Mod Menu 即時開關（關閉或卸載時還原原文）",
    )

    # 4. Drop dev-only constants & state vars
    drop_line_patterns = [
        r"^const UNTRANSLATED_FILE\b.*$",
        r"^const UNTRANSLATED_CTX_FILE\b.*$",
        r"^const MATCH_UI_DUMP_FILE\b.*$",
        r"^const RTS_CATALOG_DUMP_FILE\b.*$",
        r"^const UIGUIDE_LAYOUT_SAMPLE_FILE\b.*$",
        r"^const UI_TEXT_TABLES_DUMP_FILE\b.*$",
        r"^const UIGUIDE_CONTROLS_SAMPLE_FILE\b.*$",
        r"^const TUTORIAL_DUMP_FILE\b.*$",
        r"^const DOSSIER_DUMP_FILE\b.*$",
        r"^const EXCLUDED_DUMP_NODES\b.*$",
        r"^var _untranslated\b.*$",
        r"^var _untranslated_ctx\b.*$",
        r"^var _untranslated_dirty\b.*$",
        r"^var _flush_timer\b.*$",
        r"^var _catalog_dumped\b.*$",
        r"^var _uiguide_sample_dumped\b.*$",
        r"^var _text_tables_dumped\b.*$",
        r"^var _uiguide_controls_sample_dumped\b.*$",
        r"^var _tutorial_dumped\b.*$",
        r"^var _dossier_scripts_dumped\b.*$",
        r"^var _dossier_squad_dumped\b.*$",
        r"^var _dossier_roll_dumped\b.*$",
        r"^var _dossier_card_dumped\b.*$",
        r"^var _dossier_dump_cache\b.*$",
        r"^var _rx_has_latin\b.*$",
        r"^var _rx_path_or_log\b.*$",
        r"^var _rx_fps_only\b.*$",
        r"^var _rx_ver_only\b.*$",
        r"^var _rx_hc_code\b.*$",
    ]
    src = "\n".join(
        line
        for line in src.splitlines()
        if not any(re.match(p, line) for p in drop_line_patterns)
    ) + "\n"

    # 5. Clean lifecycle & _process hooks
    src = src.replace("\t_load_existing_untranslated()\n", "")
    src = src.replace('\tcall_deferred("_flush_untranslated_if_dirty")\n', "")
    src = src.replace("\t_flush_untranslated_if_dirty()\n", "")
    src = re.sub(
        r"\n\tif _untranslated_dirty:\n\t\t_flush_timer \+= delta\n\t\tif _flush_timer >= 3\.0:\n\t\t\t_flush_timer = 0\.0\n(?:\t\t\t_flush_untranslated_if_dirty\(\)\n)?",
        "\n",
        src,
    )
    src = src.replace(
        '\t\tvar active := bool(_api.get_setting("enabled", true))\n'
        '\t\tvar dump_on := bool(_api.get_setting("dump_untranslated", true))\n'
        "\t\tif active or dump_on:\n"
        "\t\t\t_scan_entire_tree(not active)",
        '\t\tvar active := bool(_api.get_setting("enabled", true))\n'
        "\t\tif active:\n"
        "\t\t\t_scan_entire_tree(false)",
    )
    src = src.replace(
        '\t\tvar active := bool(_api.get_setting("enabled", true))\n'
        "\t\tfor n in batch:\n"
        "\t\t\tif is_instance_valid(n):\n"
        "\t\t\t\t_process_node_and_children(n, not active)",
        '\t\tvar active := bool(_api.get_setting("enabled", true))\n'
        "\t\tif active:\n"
        "\t\t\tfor n in batch:\n"
        "\t\t\t\tif is_instance_valid(n):\n"
        "\t\t\t\t\t_process_node_and_children(n, false)",
    )

    # 6. Remove dev-only MCM settings
    for mcm_key in ["dump_untranslated", "flush_dump", "dump_match_ui", "clear_dump"]:
        pat = re.compile(r'\n\t_api\.register_setting\("' + mcm_key + r'",\s*\{.*?\n\t\}\)\n', re.S)
        src, count = pat.subn("\n", src)
        if count != 1:
            raise RuntimeError(f"Expected 1 removal for MCM setting '{mcm_key}', got {count}")

    # Default hide_bug_report_guide to false for public users
    src = src.replace(
        '_api.register_setting("hide_bug_report_guide", {\n'
        '\t\t"type": "bool",\n'
        '\t\t"label": "隱藏主選單 Bug 回報教學視窗",\n'
        '\t\t"default": true,',
        '_api.register_setting("hide_bug_report_guide", {\n'
        '\t\t"type": "bool",\n'
        '\t\t"label": "隱藏主選單 Bug 回報教學視窗",\n'
        '\t\t"default": false,',
    )
    src = src.replace(
        'bool(_api.get_setting("hide_bug_report_guide", true))',
        'bool(_api.get_setting("hide_bug_report_guide", false))',
    )

    # 7. Clean _hot_reload dump resets
    for reset_line in [
        "\t_catalog_dumped = false\n",
        "\t_uiguide_sample_dumped = false\n",
        "\t_text_tables_dumped = false\n",
        "\t_uiguide_controls_sample_dumped = false\n",
        "\t_tutorial_dumped = false\n",
        "\t_dossier_scripts_dumped = false\n",
        "\t_dossier_squad_dumped = false\n",
        "\t_dossier_roll_dumped = false\n",
        "\t_dossier_card_dumped = false\n",
        "\t_dossier_dump_cache.clear()\n",
        "\t_prune_translated_from_untranslated()\n",
    ]:
        src = src.replace(reset_line, "")

    # 8. Simplify _compile_helper_regexes (use lambda so re.sub never unescapes backslashes)
    clean_regex_fn = (
        "func _compile_helper_regexes() -> void:\n"
        '\t_rx_has_cjk = RegEx.new()\n'
        '\t_rx_has_cjk.compile("[\\\\x{4E00}-\\\\x{9FFF}\\\\x{3400}-\\\\x{4DBF}\\\\x{F900}-\\\\x{FAFF}]")\n'
        "\n"
        "\t_rx_bbcode_tag = RegEx.new()\n"
        '\t_rx_bbcode_tag.compile("\\\\[[^\\\\]]+\\\\]")\n'
    )
    src = re.sub(
        r"func _compile_helper_regexes\(\) -> void:.*?(?=\nfunc _init_cjk_font)",
        lambda _m: clean_regex_fn,
        src,
        flags=re.S,
    )

    # 9. Clean dump hooks in tree walkers & custom node processors
    src = src.replace(
        "\tvar next_skip_dump := skip_dump or (str(node.name) in EXCLUDED_DUMP_NODES)\n",
        "\tvar next_skip_dump := skip_dump\n",
    )
    src = src.replace(
        "\tvar skip_dump := _is_dump_excluded(node)\n",
        "\tvar skip_dump := false\n",
    )
    src = src.replace(
        '\telif "first_battle.gd" in sp:\n\t\tif not _tutorial_dumped:\n\t\t\t_dump_tutorial_texts(node)\n',
        "",
    )
    src = re.sub(
        r"\t\tif not _catalog_dumped and items\.size\(\) > 0:.*?\n\t\tfor it in items:",
        "\t\tfor it in items:",
        src,
        flags=re.S,
    )
    src = src.replace(
        "\tif not _text_tables_dumped:\n\t\t_text_tables_dumped = true\n\t\t_dump_ui_text_tables(node)\n",
        "",
    )
    src = re.sub(
        r"\t\t\tif is_controls_layout and not _uiguide_controls_sample_dumped:.*?\n\t\t\tvar old_say_n:",
        "\t\t\tvar old_say_n:",
        src,
        flags=re.S,
    )
    src = src.replace(
        "\tif not _tutorial_dumped:\n\t\t_dump_tutorial_texts(node)\n",
        "",
    )
    src = src.replace("\t_maybe_dump_dossier_live(node)\n", "")
    src = src.replace(
        "# Soldier pips (HP bar + ammo bar + untranslated weapon/role tag DMR/LMG/AR/SUP/RPG)",
        "# Soldier pips (HP bar + ammo bar + original weapon/role tag DMR/LMG/AR/SUP/RPG)",
    )

    # 10. Replace any remaining _record_untranslated(...) calls with pass
    out_lines = []
    for line in src.splitlines():
        if "_record_untranslated(" in line:
            indent = line[: len(line) - len(line.lstrip("\t"))]
            out_lines.append(indent + "pass")
        else:
            out_lines.append(line)
    return "\n".join(out_lines) + "\n"


def verify_release(rel_mod: Path, zip_path: Path) -> tuple[int, int]:
    errors: list[str] = []

    gd_src = (rel_mod / "main.gd").read_text(encoding="utf-8")
    gd_lines = gd_src.splitlines()

    forbidden = [
        "untranslated",
        "UNTRANSLATED",
        "MATCH_UI_DUMP",
        "RTS_CATALOG_DUMP",
        "UIGUIDE_LAYOUT_SAMPLE",
        "UI_TEXT_TABLES_DUMP",
        "UIGUIDE_CONTROLS_SAMPLE",
        "TUTORIAL_DUMP",
        "DOSSIER_DUMP",
        "FileAccess.WRITE",
        "DirAccess.make_dir",
        "save_json",
        "_save_sorted_json",
        "_record_untranslated",
        "flush_dump",
        "clear_dump",
        "dump_match_ui",
        "_dump_ui_text_tables",
        "_dump_tutorial_texts",
        "_maybe_dump_dossier_live",
        "dossier_live_dump",
        "match_ui_dump",
        "_flush_timer",
        "_untranslated_dirty",
        "_catalog_dumped",
        "_tutorial_dumped",
    ]
    for tok in forbidden:
        if tok in gd_src:
            errors.append(f"Forbidden token '{tok}' found in release main.gd")

    if r'[\\x{4E00}' not in gd_src or r'\\[[^\\]]+\\]' not in gd_src:
        errors.append("release main.gd: regex string escape sequences were corrupted (missing double backslashes)")

    for ln, line in enumerate(gd_lines, 1):
        if line.startswith(" "):
            errors.append(f"release main.gd:{ln}: space indentation instead of tabs")
        s = line.strip()
        if ":=" in s and not s.startswith("#"):
            rhs = s.split(":=", 1)[1].strip()
            if any(
                tok in rhs
                for tok in [".get(", ".call(", "_api.", "JSON.parse_string", "get_script_constant_map"]
            ):
                if not any(rhs.startswith(w) for w in ["bool(", "int(", "float(", "str("]):
                    errors.append(f"release main.gd:{ln}: risky untyped := on Variant RHS: {s}")

    defined_funcs = set(re.findall(r"^func\s+(_[a-zA-Z0-9_]+)\s*\(", gd_src, re.M))
    called_funcs = set(re.findall(r"(?<![\w.])(_[a-zA-Z0-9_]+)\s*\(", gd_src))
    builtin_priv = {
        "_init",
        "_ready",
        "_process",
        "_physics_process",
        "_input",
        "_draw",
        "_gui_input",
        "_notification",
        "_enter_tree",
        "_exit_tree",
    }
    dangling = sorted(called_funcs - defined_funcs - builtin_priv)
    if dangling:
        errors.append(f"Dangling internal calls in release main.gd: {dangling}")

    mod_meta = json.loads((rel_mod / "mod.json").read_text(encoding="utf-8"))
    if not mod_meta.get("version"):
        errors.append("mod.json missing version")

    tr_data = json.loads((rel_mod / "translations_zh_tw.json").read_text(encoding="utf-8"))
    pat_data = json.loads((rel_mod / "patterns_zh_tw.json").read_text(encoding="utf-8"))
    for i, entry in enumerate(pat_data):
        pat = entry.get("pattern", "")
        rep = entry.get("replace", "")
        py_pat = "(?i)^" + pat[5:] if pat.startswith("^(?i)") else pat
        try:
            rx = re.compile(py_pat)
        except Exception as exc:
            errors.append(f"Pattern[{i}] compile error: {exc} ({pat})")
            continue
        for g in range(1, rx.groups + 1):
            if f"${g}" not in rep:
                errors.append(f"Pattern[{i}] missing ${g}: {pat} -> {rep}")

    with zipfile.ZipFile(zip_path, "r") as zf:
        bad = zf.testzip()
        if bad is not None:
            errors.append(f"Zip CRC error on {bad}")

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        sys.exit(1)

    return len(tr_data), len(pat_data)


def main() -> None:
    dev_mod_meta = json.loads((ROOT / "mod.json").read_text(encoding="utf-8"))
    version = str(dev_mod_meta.get("version", "1.0.0")).strip()
    author = str(dev_mod_meta.get("author", "Community")).strip() or "Community"

    stage_root = DIST_DIR / "stage"
    rel_mod = stage_root / "mods" / "zh_tw_localization"
    rel_fonts = rel_mod / "fonts"

    if DIST_DIR.exists():
        shutil.rmtree(DIST_DIR)
    rel_fonts.mkdir(parents=True, exist_ok=True)

    # Clean mod.json
    clean_meta = {
        "id": dev_mod_meta.get("id", "zh_tw_localization"),
        "name": dev_mod_meta.get("name", "繁體中文（台灣）本地化"),
        "version": version,
        "author": author,
        "description": "Defilade 繁體中文（台灣用語）執行期介面漢化模組。支援自訂繁中字型、字重調整、F7 熱重載與 F9 即時開關。",
        "priority": dev_mod_meta.get("priority", 200),
        "depends": dev_mod_meta.get("depends", []),
        "entry": "main.gd",
        "packs": [],
        "patches": "",
    }
    (rel_mod / "mod.json").write_text(
        json.dumps(clean_meta, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    # Clean pure-localization main.gd
    dev_gd_src = (ROOT / "main.gd").read_text(encoding="utf-8")
    clean_gd_src = strip_dev_features(dev_gd_src)
    (rel_mod / "main.gd").write_text(clean_gd_src, encoding="utf-8")

    # Copy dictionaries & fonts README
    shutil.copy2(ROOT / "translations_zh_tw.json", rel_mod / "translations_zh_tw.json")
    shutil.copy2(ROOT / "patterns_zh_tw.json", rel_mod / "patterns_zh_tw.json")
    fonts_readme = ROOT / "fonts" / "README.txt"
    if fonts_readme.exists():
        shutil.copy2(fonts_readme, rel_fonts / "README.txt")

    # Pack release zip
    zip_name = f"defilade-zh-tw-localization-v{version}.zip"
    zip_path = DIST_DIR / zip_name
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for file_path in sorted(rel_mod.rglob("*")):
            if file_path.is_file():
                arcname = file_path.relative_to(stage_root).as_posix()
                zf.write(file_path, arcname)

    tr_count, pat_count = verify_release(rel_mod, zip_path)
    print(f"Built clean release: {zip_path} ({zip_path.stat().st_size:,} bytes)")
    print(f"Verified: translations={tr_count}, patterns={pat_count}, main.gd={len(clean_gd_src.splitlines())} lines")

    gh_out = os.environ.get("GITHUB_OUTPUT")
    if gh_out:
        with open(gh_out, "a", encoding="utf-8") as f:
            f.write(f"version={version}\n")
            f.write(f"zip_name={zip_name}\n")
            f.write(f"zip_path={zip_path.as_posix()}\n")
            f.write(f"tr_count={tr_count}\n")
            f.write(f"pat_count={pat_count}\n")


if __name__ == "__main__":
    main()
