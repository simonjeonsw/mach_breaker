"""Independent validation of four client logs for a GP and a fresh ranked sprint."""
from collections import defaultdict
from qa_friendly import PHASES


def validate(events, players, playlist):
    errors = []
    grouped = defaultdict(list)
    for e in events:
        grouped[e.get("slot"), e["kind"], e.get("round")].append(e)
    slots = range(1, players + 1)
    length = playlist["length"]
    ids = {e["id"] for e in events if e["kind"] == "start"}
    if len(ids) != players:
        errors.append("Expected one distinct player ID per client")
    for slot in slots:
        for kind, rnd in [("start", 0), ("audit", 0), ("queuedGP", 0), ("ranked", length+1), ("done", length+1)]:
            if len(grouped[slot, kind, rnd]) != 1:
                errors.append(f"P{slot} missing or duplicate {kind}")
        totals = dict.fromkeys(ids, 0)
        history = {uid: [] for uid in ids}
        for rnd, event in enumerate([*playlist["pool"], "slice_01_turbo_sprint"], 1):
            label = f"P{slot} R{rnd}"
            states = grouped[slot, "state", rnd]
            phases = PHASES + (["LOBBY"] if rnd >= length else [])
            if [s["phase"] for s in states] != phases:
                errors.append(f"{label} phase sequence")
            active = [s for s in states if s["phase"] != "LOBBY"]
            gp = rnd <= length
            for state in active:
                if (set(state["roster"]) != {f"Player{x}" for x in slots} or state["event"] != event
                        or state["mode"] != ("GRAND_PRIX" if gp else "RANKED_TIMETRIAL")
                        or state.get("competition") != (1 if gp else length+1)
                        or (gp and (state.get("version") != playlist["version"] or state.get("index") != rnd
                                   or state.get("route") != playlist["pool"]))):
                    errors.append(f"{label} roster, mode or schedule")
                    break
            audited = {a["phase"] for a in grouped[slot, "audit", rnd]}
            if not {"ACTIVE", "JUDGING"}.issubset(audited) or (rnd >= length and "LOBBY" not in audited):
                errors.append(f"{label} missing UI evidence")
            if not gp:
                continue
            results = grouped[slot, "result", rnd]
            if len(results) != 1:
                errors.append(f"{label} expected one GP result")
                continue
            packet = results[0]
            if (packet.get("competition") != 1 or packet.get("status") != ("FINAL" if rnd == length else "OPEN")
                    or packet.get("nextEvent") != (playlist["pool"][rnd] if rnd < length else None)
                    or packet["index"] != rnd or packet["total"] != length):
                errors.append(f"{label} wrong GP metadata")
            scores = packet["results"]
            if len(scores) != players or {v["id"] for v in scores} != ids or any(v["coins"] for v in scores):
                errors.append(f"{label} missing entries or currency granted")
                continue
            higher = playlist["directions"][event] == "higher_is_better"
            finishers = sorted([v for v in scores if not v.get("dnf")], key=lambda v: v["score"], reverse=higher)
            awards = defaultdict(list)
            for pos, value in enumerate(finishers):
                awards[value["score"]].append(players - pos)
            for v in scores:
                uid = v["id"]
                pts = awards[v["score"]] if not v.get("dnf") else [0]
                history[uid].append(sum(pts) / len(pts))
                totals[uid] += history[uid][-1]
            rows = packet["rows"]
            if {r["id"] for r in rows} != {uid for uid in ids if totals[uid]}:
                errors.append(f"{label} unplaced or missing entrant")
            for r in rows:
                uid = r["id"]
                if (uid not in ids or r["points"] != totals[uid] or r["gained"] != history[uid][-1]
                        or r["place"] != 1 + sum(v > totals[uid] for v in totals.values())
                        or r.get("history") != history[uid]):
                    errors.append(f"{label} scoring mismatch for {uid}")
    return errors
