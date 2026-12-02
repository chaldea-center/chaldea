#!/usr/bin/env python3
"""Generate a compact chaldea-report example fixture.

Input:
  - one JP `logintop` response (from the app cache)
  - local gamedata tables (`servants.*`, `mstGacha.*`, `questPhases.*`)

Output:
  - `web_views/fixtures/chaldea-report.example.json`

Privacy:
  - The raw login response is read in place, or copied to
    `web_views/fixtures/source/` by `--copy-source`.
  - That directory is git-ignored and never committed.
  - The output sanitizes master name, friend code, account creation time and
    instance IDs. The entire `web_views/fixtures/` directory is Git-ignored.

The aggregation here is intentionally close to `FgoAnnualReportData`, but not
identical: gacha `type` is used when present and falls back to name heuristics;
quest failure count is approximated by `challengeNum - clearNum`.
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import shutil
import urllib.request
from datetime import datetime, timedelta, timezone

APP_DOCS = "/Users/narumi/Library/Containers/cc.narumi.chaldea/Data/Documents"
APP_GAMEDATA = os.path.join(APP_DOCS, "game")
APP_FAKER_JP = os.path.join(APP_DOCS, "temp", "faker", "JP")
REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CACHE_SOURCE = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "fixtures", "source"))

FALLBACK_BANNER = "https://static.atlasacademy.io/JP/SummonBanners/img_summon_82204.png"
FALLBACK_SPOT = (
    "https://static.atlasacademy.io/file/aa-fgo-extract-jp/Battle/Common/CommonUIAtlas/img_arrow_under.png"
)
MASTER_NAME = "藤丸立香"
FRIEND_CODE_MASKED = "000***048"
CLASS_GROUP_ORDER = [
    "saber",
    "archer",
    "lancer",
    "rider",
    "caster",
    "assassin",
    "berserker",
    "EXTRA1",
    "EXTRA2",
]


def class_group(class_id: int) -> str:
    if 1 <= class_id <= 7:
        return CLASS_GROUP_ORDER[class_id - 1]
    # SvtClassX.extraI = ruler/avenger/moonCancer/shielder; everything else is extra II.
    if class_id in (8, 9, 11, 23):
        return "EXTRA1"
    return "EXTRA2"


def svt_class_icon_url(class_info: dict, class_id: int, rarity: int, grand_classes: set[int]) -> str:
    if 10001 <= class_id <= 10007 and class_id not in grand_classes:
        return ("https://static.atlasacademy.io/file/aa-fgo-extract-jp/GrandServantList/"
                f"DownloadGrandServantListAtlas1/icon_class_off{class_id - 10000:03d}.png")
    icon_id = int((class_info.get(str(class_id)) or {}).get("iconImageId") or 12)
    tier = {0: 0, 1: 1, 2: 1, 3: 2, 4: 3, 5: 3}.get(rarity, rarity)
    tier = {1003: 2, 17: 3, 1006: 2}.get(icon_id, tier)
    return f"https://static.atlasacademy.io/JP/ClassIcons/class{tier}_{icon_id}.png"


def latest_logintop() -> str:
    files = sorted(glob.glob(os.path.join(APP_FAKER_JP, "*__logintop.json")))
    if not files:
        raise SystemExit(f"no logintop found under {APP_FAKER_JP}")
    return files[-1]


def read_app_version() -> tuple[str, int]:
    pubspec = os.path.join(REPO_ROOT, "pubspec.yaml")
    try:
        for line in open(pubspec, encoding="utf-8"):
            if line.startswith("version:"):
                value = line.split(":", 1)[1].strip()
                main, _, build = value.partition("+")
                return main, int(build or 0)
    except Exception:
        pass
    return "unknown", 0


def load_json(path: str):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def merge_lists(pattern: str):
    out = []
    for path in sorted(glob.glob(pattern)):
        data = load_json(path)
        if isinstance(data, list):
            out.extend(data)
        elif isinstance(data, dict):
            out.extend(data.values())
    return out


def copy_source(logintop: str, gamedata: str) -> tuple[str, str]:
    os.makedirs(os.path.join(CACHE_SOURCE, "gamedata"), exist_ok=True)
    dst_logintop = os.path.join(CACHE_SOURCE, "logintop.json")
    shutil.copy2(logintop, dst_logintop)
    dst_gamedata = os.path.join(CACHE_SOURCE, "gamedata")
    patterns = [
        "servants.*.json",
        "mstGacha.*.json",
        "questPhases.*.json",
        "wars.*.json",
        "mappingData.*.json",
        "mappingPatch.json",
        "constData.json",
        "mysticCodes.json",
        "grandGraphs.json",
        "version.json",
    ]
    for pattern in patterns:
        for path in sorted(glob.glob(os.path.join(gamedata, pattern))):
            shutil.copy2(path, os.path.join(dst_gamedata, os.path.basename(path)))
    print(f"copied source to {CACHE_SOURCE}")
    return dst_logintop, dst_gamedata


def table(cache: dict, name: str):
    return cache.get("updated", {}).get(name) or cache.get("replaced", {}).get(name) or []


def svt_icon(svt: dict, disp_limit_count: int) -> str:
    status = (svt.get("extraAssets") or {}).get("status") or {}
    for key in ("ascension", "costume"):
        table_map = status.get(key) or {}
        if str(disp_limit_count) in table_map:
            return table_map[str(disp_limit_count)]
        if table_map:
            best = max(table_map.keys(), key=lambda x: int(x) if str(x).isdigit() else 0)
            return table_map[best]
    return f"https://static.atlasacademy.io/JP/Servants/Status/{svt.get('id')}/status_servant_3.png"


def rarity_icon(rarity: int, level: int, grailed: bool) -> str:
    style = 0
    if grailed:
        style = 3 if level == 120 else 2 if level >= 100 else 1
    if rarity == 0:
        style += 1
    return f"https://static.atlasacademy.io/JP/CharaGraphOption/rarity{rarity}_{style}.png"


def banner_url(image_id: int, check: bool, cache: dict[int, str]) -> str:
    if not image_id:
        return FALLBACK_BANNER
    if image_id in cache:
        return cache[image_id]
    url = f"https://static.atlasacademy.io/JP/SummonBanners/img_summon_{image_id}.png"
    if check:
        try:
            req = urllib.request.Request(url, method="HEAD")
            with urllib.request.urlopen(req, timeout=5) as resp:
                url = url if resp.status == 200 else FALLBACK_BANNER
        except Exception:
            url = FALLBACK_BANNER
    else:
        url = url if image_id else FALLBACK_BANNER
    cache[image_id] = url
    return url


def lucky_grade(rate: float) -> str:
    if rate >= 1.25:
        return "grandLucky"
    if rate >= 1.15:
        return "lucky"
    if rate >= 1.05:
        return "middle"
    if rate >= 1.0:
        return "notLucky"
    if rate >= 0.85:
        return "unlucky"
    return "veryUnlucky"


def main() -> None:
    fixture_path = os.path.join(REPO_ROOT, "web_views", "fixtures", "chaldea-report.example.json")
    parser = argparse.ArgumentParser()
    parser.add_argument("--logintop", help="JP login response (defaults to the newest JP App cache entry)")
    parser.add_argument("--gamedata", default=APP_GAMEDATA)
    parser.add_argument("--out", default=fixture_path)
    parser.add_argument("--copy-source", action="store_true")
    parser.add_argument("--name", default=MASTER_NAME)
    parser.add_argument("--no-image-check", action="store_true")
    args = parser.parse_args()
    app_version, app_build = read_app_version()

    logintop_path = args.logintop or latest_logintop()
    gamedata_dir = args.gamedata
    if args.copy_source:
        logintop_path, gamedata_dir = copy_source(logintop_path, gamedata_dir)

    top = load_json(logintop_path)
    cache = top.get("cache") or {}
    server_time = int(cache.get("serverTime") or 0)

    servants = merge_lists(os.path.join(gamedata_dir, "servants.*.json"))
    gachas = merge_lists(os.path.join(gamedata_dir, "mstGacha.*.json"))
    quests = merge_lists(os.path.join(gamedata_dir, "questPhases.*.json"))
    wars = merge_lists(os.path.join(gamedata_dir, "wars.*.json"))
    mystic_codes = merge_lists(os.path.join(gamedata_dir, "mysticCodes.json"))
    const_data = load_json(os.path.join(gamedata_dir, "constData.json"))
    class_info = const_data.get("classInfo") or {}
    spot_images = {}
    for war in wars:
        for spot in war.get("spots") or []:
            if spot.get("id") and spot.get("image"):
                spot_images[int(spot["id"])] = spot["image"]

    svt_by_id = {s["id"]: s for s in servants if "id" in s}
    gacha_by_id = {g["id"]: g for g in gachas if "id" in g}
    mystic_by_id = {m["id"]: m for m in mystic_codes if "id" in m}

    # `questPhases` only contains a subset and often lacks `flags`; the quest
    # objects embedded in `wars.spots` carry the full flags/afterClear data.
    war_quests = {}
    for war in wars:
        for spot in war.get("spots") or []:
            for q in spot.get("quests") or []:
                qid = q.get("id")
                if qid is not None:
                    war_quests[int(qid)] = q
    quest_by_id = {}
    for q in quests:
        qid = q.get("id")
        if qid is None:
            continue
        if qid not in quest_by_id or q.get("phase", 0) < quest_by_id[qid].get("phase", 0):
            quest_by_id[qid] = q
    quest_by_id.update(war_quests)

    user_game = table(cache, "userGame")[0]
    user_login = table(cache, "userLogin")[0]
    user_svts = table(cache, "userSvt") + table(cache, "userSvtStorage")
    collections = table(cache, "userSvtCollection")
    user_gachas = table(cache, "userGacha")
    user_quests = table(cache, "userQuest")
    user_items = table(cache, "userItem")
    user_equips = table(cache, "userEquip")
    append_lvs = table(cache, "userSvtAppendPassiveSkillLv")

    user_equip_map = {
        int(e["id"]): int(e.get("equipId") or 0) for e in user_equips if "id" in e
    }
    equip_id = user_equip_map.get(int(user_game.get("userEquipId") or 0), 0)
    gender_type = int(user_game.get("genderType") or 0)
    gender_key = "female" if gender_type == 2 else "male"
    master_assets = (mystic_by_id.get(equip_id) or {}).get("extraAssets") or {}
    master_figure_url = (master_assets.get("masterFigure") or {}).get(
        gender_key
    ) or "https://static.atlasacademy.io/JP/MasterFigure/equip00332.png"
    master_face_url = (master_assets.get("masterFace") or {}).get(
        gender_key
    ) or "https://static.atlasacademy.io/JP/MasterFace/equip00332.png"

    item_nums = {i.get("itemId"): i.get("num", 0) for i in user_items}
    col_by_svt = {c.get("svtId"): c for c in collections}
    user_svt_by_id = {s.get("id"): s for s in user_svts}

    # Match Items in lib/models/gamedata/item.dart. Name fragments also match
    # unrelated inventory, e.g. 聖杯の雫 (7998) before 聖杯 (7999).
    lantern_id, grail_id, crystal_id, anonymous_id = 1000, 7999, 6999, 17

    # Sliced gamedata omits `type` for normal servants; treat missing as normal.
    playable = [
        s
        for s in servants
        if s.get("collectionNo", 0) > 0 and (s.get("type") or "normal") in ("normal", "heroine")
    ]
    playable_ids = {s["id"] for s in playable}

    def gacha_type(g: dict) -> int | None:
        gid = int(g.get("gachaId") or 0)
        return (gacha_by_id.get(gid) or {}).get("type")

    def is_free(g: dict) -> bool:
        gid = int(g.get("gachaId") or 0)
        t = gacha_type(g)
        if t is not None:
            return t == 3  # GachaType.freeGacha
        name = (gacha_by_id.get(gid) or {}).get("name") or ""
        return gid < 100 or "フレンドポイント" in name or "Friend Point" in name

    def is_lucky(g: dict) -> bool:
        gid = int(g.get("gachaId") or 0)
        t = gacha_type(g)
        if t is not None:
            return t == 7  # GachaType.chargeStone
        # Some sliced records omit `type`; fall back to explicit lucky-bag wording.
        name = (gacha_by_id.get(gid) or {}).get("name") or ""
        return any(k in name for k in ("福袋", "ラッキーバッグ", "Lucky Bag"))

    paid_gachas = [g for g in user_gachas if not is_free(g)]
    lucky_gachas = [g for g in paid_gachas if is_lucky(g)]
    lucky_count = len(lucky_gachas)
    # Match `FgoAnnualReportData`: sum all paid pulls, then subtract one pull
    # per lucky bag (the guaranteed slot), not the whole 11-pull purchase.
    total_pulls_all = sum(int(g.get("num") or 0) for g in paid_gachas)
    total_pulls = max(0, total_pulls_all - lucky_count)

    owned_cols = [c for c in col_by_svt.values() if c.get("status") == 2 and c.get("svtId") in playable_ids]
    ssr_cols = [
        c
        for c in owned_cols
        if (svt_by_id.get(c.get("svtId")) or {}).get("rarity") == 5
        and ((svt_by_id.get(c.get("svtId")) or {}).get("type") or "normal") == "normal"
        and c.get("svtId") not in (800100, 2801200)
    ]
    ssr_get = sum(int(c.get("totalGetNum") or 0) for c in ssr_cols)
    ssr_count = max(0, ssr_get - lucky_count)
    ssr_rate = ssr_count / total_pulls * 100 if total_pulls > 0 else 0.0

    def gacha_entry(g: dict) -> dict:
        gid = int(g.get("gachaId") or 0)
        master = gacha_by_id.get(gid) or {}
        name = master.get("name") or f"Gacha {gid}"
        image_id = int(master.get("imageId") or 0)
        return {
            "gachaId": gid,
            "num": int(g.get("num") or 0),
            "imageId": image_id,
            "openedAt": int(master.get("openedAt") or 0),
            "closedAt": int(master.get("closedAt") or 0),
            "name": name,
            "banner": banner_url(image_id, not args.no_image_check, banner_cache),
        }

    banner_cache: dict[int, str] = {}

    def gacha_list(records: list[dict], limit: int = 3) -> list[dict]:
        ordered = sorted(
            records,
            key=lambda g: int((gacha_by_id.get(int(g.get("gachaId") or 0)) or {}).get("openedAt") or 0),
            reverse=True,
        )
        ordered = sorted(ordered, key=lambda g: int(g.get("num") or 0), reverse=True)
        return [gacha_entry(g) for g in ordered[:limit]]

    jp_timezone = timezone(timedelta(hours=9))
    year_now = 2026
    generated_at = int(datetime(2026, 11, 29, tzinfo=timezone.utc).timestamp())
    def is_year_pool(record: dict) -> bool:
        pool = gacha_by_id.get(int(record.get("gachaId") or 0)) or {}
        start, end = int(pool.get("openedAt") or 0), int(pool.get("closedAt") or 0)
        if not (0 < start <= end and end - start < 365 * 86400):
            return False
        return any(datetime.fromtimestamp(stamp, tz=jp_timezone).year == year_now for stamp in (start, end))

    account_created_at = int(datetime(2017, 7, 30, tzinfo=timezone.utc).timestamp())
    total_days = (generated_at - account_created_at) // 86400

    grand_instances = {r.get("userSvtId") for r in table(cache, "userSvtGrand")}
    grand_classes = {detail["grandClassId"] for graph in merge_lists(os.path.join(gamedata_dir, "grandGraphs.json"))
                     for detail in graph.get("details", [])}
    cleared = {r.get("questId") for r in user_quests if int(r.get("clearNum") or 0) > 0}
    grade = "pride" if 4000709 in cleared else "cause" if 1000822 in cleared else ""

    def svt_entry(instance: dict | None, synthetic_id: int) -> dict | None:
        if instance is None:
            return None
        svt = svt_by_id.get(instance.get("svtId"))
        if svt is None:
            return None
        collection = col_by_svt.get(instance.get("svtId")) or {}
        display = int(instance.get("dispLimitCount") or 0)
        limit = {0: 0, 1: 0, 2: 2, 3: 4, 4: 4}.get(display, display)
        overrides = svt.get("ascensionAdd", {}).get("overwriteRarity", {})
        rarity = overrides.get("ascension", {}).get(str(limit), overrides.get("costume", {}).get(str(limit)))
        if rarity is None:
            rarity = int(svt.get("rarity") or 0)
        grailed = int(instance.get("exceedCount") or 0) > 0
        cls = int(svt.get("classId") or 0) + (10000 if instance.get("id") in grand_instances else 0)
        return {
            "userSvtId": synthetic_id,
            "svtId": int(instance.get("svtId") or 0),
            "lv": int(instance.get("lv") or 0),
            "tdLv": int(instance.get("treasureDeviceLv1") or 0),
            "dispLimitCount": int(instance.get("dispLimitCount") or 0),
            "bondLv": int(collection.get("friendshipRank") or 0),
            "maxBondLv": (5 if svt["id"] == 800100 else 10) + int(collection.get("friendshipExceedCount") or 0),
            "image": svt_icon(svt, int(instance.get("dispLimitCount") or 0)),
            "rarityIcon": rarity_icon(rarity, int(instance.get("lv") or 0), grailed),
            "classIcon": svt_class_icon_url(class_info, cls, max(5, rarity) if grailed else rarity, grand_classes),
        }

    push_id = int(user_game.get("pushUserSvtId") or 0)
    fav_id = int(user_game.get("favoriteUserSvtId") or 0)
    push = user_svt_by_id.get(push_id)
    fav = user_svt_by_id.get(fav_id)
    favorite_key = 1 if push is not None and fav is push else 2
    svts = [entry for entry in (svt_entry(push, 1), svt_entry(fav, favorite_key) if fav is not push else None) if entry]

    by_rarity = []
    for rarity in (5, 4, 3, 2, 1, 0):
        owned = sum(
            1
            for c in owned_cols
            if (svt_by_id.get(c.get("svtId")) or {}).get("rarity") == rarity
        )
        released = sum(1 for s in playable if s.get("rarity") == rarity)
        if released or owned:
            by_rarity.append({"rarity": rarity, "owned": owned, "released": released})

    early_class_counts = dict.fromkeys(CLASS_GROUP_ORDER, 0)
    class_counts: dict[str, int] = {name: 0 for name in CLASS_GROUP_ORDER}
    for c in owned_cols:
        svt = svt_by_id.get(c.get("svtId")) or {}
        group = class_group(int(svt.get("classId") or 0))
        class_counts[group] += 1
        if svt["collectionNo"] <= 100:
            early_class_counts[group] += 1

    bond_ce_ids = set()
    for collection in owned_cols:
        s = svt_by_id[collection["svtId"]]
        for bid in s.get("bondEquips") or []:
            bond_ce_ids.add(int(bid))
        if s.get("bondEquip"):
            bond_ce_ids.add(int(s["bondEquip"]))

    bond_history: dict[int, int] = {}
    for instance in user_svts:
        if instance.get("svtId") in bond_ce_ids and int(instance.get("createdAt") or 0) > 0:
            year = datetime.fromtimestamp(int(instance["createdAt"]), tz=jp_timezone).year
            bond_history[year] = bond_history.get(year, 0) + 1

    rank_counts = {}
    lantern_uses = []
    for c in owned_cols:
        rank = int(c.get("friendshipRank") or 0)
        rank_counts[rank] = rank_counts.get(rank, 0) + 1
        exceeds = int(c.get("friendshipExceedCount") or 0)
        lantern_uses.append(max(0, exceeds - (5 if c["svtId"] == 800100 else 0)))
    bond10 = sum(1 for c in owned_cols if int(c.get("friendshipRank") or 0) >= 10)
    bond15 = sum(1 for c in owned_cols if int(c.get("friendshipRank") or 0) >= 15)
    cur_year_bond = bond_history.get(year_now, 0)

    bond_svts = []
    for c in sorted(owned_cols, key=lambda x: int(x.get("friendshipRank") or 0), reverse=True):
        if int(c.get("friendshipRank") or 0) < 15:
            continue
        svt = svt_by_id.get(c.get("svtId"))
        if svt is None:
            continue
        inst = next((s for s in user_svts if s.get("svtId") == c.get("svtId")), None)
        if inst is None:
            continue
        bond_svts.append(
            {
                "svtId": int(c["svtId"]),
                "bondLv": int(c.get("friendshipRank") or 0),
                "maxBondLv": 15,
                "image": svt_icon(svt, int(inst.get("dispLimitCount") or 0)),
            }
        )
        if len(bond_svts) >= 5:
            break

    quest_buckets = {"free": [], "eventFree": [], "raid": [], "challengeFail": []}
    for uq in user_quests:
        qid = int(uq.get("questId") or 0)
        q = quest_by_id.get(qid)
        if q is None:
            continue
        success = int(uq.get("clearNum") or 0)
        fail = max(0, int(uq.get("challengeNum") or 0) - success)
        if success > 0:
            qtype = q.get("type")
            flags = q.get("flags") or []
            after_clear = q.get("afterClear")
            disqualify = {"noBattle", "dropFirstTimeOnly", "forceToNoDrop", "notRetrievable"}
            # Mirror `Quest.isAnyFree` / `isRepeatRaid`: only repeatable quests
            # count as free/raid; high-difficulty one-off quests are excluded.
            flag = None
            if after_clear == "repeatLast" and not (disqualify & set(flags)):
                if "raid" in flags:
                    flag = "raid"
                elif qtype == "free" and int(q.get("warId") or 0) < 1000:
                    flag = "free"
                else:
                    flag = "eventFree"
            if flag:
                quest_buckets[flag].append(
                    {
                        "questId": qid,
                        "successNum": success,
                        "failNum": fail,
                        "name": q.get("name") or f"Quest {qid}",
                        "spotId": int(q.get("spotId") or 0),
                        "spotImage": spot_images.get(int(q.get("spotId") or 0), FALLBACK_SPOT),
                    }
                )
        if fail > 0:
            quest_buckets["challengeFail"].append(
                {
                    "questId": qid,
                    "successNum": success,
                    "failNum": fail,
                    "name": q.get("name") or f"Quest {qid}",
                    "spotId": int(q.get("spotId") or 0),
                    "spotImage": spot_images.get(int(q.get("spotId") or 0), FALLBACK_SPOT),
                }
            )

    quests_payload = {
        key: sorted(values, key=lambda x: x["successNum"], reverse=True)[:1]
        for key, values in quest_buckets.items()
        if key != "challengeFail"
    }
    quests_payload["challengeFail"] = sorted(
        quest_buckets["challengeFail"], key=lambda x: x["failNum"], reverse=True
    )[:1]

    selected_quests = [quest for rows in quests_payload.values() for quest in rows]
    selected_servants = svts + bond_svts
    servant_jp_names = {}
    for entry in selected_servants:
        svt = svt_by_id[entry["svtId"]]
        overwrite = (svt.get("ascensionAdd") or {}).get("overWriteServantName") or {}
        servant_jp_names[entry["svtId"]] = (overwrite.get("ascension") or {}).get("0") or svt.get("name") or ""
    servant_names = {name: {} for name in servant_jp_names.values()}
    quest_names = {quest["name"]: {} for quest in selected_quests}
    mapping_files = sorted(glob.glob(os.path.join(gamedata_dir, "mappingData.*.json")))
    mapping_files += glob.glob(os.path.join(gamedata_dir, "mappingPatch.json"))
    for path in mapping_files:
        mapping = load_json(path)
        for key, names in (("svt_names", servant_names), ("quest_names", quest_names)):
            translations = mapping.get(key) or {}
            for name in names.keys() & translations.keys():
                names[name].update(translations[name] or {})

    parser_svt_names = os.path.join(os.path.dirname(REPO_ROOT), "chaldea-parser", "data", "mappings", "svt_names.json")
    parser_names = load_json(parser_svt_names) if os.path.isfile(parser_svt_names) else {}
    languages = {"JP": "ja", "CN": "zh", "TW": "zh_Hant", "NA": "en", "KR": "ko"}

    def localized_names(name: str, translations: dict, fallback: dict | None = None) -> dict:
        names = {"ja": name}
        for region, lang in languages.items():
            value = translations.get(region)
            if fallback and (not isinstance(value, str) or not value.strip()):
                value = fallback.get(region)
            if isinstance(value, str) and value.strip():
                names[lang] = value
        return names

    for entry in selected_servants:
        name = servant_jp_names[entry["svtId"]]
        entry["names"] = localized_names(name, servant_names[name], parser_names.get(name))
    for quest in selected_quests:
        name = quest["name"]
        names = localized_names(name, quest_names[name])
        if len(names) > 1:
            quest["names"] = names

    active_crystals = sum(
        1
        for s in user_svts
        for lv in (s.get("skillLv1"), s.get("skillLv2"), s.get("skillLv3"))
        if int(lv or 0) == 10
    )
    passive_crystals = sum(
        1
        for row in append_lvs
        for lv in (row.get("appendPassiveSkillLvs") or [])
        if int(lv or 0) == 10
    )

    payload = {
        "v": 1,
        "page": "chaldea-report",
        "lang": "zh",
        "region": "jp",
        "curYear": year_now,
        "build": {
            "appVer": app_version,
            "buildNumber": app_build,
            "generatedAt": generated_at,
            "serverTime": server_time or generated_at,
        },
        "master": {
            "name": args.name,
            "gender": int(user_game.get("genderType") or 0),
            "lv": int(user_game.get("lv") or 0),
            "equipId": equip_id,
            "figure": master_figure_url,
            "face": master_face_url,
            "friendCodeMasked": FRIEND_CODE_MASKED,
            "createdAt": account_created_at,
            "totalLogin": min(int(user_login.get("totalLoginCount") or 0), total_days),
            "ageDays": total_days,
            **({"magusGrade": grade} if grade else {}),
            "pushUserSvtId": 1 if push else 0,
            "favoriteUserSvtId": favorite_key if fav else 0,
        },
        "svts": svts,
        "gachas": {
            "pulls": total_pulls,
            "ssrs": ssr_count,
            "ssrRate": round(ssr_rate, 2),
            "luckyGrade": lucky_grade(ssr_rate),
            "luckyBagCount": lucky_count,
            "top": gacha_list(paid_gachas),
            "topThisYear": gacha_list([g for g in paid_gachas if is_year_pool(g)]),
        },
        "svtCollections": {
            "owned": len(owned_cols),
            "released": len(playable),
            "byRarity": by_rarity,
            "byClass": [
                {"className": name, "count": class_counts[name]}
                for name in CLASS_GROUP_ORDER
            ],
            "ssrTdLvSum": sum(int(c.get("treasureDeviceLv1") or 0) for c in ssr_cols),
        },
        "bonds": {
            "byLv": [{"lv": r, "count": rank_counts[r]} for r in sorted(rank_counts)],
            "lv10Plus": bond10,
            "lv15Plus": bond15,
            "ceThisYear": cur_year_bond,
            "releasedBondEquipCount": len(bond_ce_ids),
            "ceByYear": [
                {"year": year, "count": bond_history[year]}
                for year in sorted(bond_history)
            ],
            "svts": bond_svts,
        },
        "quests": quests_payload,
        "items": {
            "lantern": {
                "used": sum(min(n, 5) for n in lantern_uses),
                "owned": item_nums.get(lantern_id, 0),
            },
            "greatLantern": {
                "used": sum(max(n - 5, 0) for n in lantern_uses),
                "owned": item_nums.get(1001, 0),
            },
            "grail": {
                "used": sum(
                    max(0, int(s.get("exceedCount") or 0) - (2 if s["svtId"] == 800100 else 0))
                    for s in user_svts
                ),
                "owned": item_nums.get(grail_id, 0),
            },
            "crystal": {
                "usedActive": active_crystals,
                "usedAppend": passive_crystals,
                "owned": item_nums.get(crystal_id, 0),
            },
            "svtAnonymous": {
                "exchanges": sum(
                    int(shop.get("num") or 0) for shop in table(cache, "userShop")
                    if int(shop.get("shopId") or 0) // 100_000 == 40
                ),
                "owned": item_nums.get(anonymous_id, 0),
            },
        },
    }

    out_dir = os.path.dirname(args.out)
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)
        f.write("\n")

    # Browsers block fetch() of sibling JSON when a design preview opens via file://.
    # Carry the numeric catalog IDs alongside the data for the file:// entry point.
    if os.path.abspath(args.out) == fixture_path:
        icon_ids = load_json(os.path.join(REPO_ROOT, "web_views", "src", "catalog", "icon-ids.json"))
        with open(fixture_path.removesuffix(".json") + ".local.js", "w", encoding="utf-8") as f:
            f.write('document.dispatchEvent(new CustomEvent("report-example", { detail: ')
            json.dump({"data": payload, "iconIds": icon_ids}, f, ensure_ascii=True, separators=(",", ":"), allow_nan=False)
            f.write(" }));\n")

        # Gallery-only subset of the same account; kept outside the report payload.
        with open(fixture_path.removesuffix(".json") + ".gallery.local.js", "w", encoding="utf-8") as f:
            f.write("document.documentElement.dataset.magusGrade = " + json.dumps(grade) + ";\n")
            f.write('document.dispatchEvent(new CustomEvent("gallery-cohort", {detail:')
            json.dump(early_class_counts, f, separators=(",", ":"))
            f.write('}));\n')

    print(f"wrote {args.out}")
    print(
        json.dumps(
            {
                "pulls": total_pulls,
                "ssr": ssr_count,
                "rate": round(ssr_rate, 2),
                "lucky": lucky_count,
                "svts": len(svts),
                "bond10": bond10,
                "bond15": bond15,
                "owned": len(owned_cols),
            },
            ensure_ascii=False,
        )
    )


if __name__ == "__main__":
    main()
