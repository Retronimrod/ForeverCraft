"""Build an optional ForeverCraft release with fresh Forever recipe data and skill thresholds."""

import argparse
import hashlib
import io
import json
import os
import re
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from zipfile import ZIP_DEFLATED, ZipFile

API = "https://api.curseforge.com/v1/mods/1558781/files"
ROOT = Path(__file__).resolve().parents[1]
CORE_FILE = re.compile(r"ProfessionDB/Data/Forever/_core/[^/]+\.lua")
RECIPE = re.compile(r"^\t\t\[(\d+)\] = \{\s*\n(.*?)^\t\t\},", re.M | re.S)
DIFFICULTY = re.compile(r'\["difficulty"\] = \{\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+),?\s*\}')
SNAPSHOT_ROW = re.compile(r"\[(\d+)\] = \{ (\d+), (\d+), (\d+) \}")


def fetch_forever_archive(key):
    request = Request(f"{API}?gameVersion=1.60.1&pageSize=50", headers={"x-api-key": key})
    with urlopen(request, timeout=30) as response:
        files = json.load(response)["data"]
    candidates = [
        file for file in files
        if file["releaseType"] == 1 and "1.60.1" in file["gameVersions"] and file.get("downloadUrl")
    ]
    if not candidates:
        raise ValueError("No downloadable stable WoW Forever file found")
    latest = max(candidates, key=lambda file: (file["fileDate"], file["id"]))
    with urlopen(latest["downloadUrl"], timeout=60) as response:
        archive = response.read()
    sha1 = next((entry["value"] for entry in latest.get("hashes", []) if entry["algo"] == 1), None)
    if sha1 and hashlib.sha1(archive).hexdigest() != sha1.lower():
        raise ValueError("CurseForge archive checksum does not match")
    return archive


def read_thresholds(archive):
    rows, builds = {}, set()
    with ZipFile(io.BytesIO(archive)) as source:
        toc = source.read("ProfessionDB/ProfessionDB_Camelot.toc").decode("utf-8-sig")
        version = re.search(r"^## Version: ProfessionDB-v([\d.]+)\s*$", toc, re.M)
        if not version:
            raise ValueError("Cannot identify the LibProfessionDB version")
        for name in source.namelist():
            if not CORE_FILE.fullmatch(name):
                continue
            content = source.read(name).decode("utf-8-sig").replace("\r\n", "\n")
            if "lib:LoadCore(" not in content:
                continue
            build = re.search(r"^-- build (\d+\.\d+\.\d+\.\d+) - (\d+) recipes\s*$", content, re.M)
            recipe_block = content.split("lib:LoadCore(", 1)[1].split("\n\t})", 1)[0]
            recipes = RECIPE.findall(recipe_block)
            if not build or len(recipes) != int(build[2]):
                raise ValueError(f"Recipe layout or count changed in {name}")
            builds.add(build[1])
            for recipe_id, fields in recipes:
                match = DIFFICULTY.search(fields)
                if not match:
                    continue
                _, yellow, green, gray = map(int, match.groups())
                if 0 < yellow <= green <= gray:
                    rows[int(recipe_id)] = (yellow, green, gray)
        license_text = source.read("ProfessionDB/LICENSE")
    if len(builds) != 1 or not rows:
        raise ValueError("Missing recipe data or inconsistent WoW Forever builds")
    return version[1], builds.pop(), rows, license_text


LUA_TOKEN = re.compile(r'\s+|--[^\n]*|("(?:\\.|[^"\\])*")|(-?\d+)|([A-Za-z_]\w*)|([{}\[\]=,])')


def parse_lua(text):
    """Parse one Lua table literal (numbers, strings, booleans, nested tables)."""
    tokens, position = [], 0
    while position < len(text):
        match = LUA_TOKEN.match(text, position)
        if not match:
            break
        position = match.end()
        if match[1]:
            tokens.append(("value", match[1][1:-1]))
        elif match[2]:
            tokens.append(("value", int(match[2])))
        elif match[3]:
            word = match[3]
            tokens.append(("value", word == "true") if word in ("true", "false") else ("name", word))
        elif match[4]:
            tokens.append(("symbol", match[4]))
    index = 0

    def take(expected=None):
        nonlocal index
        token = tokens[index]
        if expected and token != ("symbol", expected):
            raise ValueError(f"Unexpected Lua layout near {token}")
        index += 1
        return token

    def value():
        if tokens[index] != ("symbol", "{"):
            return take()[1]
        take("{")
        table, auto = {}, 1
        while tokens[index] != ("symbol", "}"):
            if tokens[index] == ("symbol", "["):
                take()
                key = take()[1]
                take("]")
                take("=")
                table[key] = value()
            elif tokens[index][0] == "name":
                key = take()[1]
                take("=")
                table[key] = value()
            else:
                table[auto] = value()
                auto += 1
            if tokens[index] == ("symbol", ","):
                take()
        take("}")
        return table

    return value()


def lua_calls(content, call):
    """Table arguments of every `lib:<call>(` in a file (optionally after a profession id)."""
    return [(int(match[1]) if match[1] else None, parse_lua(content[match.end() - 1:]))
            for match in re.finditer(rf"lib:{call}\((?:(\d+), )?\{{", content)]


def read_recipes(archive):
    """Compact recipe rows from WoW Forever's own data. Values the library borrowed from other
    game versions (required skill, emulator sources, hidden flags) are deliberately left out."""
    professions, borrowed, files = {}, set(), {}
    with ZipFile(io.BytesIO(archive)) as source:
        for name in source.namelist():
            if name.startswith("ProfessionDB/Data/Forever/_core/") and name.endswith(".lua"):
                files[name.rsplit("/", 1)[1]] = source.read(name).decode("utf-8-sig").replace("\r\n", "\n")
    for content in files.values():
        for ids in re.findall(r'lib:LoadBorrowed\("requiredSkill", "\w+", \{([\d,\s]*)\}', content):
            borrowed.update(int(value) for value in re.findall(r"\d+", ids))

    def single(file, call):
        calls = lua_calls(files.get(file, ""), call)
        if not calls:
            raise ValueError(f"Missing {call} in {file}")
        return calls[0][1]

    teaching = single("RecipeItems.lua", "LoadRecipeItems")
    acquire = single("AcquireMethods.lua", "LoadAcquireMethods")
    vendors = single("VendorSources.lua", "LoadSources")
    factions = single("VendorSources.lua", "LoadSourceFactions")
    costs = single("VendorSources.lua", "LoadVendorCosts")
    names = single("VendorSources.lua", "LoadSourceNames")
    for content in files.values():
        for profession, recipes in lua_calls(content, "LoadCore"):
            if profession is None:
                continue
            rows = professions.setdefault(profession, {})
            for recipe_id, fields in recipes.items():
                row = {}
                if fields.get("craftedItemId"):
                    row["o"] = fields["craftedItemId"]
                reagents = fields.get("reagents") or {}
                if reagents:
                    row["r"] = [n for item in sorted(reagents) for n in (item, reagents[item])]
                required = fields.get("requiredSkill") if recipe_id not in borrowed else None
                if required:
                    row["s"] = required
                orange = (fields.get("difficulty") or {}).get(1, 0)
                # A client value of 1 is also the placeholder for "not set".
                if orange > 1 or (orange == 1 and required == 1):
                    row["d"] = orange
                item = fields.get("itemId") or teaching.get(recipe_id)
                if item:
                    row["t"] = item
                for key, field in (("p", "requiredSpec"), ("e", "enchantId"), ("w", "enchantSlot")):
                    if fields.get(field):
                        row[key] = fields[field]
                if acquire.get(recipe_id) == 1:
                    row["a"] = True
                rows[recipe_id] = row
    if sum(map(len, professions.values())) == 0:
        raise ValueError("No recipe rows found")
    sellers = {}
    for recipe_id, kinds in vendors.items():
        entries = []
        for npc in kinds.get("v", {}).values():
            price = (costs.get(recipe_id) or {}).get(npc) or {}
            entry = [npc]
            for part in price.values():
                kind = "g" if "g" in part else "c" if "c" in part else "i"
                entry.append({"kind": kind, "id": None if kind == "g" else part[kind],
                              "n": part["g"] if kind == "g" else part.get("n", 1)})
            entries.append(entry)
        sellers[recipe_id] = entries
    npcs = {npc: (names.get(npc), factions.get(npc)) for entries in sellers.values() for npc, *_ in entries}
    return professions, sellers, npcs


def lua_value(value):
    if value is True:
        return "true"
    if value is None:
        return "nil"
    if isinstance(value, str):
        return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if isinstance(value, list):
        return "{" + ",".join(map(lua_value, value)) + "}"
    if isinstance(value, dict):
        return "{" + ",".join(f"{k}={lua_value(v)}" for k, v in value.items() if v is not None) + "}"
    return str(value)


def recipe_snapshot(upstream, build, professions, sellers, npcs):
    lines = [
        f"-- Recipe data from LibProfessionDB {upstream}, WoW Forever build {build}. Generated by",
        "-- tools/update_profession_data.py; do not edit. Copyright (c) 2026 Pimptasty, MIT License,",
        "-- see LibProfessionDB-LICENSE.txt. Only WoW Forever's own values; skill tiers are in",
        "-- SkillThresholdData.lua. o=output r=reagents{item,count} s=required skill d=orange",
        "-- t=teaching item p=specialization e=enchant w=enchant slot a=learned with the profession",
        "local _, addon = ...",
        f'addon.recipeSnapshot = {{ version = "{upstream}", build = "{build}", professions = {{}},',
        "    vendors = {}, npcs = {} }",
        "local snapshot = addon.recipeSnapshot",
    ]
    for profession in sorted(professions):
        # One function per profession keeps each below Lua 5.1's constant limit.
        rows = sorted(professions[profession].items())
        lines.append(f"snapshot.professions[{profession}] = (function() return {{")
        lines += [f"[{key}]={lua_value(row)}," for key, row in rows]
        lines.append("} end)()")
    lines += [f"snapshot.vendors[{key}] = {lua_value(sellers[key])}" for key in sorted(sellers)]
    lines += [f"snapshot.npcs[{key}] = {{ {lua_value(npcs[key][0])}, {lua_value(npcs[key][1])} }}"
              for key in sorted(npcs)]
    return "\n".join(lines) + "\n"


def body(snapshot):
    return "\n".join(line for line in snapshot.splitlines() if not line.startswith("--") and "version =" not in line)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, help="Use a local LibProfessionDB ZIP")
    parser.add_argument("--output", type=Path, default=ROOT / "dist")
    parser.add_argument("--force", action="store_true", help="Build even if the recipe data matches")
    parser.add_argument("--write", action="store_true", help="Also update the snapshots in the source folder")
    args = parser.parse_args()
    if args.archive:
        archive = args.archive.read_bytes()
    else:
        key = os.environ.get("CURSEFORGE_API_KEY", "").strip()
        if not key:
            # The upload token of the release workflow (secret CURSEFORGED) does NOT work for the data API: this
            # needs its own API key from console.curseforge.com, stored as the repository secret CURSEFORGE_API_KEY.
            print("::error title=CURSEFORGE_API_KEY missing::The repository secret CURSEFORGE_API_KEY (a CurseForge "
                  "API key for api.curseforge.com/v1, read access to the files of mod 1558781) is not set or empty. "
                  "The upload token CURSEFORGED cannot be used for this.")
            raise SystemExit(2)
        try:
            archive = fetch_forever_archive(key)
        except HTTPError as error:
            if error.code in (401, 403):
                print(f"::error title=CurseForge API refused the key::HTTP {error.code}: the API key in "
                      "CURSEFORGE_API_KEY is invalid or has no access to the files endpoint.")
                raise SystemExit(2)
            raise
    upstream, build, rows, license_text = read_thresholds(archive)
    addon = ROOT / "ForeverCraft"
    current = (addon / "SkillThresholdData.lua").read_text()
    old_rows = {int(row[0]): tuple(map(int, row[1:])) for row in SNAPSHOT_ROW.findall(current)}
    if len(rows) < len(old_rows) * 0.9:
        raise ValueError(f"Import lost too many recipe thresholds: {len(old_rows)} → {len(rows)}")
    professions, sellers, npcs = read_recipes(archive)
    recipes = recipe_snapshot(upstream, build, professions, sellers, npcs)
    count = sum(map(len, professions.values()))
    bundled = addon / "RecipeSnapshot.lua"
    old_recipes = bundled.read_text(encoding="utf-8") if bundled.exists() else ""
    old_count = len(re.findall(r"^\[\d+\]=\{", old_recipes, re.M))
    if count < old_count * 0.9:
        raise ValueError(f"Import lost too many recipes: {old_count} → {count}")
    output = os.environ.get("GITHUB_OUTPUT")
    if rows == old_rows and body(recipes) == body(old_recipes) and not (args.force or args.write):
        print(f"Recipe data matches the bundled snapshot ({count} recipes, {len(rows)} skill tiers).")
        if output:
            with open(output, "a") as handle:
                handle.write("changed=false\n")
        return

    data = "".join(f"    [{key}] = {{ {a}, {b}, {c} }},\n" for key, (a, b, c) in sorted(rows.items()))
    digest = hashlib.sha256((data + body(recipes)).encode()).hexdigest()[:10]
    toc = (addon / "ForeverCraft_Forever.toc").read_text()
    base = re.search(r"^## Version: (\S+)$", toc, re.M)[1]
    version = f"{base}.db.{upstream}.{digest}"
    snapshot = (
        f"-- Skill tiers from LibProfessionDB {upstream}, WoW Forever build {build}.\n"
        "-- Copyright (c) 2026 Pimptasty. See LibProfessionDB-LICENSE.txt.\n"
        'local _, addon = ...\naddon.skillThresholdData = {\n' + data + "}\n"
    )
    if args.write:
        (addon / "SkillThresholdData.lua").write_text(snapshot, encoding="utf-8")
        bundled.write_text(recipes, encoding="utf-8")
        (addon / "LibProfessionDB-LICENSE.txt").write_bytes(license_text)
        print(f"Updated source snapshots: {count} recipes, {len(rows)} skill tiers.")
        return
    args.output.mkdir(parents=True, exist_ok=True)
    bundle = args.output / f"ForeverCraft-v{version}.zip"
    with ZipFile(bundle, "w", ZIP_DEFLATED) as package:
        for path in sorted(addon.rglob("*")):
            if not path.is_file():
                continue
            target = path.relative_to(ROOT).as_posix()
            if path.name == "SkillThresholdData.lua":
                package.writestr(target, snapshot)
            elif path.name == "RecipeSnapshot.lua":
                package.writestr(target, recipes)
            elif path.name == "LibProfessionDB-LICENSE.txt":
                package.writestr(target, license_text)
            elif path.name in {"Core.lua", "README.txt", "ForeverCraft_Forever.toc"}:
                package.writestr(target, path.read_text().replace(base, version))
            else:
                package.write(path, target)
    if output:
        with open(output, "a") as handle:
            handle.write(f"changed=true\ntag=v{version}\narchive={bundle}\nupstream={upstream}\nbuild={build}\n")
    print(f"{bundle} ({len(rows)} recipes, LibProfessionDB {upstream}, WoW build {build})")


if __name__ == "__main__":
    main()
