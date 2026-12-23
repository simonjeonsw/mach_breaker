#!/usr/bin/env python3
"""
Universal Roblox Game Factory Bootstrapper.
Reads PROJECT_MANIFEST.json and instantiates all *.template.* and *.template files across
docs/, configs/, src/, and root configuration files with zero manual copy-paste errors.
"""
import argparse
import json
import re
import sys
from pathlib import Path

PLACEHOLDER_PATTERN = re.compile(r"\{\{([A-Z0-9_]+)\}\}")
EXCLUDED_NAMES = {
    "PROJECT_MANIFEST.template.json",
    "0000_ADR.template.md",
    "mame_telemetry_logger.template.lua",
}


def load_manifest(path: Path) -> dict:
    if not path.exists():
        print(f"[ERROR] Manifest not found: {path}")
        sys.exit(1)
    with path.open("r", encoding="utf-8") as f:
        return json.load(f)


def build_replacements(manifest: dict) -> dict:
    proj = manifest.get("project", {})
    env = manifest.get("robloxEnvironments", {})
    places = env.get("places", {})
    return {
        "PROJECT_SLUG": str(proj.get("projectSlug", "{{PROJECT_SLUG}}")),
        "GAME_DISPLAY_NAME": str(proj.get("displayName", "{{GAME_DISPLAY_NAME}}")),
        "GAME_PROFILE_ID": str(proj.get("gameProfileId", "{{GAME_PROFILE_ID}}")),
        "GENRE": str(proj.get("genre", "{{GENRE}}")),
        "OPTIONAL_REFERENCE_GAME_NAME_OR_NONE": str(proj.get("referenceGameName", "NONE")),
        "OPTIONAL_REFERENCE_GAME_SLUG_OR_NONE": str(proj.get("referenceGameSlug", "none")),
        "ROBLOX_GROUP_ID": str(env.get("groupId", "{{ROBLOX_GROUP_ID}}")),
        "ROBLOX_UNIVERSE_ID": str(env.get("universeId", "{{ROBLOX_UNIVERSE_ID}}")),
        "DEV_PLACE_ID": str(places.get("devPlaceId", "{{DEV_PLACE_ID}}")),
        "ASSET_PLACE_ID": str(places.get("assetPlaceId", "{{ASSET_PLACE_ID}}")),
        "STABLE_PLACE_ID": str(places.get("stablePlaceId", "{{STABLE_PLACE_ID}}")),
        "PROD_PLACE_ID": str(places.get("prodPlaceId", "{{PROD_PLACE_ID}}")),
    }


def collect_template_files(repo_root: Path):
    found = set()
    for p in repo_root.rglob("*.template.*"):
        if p.is_file():
            found.add(p)
    for p in repo_root.rglob("*.template"):
        if p.is_file():
            found.add(p)
    return sorted(found)


def instantiate_templates(repo_root: Path, replacements: dict, dry_run: bool, force: bool):
    template_files = collect_template_files(repo_root)
    created = []
    skipped = []
    for tpl in template_files:
        if tpl.name in EXCLUDED_NAMES:
            continue

        if tpl.name.endswith(".template"):
            target_name = tpl.name[: -len(".template")]
        else:
            target_name = tpl.name.replace(".template", "")

        if target_name == "GAME_PROFILE.json" and not replacements["GAME_PROFILE_ID"].startswith("{{"):
            target_name = f"{replacements['GAME_PROFILE_ID']}.json"

        target_path = tpl.with_name(target_name)

        if target_path.exists() and not force:
            skipped.append(str(target_path.relative_to(repo_root)))
            continue

        raw = tpl.read_text(encoding="utf-8")
        rendered = PLACEHOLDER_PATTERN.sub(
            lambda m: replacements.get(m.group(1), m.group(0)), raw
        )
        if dry_run:
            print(f"[DRY-RUN] Would create: {target_path.relative_to(repo_root)}")
        else:
            target_path.write_text(rendered, encoding="utf-8")
            print(f"[CREATED] {target_path.relative_to(repo_root)}")
        created.append(str(target_path.relative_to(repo_root)))

    print(f"\nSummary: {len(created)} instantiated, {len(skipped)} skipped (already exist).")
    if skipped:
        print("Use --force to overwrite existing instantiated files.")


def main():
    parser = argparse.ArgumentParser(description="Instantiate Universal Roblox Game Factory templates.")
    parser.add_argument("--manifest", default="PROJECT_MANIFEST.json", help="Path to filled PROJECT_MANIFEST.json")
    parser.add_argument("--repo-root", default=".", help="Repository root directory")
    parser.add_argument("--dry-run", action="store_true", help="Preview changes without writing files")
    parser.add_argument("--force", action="store_true", help="Overwrite existing instantiated files")
    args = parser.parse_args()

    repo_root = Path(args.repo_root).resolve()
    manifest = load_manifest(repo_root / args.manifest)
    replacements = build_replacements(manifest)

    unresolved = [k for k in ("PROJECT_SLUG", "GAME_DISPLAY_NAME", "GAME_PROFILE_ID", "GENRE") if "{{" in replacements[k]]
    if unresolved:
        print(f"[ERROR] Fill required keys in {args.manifest} first: {', '.join(unresolved)}")
        sys.exit(2)

    instantiate_templates(repo_root, replacements, args.dry_run, args.force)


if __name__ == "__main__":
    main()
