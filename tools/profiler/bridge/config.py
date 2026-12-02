"""Independent startup configuration for the Psychopatz bridge (JSON)."""

from __future__ import annotations

from dataclasses import dataclass
import json
from pathlib import Path


BRIDGE_CONFIG_FILENAME = "bridge_config.json"


def default_bridge_config_path() -> Path:
    return (
        Path.home()
        / "Zomboid"
        / "mod_storage"
        / "psychopatzcore"
        / "local"
        / "core"
        / BRIDGE_CONFIG_FILENAME
    )


@dataclass(frozen=True)
class BridgeConfig:
    enabled: bool = False
    transport: str = "file"
    poll_interval_ms: int = 250
    version: int = 1

    @property
    def fingerprint(self) -> str:
        return f"v{self.version}|{str(self.enabled).lower()}|{self.transport}|{self.poll_interval_ms}"

    def serialize(self) -> str:
        return json.dumps({
            "version": self.version,
            "enabled": self.enabled,
            "transport": self.transport,
            "poll_interval_ms": self.poll_interval_ms,
        }, indent=2, sort_keys=True) + "\n"


def parse_bridge_config(text: str) -> BridgeConfig:
    try:
        raw = json.loads(text)
    except json.JSONDecodeError:
        raw = None
    values = raw if isinstance(raw, dict) else {}
    raw_enabled = values.get("enabled", values.get("bridge_enabled", False))
    if isinstance(raw_enabled, bool):
        enabled = raw_enabled
    else:
        enabled = str(raw_enabled).casefold() in {"1", "true", "yes", "on"}
    transport = str(values.get("transport", values.get("bridge_transport", "file"))).casefold()
    if transport != "file":
        transport = "file"
    try:
        interval = int(values.get("poll_interval_ms", values.get("bridge_poll_interval_ms", 250)))
    except (TypeError, ValueError):
        interval = 250
    return BridgeConfig(
        enabled=enabled,
        transport=transport,
        poll_interval_ms=max(100, min(5000, interval)),
    )


def read_bridge_config(path: Path | None = None) -> BridgeConfig:
    target = Path(path) if path else default_bridge_config_path()
    try:
        return parse_bridge_config(target.read_text(encoding="utf-8"))
    except (FileNotFoundError, PermissionError, OSError, UnicodeError):
        return BridgeConfig()


def write_bridge_config(config: BridgeConfig, path: Path | None = None) -> Path:
    target = Path(path) if path else default_bridge_config_path()
    target.parent.mkdir(parents=True, exist_ok=True)
    temporary = target.with_name(target.name + ".tmp")
    temporary.write_text(config.serialize(), encoding="utf-8")
    temporary.replace(target)
    return target
