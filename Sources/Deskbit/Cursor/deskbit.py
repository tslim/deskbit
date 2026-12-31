#!/usr/bin/env python3
import hashlib
import json
import os
import re
import sys
import tempfile
import time
from pathlib import Path

SWIFT_REFERENCE_DATE = 978307200.0
AGENTS_DIR = Path.home() / "Library" / "Application Support" / "Deskbit" / "Agents"


def short_hash(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()[:16]


def conversation_hash(payload: dict) -> str:
    raw = str(payload.get("conversation_id") or payload.get("session_id") or "default")
    return short_hash(raw)


def subagent_key(payload: dict):
    for field in ("subagent_id", "task_id", "agent_id", "tool_use_id", "generation_id"):
        value = payload.get(field)
        if value:
            return str(value)
    return None


def agent_id_for(payload: dict) -> str:
    conv = conversation_hash(payload)
    event = payload.get("hook_event_name")
    if event in ("subagentStart", "subagentStop"):
        sub = subagent_key(payload)
        if sub:
            return f"cursor-{conv}-sub-{short_hash(sub)}"
    return f"cursor-{conv}"


def clear_subagents(directory: Path, conv_hash: str) -> None:
    prefix = f"cursor-{conv_hash}-sub-"
    try:
        for entry in directory.iterdir():
            if entry.name.startswith(prefix) and entry.name.endswith(".json"):
                try:
                    entry.unlink()
                except FileNotFoundError:
                    pass
    except FileNotFoundError:
        pass


UUID_PATTERN = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", re.IGNORECASE)


def leaked_conversation_hashes(payload: dict) -> list:
    # A subagent's preToolUse carries its own conversation_id, which publishes a
    # top-level cursor-<hash> record that no parent stop will ever clear. On
    # subagentStop, identify that record by a conversation distinct from the
    # parent, or by a conversation UUID embedded in the subagent transcript path.
    parent = payload.get("parent_conversation_id")
    parent_hash = short_hash(str(parent)) if parent else None
    hashes = []
    top = conversation_hash(payload)
    if parent_hash and parent_hash != top:
        hashes.append(top)
    for field in ("agent_transcript_path", "transcript_path"):
        for token in UUID_PATTERN.findall(str(payload.get(field) or "")):
            token_hash = short_hash(token)
            if token_hash != parent_hash and token_hash not in hashes:
                hashes.append(token_hash)
    return hashes


def phase_for(payload: dict):
    event = payload.get("hook_event_name")
    if event in ("beforeSubmitPrompt", "preToolUse", "postToolUse", "postToolUseFailure"):
        return "running"
    if event == "subagentStart":
        return "running"
    if event == "subagentStop":
        return None if subagent_key(payload) else "running"
    if event == "stop":
        status = payload.get("status")
        if status == "error":
            return "failed"
        return None
    if event == "sessionEnd":
        return None
    return False


def publish(directory: Path, agent_id: str, phase) -> None:
    target = directory / f"{agent_id}.json"
    if phase is None:
        try:
            target.unlink()
        except FileNotFoundError:
            pass
        return

    directory.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(directory, 0o700)
    except OSError:
        pass

    record = {
        "id": agent_id,
        "phase": phase,
        "timestamp": time.time() - SWIFT_REFERENCE_DATE,
    }
    data = json.dumps(record).encode("utf-8")
    fd, tmp_path = tempfile.mkstemp(prefix=f".{agent_id}-", suffix=".tmp", dir=str(directory))
    try:
        os.chmod(tmp_path, 0o600)
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.replace(tmp_path, target)
    finally:
        try:
            os.unlink(tmp_path)
        except FileNotFoundError:
            pass


def main() -> int:
    try:
        raw = sys.stdin.read()
        if not raw.strip():
            print("{}")
            return 0
        payload = json.loads(raw)
        if not isinstance(payload, dict):
            print("{}")
            return 0
        phase = phase_for(payload)
        if phase is not False:
            directory = Path(os.environ.get("DESKBIT_AGENTS_DIR") or AGENTS_DIR)
            event = payload.get("hook_event_name")
            if event in ("stop", "sessionEnd"):
                clear_subagents(directory, conversation_hash(payload))
            publish(directory, agent_id_for(payload), phase)
            if event == "subagentStop":
                for conv_hash in leaked_conversation_hashes(payload):
                    publish(directory, f"cursor-{conv_hash}", None)
    except Exception:
        pass
    print("{}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
