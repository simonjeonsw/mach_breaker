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
    for path in [*(ROOT / "src/client").rglob("*.luau"), dictionary.with_name("SprintStanding.luau")]:
        source = path.read_text(encoding="utf8")
        if re.search(r"(?:==|~=)\s*tr\(", source):
            sys.exit(f"Translated state comparison in {path.name}")
        for key in re.findall(r'\btr\(\s*"([^"]+)"', source):
            if key not in keys:
                sys.exit(f"Missing Korean key in {path.name}: {key}")
    print(f"LocaleText: {len(entries)} keys checked")


def run(name):
    if name in ("quick", "verify"):
        check_locale()
    target = {"quick": "tests/lune/runner", "verify": "tools/verify_all",
              "simulate": "tools/qa/simulate"}[name]
    log = OUT / (name + ".log")
    with log.open("wb") as output:
        result = subprocess.run(["lune", "run", target], cwd=ROOT, stdout=output,
                                stderr=subprocess.STDOUT)
    lines = log.read_text(encoding="utf8", errors="replace").splitlines()
    if result.returncode:
        print("\n".join(lines[-18:]))
        sys.exit(result.returncode)
    print("\n".join(line for line in lines if line.startswith(
        ("Lune Test Summary", "[OK] ALL", "SIM "))))
    print("Full log", log)


def prepare(players):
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
    (folder / "config.json").write_text(json.dumps(dict(players=players, start=time.time())))
    (OUT / "latest").write_text(token)
    print(f"Studio Edit: execute {folder}/install.luau, start {players} clients, then run report.")
    print("After stopping Studio play, execute cleanup.luau in Edit.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=("verify", "quick", "simulate", "multiplayer", "report", "replay"))
    parser.add_argument("--players", type=int, choices=(2, 3, 4), default=4)
    parser.add_argument("--logs", type=Path, default=LOGS)
    parser.add_argument("--wait", type=int, default=0)
    parser.add_argument("--run", help="12-character QA run ID (default: latest)")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    if args.command == "multiplayer":
        prepare(args.players)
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
        run(args.command)


if __name__ == "__main__":
    main()
