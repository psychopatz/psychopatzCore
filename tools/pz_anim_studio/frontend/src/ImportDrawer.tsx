import React, { useRef, useState } from 'react';
import { api } from './api';
import type { ClipPayload, ImportConvertResult, ImportInspectResult } from './types';

interface ImportDrawerProps {
  open: boolean;
  onClose: () => void;
  onImportedPreview: (payload: ClipPayload, outputPath: string, clipName: string) => void;
  onOpenExport: () => void;
}

function arrayBufferToBase64(buffer: ArrayBuffer): string {
  const bytes = new Uint8Array(buffer);
  let binary = '';
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

export const ImportDrawer: React.FC<ImportDrawerProps> = ({
  open,
  onClose,
  onImportedPreview,
  onOpenExport,
}) => {
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const [dragOver, setDragOver] = useState(false);
  const [sourcePath, setSourcePath] = useState('');
  const [clipName, setClipName] = useState('');
  const [inspectRes, setInspectRes] = useState<ImportInspectResult | null>(null);
  const [convertRes, setConvertRes] = useState<ImportConvertResult | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');

  // Retarget & Dance Post-Processing Controls
  const [takeIndex, setTakeIndex] = useState(0);
  const [rigProfile, setRigProfile] = useState<'auto' | 'mixamo' | 'unity_vrm' | 'unreal' | 'bvh_cmu' | 'pz_bip01'>('auto');
  const [sourceUp, setSourceUp] = useState('auto');
  const [sourceForward, setSourceForward] = useState('auto');
  const [armRestRoll, setArmRestRoll] = useState(0);
  const [inPlace, setInPlace] = useState(true);
  const [groundFeet, setGroundFeet] = useState(true);
  const [makeLoop, setMakeLoop] = useState(true);
  const [mirror, setMirror] = useState(false);
  const [speedScale, setSpeedScale] = useState(1.0);
  const [fps, setFps] = useState(30);
  const [trimStart, setTrimStart] = useState('0');
  const [trimEnd, setTrimEnd] = useState('');
  const [showBoneMap, setShowBoneMap] = useState(false);
  const [boneOverrides, setBoneOverrides] = useState<Record<string, string>>({});

  if (!open) return null;

  const inspectFile = async (params: { source_path?: string; file_base64?: string; filename?: string }) => {
    setBusy(true);
    setErr('');
    setConvertRes(null);
    try {
      const res = await api.importInspect({
        ...params,
        take_index: takeIndex,
        rig_profile: rigProfile,
        source_up: sourceUp,
        source_forward: sourceForward,
        bone_map_overrides: Object.keys(boneOverrides).length > 0 ? boneOverrides : undefined,
      });
      setInspectRes(res);
      setSourcePath(res.source_path);
      if (!clipName) {
        const stem = (res.name || 'Imported_Anim').replace(/[^A-Za-z0-9_]+/g, '_');
        setClipName(stem.startsWith('PNC_') ? stem : `PNC_${stem}`);
      }
      setTakeIndex(res.take_index || 0);
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  };

  const handleFileSelected = async (file: File) => {
    const buf = await file.arrayBuffer();
    const b64 = arrayBufferToBase64(buf);
    const stem = file.name.replace(/\.[^.]+$/, '').replace(/[^A-Za-z0-9_]+/g, '_');
    setClipName(stem.startsWith('PNC_') ? stem : `PNC_${stem}`);
    await inspectFile({ file_base64: b64, filename: file.name });
  };

  const applyDancePreset = () => {
    setInPlace(true);
    setGroundFeet(true);
    setMakeLoop(true);
    setFps(30);
    setSpeedScale(1.0);
  };

  const runConvert = async () => {
    if (!sourcePath.trim()) {
      setErr('Drop a .fbx / .glb / .gltf / .bvh file or enter a local path first.');
      return;
    }
    setBusy(true);
    setErr('');
    try {
      const res = await api.importConvert({
        source_path: sourcePath.trim(),
        clip_name: clipName.trim() || undefined,
        take_index: takeIndex,
        rig_profile: rigProfile,
        source_up: sourceUp,
        source_forward: sourceForward,
        arm_rest_roll_deg: armRestRoll,
        in_place: inPlace,
        ground_feet: groundFeet,
        make_loop: makeLoop,
        mirror,
        speed_scale: speedScale,
        fps,
        trim_start_sec: Number(trimStart) || 0,
        trim_end_sec: trimEnd.trim() !== '' ? Number(trimEnd) : undefined,
        bone_map_overrides: Object.keys(boneOverrides).length > 0 ? boneOverrides : undefined,
        validate_jassimp: true,
      });
      setConvertRes(res);
      if (res.clip_payload) {
        onImportedPreview(res.clip_payload, res.output_path, res.clip_name);
      }
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-panel" style={{ width: 620, maxHeight: '90vh' }} onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <h2>Import 3D Animation (.fbx / .glb / .gltf / .bvh → PZ .x)</h2>
          <button onClick={onClose}>Close</button>
        </div>

        <div className="modal-body" style={{ overflowY: 'auto', padding: 14, display: 'flex', flexDirection: 'column', gap: 10 }}>
          {/* Drag-and-Drop Zone */}
          <div
            onDragOver={(e) => {
              e.preventDefault();
              setDragOver(true);
            }}
            onDragLeave={() => setDragOver(false)}
            onDrop={(e) => {
              e.preventDefault();
              setDragOver(false);
              const f = e.dataTransfer.files?.[0];
              if (f) handleFileSelected(f);
            }}
            onClick={() => fileInputRef.current?.click()}
            style={{
              border: `2px dashed ${dragOver ? '#4ec6ff' : '#324869'}`,
              background: dragOver ? 'rgba(78, 198, 255, 0.10)' : 'rgba(15, 24, 38, 0.7)',
              borderRadius: 8,
              padding: '16px 12px',
              textAlign: 'center',
              cursor: 'pointer',
            }}
          >
            <input
              ref={fileInputRef}
              type="file"
              accept=".fbx,.glb,.gltf,.bvh,.dae"
              style={{ display: 'none' }}
              onChange={(e) => {
                const f = e.target.files?.[0];
                if (f) handleFileSelected(f);
              }}
            />
            <div style={{ fontWeight: 600, color: '#cfe4ff', marginBottom: 4 }}>
              Drop Mixamo .fbx, .glb/.gltf, or .bvh here — or click to browse
            </div>
            <div style={{ fontSize: 11, color: '#7e93b2' }}>
              Zero Blender required · Uses PZ native Jassimp + pure-Python BVH world-space retargeting
            </div>
          </div>

          {/* Local Path Input */}
          <div className="row" style={{ gap: 6 }}>
            <input
              type="text"
              style={{ flex: 1 }}
              placeholder="/path/to/SalsaDancing.fbx or dance.bvh"
              value={sourcePath}
              onChange={(e) => setSourcePath(e.target.value)}
            />
            <button
              disabled={busy || !sourcePath.trim()}
              onClick={() => inspectFile({ source_path: sourcePath.trim() })}
            >
              Inspect
            </button>
          </div>

          {/* Detected Rig Summary */}
          {inspectRes && (
            <div className="card" style={{ padding: 10 }}>
              <div className="row" style={{ justifyContent: 'space-between', alignItems: 'center', marginBottom: 6 }}>
                <span style={{ color: '#58d68d', fontWeight: 600, fontSize: 12 }}>
                  Rig: {inspectRes.detected_rig.toUpperCase()} ({inspectRes.mapped_count}/{inspectRes.total_core_pz_bones} bones mapped)
                </span>
                <span style={{ color: '#8ba4c7', fontSize: 11 }}>
                  {inspectRes.format.toUpperCase()} · {inspectRes.duration_sec}s @ {inspectRes.fps}fps · Up={inspectRes.detected_axes.up}, Fwd={inspectRes.detected_axes.forward}
                </span>
              </div>

              {inspectRes.takes.length > 1 && (
                <div className="row" style={{ marginBottom: 6, alignItems: 'center', gap: 6 }}>
                  <label style={{ fontSize: 11, color: '#9bb2d1', minWidth: 60 }}>Take</label>
                  <select
                    style={{ flex: 1 }}
                    value={takeIndex}
                    onChange={(e) => setTakeIndex(Number(e.target.value))}
                  >
                    {inspectRes.takes.map((tk) => (
                      <option key={tk.index} value={tk.index}>
                        [{tk.index}] {tk.name} ({tk.duration_sec}s, {tk.channel_count} ch)
                      </option>
                    ))}
                  </select>
                </div>
              )}

              <button
                style={{ fontSize: 11, padding: '3px 8px' }}
                onClick={() => setShowBoneMap((v) => !v)}
              >
                {showBoneMap ? 'Hide Bone Mapping' : 'Inspect / Override Bone Mapping'}
              </button>

              {showBoneMap && (
                <div style={{ maxHeight: 150, overflowY: 'auto', marginTop: 8, fontSize: 11 }}>
                  {Object.entries(inspectRes.mapped_bones).map(([pzBone, srcBone]) => (
                    <div key={pzBone} className="row" style={{ gap: 6, marginBottom: 3, alignItems: 'center' }}>
                      <span style={{ width: 150, color: '#9fc5ff' }}>{pzBone}</span>
                      <select
                        style={{ flex: 1, fontSize: 11 }}
                        value={boneOverrides[pzBone] || srcBone}
                        onChange={(e) =>
                          setBoneOverrides((prev) => ({ ...prev, [pzBone]: e.target.value }))
                        }
                      >
                        {inspectRes.source_bones.map((sb) => (
                          <option key={sb} value={sb}>
                            {sb}
                          </option>
                        ))}
                      </select>
                    </div>
                  ))}
                </div>
              )}
            </div>
          )}

          {/* Output Name + Dance Preset */}
          <div className="row" style={{ gap: 6, alignItems: 'center' }}>
            <label style={{ fontSize: 11, color: '#9bb2d1', minWidth: 74 }}>Clip Name</label>
            <input
              type="text"
              style={{ flex: 1 }}
              placeholder="PNC_DanceSalsa"
              value={clipName}
              onChange={(e) => setClipName(e.target.value)}
            />
            <button className="primary" onClick={applyDancePreset} title="In-Place + Ground Feet + Seamless Loop + 30 FPS">
              Dance Loop Preset
            </button>
          </div>

          {/* Retarget & Axis Calibration */}
          <div className="card" style={{ padding: 10 }}>
            <div className="row" style={{ gap: 8, marginBottom: 8 }}>
              <label style={{ fontSize: 11, flex: 1 }}>
                Rig Profile
                <select value={rigProfile} onChange={(e) => setRigProfile(e.target.value as typeof rigProfile)}>
                  <option value="auto">Auto-Detect</option>
                  <option value="mixamo">Mixamo</option>
                  <option value="unity_vrm">Unity / VRM</option>
                  <option value="unreal">Unreal UE4/UE5</option>
                  <option value="bvh_cmu">BVH / CMU</option>
                  <option value="pz_bip01">PZ Bip01</option>
                </select>
              </label>
              <label style={{ fontSize: 11, flex: 1 }}>
                Source Forward
                <select value={sourceForward} onChange={(e) => setSourceForward(e.target.value)}>
                  <option value="auto">Auto</option>
                  <option value="+Z">+Z (Mixamo/glTF)</option>
                  <option value="-Z">-Z (PZ Native)</option>
                  <option value="+X">+X</option>
                  <option value="-X">-X</option>
                </select>
              </label>
              <label style={{ fontSize: 11, flex: 1 }}>
                Source Up
                <select value={sourceUp} onChange={(e) => setSourceUp(e.target.value)}>
                  <option value="auto">Auto</option>
                  <option value="Y">+Y</option>
                  <option value="Z">+Z (Blender/UE)</option>
                </select>
              </label>
            </div>

            <div className="row" style={{ gap: 10, marginBottom: 8, alignItems: 'center' }}>
              <label style={{ fontSize: 11, flex: 1 }}>
                Arm Rest Calibration ({armRestRoll}°)
                <input
                  type="range"
                  min={-45}
                  max={45}
                  step={1}
                  value={armRestRoll}
                  onChange={(e) => setArmRestRoll(Number(e.target.value))}
                />
              </label>
              <label style={{ fontSize: 11, width: 90 }}>
                Speed
                <input
                  type="number"
                  step={0.1}
                  min={0.2}
                  max={3.0}
                  value={speedScale}
                  onChange={(e) => setSpeedScale(Number(e.target.value) || 1.0)}
                />
              </label>
              <label style={{ fontSize: 11, width: 72 }}>
                FPS
                <input
                  type="number"
                  step={5}
                  min={10}
                  max={60}
                  value={fps}
                  onChange={(e) => setFps(Number(e.target.value) || 30)}
                />
              </label>
            </div>

            <div className="row" style={{ gap: 12, flexWrap: 'wrap', marginBottom: 8 }}>
              <label className="check-row" style={{ fontSize: 12 }}>
                <input type="checkbox" checked={inPlace} onChange={(e) => setInPlace(e.target.checked)} />
                In-Place (Zero XY Drift)
              </label>
              <label className="check-row" style={{ fontSize: 12 }}>
                <input type="checkbox" checked={groundFeet} onChange={(e) => setGroundFeet(e.target.checked)} />
                Ground Feet (Y=0.065)
              </label>
              <label className="check-row" style={{ fontSize: 12 }}>
                <input type="checkbox" checked={makeLoop} onChange={(e) => setMakeLoop(e.target.checked)} />
                Seamless Loop
              </label>
              <label className="check-row" style={{ fontSize: 12 }}>
                <input type="checkbox" checked={mirror} onChange={(e) => setMirror(e.target.checked)} />
                Mirror L ↔ R
              </label>
            </div>

            <div className="row" style={{ gap: 8 }}>
              <label style={{ fontSize: 11, flex: 1 }}>
                Trim Start (s)
                <input type="number" step={0.05} min={0} value={trimStart} onChange={(e) => setTrimStart(e.target.value)} />
              </label>
              <label style={{ fontSize: 11, flex: 1 }}>
                Trim End (s, blank = full)
                <input type="number" step={0.05} min={0} value={trimEnd} onChange={(e) => setTrimEnd(e.target.value)} />
              </label>
            </div>
          </div>

          {err && (
            <div style={{ color: '#ff8a8a', background: 'rgba(255,60,60,0.12)', padding: 8, borderRadius: 6, fontSize: 12 }}>
              {err}
            </div>
          )}

          {/* Convert Result Telemetry */}
          {convertRes && (
            <div
              className="card"
              style={{
                padding: 10,
                borderColor: convertRes.jassimp?.ok ? '#2f855a' : '#b7791f',
              }}
            >
              <div style={{ fontWeight: 600, fontSize: 12, color: '#68d391', marginBottom: 4 }}>
                Converted &amp; Loaded: {convertRes.clip_name}.x ({convertRes.duration_sec}s @ {convertRes.fps}fps)
              </div>
              <div style={{ fontSize: 11, color: '#a5bbd8' }}>
                PZ Jassimp: <strong style={{ color: convertRes.jassimp?.ok ? '#68d391' : '#f6ad55' }}>
                  {convertRes.jassimp?.ok ? 'PASS (Engine-Valid)' : 'Skipped / Warn'}
                </strong>
                {' · '}Scale: {convertRes.detected_axes.applied_scale}
                {' · '}Mapped: {convertRes.mapped_count}/{convertRes.total_core_pz_bones}
              </div>
              <div style={{ fontSize: 10, color: '#7a8ca8', marginTop: 4, wordBreak: 'break-all' }}>
                Saved: {convertRes.output_path}
              </div>
            </div>
          )}
        </div>

        <div className="modal-footer" style={{ display: 'flex', justifyContent: 'space-between', padding: 12 }}>
          <button onClick={onClose}>Close</button>
          <div className="row" style={{ gap: 8 }}>
            {convertRes && (
              <button
                className="good"
                onClick={() => {
                  onClose();
                  onOpenExport();
                }}
              >
                Export to ProjectHoomans →
              </button>
            )}
            <button className="primary" disabled={busy || !sourcePath.trim()} onClick={runConvert}>
              {busy ? 'Converting...' : 'Convert & Preview on Survivor'}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
};
