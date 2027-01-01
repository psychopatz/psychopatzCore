import type {
  AnimSetXmlItem,
  BodyMeshPayload,
  CatalogItem,
  ClipPayload,
  ClipSearchItem,
  DraftPreviewResponse,
  DraftState,
  ExportResponse,
  FaceAssetsStatus,
  FaceCatalogResponse,
  FeelingIntensity,
  ImportConvertResult,
  ImportInspectResult,
  LiveSessionStatus,
  PairFrameMetrics,
  PuppetOperaCoupling,
  SpeechCadenceResult,
} from './types';

async function jsonFetch<T>(url: string, init?: RequestInit): Promise<T> {
  const res = await fetch(url, init);
  const data = await res.json();
  if (!res.ok) {
    throw new Error(data?.error || `HTTP ${res.status}`);
  }
  return data as T;
}

function postJson<T>(url: string, body: unknown): Promise<T> {
  return jsonFetch<T>(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
}

export const api = {
  getBodyMesh(body: 'male' | 'female'): Promise<BodyMeshPayload> {
    return jsonFetch(`/api/body_mesh?body=${encodeURIComponent(body)}`);
  },

  searchClips(query: string, scope = 'all', limit = 80): Promise<{ total_matches: number; clips: ClipSearchItem[] }> {
    return jsonFetch(
      `/api/clips?q=${encodeURIComponent(query)}&scope=${encodeURIComponent(scope)}&limit=${limit}`
    );
  },

  searchAnimSets(query: string, scope = 'mod', limit = 100): Promise<{ total_matches: number; animsets: AnimSetXmlItem[] }> {
    return jsonFetch(
      `/api/animsets?q=${encodeURIComponent(query)}&scope=${encodeURIComponent(scope)}&limit=${limit}`
    );
  },

  searchCatalog(
    query: string,
    scope: 'mods' | 'vanilla' | 'all' = 'mods',
    kind: 'all' | 'x' | 'xml' = 'all',
    modFilter = '',
    limit = 150,
    sort: 'newest' | 'oldest' | 'name' = 'newest',
    refresh = false
  ): Promise<{ mods: string[]; sort?: string; total_matches: number; items: CatalogItem[] }> {
    const qs = new URLSearchParams({
      q: query,
      scope,
      kind,
      mod: modFilter,
      sort,
      limit: String(limit),
    });
    if (refresh) qs.set('refresh', '1');
    return jsonFetch(`/api/catalog?${qs.toString()}`);
  },

  getClipFrames(clipRef: string): Promise<ClipPayload> {
    return jsonFetch(`/api/clip_frames?clip=${encodeURIComponent(clipRef)}`);
  },

  getLiveStatus(clipAPath?: string, clipBPath?: string): Promise<LiveSessionStatus> {
    const qs = new URLSearchParams();
    if (clipAPath) qs.set('clipA', clipAPath);
    if (clipBPath) qs.set('clipB', clipBPath);
    return jsonFetch(`/api/live_status?${qs.toString()}`);
  },

  getPairMetrics(
    clipA: string,
    clipB: string,
    offsetB: [number, number, number],
    yawBDeg: number,
    sampleCount = 36
  ): Promise<{ coupling: PuppetOperaCoupling; frames: PairFrameMetrics[] }> {
    return postJson('/api/pair_metrics', {
      clip_a: clipA,
      clip_b: clipB,
      offset_b: offsetB,
      yaw_b_deg: yawBDeg,
      sample_count: sampleCount,
    });
  },

  getDraftState(): Promise<{ draft: DraftState; can_undo: boolean; can_redo: boolean; coupling: PuppetOperaCoupling }> {
    return jsonFetch('/api/draft/state');
  },

  setDraft(draft: Partial<DraftState>, pushUndo = true): Promise<DraftPreviewResponse> {
    return postJson('/api/draft/set', { draft, push_undo: pushUndo });
  },

  previewDraft(draft?: DraftState): Promise<DraftPreviewResponse> {
    return postJson('/api/draft/preview', draft ? { draft } : {});
  },

  updateKeyframe(
    actor: 'actor_a' | 'actor_b',
    keyframeIndex: number,
    patch: Record<string, unknown>,
    pushUndo = true
  ): Promise<DraftPreviewResponse> {
    return postJson('/api/draft/update_keyframe', {
      actor,
      keyframe_index: keyframeIndex,
      patch,
      push_undo: pushUndo,
    });
  },

  solveIk(
    actor: 'actor_a' | 'actor_b',
    keyframeIndex: number,
    limb: string,
    target: [number, number, number],
    pushUndo = false
  ): Promise<DraftPreviewResponse> {
    return postJson('/api/draft/solve_ik', {
      actor,
      keyframe_index: keyframeIndex,
      limb,
      target,
      push_undo: pushUndo,
    });
  },

  undoDraft(): Promise<DraftPreviewResponse> {
    return postJson('/api/draft/undo', {});
  },

  redoDraft(): Promise<DraftPreviewResponse> {
    return postJson('/api/draft/redo', {});
  },

  saveDraft(outputPathA: string, outputPathB?: string): Promise<{ written_a: string; written_b: string | null }> {
    return postJson('/api/draft/save', {
      output_path_a: outputPathA,
      output_path_b: outputPathB || null,
    });
  },

  exportProjectHoomans(payload: Record<string, unknown>): Promise<ExportResponse> {
    return postJson('/api/export/project_hoomans', payload);
  },

  importInspect(payload: Record<string, unknown>): Promise<ImportInspectResult> {
    return postJson('/api/import/inspect', payload);
  },

  importConvert(payload: Record<string, unknown>): Promise<ImportConvertResult> {
    return postJson('/api/import/convert', payload);
  },

  getFaceCatalog(): Promise<FaceCatalogResponse> {
    return jsonFetch('/api/face_catalog');
  },

  getFaceAssetsStatus(): Promise<FaceAssetsStatus> {
    return jsonFetch('/api/face_assets/status');
  },

  regenerateFaceAssets(): Promise<{ ok: boolean; count: number; output_root: string }> {
    return postJson('/api/face_assets/regenerate', {});
  },

  buildSpeechCadence(
    text: string,
    wordsPerSec = 15,
    feeling = 'calm',
    intensity: FeelingIntensity = 'moderate'
  ): Promise<SpeechCadenceResult> {
    return postJson('/api/face_speech/cadence', { text, words_per_sec: wordsPerSec, feeling, intensity });
  },
};
