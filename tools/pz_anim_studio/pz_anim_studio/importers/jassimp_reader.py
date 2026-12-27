"""Native Project Zomboid Jassimp (.fbx, .glb, .gltf, .dae) animation extractor.

Uses PZ's bundled jre64/bin/java + projectzomboid.jar + natives/libjassimp64.so
(never launches Project Zomboid, zero Blender, zero pip dependencies).
Compiles PzJassimpExtract.java once into ~/.cache/pz-anim-studio/java/ and reuses it.
"""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import subprocess
from typing import Any

from ..config import StudioConfig, discover_config
from ..math3d import Mat4, q_norm
from ..pz_engine_validator import find_pz_install_dir
from . import SourceAnimation, SourceNode, SourceTakeInfo, SourceTrack

_JAVA_EXTRACT_SRC = r"""
import java.util.EnumSet;
import java.util.List;
import jassimp.AiAnimation;
import jassimp.AiBuiltInWrapperProvider;
import jassimp.AiMatrix4f;
import jassimp.AiNode;
import jassimp.AiNodeAnim;
import jassimp.AiPostProcessSteps;
import jassimp.AiScene;
import jassimp.Jassimp;
import jassimp.JassimpLibraryLoader;

public class PzJassimpExtract {
    private static String esc(String s) {
        if (s == null) return "";
        StringBuilder sb = new StringBuilder(s.length() + 8);
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '\\') sb.append("\\\\");
            else if (c == '"') sb.append("\\\"");
            else if (c == '\n') sb.append("\\n");
            else if (c == '\r') sb.append("\\r");
            else if (c == '\t') sb.append("\\t");
            else if (c < 0x20) sb.append(' ');
            else sb.append(c);
        }
        return sb.toString();
    }

    private static double safeDouble(double v) {
        if (Double.isNaN(v) || Double.isInfinite(v)) return 0.0;
        return v;
    }

    private static void emitNode(AiNode node, String parentName, AiBuiltInWrapperProvider wp, StringBuilder out, boolean[] firstFlag) {
        if (!firstFlag[0]) out.append(',');
        firstFlag[0] = false;
        String name = node.getName();
        AiMatrix4f m = node.getTransform(wp);
        out.append("{\"name\":\"").append(esc(name)).append("\",\"parent\":");
        if (parentName == null) out.append("null");
        else out.append('"').append(esc(parentName)).append('"');
        out.append(",\"m\":[");
        for (int r = 0; r < 4; r++) {
            for (int c = 0; c < 4; c++) {
                if (r > 0 || c > 0) out.append(',');
                out.append(safeDouble(m.get(r, c)));
            }
        }
        out.append("]}");
        List<AiNode> children = node.getChildren();
        if (children != null) {
            for (AiNode ch : children) {
                emitNode(ch, name, wp, out, firstFlag);
            }
        }
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 1) {
            System.err.println("Usage: PzJassimpExtract <file> [takeIndex]");
            System.exit(2);
        }
        String filePath = args[0];
        int takeIndex = args.length >= 2 ? Integer.parseInt(args[1]) : 0;

        Jassimp.setLibraryLoader(new JassimpLibraryLoader() {
            @Override
            public void loadLibrary() {
                System.loadLibrary("jassimp64");
            }
        });

        EnumSet<AiPostProcessSteps> steps = EnumSet.noneOf(AiPostProcessSteps.class);
        AiScene scene = Jassimp.importFile(filePath, steps);
        AiBuiltInWrapperProvider wp = new AiBuiltInWrapperProvider();
        AiNode root = scene.getSceneRoot(wp);

        int nAnims = scene.getNumAnimations();
        List<AiAnimation> anims = scene.getAnimations();
        StringBuilder out = new StringBuilder(65536);
        out.append("{\"ok\":true,\"num_meshes\":").append(scene.getNumMeshes());
        out.append(",\"num_animations\":").append(nAnims);

        out.append(",\"takes\":[");
        for (int i = 0; i < nAnims; i++) {
            AiAnimation a = anims.get(i);
            if (i > 0) out.append(',');
            out.append("{\"index\":").append(i)
               .append(",\"name\":\"").append(esc(a.getName())).append('"')
               .append(",\"duration\":").append(safeDouble(a.getDuration()))
               .append(",\"ticks_per_second\":").append(safeDouble(a.getTicksPerSecond()))
               .append(",\"channels\":").append(a.getNumChannels()).append('}');
        }
        out.append(']');

        out.append(",\"nodes\":[");
        if (root != null) {
            boolean[] firstFlag = new boolean[] { true };
            emitNode(root, null, wp, out, firstFlag);
        }
        out.append(']');

        out.append(",\"take_index\":").append(takeIndex);
        out.append(",\"channels\":[");
        if (nAnims > 0 && takeIndex >= 0 && takeIndex < nAnims) {
            AiAnimation a = anims.get(takeIndex);
            List<AiNodeAnim> chs = a.getChannels();
            for (int ci = 0; ci < chs.size(); ci++) {
                AiNodeAnim ch = chs.get(ci);
                if (ci > 0) out.append(',');
                out.append("{\"bone\":\"").append(esc(ch.getNodeName())).append('"');
                out.append(",\"pos\":[");
                int np = ch.getNumPosKeys();
                for (int k = 0; k < np; k++) {
                    if (k > 0) out.append(',');
                    out.append('[').append(safeDouble(ch.getPosKeyTime(k))).append(',')
                       .append(safeDouble(ch.getPosKeyX(k))).append(',')
                       .append(safeDouble(ch.getPosKeyY(k))).append(',')
                       .append(safeDouble(ch.getPosKeyZ(k))).append(']');
                }
                out.append("],\"rot\":[");
                int nr = ch.getNumRotKeys();
                for (int k = 0; k < nr; k++) {
                    if (k > 0) out.append(',');
                    out.append('[').append(safeDouble(ch.getRotKeyTime(k))).append(',')
                       .append(safeDouble(ch.getRotKeyW(k))).append(',')
                       .append(safeDouble(ch.getRotKeyX(k))).append(',')
                       .append(safeDouble(ch.getRotKeyY(k))).append(',')
                       .append(safeDouble(ch.getRotKeyZ(k))).append(']');
                }
                out.append("],\"scale\":[");
                int ns = ch.getNumScaleKeys();
                for (int k = 0; k < ns; k++) {
                    if (k > 0) out.append(',');
                    out.append('[').append(safeDouble(ch.getScaleKeyTime(k))).append(',')
                       .append(safeDouble(ch.getScaleKeyX(k))).append(',')
                       .append(safeDouble(ch.getScaleKeyY(k))).append(',')
                       .append(safeDouble(ch.getScaleKeyZ(k))).append(']');
                }
                out.append("]}");
            }
        }
        out.append("]}");
        System.out.println(out.toString());
    }
}
"""


def _ensure_compiled_extractor(pz_jar: Path, cfg: StudioConfig) -> Path:
    cache_dir = cfg.preview_dir / "java"
    cache_dir.mkdir(parents=True, exist_ok=True)
    digest = hashlib.sha256(_JAVA_EXTRACT_SRC.encode("utf-8")).hexdigest()[:12]
    stamp_file = cache_dir / f"PzJassimpExtract.{digest}.stamp"
    class_file = cache_dir / "PzJassimpExtract.class"
    if stamp_file.is_file() and class_file.is_file():
        return cache_dir

    src_file = cache_dir / "PzJassimpExtract.java"
    src_file.write_text(_JAVA_EXTRACT_SRC, encoding="utf-8")
    comp = subprocess.run(
        ["javac", "-cp", str(pz_jar), "-d", str(cache_dir), str(src_file)],
        capture_output=True,
        text=True,
        timeout=60,
    )
    if comp.returncode != 0:
        raise RuntimeError(f"Failed to compile PzJassimpExtract.java: {comp.stderr.strip()[-1000:]}")
    stamp_file.write_text(digest, encoding="utf-8")
    return cache_dir


def parse_jassimp_file(
    path: str | Path,
    take_index: int = 0,
    cfg: StudioConfig | None = None,
) -> SourceAnimation:
    cfg = cfg or discover_config()
    p = Path(path).expanduser().resolve()
    if not p.is_file():
        raise FileNotFoundError(f"3D animation file not found: {p}")

    pz_dir = find_pz_install_dir(cfg)
    if not pz_dir:
        raise FileNotFoundError("Project Zomboid Steam installation directory not found (needed for libjassimp64.so)")

    java_bin = pz_dir / "jre64" / "bin" / "java"
    pz_jar = pz_dir / "projectzomboid.jar"
    natives_dir = pz_dir / "natives"
    if not java_bin.is_file() or not pz_jar.is_file():
        raise FileNotFoundError(f"Missing PZ Java runtime or projectzomboid.jar under {pz_dir}")

    class_dir = _ensure_compiled_extractor(pz_jar, cfg)
    cp = f"{pz_jar}{os.pathsep}{class_dir}"
    cmd = [
        str(java_bin),
        "--enable-native-access=ALL-UNNAMED",
        f"-Djava.library.path={natives_dir}",
        "-cp",
        cp,
        "PzJassimpExtract",
        str(p),
        str(int(take_index)),
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=90)
    if proc.returncode != 0:
        err = (proc.stderr or proc.stdout or "").strip()[-1200:]
        raise RuntimeError(f"Jassimp failed to import '{p.name}': {err}")

    # Parse last JSON line (ignore any JVM warnings on stdout if present)
    json_line = ""
    for ln in reversed(proc.stdout.splitlines()):
        s = ln.strip()
        if s.startswith("{") and s.endswith("}"):
            json_line = s
            break
    if not json_line:
        raise RuntimeError(f"Jassimp extractor produced no JSON payload for '{p.name}'")

    data: dict[str, Any] = json.loads(json_line)
    num_anims = int(data.get("num_animations") or 0)
    if num_anims <= 0:
        raise ValueError(
            f"'{p.name}' contains 0 animation tracks (static mesh only). Export with animation/keyframes enabled."
        )

    takes_raw = data.get("takes") or []
    takes: list[SourceTakeInfo] = []
    for tk in takes_raw:
        tps = float(tk.get("ticks_per_second") or 0.0)
        if tps <= 0.0:
            tps = 30.0 if p.suffix.lower() == ".fbx" else 1.0
        dur_ticks = float(tk.get("duration") or 0.0)
        dur_sec = dur_ticks / tps if tps > 0 else dur_ticks
        takes.append(SourceTakeInfo(
            index=int(tk.get("index") or 0),
            name=str(tk.get("name") or f"Take_{tk.get('index', 0)}"),
            duration_sec=dur_sec,
            fps=30.0 if tps <= 1.0 else min(120.0, tps),
            channel_count=int(tk.get("channels") or 0),
        ))

    if take_index < 0 or take_index >= len(takes):
        raise IndexError(f"take_index={take_index} out of range (file has {len(takes)} take(s))")

    chosen_tk_raw = takes_raw[take_index]
    tps = float(chosen_tk_raw.get("ticks_per_second") or 0.0)
    if tps <= 0.0:
        # glTF2 in Assimp often reports ticksPerSecond=1000 or 1.0; FBX defaults to 24/30
        tps = 30.0 if p.suffix.lower() == ".fbx" else 1.0

    node_order: list[str] = []
    nodes: dict[str, SourceNode] = {}
    for nd in data.get("nodes") or []:
        nname = str(nd.get("name") or "")
        if not nname:
            continue
        if nname in nodes:
            # Keep first occurrence to preserve hierarchy determinism
            continue
        parent = nd.get("parent")
        parent_str = str(parent) if (parent is not None and str(parent) in nodes) else None
        mv = nd.get("m") or [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
        mat: Mat4 = (
            (float(mv[0]), float(mv[1]), float(mv[2]), float(mv[3])),
            (float(mv[4]), float(mv[5]), float(mv[6]), float(mv[7])),
            (float(mv[8]), float(mv[9]), float(mv[10]), float(mv[11])),
            (float(mv[12]), float(mv[13]), float(mv[14]), float(mv[15])),
        )
        nodes[nname] = SourceNode(name=nname, parent=parent_str, rest_matrix=mat)
        node_order.append(nname)
        if parent_str:
            nodes[parent_str].children.append(nname)

    tracks: dict[str, SourceTrack] = {}
    max_t = 0.0
    for ch in data.get("channels") or []:
        bn = str(ch.get("bone") or "")
        if not bn:
            continue
        tr = SourceTrack(bone=bn)
        for row in ch.get("pos") or []:
            t_s = float(row[0]) / tps
            tr.positions.append((t_s, (float(row[1]), float(row[2]), float(row[3]))))
            if t_s > max_t:
                max_t = t_s
        for row in ch.get("rot") or []:
            t_s = float(row[0]) / tps
            tr.rotations.append((t_s, q_norm((float(row[1]), float(row[2]), float(row[3]), float(row[4])))))
            if t_s > max_t:
                max_t = t_s
        for row in ch.get("scale") or []:
            t_s = float(row[0]) / tps
            tr.scales.append((t_s, (float(row[1]), float(row[2]), float(row[3]))))
        if tr.positions or tr.rotations or tr.scales:
            tracks[bn] = tr

    if not tracks:
        raise ValueError(f"Take {take_index} in '{p.name}' has 0 animated bone channels")

    dur_sec = takes[take_index].duration_sec
    if dur_sec <= 1e-5 and max_t > 0.0:
        dur_sec = max_t

    return SourceAnimation(
        name=takes[take_index].name or p.stem,
        format=p.suffix.lower().lstrip("."),
        duration_sec=dur_sec,
        fps=takes[take_index].fps,
        node_order=node_order,
        nodes=nodes,
        tracks=tracks,
        takes=takes,
        take_index=take_index,
        source_path=p,
    )
