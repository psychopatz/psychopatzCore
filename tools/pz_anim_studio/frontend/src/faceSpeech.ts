import * as THREE from 'three';
import type {
  BodyType,
  FaceOverlayState,
  FeelingFaceSpec,
  FeelingIntensity,
  ReflexBeat,
  ReflexSpec,
  SkinTone,
  SpeechBeat,
  SpeechCadenceResult,
  SpeechToken,
} from './types';

const STAGE_SPLIT_RE = /(\*[^*]+\*)/g;
const TOKEN_RE = /\S+/g;
const OPEN_VOWEL_RE = /[aouAOU]/;
const ANY_VOWEL_RE = /[aeiouyAEIOUY]+/g;

export const DEFAULT_CALM_FEELING: FeelingFaceSpec = {
  id: 'calm',
  label: 'Calm',
  family: 'baseline',
  upper: 'calm',
  resting_mouth: 'neutral',
  speak_half: 'talk_half',
  speak_wide: 'talk_wide',
  strong_wide: 'talk_wide',
  blink_gap_ms: [2600, 5200],
  blink_dur_ms: 135,
  preview_clip: 'PC_CalmNod',
  idle_clip: 'PC_IdleCalm',
  sample_line: 'Take a breath. We still have canned soup, clean bandages, and half a tank of gas left.',
};

/**
 * Deterministic client-side word-by-word reveal + emotive 2-stage lip-sync scheduler.
 * Mirrors `pz_anim_studio/face_assets.py:build_speech_cadence` 1:1.
 */
export function buildSpeechCadenceLocal(
  text: string,
  wordsPerSec = 15,
  feelingSpec: FeelingFaceSpec = DEFAULT_CALM_FEELING,
  intensity: FeelingIntensity = 'moderate'
): SpeechCadenceResult {
  const wps = Math.max(4, Math.min(40, Number(wordsPerSec) || 15));
  const baseWordMs = 1000 / wps;
  const restMouth = feelingSpec.resting_mouth || 'neutral';
  const halfMouth = feelingSpec.speak_half || 'talk_half';
  const wideMouth = intensity === 'strong' ? feelingSpec.strong_wide : feelingSpec.speak_wide;

  const tokens: SpeechToken[] = [];
  let tMs = 0;

  const segments = (text || '').split(STAGE_SPLIT_RE);
  for (const seg of segments) {
    if (!seg) continue;
    const isStage = seg.length >= 2 && seg.startsWith('*') && seg.endsWith('*') && !seg.startsWith('**');
    TOKEN_RE.lastIndex = 0;
    let m: RegExpExecArray | null;
    while ((m = TOKEN_RE.exec(seg)) !== null) {
      const word = m[0];
      const core = word.replace(/[^A-Za-z0-9']/g, '');
      const lengthFactor = Math.max(0.75, Math.min(1.85, 0.65 + core.length * 0.11));
      const wordMs = baseWordMs * lengthFactor;

      let pauseMs = 0;
      if (word.endsWith('...') || word.endsWith('…')) {
        pauseMs = Math.max(240, baseWordMs * 2.8);
      } else if (word.endsWith('.') || word.endsWith('!') || word.endsWith('?')) {
        pauseMs = Math.max(210, baseWordMs * 2.4);
      } else if (word.endsWith(',') || word.endsWith(';') || word.endsWith(':')) {
        pauseMs = Math.max(120, baseWordMs * 1.45);
      }

      const beats: SpeechBeat[] = [];
      if (isStage || !core) {
        beats.push({ t_ms: Math.round(tMs * 10) / 10, mouth: restMouth });
      } else {
        const vowelMatches = core.match(ANY_VOWEL_RE);
        const syllables = Math.max(1, Math.min(3, vowelMatches ? vowelMatches.length : 1));
        const widePrimary = OPEN_VOWEL_RE.test(core) || word.endsWith('!');
        const emWide = word.endsWith('!') ? feelingSpec.strong_wide : wideMouth;
        const slotMs = wordMs / syllables;
        for (let s = 0; s < syllables; s++) {
          let mouth: string;
          if (s === 0) mouth = widePrimary ? emWide : halfMouth;
          else if (s === 1) mouth = widePrimary ? halfMouth : emWide;
          else mouth = halfMouth;
          beats.push({ t_ms: Math.round((tMs + s * slotMs) * 10) / 10, mouth });
        }
        if (pauseMs > 0) {
          beats.push({ t_ms: Math.round((tMs + wordMs) * 10) / 10, mouth: restMouth });
        }
      }

      tokens.push({
        text: word,
        stage: isStage,
        start_ms: Math.round(tMs * 10) / 10,
        end_ms: Math.round((tMs + wordMs + pauseMs) * 10) / 10,
        speak_end_ms: Math.round((tMs + wordMs) * 10) / 10,
        pause_ms: Math.round(pauseMs * 10) / 10,
        beats,
      });
      tMs += wordMs + pauseMs;
    }
  }

  return {
    text: text || '',
    feeling: feelingSpec.id,
    intensity,
    resting_mouth: restMouth,
    words_per_sec: wps,
    total_duration_ms: Math.round(tMs * 10) / 10,
    tokens,
  };
}

export interface SampledSpeechFrame {
  visibleCount: number;
  mouth: string;
  isSpeaking: boolean;
  isStage: boolean;
  isDone: boolean;
}

export function sampleSpeechCadence(
  cadence: SpeechCadenceResult | null,
  elapsedMs: number
): SampledSpeechFrame {
  const rest = cadence?.resting_mouth || 'neutral';
  if (!cadence || !cadence.tokens.length) {
    return { visibleCount: 0, mouth: rest, isSpeaking: false, isStage: false, isDone: true };
  }
  if (elapsedMs >= cadence.total_duration_ms) {
    return {
      visibleCount: cadence.tokens.length,
      mouth: rest,
      isSpeaking: false,
      isStage: false,
      isDone: true,
    };
  }

  let visibleCount = 0;
  let activeToken: SpeechToken | null = null;
  for (let i = 0; i < cadence.tokens.length; i++) {
    const tok = cadence.tokens[i];
    if (elapsedMs >= tok.start_ms) {
      visibleCount = i + 1;
      if (elapsedMs < tok.end_ms) {
        activeToken = tok;
      }
    } else {
      break;
    }
  }

  if (!activeToken) {
    return { visibleCount, mouth: rest, isSpeaking: true, isStage: false, isDone: false };
  }

  let mouth = rest;
  for (let b = 0; b < activeToken.beats.length; b++) {
    if (elapsedMs >= activeToken.beats[b].t_ms) {
      mouth = activeToken.beats[b].mouth;
    } else {
      break;
    }
  }

  return {
    visibleCount,
    mouth,
    isSpeaking: true,
    isStage: activeToken.stage,
    isDone: false,
  };
}

export interface SampledReflexFrame {
  beat: ReflexBeat;
  done: boolean;
  totalDurationMs: number;
}

export function sampleReflexSequence(reflex: ReflexSpec, elapsedMs: number): SampledReflexFrame {
  let total = 0;
  for (const b of reflex.beats) total += b.dur_ms;
  if (!reflex.beats.length) {
    return { beat: { dur_ms: 0, upper: 'calm', blink: null, mouth: 'neutral' }, done: true, totalDurationMs: 0 };
  }
  if (reflex.sustained) {
    return { beat: reflex.beats[0], done: false, totalDurationMs: total };
  }
  if (elapsedMs >= total) {
    return { beat: reflex.beats[reflex.beats.length - 1], done: true, totalDurationMs: total };
  }
  let acc = 0;
  for (const b of reflex.beats) {
    acc += b.dur_ms;
    if (elapsedMs < acc) {
      return { beat: b, done: false, totalDurationMs: total };
    }
  }
  return { beat: reflex.beats[reflex.beats.length - 1], done: true, totalDurationMs: total };
}

// ---------------------------------------------------------------------------
// Live 256x256 3-Layer Canvas Face Compositor (matches CharacterSmartTexture)
// ---------------------------------------------------------------------------

const IMAGE_CACHE = new Map<string, Promise<HTMLImageElement | null>>();

function loadImageCached(url: string): Promise<HTMLImageElement | null> {
  const existing = IMAGE_CACHE.get(url);
  if (existing) return existing;
  const p = new Promise<HTMLImageElement | null>((resolve) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => resolve(img);
    img.onerror = () => {
      IMAGE_CACHE.delete(url);
      resolve(null);
    };
    img.src = url;
  });
  IMAGE_CACHE.set(url, p);
  return p;
}

export function clearFaceImageCache(): void {
  IMAGE_CACHE.clear();
}

export interface CompositorParams {
  body: BodyType;
  skinVariant: 'human' | 'zombie';
  tone: SkinTone;
  face: FaceOverlayState;
  assetNonce: number;
}

/**
 * Composites vanilla 256x256 base body skin + Upper + Blink/Squeeze + Mouth
 * onto a persistent THREE.CanvasTexture with zero mesh rebuilds on state flips.
 */
export class FaceTextureCompositor {
  public readonly canvas: HTMLCanvasElement;
  public readonly texture: THREE.CanvasTexture;
  private ctx: CanvasRenderingContext2D | null;
  private reqSeq = 0;
  private disposed = false;

  constructor() {
    this.canvas = document.createElement('canvas');
    this.canvas.width = 256;
    this.canvas.height = 256;
    this.ctx = this.canvas.getContext('2d');
    this.texture = new THREE.CanvasTexture(this.canvas);
    this.texture.colorSpace = THREE.SRGBColorSpace;
    this.texture.flipY = true;
    this.texture.magFilter = THREE.LinearFilter;
    this.texture.minFilter = THREE.LinearMipmapLinearFilter;
  }

  public prewarmOverlays(
    body: BodyType,
    tone: SkinTone,
    assetNonce: number,
    extras?: { uppers?: string[]; mouths?: string[] }
  ): void {
    if (body === 'none') return;
    const b = body === 'female' ? 'female' : 'male';
    const v = assetNonce;
    void loadImageCached(`/api/face_overlay?body=${b}&tone=${tone}&layer=blink&variant=blink&v=${v}`);
    void loadImageCached(`/api/face_overlay?body=${b}&tone=${tone}&layer=blink&variant=squeeze&v=${v}`);
    for (const u of extras?.uppers || ['calm']) {
      void loadImageCached(`/api/face_overlay?body=${b}&tone=${tone}&layer=upper&variant=${u}&v=${v}`);
    }
    for (const m of extras?.mouths || ['neutral', 'talk_half', 'talk_wide']) {
      void loadImageCached(`/api/face_overlay?body=${b}&tone=${tone}&layer=mouth&variant=${m}&v=${v}`);
    }
  }

  public async update(params: CompositorParams): Promise<boolean> {
    if (this.disposed || !this.ctx || params.body === 'none') return false;
    const seq = ++this.reqSeq;
    const b = params.body === 'female' ? 'female' : 'male';
    const tone = params.tone;
    const v = params.assetNonce;

    const baseUrl = `/api/body_texture?body=${b}&skin=${params.skinVariant}&tone=${tone}`;
    const overlayUrls: string[] = [];
    if (params.skinVariant === 'human') {
      if (params.face.upper) {
        overlayUrls.push(
          `/api/face_overlay?body=${b}&tone=${tone}&layer=upper&variant=${encodeURIComponent(params.face.upper)}&v=${v}`
        );
      }
      if (params.face.blink) {
        overlayUrls.push(
          `/api/face_overlay?body=${b}&tone=${tone}&layer=blink&variant=${encodeURIComponent(params.face.blink)}&v=${v}`
        );
      }
      if (params.face.mouth) {
        overlayUrls.push(
          `/api/face_overlay?body=${b}&tone=${tone}&layer=mouth&variant=${encodeURIComponent(params.face.mouth)}&v=${v}`
        );
      }
    }

    const [baseImg, ...overlays] = await Promise.all([
      loadImageCached(baseUrl),
      ...overlayUrls.map((u) => loadImageCached(u)),
    ]);

    if (this.disposed || seq !== this.reqSeq || !this.ctx || !baseImg) {
      return false;
    }

    this.ctx.clearRect(0, 0, 256, 256);
    this.ctx.drawImage(baseImg, 0, 0, 256, 256);
    for (const ov of overlays) {
      if (ov) {
        this.ctx.drawImage(ov, 0, 0, 256, 256);
      }
    }
    this.texture.needsUpdate = true;
    return true;
  }

  public dispose(): void {
    this.disposed = true;
    this.texture.dispose();
  }
}
