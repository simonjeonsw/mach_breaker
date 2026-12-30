"""Small-output QA commands. Only local, generated artifacts go under local_backups."""
import argparse
import json
import os
import re
from pathlib import Path
import subprocess
import sys
import time
import uuid

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(errors="backslashreplace")

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "local_backups" / "qa"
SRC = ROOT / "tools" / "qa"
LOGS = Path(os.getenv("LOCALAPPDATA", ".")) / "Roblox" / "logs"


def check_locale():
    dictionary = ROOT / "src/shared/MathCore/LocaleText.luau"
    entries = re.findall(r'\["([^"]+)"\]\s*=\s*"([^"]+)"', dictionary.read_text(encoding="utf8"))
    keys = {key for key, _ in entries}
    if not entries or len(keys) != len(entries):
        sys.exit("Empty or duplicate LocaleText keys")
    formats = re.compile(r"%[-+0-9.]*[dfs%]")
    for key, value in entries:
        if formats.findall(key) != formats.findall(value):
            sys.exit(f"LocaleText format mismatch: {key}")
    for path in [*(ROOT / "src/client").rglob("*.luau"), dictionary.with_name("SprintStanding.luau"), dictionary.with_name("CupSummary.luau")]:
        source = path.read_text(encoding="utf8")
        if re.search(r"(?:==|~=)\s*tr\(", source):
            sys.exit(f"Translated state comparison in {path.name}")
        for key in re.findall(r'\btr\(\s*"([^"]+)"', source):
            if key not in keys:
                sys.exit(f"Missing Korean key in {path.name}: {key}")
    print(f"LocaleText: {len(entries)} keys checked")


def run(name, cases=None):
    if name in ("quick", "verify"):
        check_locale()
    if name in ("quick", "simulate", "competition"):
        subprocess.run(["lune", "run", "tools/compile_profile"], cwd=ROOT, check=True)
    target = {"quick": "tests/lune/runner", "verify": "tools/verify_all",
              "simulate": "tools/qa/simulate", "competition": "tools/qa/competition/run"}[name]
    command = ["lune", "run", target]
    if cases:
        command.append(str(cases.resolve()))
    log = OUT / (name + ".log")
    with log.open("wb") as output:
        result = subprocess.run(command, cwd=ROOT, stdout=output,
                                stderr=subprocess.STDOUT)
    lines = log.read_text(encoding="utf8", errors="replace").splitlines()
    if result.returncode:
        print("\n".join(lines[-18:]))
        sys.exit(result.returncode)
    print("\n".join(line for line in lines if line.startswith(
        ("Lune Test Summary", "[OK] ALL", "SIM "))))
    if name == "verify":
        result = subprocess.run(["lune", "run", "tools/qa/inspect_build"], cwd=ROOT,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        with log.open("ab") as output:
            output.write(result.stdout)
        print(result.stdout.decode("utf8", errors="replace")[-650:].strip())
        if result.returncode:
            sys.exit(result.returncode)
    print("Full log", log)
    if name == "competition":
        from qa_competition import render
        print("Offline report", render(OUT))


def playlist_snapshot():
    project = json.loads((ROOT / "PROJECT_MANIFEST.json").read_text(encoding="utf8"))["project"]
    base = ROOT / "configs/profiles" / project["gameProfileId"]
    config = json.loads(base.with_suffix(".playlists.json").read_text(encoding="utf8"))
    events = json.loads(base.with_suffix(".json").read_text(encoding="utf8"))["stagesOrEvents"]
    spec = config["presets"][config["active"]]
    active = {ev["id"]: ev["scoreDirection"] for ev in events if ev["enabledInVerticalSlice"]}
    pool = [key for key in dict.fromkeys(spec["pool"] or active)
            if key in active and key not in spec["exclude"]]
    return dict(pool=pool, length=min(len(pool), spec["eventCount"]), selection=spec["selection"],
                directions=active, avoidRecent=spec["avoidRecent"], personalResults=True)


def prepare(players, gp=False):
    run("verify")
    token = uuid.uuid4().hex[:12]
    folder = OUT / token
    folder.mkdir()
    server = (SRC / "server.luau").read_text(encoding="utf8")
    source = "\n".join((SRC / f"{part}.luau").read_text(encoding="utf8")
                       for part in ("probe", "friendly"))
    install = f'''assert(game:GetService("RunService"):IsStudio() and not game:GetService("RunService"):IsRunning())
local root=game:GetService("ReplicatedFirst")
local scripts=game:GetService("ServerScriptService")
assert(not scripts:FindFirstChild("GameQA"),"Remove the prior server fixture first")
assert(not root:FindFirstChild("GameQA"),"Remove the prior QA fixture first")
local fixture=Instance.new("LocalScript")
fixture.Name="GameQA"
fixture:SetAttribute("Run","{token}")
fixture:SetAttribute("Players",{players})
fixture:SetAttribute("GrandPrix",{str(gp).lower()})
fixture.Source=[==[{source}]==]
local observer=Instance.new("Script")
observer.Name="GameQA"
observer:SetAttribute("Run","{token}")
observer:SetAttribute("Players",{players})
observer.Source=[==[{server}]==]
observer.Parent=scripts
fixture.Parent=root
return fixture:GetAttribute("Run")'''
    cleanup = f'''local fixture=game.ReplicatedFirst:FindFirstChild("GameQA")
if fixture and fixture:GetAttribute("Run")=="{token}" then fixture:Destroy() end
local observer=game.ServerScriptService:FindFirstChild("GameQA")
if observer and observer:GetAttribute("Run")=="{token}" then observer:Destroy() end
return game.ReplicatedFirst:FindFirstChild("GameQA")==nil and game.ServerScriptService:FindFirstChild("GameQA")==nil'''
    for name, code in (("install", install), ("cleanup", cleanup)):
        (folder / (name + ".luau")).write_text(code, encoding="utf8")
    playlist = playlist_snapshot()
    if gp:
        profile = json.loads((ROOT / "configs/profiles/hyper_stride_v1.json").read_text(encoding="utf8"))
        spec = profile["session"]["grandPrix"]
        playlist.update(pool=spec["rotation"], length=len(spec["rotation"]), version=spec["version"])
    (folder / "config.json").write_text(json.dumps(dict(players=players, start=time.time(), playlist=playlist, grandPrix=gp)))
    (OUT / "latest").write_text(token)
    print(f"Studio Edit: execute {folder}/install.luau, start {players} clients, then run report.")
    print("After stopping Studio play, execute cleanup.luau in Edit.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=("verify", "quick", "simulate", "competition", "multiplayer", "report", "replay"))
    parser.add_argument("--cases", type=Path, help="scenario JSON for competition")
    parser.add_argument("--players", type=int, choices=(2, 3, 4), default=4)
    parser.add_argument("--gp", action="store_true", help="test Grand Prix then ranked sprint with 4 clients")
    parser.add_argument("--logs", type=Path, default=LOGS)
    parser.add_argument("--wait", type=int, default=0)
    parser.add_argument("--run", help="12-character QA run ID (default: latest)")
    args = parser.parse_args()
    if args.cases and args.command != "competition":
        parser.error("--cases is only valid for competition")
    OUT.mkdir(parents=True, exist_ok=True)
    if args.gp and (args.command != "multiplayer" or args.players != 4):
        parser.error("--gp requires multiplayer --players 4")
    if args.command == "multiplayer":
        prepare(args.players, args.gp)
    elif args.command in ("report", "replay"):
        from qa_report import report
        if not args.run and not (OUT / "latest").is_file():
            parser.error("prepare a multiplayer test first")
        token = args.run or (OUT / "latest").read_text().strip()
        if len(token) != 12 or any(c not in "0123456789abcdef" for c in token):
            parser.error("invalid run ID")
        folder = OUT / token
        if not (folder / "config.json").is_file():
            parser.error("run folder missing")
        if args.command == "replay" and not (folder / "events.jsonl").is_file():
            parser.error("collect a report for this run before replay")
        sys.exit(report(folder, args.logs, args.wait, args.command == "replay"))
    else:
        run(args.command, args.cases)


if __name__ == "__main__":
    main()
