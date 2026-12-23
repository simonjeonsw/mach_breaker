#!/usr/bin/env python3
"""
Mach Breakers — Clean-Room Analysis & Blueprint Bundle Exporter
프로젝트의 핵심 문서, 설정, 추출된 Game DNA, 검증 로그를
웹 AI 분석/평가용 단일 통합 .txt 파일로 번들링합니다.

Usage:
    python scripts/export_review_bundle.py
    python scripts/export_review_bundle.py --out dist/custom_bundle.txt --include-telemetry
"""
import argparse
from datetime import datetime
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

# 웹 AI 평가 시 기준이 되는 Tier 1 표준 문서 + 이번 작업의 모든 Tier 2/3 산출물
CORE_FILES = [
    ("PROJECT_MANIFEST", "PROJECT_MANIFEST.json"),
    ("RUNTIME_PROFILE_CONFIG", "configs/profiles/mach_breakers_v1.json"),
    ("DNA_BLUEPRINT_JSON", "docs/10_project_blueprints/02_REFERENCE_GAME_DNA.json"),
    ("MECHANICS_SPEC_MD", "docs/10_project_blueprints/02_REFERENCE_MECHANICS_SPEC.md"),
    ("GDD_AND_ECONOMY_MD", "docs/10_project_blueprints/01_GDD_AND_ECONOMY.md"),
    ("STYLE_BIBLE_MD", "docs/10_project_blueprints/03_STYLE_BIBLE_AND_ASSET_CONTRACT.md"),
    ("ASSET_HANDOFF_JSON", "docs/10_project_blueprints/06_ASSET_HANDOFF.json"),
    ("HANDOFF_STATE_MD", "docs/20_live_ops_state/01_HANDOFF_STATE.md"),
    ("QA_VERIFICATION_LOG_MD", "docs/20_live_ops_state/02_QA_VERIFICATION_LOG.md"),
    ("SOURCE_MAP_INDEX_JSON", "docs/20_live_ops_state/04_SOURCE_MAP_INDEX.json"),
]

# 웹 AI가 프로젝트 거버넌스/평가 기준을 함께 참고할 수 있도록 Tier 1 규칙 포함
GOVERNANCE_FILES = [
    ("GOVERNANCE_AND_GATES", "docs/00_universal/01_AGENT_GOVERNANCE_AND_GATES.md"),
    ("DISSECTION_PLAYBOOK", "docs/00_universal/05_REFERENCE_GAME_DISSECTION_PLAYBOOK.md"),
]

# 선택적: ROM에서 추출한 수치 근거 데이터 (바이너리 제외, 순수 JSON 수치 테이블만)
TELEMETRY_EVIDENCE_FILES = [
    ("EVIDENCE_CURVE_FIT_EV00", "research_sandbox/fitted_ev00_decay.json"),
    ("EVIDENCE_CURVE_FIT_DEFAULT", "research_sandbox/fitted_default_decay.json"),
    ("EVIDENCE_EV00_BENCHMARKS", "research_sandbox/decompiled_temp/ev00_benchmarks.json"),
    ("EVIDENCE_EVENT_SIGNATURES", "research_sandbox/decompiled_temp/event_signatures.json"),
    ("EVIDENCE_QUALIFYING_MATRIX_416", "research_sandbox/decompiled_temp/qualifying_matrix.json"),
    ("EVIDENCE_HARDWARE_SUMMARY", "research_sandbox/decompiled_temp/hardware_rom_summary.json"),
]

EVALUATION_PROMPT_HEADER = """\
================================================================================
MACH BREAKERS — CLEAN-ROOM ROM DISSECTION & ROBLOX BLUEPRINT REVIEW BUNDLE
================================================================================
Generated At : {timestamp}
Repository   : {repo_root}
Bundle Mode  : {mode}

[웹 AI 분석/평가 가이드]
이 통합 파일에는 다음 내용이 포함되어 있습니다:
1. Namco NB-2 (machbrkrj) 68EC020 ROM 역분석으로 추출한 클린룸 Game DNA 및 수식
2. Roblox 프로젝트 매니페스트, GDD/경제, 스타일 바이블, 3D/애니메이션 에셋 규격서
3. 프로젝트 런타임 설정(mach_breakers_v1.json) 및 QA 검증 로그(G-RESEARCH / Doctor)
4. (옵션 포함 시) 13종목 416개 예선 기준치, 커브 피팅 결과, 시뮬레이션 벤치마크

[평가 요청 포인트]
- Clean-Room 원칙 준수 여부 (원본 코드/에셋 복사 없이 추상 수식/규칙만 추출했는지)
- 68EC020 수식의 delta-time(dt) 정규화 및 Roblox 멀티플레이어 변환 타당성
- GDD, Asset Handoff, Config 간의 수치 일관성(SSOT) 및 누락/리스크 점검
================================================================================
"""


def build_bundle(
    out_path: Path,
    include_governance: bool = True,
    include_telemetry: bool = True,
) -> dict:
    groups = list(CORE_FILES)
    if include_governance:
        groups.extend(GOVERNANCE_FILES)
    if include_telemetry:
        groups.extend(TELEMETRY_EVIDENCE_FILES)

    included = []
    missing = []

    sections = [
        EVALUATION_PROMPT_HEADER.format(
            timestamp=datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
            repo_root=str(REPO_ROOT),
            mode=f"core + gov={include_governance} + telemetry={include_telemetry}",
        )
    ]

    # 목차 생성
    toc_lines = ["\n[TABLE OF CONTENTS]"]
    for idx, (tag, rel_path) in enumerate(groups, start=1):
        full_path = REPO_ROOT / rel_path
        status = "OK" if full_path.is_file() else "MISSING"
        size_kb = f"{full_path.stat().st_size / 1024:.1f} KB" if status == "OK" else "-"
        toc_lines.append(f"  {idx:02d}. [{tag}] {rel_path} ({status}, {size_kb})")
    toc_lines.append("=" * 80 + "\n")
    sections.append("\n".join(toc_lines))

    for idx, (tag, rel_path) in enumerate(groups, start=1):
        full_path = REPO_ROOT / rel_path
        if not full_path.is_file():
            missing.append(rel_path)
            continue

        content = full_path.read_text(encoding="utf-8", errors="replace").rstrip()
        header = (
            f"\n{'#' * 80}\n"
            f"# FILE {idx:02d}: [{tag}] {rel_path}\n"
            f"{'#' * 80}\n"
        )
        sections.append(header + content + "\n")
        included.append((rel_path, len(content)))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    final_text = "\n".join(sections)
    out_path.write_text(final_text, encoding="utf-8")

    return {
        "out_path": out_path,
        "included_count": len(included),
        "missing": missing,
        "total_bytes": out_path.stat().st_size,
        "total_lines": final_text.count("\n") + 1,
    }


def main():
    parser = argparse.ArgumentParser(
        description="Export Mach Breakers project docs & extracted ROM data into one .txt bundle."
    )
    parser.add_argument(
        "--out",
        default="dist/mach_breakers_review_bundle.txt",
        help="Output .txt bundle path (relative to repo root or absolute)",
    )
    parser.add_argument(
        "--no-governance",
        action="store_true",
        help="Exclude Tier 1 governance/playbook reference docs",
    )
    parser.add_argument(
        "--no-telemetry",
        action="store_true",
        help="Exclude research_sandbox JSON telemetry evidence files",
    )
    args = parser.parse_args()

    out_path = Path(args.out)
    if not out_path.is_absolute():
        out_path = REPO_ROOT / out_path

    stats = build_bundle(
        out_path=out_path,
        include_governance=not args.no_governance,
        include_telemetry=not args.no_telemetry,
    )

    print(f"[OK] Bundle created: {stats['out_path']}")
    print(f"     Included files : {stats['included_count']}")
    print(f"     Total size     : {stats['total_bytes']:,} bytes ({stats['total_bytes'] / 1024:.1f} KB)")
    print(f"     Total lines    : {stats['total_lines']:,}")
    if stats["missing"]:
        print(f"     Missing files  : {stats['missing']}")


if __name__ == "__main__":
    main()
