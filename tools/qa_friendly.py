"""Friendly Cup oracle independent of the game's points calculator."""
from collections import defaultdict

EVENTS = ("slice_01_turbo_sprint", "ev01_aero_glider", "ev02_tower_breaker")
PHASES = ["COUNTDOWN", "GO_LAUNCH", "ACTIVE", "BRAKE_COAST", "JUDGING", "RESET"]


def validate(events, players):
    errors = []
    grouped = defaultdict(list)
    for event in events:
        grouped[event.get("slot"), event["kind"], event.get("round")].append(event)
    slots = range(1, players + 1)
    active = range(1, min(3, players) + 1)
    ids = {}
    for slot in slots:
        starts = grouped[slot, "start", 0]
        if len(starts) != 1:
            errors.append(f"P{slot} missing or repeated start")
            continue
        ids[slot] = starts[0]["id"]
        if not grouped[slot, "audit", 0]:
            errors.append(f"P{slot} missing initial audit")
    if len(set(ids.values())) != players:
        return errors + ["need one unique ID per client"]
    if not any(e["members"] == players for e in grouped[1, "party", 0]):
        errors.append("party was not full")
    if players == 4 and not grouped[4, "depart", 1]:
        errors.append("missing planned departure")
    for slot in active:
        if len(grouped[slot, "done", 6]) != 1:
            errors.append(f"P{slot} missing final lobby")
    totals = {}
    for r in range(1, 7):
        index = (r - 1) % 3
        participants = active if r <= 3 else (1, 2)
        field = players if r <= 3 else 2
        expected = {ids[s] for s in participants}
        names = sorted(f"Player{s}" for s in (slots if r == 1 else participants))
        if index == 0:
            totals = dict.fromkeys(expected, 0)
        ref = None
        for slot in active:
            states = grouped[slot, "state", r]
            phases = [e["phase"] for e in states]
            if phases != PHASES + (["LOBBY"] if index == 2 else []):
                errors.append(f"P{slot} R{r} phases {phases}")
            for state in states:
                if state["phase"] == "LOBBY":
                    continue
                visible_names = names
                if players == 4 and r == 1 and state["phase"] in ("BRAKE_COAST", "JUDGING", "RESET"):
                    visible_names = names[:3]
                if (sorted(state["roster"]) != visible_names or state["event"] != EVENTS[index]
                        or state.get("index") != index + 1 or state["mode"] != "FRIENDLY_SERIES"):
                    errors.append(f"P{slot} R{r} wrong roster, event or mode")
                    break
            audits = {e["phase"] for e in grouped[slot, "audit", r]}
            if not {"ACTIVE", "JUDGING"} <= audits:
                errors.append(f"P{slot} R{r} missing UI sample")
            results = grouped[slot, "result", r]
            if len(results) != 1:
                errors.append(f"P{slot} R{r} expected one verdict")
                continue
            result = results[0]
            if result["phase"] != "JUDGING" or result["index"] != index + 1:
                errors.append(f"P{slot} R{r} wrong verdict phase")
            if ref is None:
                ref = result
            if result["rows"] != ref["rows"] or result["results"] != ref["results"]:
                errors.append(f"P{slot} R{r} client results disagree")
        if ref is None:
            continue
        entries = ref["results"]
        if len(entries) != len(expected) or {e["id"] for e in entries} != expected:
            errors.append(f"R{r} missing or duplicate results")
        scores = {}
        for v in entries:
            uid = v["id"]
            if v.get("dnf") or uid not in expected:
                if v["coins"] != 0:
                    errors.append(f"R{r} invalid payout {uid}")
            else:
                scores[uid] = v["score"] * (1 if index == 1 else -1)
        if r == 5 and ids[2] in scores:
            errors.append("idle glider scored")
        before = totals.copy()
        for uid, score in scores.items():
            better = sum(s > score for s in scores.values())
            tied = sum(s == score for s in scores.values())
            totals[uid] += field - better - (tied - 1) / 2
        target = {u: (p, p - before[u], 1 + sum(t > p for t in totals.values()))
                  for u, p in totals.items() if p}
        actual = {row["id"]: (row["points"], row["gained"], row["place"]) for row in ref["rows"]}
        if actual != target or len(actual) != len(ref["rows"]) or not scores:
            errors.append(f"R{r} standings {actual} expected {target}")
    return errors
