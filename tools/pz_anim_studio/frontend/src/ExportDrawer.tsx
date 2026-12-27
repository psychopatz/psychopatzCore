import React, { useState } from 'react';
import { api } from './api';
import type { ExportResponse, PuppetOperaCoupling } from './types';

interface ExportDrawerProps {
  open: boolean;
  onClose: () => void;
  useDraft: boolean;
  clipARef: string;
  clipBRef: string;
  clipAName: string;
  clipBName: string;
  offsetB: [number, number, number];
  yawBDeg: number;
  coupling: PuppetOperaCoupling | null;
}

type ModPreset = 'project_hoomans' | 'psychopatz_core' | 'custom';
type ExportMode = 'puppet_opera' | 'portrait' | 'unified_expression' | 'animation_scene' | 'upper_action' | 'animation_pack';

const MOD_ROOTS: Record<Exclude<ModPreset, 'custom'>, string> = {
  project_hoomans: '/home/psychopatz/Zomboid/Workshop/ProjectHoomans',
  psychopatz_core: '/home/psychopatz/Zomboid/Workshop/psychopatzCore',
};

export const ExportDrawer: React.FC<ExportDrawerProps> = (props) => {
  const [modPreset, setModPreset] = useState<ModPreset>('project_hoomans');
  const [modRoot, setModRoot] = useState(MOD_ROOTS.project_hoomans);
  const [mode, setMode] = useState<ExportMode>('puppet_opera');
  const [subfolder, setSubfolder] = useState('PNC_Social');
  const [style, setStyle] = useState('social_kiss');
  const [portraitState, setPortraitState] = useState('custom_emote');
  const [roleA, setRoleA] = useState('Initiator');
  const [roleB, setRoleB] = useState('Partner');
  const [phase, setPhase] = useState('kiss');
  const [xmlPrefix, setXmlPrefix] = useState('PNC_SocialKiss');
  const [beatMode, setBeatMode] = useState<'timed' | 'sustained' | 'locomotive'>('timed');
  const [loopedPortrait, setLoopedPortrait] = useState(false);
  const [blueprintId, setBlueprintId] = useState('social.kiss_custom');
  const [label, setLabel] = useState('Custom Paired Scene');
  const [writeLua, setWriteLua] = useState(true);
  const [boneMask, setBoneMask] = useState('upper_body');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const [result, setResult] = useState<ExportResponse | null>(null);

  if (!props.open) return null;

  const selectPreset = (next: ModPreset) => {
    setModPreset(next);
    setResult(null);
    if (next === 'psychopatz_core') {
      setModRoot(MOD_ROOTS.psychopatz_core);
      setMode('portrait');
      setSubfolder('PNC_Portrait');
      setXmlPrefix('');
      setWriteLua(false);
    } else if (next === 'project_hoomans') {
      setModRoot(MOD_ROOTS.project_hoomans);
      setMode('puppet_opera');
      setSubfolder('PNC_Social');
      setXmlPrefix('PNC_SocialKiss');
      setWriteLua(true);
    }
  };

  const runExport = async (dryRun: boolean) => {
    setBusy(true);
    setErr('');
    try {
      const res = await api.exportProjectHoomans({
        mod_root: modRoot,
        mode,
        use_draft: props.useDraft,
        clip_a: props.useDraft ? undefined : props.clipARef,
        clip_b: props.useDraft ? undefined : (mode === 'portrait' ? undefined : (props.clipBRef || undefined)),
        clip_a_name: props.clipAName || 'PNC_CustomA',
        clip_b_name: mode === 'portrait' ? undefined : (props.clipBName || undefined),
        subfolder,
        style,
        portrait_state: (mode === 'portrait' || mode === 'unified_expression') ? portraitState : undefined,
        role_a: roleA,
        role_b: roleB,
        phase,
        xml_prefix: xmlPrefix.trim() || undefined,
        beat_mode: beatMode,
        looped: mode === 'portrait' ? loopedPortrait : undefined,
        offset_b: props.offsetB,
        yaw_b_deg: props.yawBDeg,
        blueprint_id: blueprintId,
        label,
        write_lua: mode === 'portrait' ? false : writeLua,
        bone_mask_preset: boneMask,
        dry_run: dryRun,
      });
      setResult(res);
    } catch (e) {
      setErr(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="drawer-backdrop" onClick={props.onClose}>
      <div className="drawer-panel" onClick={(e) => e.stopPropagation()}>
        <div className="drawer-head">
          <div>
            <div style={{ fontWeight: 700, color: '#4ec6ff', fontSize: 14 }}>
              Export to Mod Pipeline (ProjectHoomans / PsychopatzCore)
            </div>
            <div style={{ fontSize: 11, color: '#8a9bb8' }}>
              Source: {props.useDraft ? 'Current 3D Studio Draft' : `${props.clipARef}${props.clipBRef ? ' + ' + props.clipBRef : ''}`}
            </div>
          </div>
          <button onClick={props.onClose}>✕ Close</button>
        </div>

        <div className="drawer-body">
          <div className="card">
            <h3>Target Mod (PH vs Core)</h3>
            <div className="row" style={{ marginBottom: 6 }}>
              <button
                className={modPreset === 'project_hoomans' ? 'primary' : ''}
                onClick={() => selectPreset('project_hoomans')}
              >
                ProjectHoomans (PH)
              </button>
              <button
                className={modPreset === 'psychopatz_core' ? 'primary' : ''}
                onClick={() => selectPreset('psychopatz_core')}
              >
                PsychopatzCore (Portrait / Shared)
              </button>
              <button
                className={modPreset === 'custom' ? 'primary' : ''}
                onClick={() => selectPreset('custom')}
              >
                Custom
              </button>
            </div>
            <label className="field-label">Mod Root Directory</label>
            <input
              type="text"
              value={modRoot}
              onChange={(e) => {
                setModRoot(e.target.value);
                setModPreset('custom');
              }}
            />
            <div className="row">
              <div>
                <label className="field-label">Pipeline Target</label>
                <select value={mode} onChange={(e) => setMode(e.target.value as ExportMode)}>
                  <option value="puppet_opera">Puppet Opera (Paired / Multi-Actor)</option>
                  <option value="portrait">Portrait Panel (PNCPortraitState)</option>
                  <option value="unified_expression">Unified Expression (Core Portrait + PH Live + Auto-Register Lua)</option>
                  <option value="animation_scene">Animation Studio (Single-NPC Scene)</option>
                  <option value="upper_action">Upper-Body Masked Overlay</option>
                  <option value="animation_pack">Animation Pack Module</option>
                </select>
              </div>
              <div>
                <label className="field-label">anims_X/Bob Subfolder</label>
                <input type="text" value={subfolder} onChange={(e) => setSubfolder(e.target.value)} />
              </div>
            </div>
          </div>

          <div className="card">
            <h3>{mode === 'portrait' ? 'PsychopatzCore Portrait Variables' : 'AnimSet Variables & Blueprint'}</h3>

            {mode === 'portrait' ? (
              <>
                <div className="row">
                  <div>
                    <label className="field-label">PNCPortraitState (e.g. wink, kiss, salute)</label>
                    <input
                      type="text"
                      value={portraitState}
                      onChange={(e) => setPortraitState(e.target.value)}
                    />
                  </div>
                  <div>
                    <label className="field-label">XML Node Name (optional)</label>
                    <input
                      type="text"
                      value={xmlPrefix}
                      placeholder="Auto: PNC_Portrait<State>"
                      onChange={(e) => setXmlPrefix(e.target.value)}
                    />
                  </div>
                </div>
                <label className="chk" style={{ marginTop: 6 }}>
                  <input
                    type="checkbox"
                    checked={loopedPortrait}
                    onChange={(e) => setLoopedPortrait(e.target.checked)}
                  />
                  Looped Portrait Idle (unchecked = one-shot emote with EarlyTransitionOut)
                </label>
                <div className="mono" style={{ marginTop: 6, fontSize: 10.5, color: '#5be09d' }}>
                  Play in Portrait via: model:setVariable(&quot;PNCPortrait&quot;, &quot;true&quot;); model:setVariable(&quot;PNCPortraitState&quot;, &quot;{portraitState}&quot;)
                </div>
              </>
            ) : (
              <>
                <div className="row">
                  <div>
                    <label className="field-label">PNC_AnimStyle</label>
                    <input type="text" value={style} onChange={(e) => setStyle(e.target.value)} />
                  </div>
                  <div>
                    <label className="field-label">PNC_AnimPhase</label>
                    <input type="text" value={phase} onChange={(e) => setPhase(e.target.value)} />
                  </div>
                  <div>
                    <label className="field-label">XML Prefix</label>
                    <input type="text" value={xmlPrefix} onChange={(e) => setXmlPrefix(e.target.value)} />
                  </div>
                </div>

                {mode === 'puppet_opera' && (
                  <>
                    <div className="row">
                      <div>
                        <label className="field-label">Role A</label>
                        <input type="text" value={roleA} onChange={(e) => setRoleA(e.target.value)} />
                      </div>
                      <div>
                        <label className="field-label">Role B</label>
                        <input type="text" value={roleB} onChange={(e) => setRoleB(e.target.value)} />
                      </div>
                      <div>
                        <label className="field-label">Beat Mode</label>
                        <select value={beatMode} onChange={(e) => setBeatMode(e.target.value as typeof beatMode)}>
                          <option value="timed">timed (once)</option>
                          <option value="sustained">sustained (loop)</option>
                          <option value="locomotive">locomotive (walk)</option>
                        </select>
                      </div>
                    </div>
                    {props.coupling && (
                      <div className="mono" style={{ marginTop: 6, fontSize: 10.5, color: '#5be09d' }}>
                        Coupling: offsetForward={props.coupling.offsetForward}, offsetRight={props.coupling.offsetRight}, facingMode=&quot;{props.coupling.facingMode}&quot;
                      </div>
                    )}
                  </>
                )}

                {mode === 'upper_action' && (
                  <>
                    <label className="field-label">Bone Mask Preset</label>
                    <select value={boneMask} onChange={(e) => setBoneMask(e.target.value)}>
                      <option value="upper_body">upper_body</option>
                      <option value="arms_only">arms_only</option>
                      <option value="right_arm">right_arm</option>
                      <option value="left_arm">left_arm</option>
                      <option value="head_only">head_only</option>
                    </select>
                  </>
                )}

                <div className="row">
                  <div>
                    <label className="field-label">Blueprint / Scene ID</label>
                    <input type="text" value={blueprintId} onChange={(e) => setBlueprintId(e.target.value)} />
                  </div>
                  <div>
                    <label className="field-label">Display Label</label>
                    <input type="text" value={label} onChange={(e) => setLabel(e.target.value)} />
                  </div>
                </div>

                <label className="chk" style={{ marginTop: 6 }}>
                  <input type="checkbox" checked={writeLua} onChange={(e) => setWriteLua(e.target.checked)} />
                  Generate auto-loaded Kahlua2-safe Lua registration file
                </label>
              </>
            )}
          </div>

          <div className="row">
            <button className="primary" disabled={busy} onClick={() => runExport(true)}>
              {busy ? 'Working...' : 'Preview Dry-Run Diff'}
            </button>
            <button className="good" disabled={busy} onClick={() => runExport(false)}>
              {busy ? 'Writing...' : `Write to ${modPreset === 'psychopatz_core' ? 'PsychopatzCore' : 'Mod'}`}
            </button>
          </div>

          {err && <div style={{ color: '#ff6b7a', fontSize: 11.5 }}>{err}</div>}

          {result && (
            <div className="card">
              <h3>
                {result.dry_run ? 'Dry-Run Preview' : 'Exported Successfully'} ({result.files_count} files)
              </h3>
              {result.files.map((f) => (
                <div key={f.path} style={{ marginBottom: 8 }}>
                  <div className="mono" style={{ fontSize: 10.5, color: f.action === 'create' ? '#5be09d' : '#f4c45d' }}>
                    [{f.action.toUpperCase()}] {f.kind}: {f.path}
                  </div>
                  {f.diff_preview && <div className="diff-box">{f.diff_preview}</div>}
                </div>
              ))}
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
