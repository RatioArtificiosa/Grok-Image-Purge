#!/usr/bin/env python3
"""Archive old Grok session images to a sidecar folder and strip data:image blobs.

Moves files from each session's assets/ and images/ folders, extracts base64
image payloads from chat_history.jsonl (and optionally updates.jsonl), and
leaves a plain-text pointer so you can open the picture later.

Live sessions listed in ~/.grok/active_sessions.json are skipped by default.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

GROK_HOME = Path(os.environ.get("GROK_HOME", Path.home() / ".grok"))
SESSIONS = GROK_HOME / "sessions"
SIDECAR = GROK_HOME / "image-sidecar"
ACTIVE = GROK_HOME / "active_sessions.json"
INDEX_NAME = "INDEX.csv"

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp"}
DATA_URL_RE = re.compile(
    r"^data:image/(png|jpeg|jpg|webp|gif|bmp);base64,(.+)$",
    re.IGNORECASE | re.DOTALL,
)
FILENAME_RE = re.compile(
    r"image-[0-9a-fA-F-]{8,}\.(?:png|jpg|jpeg|webp|gif|bmp)",
    re.IGNORECASE,
)


def _pid_is_running(pid: int) -> bool:
    if pid <= 0:
        return False
    if os.name == "nt":
        import subprocess

        r = subprocess.run(
            ["tasklist", "/FI", f"PID eq {pid}", "/NH"],
            capture_output=True,
            text=True,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
        out = ((r.stdout or "") + (r.stderr or "")).lower()
        # Require grok.exe and the pid as its own token (avoid 9748 matching 19748).
        return "grok.exe" in out and re.search(rf"(^|[\s,]){pid}([\s,]|$)", out) is not None
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def load_live_ids() -> set[str]:
    if not ACTIVE.is_file():
        return set()
    try:
        data = json.loads(ACTIVE.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return set()
    ids = set()
    if isinstance(data, list):
        for row in data:
            if not isinstance(row, dict) or not row.get("session_id"):
                continue
            try:
                pid = int(row.get("pid") or 0)
            except (TypeError, ValueError):
                pid = 0
            # Stale rows stay in active_sessions.json after you close a window.
            if pid and _pid_is_running(pid):
                ids.add(str(row["session_id"]))
    return ids


def load_active_rows() -> list[dict]:
    if not ACTIVE.is_file():
        return []
    try:
        data = json.loads(ACTIVE.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return []
    return [row for row in data if isinstance(row, dict)] if isinstance(data, list) else []


def prune_ghost_registry() -> tuple[int, int]:
    """Drop dead PIDs from active_sessions.json. Only safe when no grok chat is live."""
    live = load_live_ids()
    if live:
        return (0, len(live))
    rows = load_active_rows()
    kept = []
    removed = 0
    for row in rows:
        try:
            pid = int(row.get("pid") or 0)
        except (TypeError, ValueError):
            pid = 0
        if pid and _pid_is_running(pid):
            kept.append(row)
        else:
            removed += 1
    if removed == 0:
        return (0, 0)
    tmp = ACTIVE.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(kept, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, ACTIVE)
    return (removed, 0)


def ext_from_mime(mime: str) -> str:
    mime = mime.lower()
    if mime in {"jpeg", "jpg"}:
        return ".jpg"
    return f".{mime}"


def decode_data_url(url: str) -> tuple[str, bytes] | None:
    m = DATA_URL_RE.match(url.strip())
    if not m:
        return None
    raw = m.group(2).strip()
    if len(raw) < 80:
        return None
    import base64

    try:
        return ext_from_mime(m.group(1)), base64.b64decode(raw, validate=False)
    except Exception:
        return None


def decode_bare_b64(data: str, mime_hint: str = "png") -> tuple[str, bytes] | None:
    raw = data.strip()
    if len(raw) < 80:
        return None
    import base64

    try:
        blob = base64.b64decode(raw, validate=False)
    except Exception:
        return None
    if len(blob) < 32:
        return None
    return ext_from_mime(mime_hint), blob


def unique_dest(dest: Path) -> Path:
    if not dest.exists():
        return dest
    stem, suffix = dest.stem, dest.suffix
    n = 2
    while True:
        candidate = dest.with_name(f"{stem}-{n}{suffix}")
        if not candidate.exists():
            return candidate
        n += 1


def write_index(sidecar_dir: Path, rows: list[str]) -> None:
    sidecar_dir.mkdir(parents=True, exist_ok=True)
    index = sidecar_dir / INDEX_NAME
    new_file = not index.exists()
    with index.open("a", encoding="utf-8") as fh:
        if new_file:
            fh.write("utc,kind,source,sidecar\n")
        for row in rows:
            fh.write(row + "\n")


def session_sidecar(session_dir: Path) -> Path:
    try:
        rel = session_dir.relative_to(SESSIONS)
    except ValueError:
        rel = Path(session_dir.name)
    return SIDECAR / rel


def collect_image_files(session_dir: Path, cutoff: datetime) -> list[Path]:
    found: list[Path] = []
    for folder in ("assets", "images"):
        root = session_dir / folder
        if not root.is_dir():
            continue
        for path in root.rglob("*"):
            if path.is_symlink():
                continue
            if path.is_file() and path.suffix.lower() in IMAGE_EXTS:
                mtime = datetime.fromtimestamp(path.stat().st_mtime)
                if mtime <= cutoff:
                    found.append(path)
    return found


def move_files(
    session_dir: Path,
    files: list[Path],
    dry_run: bool,
) -> list[tuple[Path, Path]]:
    dest_root = session_sidecar(session_dir)
    moved: list[tuple[Path, Path]] = []
    index_rows: list[str] = []
    now = datetime.now(timezone.utc).isoformat(timespec="seconds")
    for src in files:
        rel = src.relative_to(session_dir)
        dest = unique_dest(dest_root / rel)
        moved.append((src, dest))
        index_rows.append(f"{now},file,{src},{dest}")
        if dry_run:
            continue
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(src), str(dest))
        link_back(src, dest)
    if not dry_run and index_rows:
        write_index(dest_root, index_rows)
    return moved


def save_blob(session_dir: Path, name: str, ext: str, blob: bytes, dry_run: bool) -> Path:
    dest_root = session_sidecar(session_dir) / "blobs"
    digest = hashlib.sha256(blob).hexdigest()[:16]
    dest = dest_root / f"{name}-{digest}{ext}"
    if dry_run:
        return dest
    dest.parent.mkdir(parents=True, exist_ok=True)
    if not dest.exists():
        dest.write_bytes(blob)
        now = datetime.now(timezone.utc).isoformat(timespec="seconds")
        write_index(session_sidecar(session_dir), [f"{now},blob,{name},{dest}"])
    return dest


def first_filename_in(obj) -> str | None:
    if isinstance(obj, str):
        m = FILENAME_RE.search(obj)
        return m.group(0) if m else None
    if isinstance(obj, list):
        for item in obj:
            hit = first_filename_in(item)
            if hit:
                return hit
    if isinstance(obj, dict):
        for value in obj.values():
            hit = first_filename_in(value)
            if hit:
                return hit
    return None


def pointer_text(dest: Path) -> str:
    return f"[image archived] {dest}"


def link_back(src: Path, dest: Path) -> None:
    """Keep the original path working so open chats can still read the file."""
    if src.exists() or src.is_symlink():
        return
    src.parent.mkdir(parents=True, exist_ok=True)
    try:
        os.symlink(dest, src)
        return
    except OSError:
        pass
    try:
        shutil.copy2(dest, src)
    except OSError:
        pass


def restore_links(session_dir: Path, dry_run: bool) -> int:
    dest_root = session_sidecar(session_dir)
    if not dest_root.is_dir():
        return 0
    n = 0
    for dest in dest_root.rglob("*"):
        if dest.name == INDEX_NAME or dest.is_dir():
            continue
        if dest.suffix.lower() not in IMAGE_EXTS:
            continue
        try:
            rel = dest.relative_to(dest_root)
        except ValueError:
            continue
        if rel.parts and rel.parts[0] == "blobs":
            continue
        src = session_dir / rel
        if src.exists() or src.is_symlink():
            continue
        n += 1
        if not dry_run:
            link_back(src, dest)
    return n


def rewrite_session_paths(text: str, session_dir: Path) -> str:
    old = str(session_dir)
    new = str(session_sidecar(session_dir))
    if old in text:
        return text.replace(old, new)
    return text


def strip_node(node, session_dir: Path, dry_run: bool, stats: dict) -> tuple[object, bool]:
    """Return (new_node, changed). Extract data:image payloads to the sidecar."""
    if isinstance(node, list):
        changed = False
        out = []
        hinted = first_filename_in(node)
        for item in node:
            new_item, item_changed = strip_node(item, session_dir, dry_run, stats)
            if (
                isinstance(item, dict)
                and item.get("type") == "image"
                and isinstance(item.get("url"), str)
                and item["url"].startswith("data:image/")
            ):
                decoded = decode_data_url(item["url"])
                if decoded:
                    ext, blob = decoded
                    name = Path(hinted).stem if hinted else "blob"
                    dest = save_blob(session_dir, name, ext, blob, dry_run)
                    stats["blobs"] += 1
                    stats["blob_bytes"] += len(item["url"])
                    out.append({"type": "text", "text": pointer_text(dest)})
                    changed = True
                    continue
            out.append(new_item)
            changed = changed or item_changed
        return out, changed

    if isinstance(node, str):
        new_text = rewrite_session_paths(node, session_dir)
        return new_text, new_text != node

    if isinstance(node, dict):
        changed = False
        new = {}
        hinted = first_filename_in(node)
        for key, value in node.items():
            if key == "url" and isinstance(value, str) and value.startswith("data:image/"):
                decoded = decode_data_url(value)
                if decoded:
                    ext, blob = decoded
                    name = Path(hinted).stem if hinted else "blob"
                    dest = save_blob(session_dir, name, ext, blob, dry_run)
                    stats["blobs"] += 1
                    stats["blob_bytes"] += len(value)
                    new[key] = pointer_text(dest)
                    if new.get("type") == "image":
                        new["type"] = "text"
                        new["text"] = new.pop("url")
                    changed = True
                    continue
            if (
                key == "data"
                and isinstance(value, str)
                and node.get("type") == "image"
                and len(value) > 80
            ):
                decoded = decode_bare_b64(value, str(node.get("mimeType") or node.get("media_type") or "png"))
                if decoded:
                    ext, blob = decoded
                    name = Path(hinted).stem if hinted else "blob"
                    dest = save_blob(session_dir, name, ext, blob, dry_run)
                    stats["blobs"] += 1
                    stats["blob_bytes"] += len(value)
                    new[key] = pointer_text(dest)
                    new["type"] = "text"
                    new["text"] = pointer_text(dest)
                    changed = True
                    continue
            new_value, value_changed = strip_node(value, session_dir, dry_run, stats)
            new[key] = new_value
            changed = changed or value_changed
        return new, changed

    return node, False


def rewrite_jsonl(path: Path, session_dir: Path, dry_run: bool, stats: dict) -> bool:
    if not path.is_file():
        return False
    lock = Path(str(path) + ".lock")
    if lock.exists():
        return False
    tmp = path.with_suffix(path.suffix + ".tmp")
    changed_any = False
    try:
        with path.open("r", encoding="utf-8", errors="replace") as src, tmp.open(
            "w", encoding="utf-8", newline="\n"
        ) as dst:
            for line in src:
                raw = line.rstrip("\n")
                if not raw:
                    dst.write("\n")
                    continue
                session_s = str(session_dir)
                if (
                    "data:image/" not in raw
                    and '"type":"image"' not in raw
                    and session_s not in raw
                ):
                    dst.write(line if line.endswith("\n") else line + "\n")
                    continue
                try:
                    obj = json.loads(raw)
                except json.JSONDecodeError:
                    dst.write(line if line.endswith("\n") else line + "\n")
                    continue
                new_obj, changed = strip_node(obj, session_dir, dry_run, stats)
                if changed:
                    changed_any = True
                    dst.write(json.dumps(new_obj, ensure_ascii=False, separators=(",", ":")) + "\n")
                else:
                    dst.write(line if line.endswith("\n") else line + "\n")
        if dry_run or not changed_any:
            tmp.unlink(missing_ok=True)
            return changed_any
        os.replace(tmp, path)
        return True
    except Exception:
        tmp.unlink(missing_ok=True)
        raise


def iter_session_dirs() -> list[Path]:
    if not SESSIONS.is_dir():
        return []
    return [p.parent for p in SESSIONS.rglob("summary.json") if p.is_file()]


def process_session(
    session_dir: Path,
    cutoff: datetime,
    live_ids: set[str],
    skip_live: bool,
    strip_updates: bool,
    purge_recaps: bool,
    dry_run: bool,
) -> dict:
    session_id = session_dir.name
    stats = {
        "session": str(session_dir),
        "skipped_live": False,
        "files": 0,
        "file_bytes": 0,
        "blobs": 0,
        "blob_bytes": 0,
        "recaps": 0,
        "recap_bytes": 0,
        "history": False,
        "updates": False,
    }
    if skip_live and session_id in live_ids:
        stats["skipped_live"] = True
        return stats

    restore_links(session_dir, dry_run)

    files = collect_image_files(session_dir, cutoff)
    stats["files"] = len(files)
    stats["file_bytes"] = sum(p.stat().st_size for p in files)
    if files:
        move_files(session_dir, files, dry_run)

    # GIP-04: never rewrite history of a chat that is still open or locked.
    # Recap JSON snapshots are separate files: safe to drop even if a stale
    # .lock is sitting around (Grok leaves those after the window closes).
    locked = (session_dir / "chat_history.jsonl.lock").is_file()
    if session_id not in live_ids and not locked:
        stats["history"] = rewrite_jsonl(
            session_dir / "chat_history.jsonl", session_dir, dry_run, stats
        )
        if strip_updates:
            stats["updates"] = rewrite_jsonl(
                session_dir / "updates.jsonl", session_dir, dry_run, stats
            )
    if purge_recaps:
        n, b = delete_old_recaps(session_dir, cutoff, dry_run)
        stats["recaps"] = n
        stats["recap_bytes"] = b
    return stats


RECAP_WRITE_GRACE = timedelta(minutes=30)


def delete_old_recaps(session_dir: Path, cutoff: datetime, dry_run: bool) -> tuple[int, int]:
    """Remove local auto-recap snapshots. These are chat copies, not your project files."""
    root = session_dir / "recap_requests"
    if not root.is_dir():
        return 0, 0
    now = datetime.now()
    grace_cut = now - RECAP_WRITE_GRACE
    n = 0
    b = 0
    for path in root.glob("*.json"):
        try:
            st = path.stat()
        except OSError:
            continue
        mtime = datetime.fromtimestamp(st.st_mtime)
        if mtime > cutoff:
            continue
        # Skip a file Grok may still be writing.
        if mtime > grace_cut:
            continue
        n += 1
        b += st.st_size
        if not dry_run:
            try:
                path.unlink()
            except OSError:
                n -= 1
                b -= st.st_size
    return n, b


def iter_recap_json() -> list[Path]:
    if not SESSIONS.is_dir():
        return []
    out: list[Path] = []
    for folder in SESSIONS.rglob("recap_requests"):
        if folder.is_dir():
            out.extend(p for p in folder.glob("*.json") if p.is_file())
    return out


def recap_inventory() -> tuple[list[tuple[Path, float, int]], int]:
    rows: list[tuple[Path, float, int]] = []
    total = 0
    for path in iter_recap_json():
        try:
            st = path.stat()
        except OSError:
            continue
        rows.append((path, st.st_mtime, st.st_size))
        total += st.st_size
    return rows, total


def janitor_recaps(max_bytes: int, min_age_hours: float, dry_run: bool) -> dict:
    """If recap snapshots exceed max_bytes, delete old ones (oldest first)."""
    rows, total = recap_inventory()
    result = {
        "triggered": False,
        "files": 0,
        "bytes": 0,
        "before": total,
        "after": total,
    }
    if max_bytes <= 0 or total < max_bytes:
        return result
    result["triggered"] = True
    now_ts = datetime.now().timestamp()
    grace_ts = now_ts - RECAP_WRITE_GRACE.total_seconds()
    age_ts = now_ts - (float(min_age_hours) * 3600.0)
    rows.sort(key=lambda r: r[1])
    remaining = total
    deleted: set[Path] = set()

    def take(pred) -> None:
        nonlocal remaining
        for path, mtime, size in rows:
            if remaining < max_bytes:
                return
            if path in deleted or mtime > grace_ts or not pred(mtime):
                continue
            if not dry_run:
                try:
                    path.unlink()
                except OSError:
                    continue
            deleted.add(path)
            remaining -= size
            result["files"] += 1
            result["bytes"] += size

    take(lambda mtime: mtime <= age_ts)
    take(lambda _mtime: True)
    result["after"] = remaining
    return result


def fmt_mb(n: int) -> str:
    return f"{n / (1024 * 1024):.1f} MB"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--hours",
        type=float,
        default=3,
        help="Archive images older than this many hours (default: 3)",
    )
    parser.add_argument("--dry-run", action="store_true", help="Report only, write nothing")
    parser.add_argument(
        "--only",
        metavar="SESSION_ID",
        help="Archive only this session id (includes it even if the chat is open)",
    )
    parser.add_argument(
        "--include-live",
        action="store_true",
        help="Also rewrite sessions that are currently open",
    )
    parser.add_argument(
        "--skip-updates",
        action="store_true",
        help="Do not rewrite updates.jsonl (faster; chat_history is what the model sees)",
    )
    parser.add_argument(
        "--keep-recaps",
        action="store_true",
        help="Leave recap_requests JSON snapshots on disk",
    )
    parser.add_argument(
        "--prune-ghosts",
        action="store_true",
        help="If no Grok chat is running, remove dead rows from active_sessions.json",
    )
    parser.add_argument(
        "--recap-max-gb",
        type=float,
        default=1.0,
        help="When total recap_requests exceed this, delete old snapshots (default 1 GB)",
    )
    parser.add_argument(
        "--recap-hours",
        type=float,
        default=3.0,
        help="Janitor prefers recaps older than this many hours (default 3)",
    )
    parser.add_argument(
        "--recap-janitor-only",
        action="store_true",
        help="Only run the 1 GB recap janitor; do not move images or rewrite history",
    )
    parser.add_argument(
        "--self-test",
        action="store_true",
        help="Run built-in recap/purge checks and exit",
    )
    args = parser.parse_args()
    if args.self_test:
        return _self_test()

    cutoff = datetime.now() - timedelta(hours=args.hours)
    live_ids = load_live_ids()
    sessions = iter_session_dirs()
    skip_live = not args.include_live
    if args.only:
        sessions = [d for d in sessions if d.name == args.only]
        skip_live = False
        if not sessions:
            print(f"No session folder matched --only {args.only}", file=sys.stderr)
            return 2
    if args.recap_janitor_only:
        sessions = []
    totals = {
        "files": 0,
        "file_bytes": 0,
        "blobs": 0,
        "blob_bytes": 0,
        "recaps": 0,
        "recap_bytes": 0,
        "rewritten": 0,
        "skipped": 0,
    }

    print(f"sessions_root  {SESSIONS}")
    print(f"sidecar_root   {SIDECAR}")
    print(f"older_than     {args.hours}h  (before {cutoff.isoformat(timespec='seconds')})")
    print(f"live_sessions  {len(live_ids)}  skip_live={skip_live}")
    if args.only:
        print(f"only           {args.only}")
    print(f"mode           {'DRY-RUN' if args.dry_run else 'WRITE'}")
    if args.prune_ghosts:
        if args.dry_run:
            live_n = len(load_live_ids())
            ghosts = 0
            for row in load_active_rows():
                try:
                    pid = int(row.get("pid") or 0)
                except (TypeError, ValueError):
                    pid = 0
                if not (pid and _pid_is_running(pid)):
                    ghosts += 1
            print(f"ghost_prune    dry-run live={live_n} stale_rows={ghosts}")
        else:
            dropped, still_live = prune_ghost_registry()
            if still_live:
                print(f"ghost_prune    skipped ({still_live} chats still open)")
            else:
                print(f"ghost_prune    removed {dropped} stale session row(s)")
    print()

    for session_dir in sessions:
        stats = process_session(
            session_dir,
            cutoff=cutoff,
            live_ids=live_ids,
            skip_live=skip_live,
            strip_updates=not args.skip_updates,
            purge_recaps=not args.keep_recaps,
            dry_run=args.dry_run,
        )
        if stats["skipped_live"]:
            totals["skipped"] += 1
            continue
        if not (
            stats["files"]
            or stats["blobs"]
            or stats["history"]
            or stats["updates"]
            or stats["recaps"]
        ):
            continue
        totals["files"] += stats["files"]
        totals["file_bytes"] += stats["file_bytes"]
        totals["blobs"] += stats["blobs"]
        totals["blob_bytes"] += stats["blob_bytes"]
        totals["recaps"] += stats["recaps"]
        totals["recap_bytes"] += stats["recap_bytes"]
        if stats["history"] or stats["updates"]:
            totals["rewritten"] += 1
        label = session_dir.parent.name + "/" + session_dir.name
        print(
            f"{label}\n"
            f"  files={stats['files']} ({fmt_mb(stats['file_bytes'])})  "
            f"blobs={stats['blobs']} ({fmt_mb(stats['blob_bytes'])})  "
            f"recaps={stats['recaps']} ({fmt_mb(stats['recap_bytes'])})  "
            f"history={stats['history']} updates={stats['updates']}"
        )

    janitor = {
        "triggered": False,
        "files": 0,
        "bytes": 0,
        "before": 0,
        "after": 0,
    }
    if not args.keep_recaps:
        max_bytes = int(max(args.recap_max_gb, 0) * (1024**3))
        janitor = janitor_recaps(max_bytes, args.recap_hours, args.dry_run)
        print(
            f"RECAP_JANITOR triggered={int(janitor['triggered'])}  "
            f"files={janitor['files']} ({fmt_mb(janitor['bytes'])})  "
            f"remain={fmt_mb(janitor['after'])}  cap={args.recap_max_gb} GB"
        )
        totals["recaps"] += janitor["files"]
        totals["recap_bytes"] += janitor["bytes"]

    print()
    print(
        f"TOTAL files={totals['files']} ({fmt_mb(totals['file_bytes'])})  "
        f"blobs={totals['blobs']} ({fmt_mb(totals['blob_bytes'])})  "
        f"recaps={totals['recaps']} ({fmt_mb(totals['recap_bytes'])})  "
        f"sessions_rewritten={totals['rewritten']}  live_skipped={totals['skipped']}"
    )
    print(f"open sidecar:  {SIDECAR}")
    return 0


def _self_test() -> int:
    import tempfile

    global SESSIONS
    old_sessions = SESSIONS
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}")

    with tempfile.TemporaryDirectory() as td:
        SESSIONS = Path(td) / "sessions"
        closed = SESSIONS / "proj" / "closed-sid"
        live = SESSIONS / "proj" / "live-sid"
        for folder in (closed, live):
            (folder / "recap_requests").mkdir(parents=True)
            (folder / "summary.json").write_text("{}", encoding="utf-8")
        (closed / "chat_history.jsonl.lock").write_text("stale", encoding="utf-8")

        old = closed / "recap_requests" / "old.json"
        recent = closed / "recap_requests" / "recent.json"
        live_old = live / "recap_requests" / "old.json"
        payload = b"x" * (80 * 1024)
        for path in (old, live_old):
            path.write_bytes(payload)
            os.utime(path, (datetime.now().timestamp() - 8 * 3600,) * 2)
        recent.write_bytes(b"y" * 1024)
        os.utime(recent, (datetime.now().timestamp() - 60,) * 2)
        tiny_cap = 100 * 1024

        # Image-purge path must delete recaps on a closed chat even with a stale lock.
        stats = process_session(
            closed,
            cutoff=datetime.now() - timedelta(hours=3),
            live_ids={"live-sid"},
            skip_live=True,
            strip_updates=True,
            purge_recaps=True,
            dry_run=True,
        )
        check("closed_lock_recaps", stats["recaps"] == 1, f"got {stats['recaps']}")
        check("closed_no_rewrite", stats["history"] is False, str(stats["history"]))
        check("old_still_there_dry", old.is_file(), "dry-run deleted a file")

        stats_w = process_session(
            closed,
            cutoff=datetime.now() - timedelta(hours=3),
            live_ids={"live-sid"},
            skip_live=True,
            strip_updates=True,
            purge_recaps=True,
            dry_run=False,
        )
        check("closed_deleted", stats_w["recaps"] == 1 and not old.is_file(), "old recap stayed")
        check("grace_kept", recent.is_file(), "deleted a recap newer than 30 minutes")

        # Under the cap: janitor is a no-op (only live_old ~80 KB left).
        j0 = janitor_recaps(tiny_cap, 3.0, dry_run=False)
        check("under_cap_noop", j0["triggered"] is False and live_old.is_file(), str(j0))

        # Over the cap: delete old snapshots, keep the 60-second file.
        extra = live / "recap_requests" / "big2.json"
        extra.write_bytes(payload)
        os.utime(extra, (datetime.now().timestamp() - 8 * 3600,) * 2)
        j1 = janitor_recaps(tiny_cap, 3.0, dry_run=False)
        check("over_cap_fired", j1["triggered"] is True, str(j1))
        check("over_cap_deleted", j1["files"] >= 1, str(j1))
        check("grace_after_janitor", recent.is_file(), "janitor ate the fresh recap")
        check("under_after", j1["after"] < tiny_cap, f"remain {j1['after']}")

        # Live skip still leaves images/history alone, but janitor can still reap recaps.
        skipped = process_session(
            live,
            cutoff=datetime.now(),
            live_ids={"live-sid"},
            skip_live=True,
            strip_updates=True,
            purge_recaps=True,
            dry_run=False,
        )
        check("live_skipped", skipped["skipped_live"] is True, str(skipped))

    SESSIONS = old_sessions
    if failures:
        print("SELFTEST FAIL")
        for line in failures:
            print(" ", line)
        return 1
    print("SELFTEST PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
