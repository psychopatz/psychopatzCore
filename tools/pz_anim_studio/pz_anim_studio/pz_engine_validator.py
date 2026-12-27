"""Project Zomboid Build 42 Engine Validator backed by:
  1. Decompiled PZ Java source analysis (`ZomboidDecompiler/output/source/.../AnimNode.java`,
     `AnimCondition.java`, `FileTask_LoadAnimation.java`) for exact XML JAXB schema & loader flags.
  2. Native Project Zomboid `jassimp.Jassimp.importFile(...)` execution via PZ's bundled
     `jre64/bin/java`, `projectzomboid.jar`, and `natives/libjassimp64.so` (never launches PZ).
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import subprocess
import tempfile
from typing import Any
import xml.etree.ElementTree as ET

from .config import StudioConfig, discover_config

_XML_ELEM_RE = re.compile(r'@XmlElement\s*\(\s*name\s*=\s*"([^"]+)"\s*\)')
_XML_ENUM_RE = re.compile(r'@XmlEnumValue\s*\(\s*"([^"]+)"\s*\)')
_POST_STEP_RE = re.compile(r"AiPostProcessSteps\.([A-Z0-9_]+)")

_JAVA_PROBE_SRC = r"""
import java.util.EnumSet;
import java.util.List;
import jassimp.AiAnimation;
import jassimp.AiPostProcessSteps;
import jassimp.AiScene;
import jassimp.Jassimp;
import jassimp.JassimpLibraryLoader;

public class PzJassimpProbe {
    public static void main(String[] args) throws Exception {
        if (args.length == 0) {
            System.err.println("Usage: PzJassimpProbe <file.x> [file2.x ...]");
            System.exit(2);
        }
        Jassimp.setLibraryLoader(new JassimpLibraryLoader() {
            @Override
            public void loadLibrary() {
                System.loadLibrary("jassimp64");
            }
        });
        EnumSet<AiPostProcessSteps> steps = EnumSet.of(
            AiPostProcessSteps.MAKE_LEFT_HANDED,
            AiPostProcessSteps.REMOVE_REDUNDANT_MATERIALS
        );
        int failures = 0;
        for (String path : args) {
            try {
                AiScene scene = Jassimp.importFile(path, steps);
                int nMeshes = scene.getNumMeshes();
                int nAnims = scene.getNumAnimations();
                String animName = "";
                int channels = 0;
                double duration = 0.0;
                if (nAnims > 0) {
                    List<AiAnimation> anims = scene.getAnimations();
                    AiAnimation a0 = anims.get(0);
                    animName = a0.getName();
                    channels = a0.getNumChannels();
                    duration = a0.getDuration();
                }
                System.out.println("OK\t" + path + "\tmeshes=" + nMeshes + "\tanims=" + nAnims + "\tname=" + animName + "\tchannels=" + channels + "\tduration=" + duration);
            } catch (Throwable t) {
                failures++;
                System.out.println("ERR\t" + path + "\t" + t.getClass().getName() + ": " + t.getMessage());
            }
        }
        if (failures > 0) System.exit(1);
    }
}
"""


def find_decompiled_java_root() -> Path | None:
    env = os.environ.get("PZ_DECOMPILED_SOURCE")
    candidates = [
        *([Path(env)] if env else []),
        Path.home() / "Desktop/Projects/ZomboidDecompiler/output/source",
        Path.home() / "ZomboidDecompiler/output/source",
    ]
    for c in candidates:
        if (c / "zombie/core/skinnedmodel/model/FileTask_LoadAnimation.java").is_file():
            return c
    return None


def find_pz_install_dir(cfg: StudioConfig | None = None) -> Path | None:
    cfg = cfg or discover_config()
    if cfg.pz_media_dir and cfg.pz_media_dir.parent.is_dir():
        return cfg.pz_media_dir.parent
    return None


def extract_decompiled_java_schema(decompiled_root: Path | None = None) -> dict[str, Any]:
    """Extract live AnimNode / AnimCondition JAXB tags & FileTask_LoadAnimation flags from decompiled PZ Java."""
    root = decompiled_root or find_decompiled_java_root()
    if not root:
        raise FileNotFoundError("Decompiled PZ Java baseline not found (ZomboidDecompiler/output/source)")

    anim_node_src = (root / "zombie/core/skinnedmodel/advancedanimation/AnimNode.java").read_text(encoding="utf-8", errors="ignore")
    anim_cond_src = (root / "zombie/core/skinnedmodel/advancedanimation/AnimCondition.java").read_text(encoding="utf-8", errors="ignore")
    load_anim_src = (root / "zombie/core/skinnedmodel/model/FileTask_LoadAnimation.java").read_text(encoding="utf-8", errors="ignore")

    load_x_match = re.search(r"public\s+ProcessedAiScene\s+loadX\s*\(\).*?\n\s*\}", load_anim_src, re.S)
    load_x_body = load_x_match.group(0) if load_x_match else load_anim_src

    return {
        "decompiled_root": str(root),
        "anim_node_elements": sorted(set(_XML_ELEM_RE.findall(anim_node_src))),
        "anim_condition_elements": sorted(set(_XML_ELEM_RE.findall(anim_cond_src))),
        "anim_condition_types": sorted(set(_XML_ENUM_RE.findall(anim_cond_src))),
        "load_x_post_process_steps": sorted(set(_POST_STEP_RE.findall(load_x_body))),
    }


def validate_animset_xml_against_decompiled(
    xml_path: str | Path,
    schema: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Validate an AnimSet XML file against the exact @XmlElement / @XmlEnumValue schema in decompiled PZ Java."""
    schema = schema or extract_decompiled_java_schema()
    allowed_node_tags = set(schema["anim_node_elements"])
    allowed_cond_tags = set(schema["anim_condition_elements"])
    allowed_cond_types = set(schema["anim_condition_types"])

    p = Path(xml_path).expanduser().resolve()
    errors: list[str] = []
    tree = ET.parse(p)
    root = tree.getroot()
    if root.tag != "animNode":
        errors.append(f"Root tag '{root.tag}' != 'animNode'")

    for child in root:
        if child.tag not in allowed_node_tags:
            errors.append(f"Unknown AnimNode @XmlElement <{child.tag}> not in decompiled AnimNode.java")
        if child.tag == "m_Conditions":
            for csub in child:
                if csub.tag not in allowed_cond_tags:
                    errors.append(f"Unknown AnimCondition @XmlElement <{csub.tag}> not in decompiled AnimCondition.java")
            ctype = (child.findtext("m_Type") or "STRING").strip().upper()
            if ctype not in allowed_cond_types:
                errors.append(f"Invalid AnimCondition.Type '{ctype}' not in decompiled AnimCondition.java")

    return {
        "ok": len(errors) == 0,
        "file": str(p),
        "errors": errors,
    }


def validate_x_files_with_pz_jassimp(
    x_paths: list[str | Path],
    cfg: StudioConfig | None = None,
) -> dict[str, Any]:
    """Run Project Zomboid's real native Jassimp.importFile() (FileTask_LoadAnimation.loadX steps) on .x clips."""
    pz_dir = find_pz_install_dir(cfg)
    if not pz_dir:
        raise FileNotFoundError("Project Zomboid Steam installation directory not found")

    java_bin = pz_dir / "jre64" / "bin" / "java"
    pz_jar = pz_dir / "projectzomboid.jar"
    natives_dir = pz_dir / "natives"
    if not java_bin.is_file() or not pz_jar.is_file():
        raise FileNotFoundError(f"Missing PZ Java runtime or projectzomboid.jar under {pz_dir}")

    resolved = [str(Path(p).expanduser().resolve()) for p in x_paths]
    with tempfile.TemporaryDirectory(prefix="pz_jassimp_probe_") as td:
        src_file = Path(td) / "PzJassimpProbe.java"
        src_file.write_text(_JAVA_PROBE_SRC, encoding="utf-8")
        comp = subprocess.run(
            ["javac", "-cp", str(pz_jar), "-d", td, str(src_file)],
            capture_output=True,
            text=True,
            timeout=60,
        )
        if comp.returncode != 0:
            return {
                "ok": False,
                "exit_code": comp.returncode,
                "results": [],
                "stderr": f"javac failed: {comp.stderr.strip()[-1000:]}",
            }
        cp = f"{pz_jar}{os.pathsep}{td}"
        cmd = [
            str(java_bin),
            "--enable-native-access=ALL-UNNAMED",
            f"-Djava.library.path={natives_dir}",
            "-cp",
            cp,
            "PzJassimpProbe",
            *resolved,
        ]
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=60)

    results: list[dict[str, Any]] = []
    for line in proc.stdout.splitlines():
        parts = line.split("\t")
        if not parts:
            continue
        if parts[0] == "OK" and len(parts) >= 7:
            kv = dict(item.split("=", 1) for item in parts[2:] if "=" in item)
            p_obj = Path(parts[1])
            stem_match = kv.get("name", "") == p_obj.stem
            ok = int(kv.get("meshes", "0")) >= 1 and int(kv.get("anims", "0")) >= 1 and int(kv.get("channels", "0")) > 0 and stem_match
            results.append({
                "ok": ok,
                "path": parts[1],
                "meshes": int(kv.get("meshes", "0")),
                "anims": int(kv.get("anims", "0")),
                "anim_name": kv.get("name", ""),
                "stem_match": stem_match,
                "channels": int(kv.get("channels", "0")),
                "duration": float(kv.get("duration", "0.0")),
            })
        elif parts[0] == "ERR" and len(parts) >= 3:
            results.append({
                "ok": False,
                "path": parts[1],
                "error": parts[2],
            })

    all_ok = proc.returncode == 0 and len(results) == len(resolved) and all(r["ok"] for r in results)
    return {
        "ok": all_ok,
        "exit_code": proc.returncode,
        "results": results,
        "stderr": proc.stderr.strip()[-1000:],
    }
