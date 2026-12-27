"""Path discovery and configuration for Project Zomboid Build 42 assets and mods."""

from __future__ import annotations

from dataclasses import dataclass
import os
from pathlib import Path


@dataclass(frozen=True)
class StudioConfig:
    pz_media_dir: Path | None
    vanilla_anims_dir: Path | None
    vanilla_models_dir: Path | None
    workshop_root: Path | None
    verify_script: Path | None
    preview_dir: Path


def _first_existing(candidates: list[Path]) -> Path | None:
    for p in candidates:
        if p.exists():
            return p
    return None


def discover_config() -> StudioConfig:
    home = Path.home()

    env_pz = os.environ.get("PZ_MEDIA_DIR")
    pz_candidates = [
        *( [Path(env_pz)] if env_pz else [] ),
        home / ".steam/debian-installation/steamapps/common/ProjectZomboid/projectzomboid/media",
        home / ".local/share/Steam/steamapps/common/ProjectZomboid/projectzomboid/media",
        home / ".steam/steam/steamapps/common/ProjectZomboid/projectzomboid/media",
    ]
    pz_media = _first_existing(pz_candidates)

    vanilla_anims = (pz_media / "anims_X") if (pz_media and (pz_media / "anims_X").is_dir()) else None
    vanilla_models = (pz_media / "models_X") if (pz_media and (pz_media / "models_X").is_dir()) else None

    env_ws = os.environ.get("PZ_WORKSHOP_ROOT")
    ws_candidates = [
        *( [Path(env_ws)] if env_ws else [] ),
        home / "Zomboid/Workshop",
    ]
    workshop_root = _first_existing(ws_candidates)

    env_verify = os.environ.get("PZ_ANIM_VERIFY_SCRIPT")
    verify_candidates = [
        *( [Path(env_verify)] if env_verify else [] ),
        home / "Desktop/Projects/Zomboid-devSkills/.agents/skills/pz-anim-verify/scripts/pz_anim_verify.py",
        home / "Zomboid-devSkills/.agents/skills/pz-anim-verify/scripts/pz_anim_verify.py",
        home / ".agents/skills/pz-anim-verify/scripts/pz_anim_verify.py",
    ]
    verify_script = _first_existing(verify_candidates)

    preview_dir = Path(os.environ.get("PZ_ANIM_PREVIEW_DIR") or (Path.home() / ".cache/pz-anim-studio/previews"))
    preview_dir.mkdir(parents=True, exist_ok=True)

    return StudioConfig(
        pz_media_dir=pz_media,
        vanilla_anims_dir=vanilla_anims,
        vanilla_models_dir=vanilla_models,
        workshop_root=workshop_root,
        verify_script=verify_script,
        preview_dir=preview_dir,
    )


_CLIP_PATH_INDEX: dict[str, Path] | None = None
_SKIP_DIRS = {"node_modules", ".git", "__pycache__", "dist", ".venv", "models_x", "models_X"}


def _build_clip_index(cfg: StudioConfig) -> dict[str, Path]:
    idx: dict[str, Path] = {}
    # Index vanilla first so mod clips override if same stem
    roots = [r for r in (cfg.vanilla_anims_dir, cfg.workshop_root) if r and r.is_dir()]
    for root in roots:
        is_ws = root == cfg.workshop_root
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [d for d in dirnames if d not in _SKIP_DIRS]
            if is_ws and "anims_x" not in dirpath.lower():
                continue
            for fn in filenames:
                if fn.lower().endswith(".x"):
                    stem = fn[:-2].lower()
                    idx[stem] = Path(dirpath) / fn
    return idx


def resolve_clip_path(clip_ref: str, cfg: StudioConfig | None = None, mod_root: str | Path | None = None) -> Path:
    """Resolve a clip reference by absolute path, mod-relative path, or clip stem name (cached)."""
    global _CLIP_PATH_INDEX
    cfg = cfg or discover_config()
    raw = clip_ref.strip()
    p = Path(raw).expanduser()
    if p.is_file():
        return p.resolve()

    stem_lower = (raw[:-2] if raw.lower().endswith(".x") else raw).lower()

    # 1. Search explicit mod_root first if provided
    if mod_root:
        mr = Path(mod_root).expanduser()
        if (mr / raw).is_file():
            return (mr / raw).resolve()
        for hit in mr.rglob("*.x"):
            if hit.stem.lower() == stem_lower:
                return hit.resolve()

    # 2. Fast direct probe in vanilla Bob anims
    if cfg.vanilla_anims_dir:
        for sub in ("Bob", ""):
            cand = cfg.vanilla_anims_dir / sub / (raw if raw.lower().endswith(".x") else f"{raw}.x")
            if cand.is_file():
                return cand.resolve()

    # 3. Cached full index across vanilla + Workshop mods (rebuild once on miss)
    if _CLIP_PATH_INDEX is None:
        _CLIP_PATH_INDEX = _build_clip_index(cfg)
    hit = _CLIP_PATH_INDEX.get(stem_lower)
    if hit and hit.is_file():
        return hit.resolve()

    # Cache miss (e.g. newly exported clip): refresh index once
    _CLIP_PATH_INDEX = _build_clip_index(cfg)
    hit = _CLIP_PATH_INDEX.get(stem_lower)
    if hit and hit.is_file():
        return hit.resolve()

    raise FileNotFoundError(f"Could not resolve PZ animation clip '{clip_ref}'")
