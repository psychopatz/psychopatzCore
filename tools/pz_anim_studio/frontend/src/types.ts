export type BodyType = 'male' | 'female' | 'none';
export type ActorKey = 'actor_a' | 'actor_b';
export type GizmoMode = 'select' | 'rotate' | 'ik' | 'place_b';
export type CameraPreset = 'iso' | 'front' | 'side' | 'back' | 'top' | 'closeup' | 'portrait' | 'reset' | 'frame';
export type IkLimb = 'left_arm' | 'right_arm' | 'left_leg' | 'right_leg' | 'head_look_at';

export interface BodyMeshPayload {
  name: string;
  vertex_count: number;
  triangle_count: number;
  vertices: number[];
  uvs?: number[];
  triangles: number[];
  skin_bones: string[];
  offset_matrices: number[][];
  weights: [number, number][][];
}

export interface ClipFrame {
  pos: Record<string, [number, number, number]>;
  mats: Record<string, number[]>;
}

export interface AnimSetXmlItem {
  name: string;
  anim_name: string;
  source: string;
  actor_set: string;
  state_dir: string;
  looped: boolean;
  speed_scale: number;
  conditions: string[];
  path: string;
}

export interface AutoPairInfo {
  clip_b: string;
  name_b: string;
  offset_b: [number, number, number];
  yaw_b_deg: number;
}

export interface ClipPayload {
  name: string;
  path: string;
  mtime: number;
  duration_sec: number;
  segments: [string, string, string, number][];
  frames: ClipFrame[];
  xml_meta?: AnimSetXmlItem;
  auto_pair?: AutoPairInfo;
  info?: {
    duration_sec: number;
    keyframe_count: number;
    approx_fps: number;
    is_seamless_loop: boolean;
    loop_seam_max_deg: number;
    hemisphere_flips: number;
    pelvis_drift_xyz: number[];
    most_active_bones: { bone: string; total_deg: number }[];
  };
}

export interface CatalogItem {
  name: string;
  kind: 'x' | 'xml';
  mod: string;
  anim_name: string;
  actor_set?: string;
  state_dir?: string;
  looped?: boolean;
  speed_scale?: number;
  conditions?: string[];
  rel_path?: string;
  path: string;
  mtime?: number;
}

export interface ClipSearchItem {
  name: string;
  path: string;
  source?: string;
  scope?: string;
}

export interface BoneRotationSpec {
  bone: string;
  pitch_deg: number;
  yaw_deg: number;
  roll_deg: number;
  space?: 'world' | 'local';
}

export interface IkEntrySpec {
  limb: string;
  target: [number, number, number];
  pole?: [number, number, number];
  weight?: number;
}

export interface KeyframeSpec {
  t_sec: number;
  easing?: string;
  base_pose?: string;
  base_t_sec?: number;
  pelvis_offset?: [number, number, number];
  root_yaw_deg?: number;
  look_at?: [number, number, number];
  rotations?: BoneRotationSpec[];
  ik?: IkEntrySpec[];
}

export interface ActorDraft {
  enabled?: boolean;
  clip_name: string;
  base_clip: string;
  fps: number;
  loop: boolean;
  ground_feet: boolean;
  zero_root_xy: boolean;
  mirror: boolean;
  keyframes: KeyframeSpec[];
}

export interface DraftState {
  actor_a: ActorDraft;
  actor_b: ActorDraft;
  offset_b: [number, number, number];
  yaw_b_deg: number;
  body_a: BodyType;
  body_b: BodyType;
}

export interface PuppetOperaCoupling {
  attachTo: string;
  offsetRight: number;
  offsetForward: number;
  offsetZ: number;
  facingMode: string;
  disableCollision: boolean;
  groundedCheck: boolean;
}

export interface HandContactMetric {
  bone: string;
  dist: number;
}

export interface PairFrameMetrics {
  head_dist: number | null;
  head_nub_dist: number | null;
  torso_clearance: number | null;
  torso_clipping: boolean;
  pelvis_dist: number | null;
  a_l_hand_contact: HandContactMetric | null;
  a_r_hand_contact: HandContactMetric | null;
  b_l_hand_contact: HandContactMetric | null;
  b_r_hand_contact: HandContactMetric | null;
  a_min_foot_y: number;
  b_min_foot_y: number;
  warnings: string[];
}

export interface DraftPreviewResponse {
  draft: DraftState;
  clip_a: ClipPayload;
  clip_b: ClipPayload | null;
  pair_metrics: PairFrameMetrics[];
  coupling: PuppetOperaCoupling;
  can_undo: boolean;
  can_redo: boolean;
}

export interface LiveSessionStatus {
  revision: number;
  clip_a: string | null;
  clip_b: string | null;
  offset_b: [number, number, number];
  yaw_b_deg: number;
  note: string;
  updated_at: number;
  clip_a_mtime: number;
  clip_b_mtime: number;
  watched_a_mtime: number;
  watched_b_mtime: number;
  recent_clips: { name: string; path: string; note: string; updated_at: number }[];
}

export interface ExportFileEntry {
  path: string;
  kind: string;
  action: 'create' | 'update';
  bytes?: number;
  clip_name?: string;
  duration_sec?: number;
  diff_preview: string;
}

export interface ExportResponse {
  ok: boolean;
  dry_run: boolean;
  mode: string;
  mod_root: string;
  coupling: PuppetOperaCoupling;
  files_count: number;
  files: ExportFileEntry[];
}

export interface ImportTakeInfo {
  index: number;
  name: string;
  duration_sec: number;
  fps: number;
  channel_count: number;
}

export interface ImportInspectResult {
  ok: boolean;
  source_path: string;
  name: string;
  format: string;
  duration_sec: number;
  fps: number;
  take_index: number;
  takes: ImportTakeInfo[];
  detected_rig: string;
  mapped_count: number;
  total_core_pz_bones: number;
  mapped_bones: Record<string, string>;
  unmapped_animated_source_bones: string[];
  missing_pz_bones: string[];
  source_bones: string[];
  detected_axes: {
    up: string;
    left: string;
    forward: string;
    source_hips_height: number;
  };
}

export interface ImportConvertResult {
  ok: boolean;
  clip_name: string;
  output_path: string;
  source_path: string;
  format: string;
  duration_sec: number;
  fps: number;
  frame_count: number;
  detected_rig: string;
  mapped_count: number;
  total_core_pz_bones: number;
  mapped_bones: Record<string, string>;
  missing_pz_bones: string[];
  detected_axes: {
    up: string;
    left: string;
    forward: string;
    source_hips_height: number;
    applied_scale: number;
  };
  jassimp?: { ok: boolean; error?: string };
  clip_payload?: ClipPayload;
}
