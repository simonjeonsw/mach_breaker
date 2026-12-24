#!/usr/bin/env python3
"""
Universal Parameterized Audit Bundler (Standard Library Only)
Packages authored source code, configs, tests, and SSOT blueprints into Brain-readable
review bundles with line numbers, Table of Contents, optional role-based grouping,
size-capped multi-part splitting, and strict clean-room/secret firewall.
"""

from __future__ import annotations

import argparse
import datetime
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

EXCLUDED_DIRS = {
    ".git",
    "Packages",
    "ServerPackages",
    "dist",
    "data",
    "research_sandbox",
    "node_modules",
    ".vscode",
    "__pycache__",
}

EXCLUDED_FILENAMES = {
    ".gitkeep",
    ".luaurc",
    "sourcemap.json",
    "wally.lock",
}

EXCLUDED_EXTENSIONS = {
    ".rbxl",
    ".rbxlx",
    ".rbxm",
    ".rbxmx",
    ".png",
    ".jpg",
    ".jpeg",
    ".webp",
    ".glb",
    ".gltf",
    ".fbx",
    ".blend",
    ".wav",
    ".ogg",
    ".mp3",
    ".zip",
    ".bin",
    ".exe",
    ".dll",
}

CODE_ROOT_FILES = [
    "PROJECT_MANIFEST.json",
    "default.project.json",
    "wally.toml",
    "rokit.toml",
    "selene.toml",
    "stylua.toml",
    "configs/stage-mcp-profiles.json",
]

CODE_RECURSIVE_DIRS = [
    "src",
    "tests",
    "tools",
    ".github/workflows",
]

DOCS_RECURSIVE_DIRS = [
    "docs/10_project_blueprints",
    "docs/20_live_ops_state",
]

VALID_GROUPS = ("all", "client", "server", "shared", "tests_tools_cfg")

# Built dynamically so this bundler never false-positives on its own source file
SECRET_PATTERNS: List[Tuple[str, re.Pattern[str]]] = [
    ("OPENAI_OR_SECRET_KEY", re.compile(r"\b" + "sk" + r"-[A-Za-z0-9]{16,}\b")),
    ("AWS_ACCESS_KEY", re.compile(r"\b" + "AK" + r"IA[0-9A-Z]{16}\b")),
    ("ROBLOX_API_KEY_ASSIGN", re.compile("ROBLOX_API_" + r"KEY\s*=\s*['\"]?[A-Za-z0-9_\-]{12,}")),
    ("PRIVATE_KEY_BLOCK", re.compile("-----BEGIN " + r"(?:RSA |EC |OPENSSH )?PRIVATE KEY-----")),
    ("GITHUB_PAT", re.compile(r"\b" + "ghp" + r"_[A-Za-z0-9]{20,}\b")),
]

IncludedItem = Tuple[str, str, int, int]  # (rel_posix, content, line_count, raw_size)


def parse_bool(value: str) -> bool:
    lowered = value.strip().lower()
    if lowered in {"1", "true", "yes", "y", "on"}:
        return True
    if lowered in {"0", "false", "no", "n", "off"}:
        return False
    raise argparse.ArgumentTypeError(f"Expected boolean value, got: {value!r}")


def is_template_file(rel_posix: str) -> bool:
    name = Path(rel_posix).name.lower()
    return ".template." in name or name.endswith(".template")


def is_excluded(rel_path: Path, include_templates: bool) -> bool:
    parts = rel_path.parts
    for part in parts[:-1]:
        if part in EXCLUDED_DIRS:
            return True
    name = rel_path.name
    if name in EXCLUDED_FILENAMES or name.startswith(".env"):
        return True
    suffix = rel_path.suffix.lower()
    if suffix in EXCLUDED_EXTENSIONS:
        return True
    # Catch compound extensions like .rbxl.lock or .rbxlx
    for ext in EXCLUDED_EXTENSIONS:
        if name.lower().endswith(ext):
            return True
    if not include_templates and is_template_file(rel_path.as_posix()):
        return True
    return False


def classify_code_group(rel_posix: str) -> str:
    """Universal disjoint partition for Roblox project source layout."""
    if rel_posix.startswith("src/client/"):
        return "client"
    if rel_posix.startswith("src/server/"):
        return "server"
    if rel_posix.startswith("src/shared/"):
        return "shared"
    return "tests_tools_cfg"


def collect_code_files(root: Path, include_templates: bool) -> List[Path]:
    found: Dict[str, Path] = {}

    for rel in CODE_ROOT_FILES:
        p = root / rel
        if p.is_file():
            rp = p.relative_to(root)
            if not is_excluded(rp, include_templates):
                found[rp.as_posix()] = p

    profiles_dir = root / "configs" / "profiles"
    if profiles_dir.is_dir():
        for p in sorted(profiles_dir.glob("*.json")):
            if p.is_file():
                rp = p.relative_to(root)
                if not is_excluded(rp, include_templates):
                    found[rp.as_posix()] = p

    for rel_dir in CODE_RECURSIVE_DIRS:
        base = root / rel_dir
        if not base.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(d for d in dirnames if d not in EXCLUDED_DIRS)
            for fname in sorted(filenames):
                full = Path(dirpath) / fname
                rp = full.relative_to(root)
                if not is_excluded(rp, include_templates):
                    found[rp.as_posix()] = full

    return [found[k] for k in sorted(found.keys())]


def collect_docs_files(root: Path, include_templates: bool) -> List[Path]:
    found: Dict[str, Path] = {}
    for rel_dir in DOCS_RECURSIVE_DIRS:
        base = root / rel_dir
        if not base.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(d for d in dirnames if d not in EXCLUDED_DIRS)
            for fname in sorted(filenames):
                full = Path(dirpath) / fname
                rp = full.relative_to(root)
                if not is_excluded(rp, include_templates):
                    found[rp.as_posix()] = full
    return [found[k] for k in sorted(found.keys())]


def read_manifest_meta(root: Path) -> Tuple[str, str]:
    manifest_path = root / "PROJECT_MANIFEST.json"
    if not manifest_path.is_file():
        return root.name, root.name
    try:
        data = json.loads(manifest_path.read_text(encoding="utf-8"))
        proj = data.get("project", {})
        slug = proj.get("slug") or proj.get("projectSlug") or root.name
        display = proj.get("displayName") or slug
        return str(slug), str(display)
    except Exception:
        return root.name, root.name


def run_git(root: Path, args: Sequence[str]) -> Tuple[int, str]:
    try:
        proc = subprocess.run(
            ["git", *args],
            cwd=str(root),
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=False,
        )
        return proc.returncode, proc.stdout.strip()
    except Exception:
        return 1, ""


def get_git_metadata(root: Path) -> Tuple[str, str, bool]:
    rc_hash, head_hash = run_git(root, ["rev-parse", "--short", "HEAD"])
    rc_branch, branch = run_git(root, ["rev-parse", "--abbrev-ref", "HEAD"])
    rc_status, status_out = run_git(root, ["status", "--porcelain"])
    return (
        head_hash if rc_hash == 0 and head_hash else "UNKNOWN",
        branch if rc_branch == 0 and branch else "UNKNOWN",
        bool(status_out) if rc_status == 0 else False,
    )


def scan_for_secrets(rel_posix: str, content: str) -> List[str]:
    hits: List[str] = []
    for line_no, line in enumerate(content.splitlines(), start=1):
        for label, pattern in SECRET_PATTERNS:
            if pattern.search(line):
                hits.append(f"{rel_posix}:{line_no} [{label}]")
    return hits


def format_with_line_numbers(content: str, enabled: bool) -> str:
    if not enabled:
        return content
    lines = content.splitlines()
    if not lines:
        return ""
    width = max(4, len(str(len(lines))))
    return "\n".join(f"{idx:0{width}d} | {line}" for idx, line in enumerate(lines, start=1))


def render_bundle_document(
    *,
    display_name: str,
    slug: str,
    now_iso: str,
    head_hash: str,
    branch: str,
    is_dirty: bool,
    mode: str,
    group: str,
    max_file_kb: int,
    line_numbers: bool,
    items: Sequence[IncludedItem],
    skipped_oversized: Sequence[Tuple[str, int]],
    part_index: Optional[int] = None,
    total_parts: Optional[int] = None,
) -> Tuple[str, int, int]:
    total_files = len(items)
    total_lines = sum(item[2] for item in items)
    total_raw_bytes = sum(item[3] for item in items)

    toc_header = (
        f"[TABLE OF CONTENTS — PART {part_index}/{total_parts}]"
        if part_index is not None and total_parts is not None
        else "[TABLE OF CONTENTS]"
    )
    toc_lines: List[str] = [toc_header]
    for idx, (rel_posix, _content, line_count, raw_size) in enumerate(items, start=1):
        toc_lines.append(
            f"{idx:02d}. {rel_posix} (lines={line_count}, bytes={raw_size}, {raw_size / 1024.0:.2f} KB)"
        )
    if skipped_oversized and (part_index is None or part_index == 1):
        toc_lines.append("")
        toc_lines.append(f"[SKIPPED OVERSIZED FILES (> {max_file_kb} KB)]")
        for rel_posix, raw_size in skipped_oversized:
            toc_lines.append(f"  - {rel_posix} ({raw_size / 1024.0:.2f} KB)")

    sections: List[str] = []
    for idx, (rel_posix, content, line_count, raw_size) in enumerate(items, start=1):
        banner = f"==== FILE {idx:02d}: {rel_posix} (lines={line_count}, bytes={raw_size}) ===="
        formatted = format_with_line_numbers(content, line_numbers)
        sections.append(f"{banner}\n{formatted}\n")

    header_lines = [
        "================================================================================",
        f"AUDIT REVIEW BUNDLE — {display_name} ({slug})",
        "================================================================================",
        f"GeneratedAt     : {now_iso}",
        f"ProjectSlug     : {slug}",
        f"DisplayName     : {display_name}",
        f"GitHead         : {head_hash} (branch={branch}, dirty={str(is_dirty).lower()})",
        f"Mode            : {mode}",
        f"Group           : {group}",
    ]
    if part_index is not None and total_parts is not None:
        header_lines.append(f"Part            : {part_index}/{total_parts}")
    header_lines.extend(
        [
            f"TotalFiles      : {total_files}",
            f"SkippedOversized: {len(skipped_oversized)} (limit={max_file_kb} KB)",
            f"TotalLines      : {total_lines}",
            f"SourceBytes     : {total_raw_bytes} ({total_raw_bytes / 1024.0:.2f} KB)",
            f"LineNumbers     : {str(line_numbers).lower()}",
            "SecretScan      : CLEAN",
            "================================================================================",
            "",
        ]
    )

    full_output = (
        "\n".join(header_lines)
        + "\n".join(toc_lines)
        + "\n\n"
        + "\n".join(sections)
    )
    return full_output, total_files, total_lines


def partition_items_by_kb(
    items: Sequence[IncludedItem],
    max_part_kb: int,
    line_numbers: bool,
) -> List[List[IncludedItem]]:
    if not items:
        return [[]]
    max_part_bytes = max(1, max_part_kb) * 1024
    # Reserve small overhead budget for per-part header & TOC
    header_overhead_bytes = 2048
    parts: List[List[IncludedItem]] = []
    current: List[IncludedItem] = []
    current_bytes = header_overhead_bytes

    for item in items:
        rel_posix, content, line_count, raw_size = item
        formatted = format_with_line_numbers(content, line_numbers)
        banner = f"==== FILE 00: {rel_posix} (lines={line_count}, bytes={raw_size}) ====\n"
        toc_est = len(rel_posix.encode("utf-8")) + 48
        section_bytes = len((banner + formatted + "\n").encode("utf-8")) + toc_est

        if current and (current_bytes + section_bytes) > max_part_bytes:
            parts.append(current)
            current = [item]
            current_bytes = header_overhead_bytes + section_bytes
        else:
            current.append(item)
            current_bytes += section_bytes

    if current:
        parts.append(current)
    return parts


def build_diff_bundle(
    root: Path,
    base_ref: str,
    include_templates: bool,
    line_numbers: bool,
    group: str,
) -> Tuple[str, int, int, List[str]]:
    code_files = collect_code_files(root, include_templates)
    if group != "all":
        code_files = [
            p for p in code_files if classify_code_group(p.relative_to(root).as_posix()) == group
        ]
        authored_set = set(code_files)
    else:
        authored_set = set(code_files) | set(collect_docs_files(root, include_templates))

    authored_paths = [
        p.relative_to(root).as_posix()
        for p in sorted(authored_set, key=lambda x: x.as_posix())
    ]
    if not authored_paths:
        return "(no authored files found)", 0, 0, []

    rc_stat, stat_out = run_git(root, ["diff", "--stat", base_ref, "--", *authored_paths])
    rc_diff, diff_out = run_git(root, ["diff", base_ref, "--", *authored_paths])
    if rc_stat != 0 or rc_diff != 0:
        raise RuntimeError(f"git diff failed against base ref {base_ref!r}")

    secret_hits = scan_for_secrets(f"git-diff({base_ref})", diff_out)
    body = (
        f"==== GIT DIFF STAT (base={base_ref}) ====\n"
        f"{stat_out or '(no diff)'}\n\n"
        f"==== UNIFIED DIFF (base={base_ref}) ====\n"
        f"{format_with_line_numbers(diff_out, line_numbers)}\n"
    )
    return body, len(authored_paths), len(diff_out.splitlines()), secret_hits


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Universal Parameterized Audit Review Bundler (Clean-Room & Secret Guarded)"
    )
    parser.add_argument("--root", default=".", help="Repository root directory (default: .)")
    parser.add_argument(
        "--mode",
        choices=["code", "docs", "full", "diff"],
        default="code",
        help="Bundle scope mode (default: code)",
    )
    parser.add_argument(
        "--group",
        choices=list(VALID_GROUPS),
        default="all",
        help="Role-based code subset filter (default: all)",
    )
    parser.add_argument(
        "--base-ref",
        default="HEAD~1",
        help="Git base ref when --mode diff (default: HEAD~1)",
    )
    parser.add_argument(
        "--out",
        required=True,
        help="Output .txt bundle path (e.g., dist/audit_bundle_code.txt)",
    )
    parser.add_argument(
        "--line-numbers",
        type=parse_bool,
        default=True,
        help="Prefix lines with 0001 | format (default: true)",
    )
    parser.add_argument(
        "--max-file-kb",
        type=int,
        default=256,
        help="Skip files larger than this size in KB with manifest note (default: 256)",
    )
    parser.add_argument(
        "--max-part-kb",
        type=int,
        default=None,
        help="Optional split threshold in KB; emits <stem>_part1.txt, <stem>_part2.txt, ...",
    )
    parser.add_argument(
        "--include-templates",
        action="store_true",
        help="Include *.template.* files (default: excluded)",
    )
    args = parser.parse_args()

    if args.max_part_kb is not None and args.max_part_kb <= 0:
        parser.error("--max-part-kb must be a positive integer")

    root = Path(args.root).resolve()
    out_path = Path(args.out)
    if not out_path.is_absolute():
        out_path = root / out_path

    slug, display_name = read_manifest_meta(root)
    head_hash, branch, is_dirty = get_git_metadata(root)
    now_iso = datetime.datetime.now(datetime.timezone.utc).astimezone().isoformat(timespec="seconds")

    if args.mode == "diff":
        diff_body, scoped_count, diff_lines, secret_hits = build_diff_bundle(
            root, args.base_ref, args.include_templates, args.line_numbers, args.group
        )
        if secret_hits:
            print("SECRET_SCAN=FAILED", file=sys.stderr)
            for hit in secret_hits:
                print(f"  [SECRET] {hit}", file=sys.stderr)
            return 2

        header = "\n".join(
            [
                "================================================================================",
                f"AUDIT REVIEW BUNDLE — {display_name} ({slug})",
                "================================================================================",
                f"GeneratedAt     : {now_iso}",
                f"ProjectSlug     : {slug}",
                f"GitHead         : {head_hash} (branch={branch}, dirty={str(is_dirty).lower()})",
                f"Mode            : diff (base={args.base_ref})",
                f"Group           : {args.group}",
                f"ScopedFiles     : {scoped_count}",
                f"DiffLines       : {diff_lines}",
                "SecretScan      : CLEAN",
                "================================================================================",
                "",
            ]
        )
        full_text = header + diff_body
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(full_text, encoding="utf-8", newline="\n")
        total_kb = out_path.stat().st_size / 1024.0
        print(
            f"[OK] Wrote {out_path} | mode=diff | group={args.group} | scoped={scoped_count} | "
            f"lines={diff_lines} | size={total_kb:.2f} KB | SECRET_SCAN=CLEAN"
        )
        return 0

    if args.mode == "code":
        target_files = collect_code_files(root, args.include_templates)
    elif args.mode == "docs":
        target_files = collect_docs_files(root, args.include_templates)
    else:
        combined: Dict[str, Path] = {}
        for p in collect_code_files(root, args.include_templates) + collect_docs_files(
            root, args.include_templates
        ):
            combined[p.relative_to(root).as_posix()] = p
        target_files = [combined[k] for k in sorted(combined.keys())]

    if args.group != "all" and args.mode in {"code", "full"}:
        target_files = [
            p
            for p in target_files
            if classify_code_group(p.relative_to(root).as_posix()) == args.group
        ]

    max_bytes = args.max_file_kb * 1024
    included: List[IncludedItem] = []
    skipped_oversized: List[Tuple[str, int]] = []
    all_secret_hits: List[str] = []

    for full_path in target_files:
        rel_posix = full_path.relative_to(root).as_posix()
        raw_size = full_path.stat().st_size
        if raw_size > max_bytes:
            skipped_oversized.append((rel_posix, raw_size))
            continue
        try:
            content = full_path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            content = full_path.read_text(encoding="utf-8", errors="replace")

        hits = scan_for_secrets(rel_posix, content)
        if hits:
            all_secret_hits.extend(hits)

        line_count = len(content.splitlines())
        included.append((rel_posix, content, line_count, raw_size))

    if all_secret_hits:
        print("SECRET_SCAN=FAILED — aborting bundle generation!", file=sys.stderr)
        for hit in all_secret_hits:
            print(f"  [SECRET] {hit}", file=sys.stderr)
        return 2

    out_path.parent.mkdir(parents=True, exist_ok=True)

    if args.max_part_kb is not None:
        parts = partition_items_by_kb(included, args.max_part_kb, args.line_numbers)
        total_parts = len(parts)
        suffix = out_path.suffix or ".txt"
        for idx, part_items in enumerate(parts, start=1):
            part_path = out_path.with_name(f"{out_path.stem}_part{idx}{suffix}")
            part_text, part_files, part_lines = render_bundle_document(
                display_name=display_name,
                slug=slug,
                now_iso=now_iso,
                head_hash=head_hash,
                branch=branch,
                is_dirty=is_dirty,
                mode=args.mode,
                group=args.group,
                max_file_kb=args.max_file_kb,
                line_numbers=args.line_numbers,
                items=part_items,
                skipped_oversized=skipped_oversized,
                part_index=idx,
                total_parts=total_parts,
            )
            part_path.write_text(part_text, encoding="utf-8", newline="\n")
            written_kb = part_path.stat().st_size / 1024.0
            print(
                f"[OK] Wrote {part_path} | mode={args.mode} | group={args.group} | "
                f"part={idx}/{total_parts} | files={part_files} | skipped={len(skipped_oversized)} | "
                f"lines={part_lines} | size={written_kb:.2f} KB | SECRET_SCAN=CLEAN"
            )
        return 0

    full_output, total_files, total_lines = render_bundle_document(
        display_name=display_name,
        slug=slug,
        now_iso=now_iso,
        head_hash=head_hash,
        branch=branch,
        is_dirty=is_dirty,
        mode=args.mode,
        group=args.group,
        max_file_kb=args.max_file_kb,
        line_numbers=args.line_numbers,
        items=included,
        skipped_oversized=skipped_oversized,
    )
    out_path.write_text(full_output, encoding="utf-8", newline="\n")
    written_kb = out_path.stat().st_size / 1024.0

    print(
        f"[OK] Wrote {out_path} | mode={args.mode} | group={args.group} | files={total_files} | "
        f"skipped={len(skipped_oversized)} | lines={total_lines} | "
        f"size={written_kb:.2f} KB | SECRET_SCAN=CLEAN"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
