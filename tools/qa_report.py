"""Incremental Studio log reader. Persist only the current run's tagged events."""
import json
from pathlib import Path
import time


def collect(folder, logs, token, start, players, wait):
    offsets = {}
    pending = {}
    events = []
    completed = set()
    deadline = time.monotonic() + wait
    marker = "GAMEQA/" + token + " "
    while True:
        for path in logs.glob("*Studio*log"):
            if path.stat().st_mtime < start:
                continue
            with path.open("rb") as stream:
                stream.seek(offsets.get(path, 0))
                data = pending.get(path, b"") + stream.read()
                offsets[path] = stream.tell()
            lines = data.split(b"\n")
            pending[path] = lines.pop()
            for raw in lines:
                if marker.encode() not in raw:
                    continue
                text = raw.decode(errors="replace").partition(marker)[2]
                try:
                    event, _ = json.JSONDecoder().raw_decode(text)
                except ValueError:
                    event = dict(kind="failure", reason="invalid event in " + path.name)
                events.append(event)
                if event["kind"] in ("done", "depart"):
                    completed.add(event["slot"])
        if len(completed) == players or time.monotonic() >= deadline:
            break
        time.sleep(2)
    return events


def report(folder, logs, wait, replay):
    from qa_friendly import validate
    token = folder.name
    config = json.loads((folder / "config.json").read_text())
    players = config["players"]
    if config.get("grandPrix"):
        from qa_gp import validate
    archive = folder / "events.jsonl"
    if replay:
        events = [json.loads(line) for line in archive.read_text().splitlines()]
    else:
        events = collect(folder, Path(logs), token, config["start"], players, wait)
        if not events:
            print("FAIL no events for", token, "in", logs)
            return 1
        if archive.exists() and len(events) < len(archive.read_text().splitlines()):
            print("FAIL fewer events than archived. Use replay to inspect the complete capture.")
            return 1
        archive.write_text("".join(json.dumps(e) + "\n" for e in events))
    errors = [e["reason"] for e in events if e["kind"] == "failure"]
    audits = [e for e in events if e["kind"] == "audit"]
    playlist = config.get("playlist")
    errors.extend(validate(events, players, playlist))
    # Keep engine failures blocking while exposing game regressions separately.
    core_failures = [reason for reason in errors if "runtime [Roblox][CoreGui." in reason
                     or "runtime [Roblox][Script Context.StarterScript]" in reason]
    if not any(e["kind"] == "ready" and e["members"] == players for e in events):
        errors.append("server readiness missing")
    creators = [e for e in events if e["kind"] == "creator"]
    if creators:  # Older archives predate this probe.
        for slot in range(1, players + 1):
            snapshots = [e for e in creators if e["slot"] == slot]
            if not {"start", "settled"}.issubset(e["stage"] for e in snapshots):
                errors.append(f"P{slot} incomplete CreatorType samples")
            for e in snapshots:
                if not e["valid"] or e["value"] not in ("User", "Group"):
                    errors.append(f"P{slot} invalid CreatorType at {e['stage']}")
    races = [e for e in audits if e["phase"] == "ACTIVE"]
    returns = [e for e in events if e["kind"] == "return"]
    for entry in returns:
        if entry["sameAccount"] != (entry["prior"] == entry["id"]):
            errors.append("inconsistent returning account evidence")
        if not any(e["kind"] == "start" and e["id"] == entry["prior"] and
                   any(d["kind"] == "depart" and d["slot"] == e["slot"] for d in events)
                   for e in events):
            errors.append("late join did not follow a recorded departure")
    leaders = [[row["name"], row["points"]] for e in events
               if e["kind"] == "result" and e["slot"] == 1
               for row in e["rows"] if row["place"] == 1 and e["index"] == (playlist["length"] if playlist else 3)]
    other_errors = [error for error in errors if error not in core_failures]
    summary = dict(run=token, players=players, events=len(events), audits=len(audits),
                   creatorSamples=len(creators), coreScriptErrors=len(core_failures), otherErrors=len(other_errors),
                   results=sum(e["kind"] == "result" for e in events),
                   lateJoins=len(returns), sameAccount=sum(e["sameAccount"] for e in returns),
                   winners=leaders, minActiveSampleFPS=min((e["fps"] for e in races), default=None),
                   worstFrameMs=max((e["worstMs"] for e in audits), default=None),
                   peakLuaKB=max((e["memoryKB"] for e in audits), default=None))
    print("FAIL" if errors else "PASS", json.dumps(summary))
    output = "replay.json" if replay else "report.json"
    (folder / output).write_text(json.dumps(dict(**summary, errors=errors), indent=2))
    for message in (core_failures[:1] + list(dict.fromkeys(other_errors))[:4]):
        print(message)
    print(folder)
    return int(bool(errors))
