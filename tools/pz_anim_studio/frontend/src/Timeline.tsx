import React, { useRef } from 'react';
import type { ActorKey, DraftState } from './types';

interface TimelineProps {
  draft: DraftState;
  isPlaying: boolean;
  loop: boolean;
  speed: number;
  currentTime: number;
  duration: number;
  activeActor: ActorKey;
  selectedKfIdx: number;
  showOnionSkin: boolean;
  canUndo: boolean;
  canRedo: boolean;
  onTogglePlay: () => void;
  onStepFrame: (delta: number) => void;
  onSeek: (timeSec: number) => void;
  onSetSpeed: (speed: number) => void;
  onToggleLoop: () => void;
  onToggleOnionSkin: () => void;
  onSelectKeyframe: (actor: ActorKey, idx: number, tSec: number) => void;
  onRetimeKeyframe: (actor: ActorKey, idx: number, newTSec: number) => void;
  onAddKeyframe: () => void;
  onDuplicateKeyframe: () => void;
  onDeleteKeyframe: () => void;
  onChangeEasing: (easing: string) => void;
  onUndo: () => void;
  onRedo: () => void;
  onUtility: (util: 'mirror' | 'loop' | 'ground_feet' | 'zero_root_xy' | 'copy_ai_spec') => void;
}

export const Timeline: React.FC<TimelineProps> = (props) => {
  const dragRef = useRef<{ actor: ActorKey; idx: number; lane: HTMLDivElement } | null>(null);
  const safeDur = Math.max(0.05, props.duration);
  const pct = Math.max(0, Math.min(100, (props.currentTime / safeDur) * 100));

  const activeDraft = props.activeActor === 'actor_b' ? props.draft.actor_b : props.draft.actor_a;
  const activeKf = activeDraft.keyframes[props.selectedKfIdx] || activeDraft.keyframes[0];

  const handleLaneClick = (e: React.MouseEvent<HTMLDivElement>) => {
    const rect = e.currentTarget.getBoundingClientRect();
    const u = Math.max(0, Math.min(1, (e.clientX - rect.left) / Math.max(1, rect.width)));
    props.onSeek(u * safeDur);
  };

  const startDiamondDrag = (e: React.MouseEvent, actor: ActorKey, idx: number) => {
    e.stopPropagation();
    const lane = e.currentTarget.parentElement as HTMLDivElement | null;
    if (!lane) return;
    dragRef.current = { actor, idx, lane };

    const onMove = (me: MouseEvent) => {
      if (!dragRef.current) return;
      const rect = dragRef.current.lane.getBoundingClientRect();
      const u = Math.max(0, Math.min(1, (me.clientX - rect.left) / Math.max(1, rect.width)));
      props.onSeek(u * safeDur);
    };
    const onUp = (ue: MouseEvent) => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
      if (!dragRef.current) return;
      const rect = dragRef.current.lane.getBoundingClientRect();
      const u = Math.max(0, Math.min(1, (ue.clientX - rect.left) / Math.max(1, rect.width)));
      const newT = Math.round(u * safeDur * 100) / 100;
      props.onRetimeKeyframe(dragRef.current.actor, dragRef.current.idx, newT);
      dragRef.current = null;
    };
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
  };

  const renderTrack = (actor: ActorKey, label: string, colorClass: string) => {
    const actorDraft = actor === 'actor_b' ? props.draft.actor_b : props.draft.actor_a;
    const enabled = actor === 'actor_a' || Boolean(actorDraft.enabled);
    return (
      <div className="track-row" style={{ opacity: enabled ? 1 : 0.45 }}>
        <div className="track-label">
          <span style={{ color: actor === 'actor_a' ? '#4ec6ff' : '#c77dff' }}>{label}</span>
          <span style={{ fontSize: 10, color: '#7a8ca8' }}>{actorDraft.keyframes.length} kf</span>
        </div>
        <div className="track-lane" onClick={handleLaneClick}>
          <div className="playhead-line" style={{ left: `${pct}%` }} />
          {actorDraft.keyframes.map((kf, idx) => {
            const leftPct = Math.max(0, Math.min(100, (kf.t_sec / safeDur) * 100));
            const isSel = props.activeActor === actor && props.selectedKfIdx === idx;
            return (
              <div
                key={`${actor}-${idx}`}
                className={`kf-diamond ${colorClass} ${isSel ? 'selected' : ''}`}
                style={{ left: `${leftPct}%` }}
                title={`${label} KF#${idx} @ ${kf.t_sec.toFixed(2)}s (${kf.easing || 'smoothstep'})`}
                onClick={(e) => {
                  e.stopPropagation();
                  props.onSelectKeyframe(actor, idx, kf.t_sec);
                }}
                onMouseDown={(e) => startDiamondDrag(e, actor, idx)}
              />
            );
          })}
        </div>
      </div>
    );
  };

  return (
    <div className="timeline-dock">
      <div className="timeline-controls">
        <div className="toolbar-group">
          <button className="primary" onClick={props.onTogglePlay} title="Play / Pause [Space]">
            {props.isPlaying ? '⏸ Pause' : '▶ Play'}
          </button>
          <button onClick={() => props.onStepFrame(-1)} title="Previous Frame [←]">⏮</button>
          <button onClick={() => props.onStepFrame(1)} title="Next Frame [→]">⏭</button>
          <button className={props.loop ? 'active' : ''} onClick={props.onToggleLoop}>Loop</button>
          <select
            style={{ width: 64 }}
            value={props.speed}
            onChange={(e) => props.onSetSpeed(Number(e.target.value))}
          >
            <option value={0.1}>0.1x</option>
            <option value={0.25}>0.25x</option>
            <option value={0.5}>0.5x</option>
            <option value={1.0}>1.0x</option>
            <option value={1.5}>1.5x</option>
            <option value={2.0}>2.0x</option>
          </select>
          <span className="mono" style={{ fontSize: 11, color: '#b7c8e3', marginLeft: 4 }}>
            {props.currentTime.toFixed(2)}s / {safeDur.toFixed(2)}s
          </span>
        </div>

        <div className="toolbar-group">
          <button onClick={props.onAddKeyframe} title="Add Keyframe at Playhead [I]">+ KF [I]</button>
          <button onClick={props.onDuplicateKeyframe}>Dup KF</button>
          <button className="danger" onClick={props.onDeleteKeyframe} disabled={activeDraft.keyframes.length <= 2}>
            Del KF
          </button>
          <select
            style={{ width: 102 }}
            value={activeKf?.easing || 'smoothstep'}
            onChange={(e) => props.onChangeEasing(e.target.value)}
            title="Keyframe Easing"
          >
            <option value="smoothstep">smoothstep</option>
            <option value="linear">linear</option>
            <option value="ease_in">ease_in</option>
            <option value="ease_out">ease_out</option>
            <option value="sine">sine</option>
            <option value="overshoot">overshoot</option>
          </select>
          <button className={props.showOnionSkin ? 'active' : ''} onClick={props.onToggleOnionSkin}>
            Onion Skin
          </button>
        </div>

        <div className="toolbar-group">
          <button onClick={() => props.onUtility('mirror')}>Mirror L↔R</button>
          <button onClick={() => props.onUtility('loop')}>Seamless Loop</button>
          <button onClick={() => props.onUtility('ground_feet')}>Ground Feet</button>
          <button onClick={() => props.onUtility('zero_root_xy')}>Zero Root XY</button>
          <button className="good" onClick={() => props.onUtility('copy_ai_spec')}>Copy AI Spec</button>
          <button onClick={props.onUndo} disabled={!props.canUndo} title="Undo [Ctrl+Z]">↶</button>
          <button onClick={props.onRedo} disabled={!props.canRedo} title="Redo [Ctrl+Y]">↷</button>
        </div>
      </div>

      <div className="timeline-tracks">
        {renderTrack('actor_a', 'Actor A', 'actor-a')}
        {renderTrack('actor_b', 'Actor B', 'actor-b')}
      </div>
    </div>
  );
};
