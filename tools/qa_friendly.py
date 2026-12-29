"""Friendly Cup oracle independent of the game's points calculator."""
from collections import defaultdict

EVENTS = ("slice_01_turbo_sprint", "ev01_aero_glider", "ev02_tower_breaker")
PHASES = ["COUNTDOWN", "GO_LAUNCH", "ACTIVE", "BRAKE_COAST", "JUDGING", "RESET"]


def validate(events, players, playlist=None):
    length = playlist["length"] if playlist else 3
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
        if len(grouped[slot, "done", length * 2]) != 1:
            errors.append(f"P{slot} missing final lobby")
    totals = {}
    personal_results = playlist and playlist.get("personalResults")
    if personal_results:
        for slot in active:
            received = grouped[slot, "rematch", length]
            if not received or any(e["total"] != len(active) or not 1 <= e["ready"] <= 2
                                   or (slot > 2 and e["accepted"]) for e in received):
                errors.append(f"P{slot} invalid rematch tally")
            if not any(e["ready"] == 2 and e["accepted"] == (slot <= 2) for e in received):
                errors.append(f"P{slot} missing final rematch acknowledgement")
    previous = []
    route = list(EVENTS)
    for r in range(1, length * 2 + 1):
        index = (r - 1) % length
        participants = active if r <= length else (1, 2)
        field = players if r <= length else 2
        expected = {ids[s] for s in participants}
        names = sorted(f"Player{s}" for s in (slots if r == 1 else participants))
        if index == 0:
            totals = dict.fromkeys(expected, 0)
            if playlist:
                states = grouped[1, "state", r]
                route = states[0].get("route") if states else None
                pool = playlist["pool"]
                if (not isinstance(route, list) or len(route) != length
                        or len(set(route)) != length or not set(route) <= set(pool)):
                    return errors + [f"R{r} invalid server playlist"]
                if playlist["selection"] == "FIXED" and route != pool[:length]:
                    errors.append("wrong fixed order")
                if previous and playlist["selection"] == "RANDOM" and playlist["avoidRecent"]:
                    fresh = min(length, len(set(pool) - set(previous)))
                    if set(route[:fresh]) & set(previous) or (length > 1 and route[0] == previous[0]):
                        errors.append("rematch priority ignored")
                previous = route
        ref = None
        for slot in active:
            states = grouped[slot, "state", r]
            phases = [e["phase"] for e in states]
            if phases != PHASES + (["LOBBY"] if index == length - 1 else []):
                errors.append(f"P{slot} R{r} phases {phases}")
            for state in states:
                if state["phase"] == "LOBBY":
                    continue
                if playlist and state.get("route") != route:
                    errors.append(f"P{slot} R{r} route changed")
                visible_names = names
                if players == 4 and r == 1 and state["phase"] in ("BRAKE_COAST", "JUDGING", "RESET"):
                    visible_names = names[:3]
                if (sorted(state["roster"]) != visible_names or state["event"] != route[index]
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
            if playlist and (result.get("total") != length or result.get("nextEvent") !=
                             (route[index + 1] if index + 1 < length else None)):
                errors.append(f"P{slot} R{r} wrong next event or count")
            if ref is None:
                ref = result
            if result["rows"] != ref["rows"] or result["results"] != ref["results"]:
                errors.append(f"P{slot} R{r} client results disagree")
        if ref is None:
            continue
        entries = ref["results"]
        if len(entries) != len(expected) or {e["id"] for e in entries} != expected:
            errors.append(f"R{r} missing or duplicate results")
        if playlist and route[index] in ("ev07_reflex_sniper", "ev08_hyper_hurdle"):
            if any(v.get("dnf") for v in entries):
                errors.append(f"R{r} timing fixture did not finish")
        scores = {}
        first_cup_coins = {}
        for v in entries:
            uid = v["id"]
            if v.get("dnf") or uid not in expected:
                if v["coins"] != 0:
                    errors.append(f"R{r} invalid payout {uid}")
            else:
                higher = (playlist["directions"][route[index]] == "higher_is_better"
                          if playlist else route[index] == EVENTS[1])
                scores[uid] = v["score"] * (1 if higher else -1)
                # Fresh Studio players share party bonuses and have no prior PB
                # on this route. Rematches can legitimately pay different PBs.
                if personal_results and r <= length:
                    paid = first_cup_coins.setdefault(v["score"], v["coins"])
                    if paid != v["coins"]:
                        errors.append(f"R{r} unequal first-cup payout for tied score {v['score']}")
        if r > length and route[index] == EVENTS[1] and ids[2] in scores:
            errors.append("idle glider scored")
        before = totals.copy()
        for uid, score in scores.items():
            better = sum(s > score for s in scores.values())
            tied = sum(s == score for s in scores.values())
            totals[uid] += field - better - (tied - 1) / 2
        target = {u: (p, p - before[u], 1 + sum(t > p for t in totals.values()))
                  for u, p in totals.items() if p}
        actual = {row["id"]: (row["points"], row["gained"], row["place"]) for row in ref["rows"]}
        if personal_results:
            ranks = {uid: 1 + sum(other > score for other in scores.values())
                     for uid, score in scores.items()}
            if any(row.get("eventPlace") != ranks.get(row["id"]) for row in ref["rows"]):
                errors.append(f"R{r} wrong event placement")
        if actual != target or len(actual) != len(ref["rows"]) or not scores:
            errors.append(f"R{r} standings {actual} expected {target}")
    return errors
