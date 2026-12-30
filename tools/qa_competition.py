"""Render the Lune results offline. All placements and scores come from the model."""
from html import escape
import json


EVENTS = {
    "slice_01_turbo_sprint": "달리기", "ev08_hyper_hurdle": "허들",
    "ev01_aero_glider": "글라이더", "ev07_reflex_sniper": "사격",
    "ev02_tower_breaker": "격파",
}
LABELS = {"DNF": "미완주", "OUT": "이탈", "DQ": "실격"}
VOID = {"VOID_FIELD": "남은 참가자 부족", "VOID_RESULTS": "득점한 참가자 부족"}
HEADER = """<!doctype html><html lang="ko"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Hyper Stride · 그랑프리 판정표</title>
<style>
*{box-sizing:border-box}body{margin:0 auto;max-width:940px;padding:4vw 16px;background:#0b1221;
color:#f3f7ff;font:16px/1.6 system-ui,sans-serif;font-variant-numeric:tabular-nums;word-break:keep-all}
header{font-weight:800;letter-spacing:2px;color:#83e6d0;font-size:13px}h1{font-size:clamp(24px,5vw,36px);margin:.3em 0}
nav,footer{display:flex;gap:6px;flex-wrap:wrap}a{padding:7px 12px;border:1px solid #425676;
border-radius:8px;text-decoration:none;color:#dae6ff;min-height:42px;display:inline-flex;align-items:center}
a:hover,a:focus-visible{border-color:white;background:#22476a}a[aria-current]{background:#94edd9;color:#07251e;
border-color:transparent;font-weight:750}section{display:none;scroll-margin-top:100px}
section:target,section:first-of-type{display:block}section:target~section{display:none}
main:has(section:target) section:not(:target){display:none}
article{margin:20px 0;background:#14213a;border:1px solid #253a5a;border-radius:16px;padding:clamp(10px,3vw,26px)}
h2{margin:0;font-size:22px}p{color:#c1d1ec;margin:8px 0 16px}strong{color:#94edd9}
table{width:100%;border-collapse:collapse;text-align:right;margin:16px 0}th,td{white-space:nowrap;padding:10px 6px;
border-bottom:1px solid #2a3c57}th{font-size:14px;color:#b4c7e3}th:first-child,td:first-child{text-align:left}
td:last-child{font-weight:800}tr.win{background:#193b40;color:#adffe6}
footer{justify-content:space-between}small{display:block;margin-top:20px;color:#9aafcf}
@media(max-width:560px){body{font-size:14px}th,td{font-size:12px;padding:10px 2px}a{padding:5px 8px}}
</style><body><header>HYPER STRIDE &nbsp; / &nbsp; GP 01</header><h1>그랑프리 판정표</h1><main>"""


def link(case, step, label, selected=False):
    active = ' aria-current="step"' if selected else ""
    return f'<a href="#c{case}r{step}"{active}>{escape(label)}</a>'


def row_html(row, unit, void):
    value = row["value"]
    if isinstance(value, str):
        value = LABELS[value]
    else:
        value = {"sec": f"{value:.2f}초", "m": f"{value:.1f}m", "pts": f"{value:g}점"}[unit]
    event = f'{row["eventPlace"]}위' if row.get("eventPlace") else "–"
    rank = f'{row["place"]}위' if row.get("place") and not void else "–"
    gain = f'+{row["gained"]:g}' if not void and row["value"] not in ("OUT", "DQ") else "–"
    total = f'{row["points"]:g}' if gain != "–" else "–"
    style = ' class="win"' if row["winner"] else ""
    return (f'<tr{style}><td>P{row["slot"]}</td><td>{value}</td><td>{event}</td>'
            f'<td>{gain}</td><td>{total}</td><td>{rank}</td></tr>')


def render(folder):
    data = json.loads((folder / "competition.json").read_text(encoding="utf8"))
    html = [HEADER]
    for i, case in enumerate(data, 1):
        frames = case["frames"]
        for j, frame in enumerate(frames, 1):
            status = frame["status"]
            void = status in VOID
            rows = sorted(frame["rows"], key=lambda r: (r.get("place", 99) if not void else 99, r["slot"]))
            if void:
                result = "대회 무효 · " + VOID[status]
            elif status == "FINAL":
                winners = [f'P{r["slot"]}' for r in rows if r["winner"]]
                result = ("공동 우승 " if len(winners) > 1 else "우승 ") + " · ".join(winners)
            else:
                result = "다음 종목 · " + EVENTS[frames[j]["event"]]
            html.append(f'<section id="c{i}r{j}"><nav aria-label="시나리오">')
            html.extend(link(k, 1, f'{k:02d} {s["title"]}', k == i) for k, s in enumerate(data, 1))
            html.append(f'</nav><article><h2>{escape(case["title"])}</h2><p>{escape(case["note"])}</p>')
            html.append('<nav aria-label="종목">')
            html.extend(link(i, k, f'{k} {EVENTS[f["event"]]}', k == j) for k, f in enumerate(frames, 1))
            html.append('</nav><table><thead><tr><th>선수</th><th>기록</th><th>종목</th>'
                        '<th>획득</th><th>누적</th><th>종합</th></tr></thead><tbody>')
            html.extend(row_html(row, frame["unit"], void) for row in rows)
            html.append(f'</tbody></table><footer><strong>{result}</strong>')
            if j < len(frames):
                html.append(link(i, j + 1, "다음 결과 →"))
            html.append('</footer></article></section>')
    html.append('</main><small>로컬 설계 시뮬레이션 · 위의 종목을 눌러 결과를 비교하세요. '
                '출발 인원 기준 배점, 동점은 평균, 미완주는 0점입니다. 이탈·실격은 종합 순위에서 제외합니다. '
                '실제 경기나 영구 보상에 반영되지 않습니다.</small></body></html>')
    path = folder / "competition.html"
    path.write_text("\n".join(html), encoding="utf8")
    return path
