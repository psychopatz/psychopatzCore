import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { api } from './api';
import { ExportDrawer } from './ExportDrawer';
import {
  buildSpeechCadenceLocal,
  clearFaceImageCache,
  DEFAULT_CALM_FEELING,
  sampleActivitySequence,
  sampleReflexSequence,
  sampleSpeechCadence,
} from './faceSpeech';
import { ImportDrawer } from './ImportDrawer';
import { Timeline } from './Timeline';
import type {
  ActivitySpec,
  ActorKey,
  BlinkVariant,
  BodyMeshPayload,
  BodyType,
  CameraPreset,
  CatalogItem,
  ClipPayload,
  DraftState,
  FaceAssetsStatus,
  FaceCatalogResponse,
  FaceOverlayState,
  FeelingFaceSpec,
  FeelingIntensity,
  GizmoMode,
  IkLimb,
  PairFrameMetrics,
  PuppetOperaCoupling,
  ReflexSpec,
  SkinTone,
  SpeechCadenceResult,
} from './types';
import { Viewport3D, type SpeechCaptionOverlay } from './Viewport3D';

const SKIN_TONE_SWATCHES: { tone: SkinTone; hex: string; darkLabel?: boolean }[] = [
  { tone: 1, hex: '#fbdcb6' },
  { tone: 2, hex: '#efc78e' },
  { tone: 3, hex: '#cea676' },
  { tone: 4, hex: '#865d3d', darkLabel: true },
  { tone: 5, hex: '#5a4124', darkLabel: true },
];

const SPEECH_TEST_PRESETS: { label: string; text: string }[] = [
  {
    label: 'Stage + Speech',
    text: '*glances toward the window* Keep your voice down... I think two walkers just wandered past the porch!',
  },
  {
    label: 'Angry',
    text: '*slams fist down* You left the gate wide open! Are you trying to get us all killed out here?',
  },
  {
    label: 'Calm',
    text: 'Take a breath. We still have canned soup, clean bandages, and half a tank of gas left.',
  },
  {
    label: 'Afraid',
    text: '*shivers and steps back* Wait... did you hear that? Something is scratching at the kitchen door!',
  },
];

const EDITABLE_BONES = [
  'Bip01_Pelvis',
  'Bip01_Spine',
  'Bip01_Spine1',
  'Bip01_Neck',
  'Bip01_Head',
  'Bip01_L_Clavicle',
  'Bip01_L_UpperArm',
  'Bip01_L_Forearm',
  'Bip01_L_Hand',
  'Bip01_R_Clavicle',
  'Bip01_R_UpperArm',
  'Bip01_R_Forearm',
  'Bip01_R_Hand',
  'Bip01_L_Thigh',
  'Bip01_L_Calf',
  'Bip01_L_Foot',
  'Bip01_R_Thigh',
  'Bip01_R_Calf',
  'Bip01_R_Foot',
];

const INITIAL_DRAFT: DraftState = {
  actor_a: {
    clip_name: 'PNC_CustomA',
    base_clip: 'Bob_Idle',
    fps: 30,
    loop: false,
    ground_feet: true,
    zero_root_xy: false,
    mirror: false,
    keyframes: [
      { t_sec: 0, easing: 'smoothstep', rotations: [], ik: [] },
      { t_sec: 2.0, easing: 'smoothstep', rotations: [], ik: [] },
    ],
  },
  actor_b: {
    enabled: false,
    clip_name: 'PNC_CustomB',
    base_clip: 'Bob_Idle',
    fps: 30,
    loop: false,
    ground_feet: true,
    zero_root_xy: false,
    mirror: false,
    keyframes: [
      { t_sec: 0, easing: 'smoothstep', rotations: [], ik: [] },
      { t_sec: 2.0, easing: 'smoothstep', rotations: [], ik: [] },
    ],
  },
  offset_b: [0, 0, -0.42],
  yaw_b_deg: 180,
  body_a: 'male',
  body_b: 'female',
};

function computeCouplingLocal(offsetB: [number, number, number], yawBDeg: number): PuppetOperaCoupling {
  const yawNorm = (((yawBDeg + 180) % 360) + 360) % 360 - 180;
  let facingMode = 'face_target';
  if (Math.abs(Math.abs(yawNorm) - 180) <= 25) facingMode = 'opposite';
  else if (Math.abs(yawNorm) <= 25) facingMode = 'match';
  // Exact decompiled PZ Model.worldToModel scale: 1.5x horizontal tiles, 0.6x vertical Z
  return {
    attachTo: 'actor_1',
    offsetRight: Math.round(-offsetB[0] * 1.5 * 1000) / 1000,
    offsetForward: Math.round(-offsetB[2] * 1.5 * 1000) / 1000,
    offsetZ: Math.round(offsetB[1] * 0.6 * 1000) / 1000,
    facingMode,
    disableCollision: true,
    groundedCheck: Math.abs(offsetB[1]) < 0.08,
  };
}

export default function App() {
  const [sidebarTab, setSidebarTab] = useState<'scene' | 'face' | 'edit' | 'pair'>('scene');
  const [bodyMeshMale, setBodyMeshMale] = useState<BodyMeshPayload | null>(null);
  const [bodyMeshFemale, setBodyMeshFemale] = useState<BodyMeshPayload | null>(null);
  const [bodyA, setBodyA] = useState<BodyType>('male');
  const [bodyB, setBodyB] = useState<BodyType>('female');

  // Clips & Draft mode
  const [useDraftMode, setUseDraftMode] = useState(false);
  const [clipA, setClipA] = useState<ClipPayload | null>(null);
  const [clipB, setClipB] = useState<ClipPayload | null>(null);
  const [walkClip, setWalkClip] = useState<ClipPayload | null>(null);
  const [walkInPreview, setWalkInPreview] = useState(false);
  const WALK_IN_SEC = 1.1;
  const [clipInputA, setClipInputA] = useState('Bob_Idle');
  const [clipInputB, setClipInputB] = useState('');
  const [offsetB, setOffsetB] = useState<[number, number, number]>([0, 0, -0.28]);
  const [yawBDeg, setYawBDeg] = useState<number>(180);

  const [draft, setDraft] = useState<DraftState>(INITIAL_DRAFT);
  const [canUndo, setCanUndo] = useState(false);
  const [canRedo, setCanRedo] = useState(false);
  const [pairMetricsFrames, setPairMetricsFrames] = useState<PairFrameMetrics[]>([]);

  // Dynamic Multi-Mod Animation Library & Live Sync
  const [catalogScope, setCatalogScope] = useState<'mods' | 'vanilla' | 'all'>('mods');
  const [catalogKind, setCatalogKind] = useState<'all' | 'x' | 'xml'>('all');
  const [catalogSort, setCatalogSort] = useState<'newest' | 'oldest' | 'name'>('newest');
  const [catalogRefreshNonce, setCatalogRefreshNonce] = useState(0);
  const [selectedMod, setSelectedMod] = useState('');
  const [availableMods, setAvailableMods] = useState<string[]>([]);
  const [searchQuery, setSearchQuery] = useState('');
  const [catalogItems, setCatalogItems] = useState<CatalogItem[]>([]);
  const [totalBrowserMatches, setTotalBrowserMatches] = useState(0);
  const [liveSyncOn, setLiveSyncOn] = useState(true);
  const [recentClips, setRecentClips] = useState<{ name: string; path: string; note: string }[]>([]);
  const lastRevRef = useRef<number>(-1);
  const lastMtimeARef = useRef<number>(0);
  const lastMtimeBRef = useRef<number>(0);
  const loadSeqRef = useRef<number>(0);

  // Playback
  const [isPlaying, setIsPlaying] = useState(true);
  const [loopPlay, setLoopPlay] = useState(true);
  const [speed, setSpeed] = useState(1.0);
  const [currentTime, setCurrentTime] = useState(0);

  // Viewport & Editing State
  const [showMesh, setShowMesh] = useState(true);
  const [showSkinTexture, setShowSkinTexture] = useState(true);
  const [skinVariant, setSkinVariant] = useState<'human' | 'zombie'>('human');
  const [skinTone, setSkinTone] = useState<SkinTone>(1);
  const [faceCatalog, setFaceCatalog] = useState<FaceCatalogResponse | null>(null);
  const [selectedFeelingId, setSelectedFeelingId] = useState<string>('calm');
  const [feelingIntensity, setFeelingIntensity] = useState<FeelingIntensity>('moderate');
  const [autoLoadEmotionClip, setAutoLoadEmotionClip] = useState<boolean>(true);
  const [manualUpperOverride, setManualUpperOverride] = useState<string>('');
  const [manualMouthOverride, setManualMouthOverride] = useState<string>('');
  const [manualBlinkOverride, setManualBlinkOverride] = useState<BlinkVariant>(null);
  const [autoBlinkOn, setAutoBlinkOn] = useState(true);
  const [autoBlinkNow, setAutoBlinkNow] = useState(false);
  const [activeReflexId, setActiveReflexId] = useState<string | null>(null);
  const [reflexElapsedMs, setReflexElapsedMs] = useState(0);
  const [activeActivityId, setActiveActivityId] = useState<string | null>(null);
  const [activityElapsedMs, setActivityElapsedMs] = useState(0);
  const [faceAssetNonce, setFaceAssetNonce] = useState(0);
  const [faceAssetsStatus, setFaceAssetsStatus] = useState<FaceAssetsStatus | null>(null);
  const [speechText, setSpeechText] = useState(SPEECH_TEST_PRESETS[0].text);
  const [speechWps, setSpeechWps] = useState(14);
  const [showSpeechCursor, setShowSpeechCursor] = useState(true);
  const [activeCadence, setActiveCadence] = useState<SpeechCadenceResult | null>(null);
  const [speechElapsedMs, setSpeechElapsedMs] = useState(0);
  const [speechRunning, setSpeechRunning] = useState(false);
  const [showSkeleton, setShowSkeleton] = useState(false);
  const [showWireframe, setShowWireframe] = useState(false);
  const [showLabels, setShowLabels] = useState(false);
  const [showOnionSkin, setShowOnionSkin] = useState(false);
  const [activeActor, setActiveActor] = useState<ActorKey>('actor_a');
  const [selectedBone, setSelectedBone] = useState('Bip01_Head');
  const [selectedIkLimb, setSelectedIkLimb] = useState<IkLimb>('right_arm');
  const [selectedKfIdx, setSelectedKfIdx] = useState(0);
  const [gizmoMode, setGizmoMode] = useState<GizmoMode>('select');
  const [gizmoSpace, setGizmoSpace] = useState<'world' | 'local'>('world');
  const [cameraPresetReq, setCameraPresetReq] = useState<{ preset: CameraPreset; seq: number } | null>(null);

  const [statusNote, setStatusNote] = useState('');
  const [exportOpen, setExportOpen] = useState(false);
  const [importOpen, setImportOpen] = useState(false);
  const [savePathA, setSavePathA] = useState('');
  const [savePathB, setSavePathB] = useState('');

  const duration = useMemo(() => {
    const dA = clipA?.duration_sec || 1.0;
    const dB = clipB?.duration_sec || 0;
    const base = Math.max(0.05, dA, dB);
    return walkInPreview && clipB ? base + WALK_IN_SEC : base;
  }, [clipA, clipB, walkInPreview]);

  const coupling = useMemo(() => computeCouplingLocal(offsetB, yawBDeg), [offsetB, yawBDeg]);

  const currentPairMetrics = useMemo(() => {
    if (!pairMetricsFrames.length) return null;
    const u = Math.max(0, Math.min(1, currentTime / Math.max(0.01, duration)));
    const idx = Math.min(pairMetricsFrames.length - 1, Math.round(u * (pairMetricsFrames.length - 1)));
    return pairMetricsFrames[idx];
  }, [pairMetricsFrames, currentTime, duration]);

  // Load MaleBody.x, FemaleBody.x, Bob_Walk, and emotive face catalog once
  useEffect(() => {
    api.getBodyMesh('male').then(setBodyMeshMale).catch(() => {});
    api.getBodyMesh('female').then(setBodyMeshFemale).catch(() => {});
    api.getClipFrames('Bob_Walk').then(setWalkClip).catch(() => {});
    api
      .getFaceCatalog()
      .then((cat) => {
        setFaceCatalog(cat);
        setFaceAssetsStatus(cat.status);
      })
      .catch(() => {
        api.getFaceAssetsStatus().then(setFaceAssetsStatus).catch(() => {});
      });
  }, []);

  const currentFeeling = useMemo<FeelingFaceSpec>(() => {
    const list = faceCatalog?.feelings || [];
    return list.find((f) => f.id === selectedFeelingId) || DEFAULT_CALM_FEELING;
  }, [faceCatalog, selectedFeelingId]);

  const activeReflex = useMemo<ReflexSpec | null>(() => {
    if (!activeReflexId) return null;
    return (faceCatalog?.reflexes || []).find((r) => r.id === activeReflexId) || null;
  }, [faceCatalog, activeReflexId]);

  const activeActivity = useMemo<ActivitySpec | null>(() => {
    if (!activeActivityId) return null;
    return (faceCatalog?.activities || []).find((a) => a.id === activeActivityId) || null;
  }, [faceCatalog, activeActivityId]);

  // Feeling-modulated natural blinking loop (afraid blinks fast, sad blinks slow, sleep holds closed)
  useEffect(() => {
    if (!autoBlinkOn || !showSkinTexture || skinVariant !== 'human' || activeReflex?.sustained) {
      setAutoBlinkNow(false);
      return;
    }
    let openTimer = 0;
    let closeTimer = 0;
    let cancelled = false;
    const [minGap, maxGap] = currentFeeling.blink_gap_ms || [2400, 5200];
    const blinkDur = currentFeeling.blink_dur_ms || 135;
    const scheduleNext = () => {
      if (cancelled) return;
      const gapMs = minGap + Math.random() * Math.max(200, maxGap - minGap);
      openTimer = window.setTimeout(() => {
        if (cancelled) return;
        setAutoBlinkNow(true);
        closeTimer = window.setTimeout(() => {
          if (cancelled) return;
          setAutoBlinkNow(false);
          scheduleNext();
        }, blinkDur);
      }, gapMs);
    };
    scheduleNext();
    return () => {
      cancelled = true;
      window.clearTimeout(openTimer);
      window.clearTimeout(closeTimer);
    };
  }, [autoBlinkOn, showSkinTexture, skinVariant, currentFeeling, activeReflex?.sustained]);

  // Multi-beat animated reflex sequence runner (Yawn, Achoo!, Cough, Laugh, Sob, Kiss, etc.)
  useEffect(() => {
    if (!activeReflex) return;
    if (activeReflex.sustained) {
      setReflexElapsedMs(0);
      return;
    }
    let rafId = 0;
    const startedAt = performance.now();
    const step = (now: number) => {
      const elapsed = now - startedAt;
      const sampled = sampleReflexSequence(activeReflex, elapsed);
      if (sampled.done) {
        setActiveReflexId(null);
        setReflexElapsedMs(0);
        return;
      }
      setReflexElapsedMs(elapsed);
      rafId = requestAnimationFrame(step);
    };
    rafId = requestAnimationFrame(step);
    return () => cancelAnimationFrame(rafId);
  }, [activeReflex]);

  // Looping consumable activity runner (Eat / Drink / Smoke / Pills)
  useEffect(() => {
    if (!activeActivity) return;
    let rafId = 0;
    const startedAt = performance.now();
    const step = (now: number) => {
      const elapsed = now - startedAt;
      const sampled = sampleActivitySequence(activeActivity, elapsed);
      if (sampled.done) {
        setActiveActivityId(null);
        setActivityElapsedMs(0);
        return;
      }
      setActivityElapsedMs(elapsed);
      rafId = requestAnimationFrame(step);
    };
    rafId = requestAnimationFrame(step);
    return () => cancelAnimationFrame(rafId);
  }, [activeActivity]);

  // Word-by-word streaming speech reveal + 1:1 emotive lip-sync timer
  useEffect(() => {
    if (!speechRunning || !activeCadence) return;
    let rafId = 0;
    const startedAt = performance.now() - speechElapsedMs;
    const step = (now: number) => {
      const elapsed = now - startedAt;
      if (elapsed >= activeCadence.total_duration_ms) {
        setSpeechElapsedMs(activeCadence.total_duration_ms);
        setSpeechRunning(false);
        return;
      }
      setSpeechElapsedMs(elapsed);
      rafId = requestAnimationFrame(step);
    };
    rafId = requestAnimationFrame(step);
    return () => cancelAnimationFrame(rafId);
  }, [speechRunning, activeCadence]);

  const sampledSpeech = useMemo(
    () => sampleSpeechCadence(activeCadence, speechElapsedMs),
    [activeCadence, speechElapsedMs]
  );

  const sampledReflex = useMemo(
    () => (activeReflex ? sampleReflexSequence(activeReflex, reflexElapsedMs) : null),
    [activeReflex, reflexElapsedMs]
  );

  const sampledActivity = useMemo(
    () => (activeActivity ? sampleActivitySequence(activeActivity, activityElapsedMs) : null),
    [activeActivity, activityElapsedMs]
  );

  const faceStateA = useMemo<FaceOverlayState>(() => {
    if (sampledReflex && !sampledReflex.done) {
      return {
        upper: sampledReflex.beat.upper,
        blink: sampledReflex.beat.blink,
        mouth: sampledReflex.beat.mouth,
      };
    }
    const baseUpper = manualUpperOverride || currentFeeling.upper || 'calm';
    if (sampledActivity && !sampledActivity.done) {
      return {
        upper: sampledActivity.beat.upper || baseUpper,
        blink: sampledActivity.beat.blink ?? (manualBlinkOverride ?? (autoBlinkNow ? 'blink' : null)),
        mouth: sampledActivity.beat.mouth,
      };
    }
    const mouth =
      speechRunning && activeCadence
        ? sampledSpeech.mouth
        : manualMouthOverride || currentFeeling.resting_mouth || 'neutral';
    const blink: BlinkVariant = manualBlinkOverride ?? (autoBlinkNow ? 'blink' : null);
    return { upper: baseUpper, blink, mouth };
  }, [
    sampledReflex,
    sampledActivity,
    manualUpperOverride,
    manualMouthOverride,
    manualBlinkOverride,
    currentFeeling,
    speechRunning,
    activeCadence,
    sampledSpeech.mouth,
    autoBlinkNow,
  ]);

  const faceStateB = useMemo<FaceOverlayState>(
    () => ({ upper: 'calm', blink: autoBlinkNow ? 'blink' : null, mouth: 'neutral' }),
    [autoBlinkNow]
  );

  const startSpeechPreview = useCallback(
    (overrideText?: string, overrideFeeling?: FeelingFaceSpec, overrideIntensity?: FeelingIntensity) => {
      const textToSpeak = (overrideText ?? speechText).trim();
      if (!textToSpeak) return;
      const fSpec = overrideFeeling || currentFeeling;
      const inten = overrideIntensity || feelingIntensity;
      const cadence = buildSpeechCadenceLocal(textToSpeak, speechWps, fSpec, inten);
      setShowMesh(true);
      setShowSkinTexture(true);
      setSkinVariant('human');
      setActiveReflexId(null);
      setActiveActivityId(null);
      setManualMouthOverride('');
      setActiveCadence(cadence);
      setSpeechElapsedMs(0);
      setSpeechRunning(true);
      setStatusNote(
        `Speaking [${fSpec.label}/${inten}] ${cadence.tokens.length} words (${(cadence.total_duration_ms / 1000).toFixed(1)}s)`
      );
    },
    [speechText, speechWps, currentFeeling, feelingIntensity]
  );

  const skipSpeechPreview = useCallback(() => {
    if (!activeCadence) return;
    setSpeechElapsedMs(activeCadence.total_duration_ms);
    setSpeechRunning(false);
  }, [activeCadence]);

  const stopSpeechPreview = useCallback(() => {
    setSpeechRunning(false);
    setActiveCadence(null);
    setSpeechElapsedMs(0);
  }, []);

  const speechCaption = useMemo<SpeechCaptionOverlay | null>(() => {
    const hasWords = Boolean(activeCadence && activeCadence.tokens.length > 0 && sampledSpeech.visibleCount > 0);
    if (!hasWords && !activeReflex && !activeActivity) return null;
    return {
      tokens: activeCadence?.tokens || [],
      visibleCount: hasWords ? sampledSpeech.visibleCount : 0,
      isSpeaking: speechRunning && !sampledSpeech.isDone,
      isStage: sampledSpeech.isStage,
      showCursor: showSpeechCursor,
      feelingLabel: currentFeeling.label,
      intensity: feelingIntensity,
      activeReflexLabel: activeReflex?.label || activeActivity?.label || null,
      upper: faceStateA.upper,
      mouth: faceStateA.mouth,
      blink: faceStateA.blink,
      onSkip: skipSpeechPreview,
    };
  }, [
    activeCadence,
    sampledSpeech,
    speechRunning,
    showSpeechCursor,
    currentFeeling.label,
    feelingIntensity,
    activeReflex,
    activeActivity,
    faceStateA,
    skipSpeechPreview,
  ]);

  const refreshPairMetricsForDiskClips = useCallback(
    async (cA: string, cB: string, off: [number, number, number], yaw: number) => {
      if (!cA || !cB) {
        setPairMetricsFrames([]);
        return;
      }
      try {
        const res = await api.getPairMetrics(cA, cB, off, yaw, 36);
        setPairMetricsFrames(res.frames);
      } catch {
        setPairMetricsFrames([]);
      }
    },
    []
  );

  const loadDiskClips = useCallback(
    async (
      refA: string,
      refB: string,
      off?: [number, number, number],
      yaw?: number,
      allowAutoPair = false
    ) => {
      let targetOff = off ?? offsetB;
      let targetYaw = yaw ?? yawBDeg;
      if (!refA.trim()) return;
      const mySeq = ++loadSeqRef.current;
      try {
        setStatusNote(`Loading ${refA}...`);
        const dataA = await api.getClipFrames(refA.trim());
        if (loadSeqRef.current !== mySeq) return;
        setClipA(dataA);
        setClipInputA(refA.trim());
        lastMtimeARef.current = dataA.mtime || 0;
        setUseDraftMode(false);
        setSavePathA(dataA.path || '');

        let resolvedRefB = refB.trim();
        if (allowAutoPair && !resolvedRefB && dataA.auto_pair) {
          resolvedRefB = dataA.auto_pair.clip_b;
          targetOff = dataA.auto_pair.offset_b;
          targetYaw = dataA.auto_pair.yaw_b_deg;
          setOffsetB(targetOff);
          setYawBDeg(targetYaw);
        }

        let dataB: ClipPayload | null = null;
        if (resolvedRefB) {
          dataB = await api.getClipFrames(resolvedRefB);
          if (loadSeqRef.current !== mySeq) return;
          setClipB(dataB);
          setClipInputB(resolvedRefB);
          lastMtimeBRef.current = dataB.mtime || 0;
          setSavePathB(dataB.path || '');
          refreshPairMetricsForDiskClips(dataA.path || refA.trim(), dataB.path || resolvedRefB, targetOff, targetYaw);
        } else {
          setClipB(null);
          setClipInputB('');
          setPairMetricsFrames([]);
        }

        if (dataA.xml_meta && dataA.xml_meta.speed_scale > 0.05 && dataA.xml_meta.speed_scale <= 3.0) {
          setSpeed(Math.round(dataA.xml_meta.speed_scale * 100) / 100);
        } else {
          setSpeed(1.0);
        }
        // Always restart from t=0 and auto-play on clip load so non-looped clips never freeze subsequent previews
        setCurrentTime(0);
        setLoopPlay(true);
        setIsPlaying(true);

        const xmlTag = dataA.xml_meta
          ? `XML ${dataA.xml_meta.name} → ${dataA.xml_meta.anim_name}${dataA.xml_meta.looped ? ' (loop)' : ' (one-shot)'}`
          : dataA.name;
        const pairTag = dataB ? ` + ${dataB.xml_meta ? dataB.xml_meta.name : dataB.name}` : ' (1-actor)';
        setStatusNote(`Playing ${xmlTag}${pairTag}`);
      } catch (e) {
        setStatusNote(`Load error: ${e instanceof Error ? e.message : String(e)}`);
      }
    },
    [offsetB, yawBDeg, refreshPairMetricsForDiskClips]
  );

  // Live search-as-you-type across all dynamically discovered Workshop mods & vanilla
  useEffect(() => {
    const timer = window.setTimeout(() => {
      api
        .searchCatalog(searchQuery, catalogScope, catalogKind, selectedMod, 180, catalogSort, catalogRefreshNonce > 0)
        .then((r) => {
          setCatalogItems(r.items);
          setTotalBrowserMatches(r.total_matches);
          if (r.mods && r.mods.length > 0) {
            setAvailableMods(r.mods);
          }
        })
        .catch(() => {});
    }, 120);
    return () => window.clearTimeout(timer);
  }, [catalogScope, catalogKind, catalogSort, catalogRefreshNonce, selectedMod, searchQuery]);

  // Initial URL params
  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    const qA = params.get('clipA');
    const qB = params.get('clipB') || '';
    const qOffX = Number(params.get('offX') || '0');
    const qOffY = Number(params.get('offY') || '0');
    const qOffZ = Number(params.get('offZ') || (qB ? '-0.42' : '0'));
    const qYaw = Number(params.get('yawB') || (qB ? '180' : '0'));
    const initOff: [number, number, number] = [qOffX, qOffY, qOffZ];

    if (qA) {
      setOffsetB(initOff);
      setYawBDeg(qYaw);
      loadDiskClips(qA, qB, initOff, qYaw);
    } else {
      api
        .getLiveStatus()
        .then((st) => {
          setRecentClips(st.recent_clips || []);
          lastRevRef.current = st.revision;
          if (st.clip_a) {
            const off = (st.offset_b?.length === 3 ? st.offset_b : [0, 0, 0.44]) as [number, number, number];
            setOffsetB(off);
            setYawBDeg(st.yaw_b_deg || 0);
            loadDiskClips(st.clip_a, st.clip_b || '', off, st.yaw_b_deg || 0);
          } else {
            loadDiskClips('Bob_Idle', '');
          }
        })
        .catch(() => loadDiskClips('Bob_Idle', ''));
    }
  }, []);

  // Poll LIVE SYNC every 1.2s (without resetting Three.js camera)
  useEffect(() => {
    if (!liveSyncOn) return;
    const timer = window.setInterval(async () => {
      try {
        const st = await api.getLiveStatus(clipA?.path, clipB?.path);
        setRecentClips(st.recent_clips || []);
        const revChanged = lastRevRef.current >= 0 && st.revision !== lastRevRef.current && Boolean(st.clip_a);
        const mtimeAChanged = Boolean(clipA?.path) && st.watched_a_mtime > 0 && st.watched_a_mtime !== lastMtimeARef.current;
        const mtimeBChanged = Boolean(clipB?.path) && st.watched_b_mtime > 0 && st.watched_b_mtime !== lastMtimeBRef.current;

        if (revChanged && st.clip_a) {
          lastRevRef.current = st.revision;
          const off = (st.offset_b?.length === 3 ? st.offset_b : offsetB) as [number, number, number];
          const yaw = st.yaw_b_deg ?? yawBDeg;
          setOffsetB(off);
          setYawBDeg(yaw);
          await loadDiskClips(st.clip_a, st.clip_b || '', off, yaw);
          setStatusNote(`Live Sync: ${st.note || 'MCP edit loaded'}`);
        } else if (mtimeAChanged || mtimeBChanged) {
          await loadDiskClips(clipA?.path || clipInputA, clipB?.path || clipInputB, offsetB, yawBDeg);
          setStatusNote('Hot-reloaded modified .x file');
        }
      } catch {
        // ignore transient poll errors
      }
    }, 1200);
    return () => window.clearInterval(timer);
  }, [liveSyncOn, clipA?.path, clipB?.path, clipInputA, clipInputB, offsetB, yawBDeg, loadDiskClips]);

  // Playback animation loop
  useEffect(() => {
    if (!isPlaying) return;
    let raf = 0;
    let lastTs = performance.now();
    const tick = (ts: number) => {
      raf = requestAnimationFrame(tick);
      const dt = Math.min(0.1, (ts - lastTs) / 1000) * speed;
      lastTs = ts;
      setCurrentTime((prev) => {
        const next = prev + dt;
        if (next >= duration) {
          return loopPlay ? next % duration : duration;
        }
        return next;
      });
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [isPlaying, speed, duration, loopPlay]);

  // Apply Draft Preview Response
  const applyDraftResponse = useCallback((res: Awaited<ReturnType<typeof api.previewDraft>>) => {
    setDraft(res.draft);
    setClipA(res.clip_a);
    setClipB(res.clip_b);
    setOffsetB(res.draft.offset_b);
    setYawBDeg(res.draft.yaw_b_deg);
    setPairMetricsFrames(res.pair_metrics || []);
    setCanUndo(res.can_undo);
    setCanRedo(res.can_redo);
    setUseDraftMode(true);
  }, []);

  const enterDraftFromCurrent = useCallback(async () => {
    const dur = Math.max(1.0, clipA?.duration_sec || 2.0);
    const nextDraft: DraftState = {
      ...draft,
      actor_a: {
        ...draft.actor_a,
        clip_name: clipA?.name || 'PNC_DraftA',
        base_clip: clipA?.path || clipInputA || 'Bob_Idle',
        keyframes: [
          { t_sec: 0, easing: 'smoothstep', rotations: [], ik: [] },
          { t_sec: Math.round(dur * 0.5 * 100) / 100, easing: 'smoothstep', rotations: [], ik: [] },
          { t_sec: Math.round(dur * 100) / 100, easing: 'smoothstep', rotations: [], ik: [] },
        ],
      },
      actor_b: {
        ...draft.actor_b,
        enabled: Boolean(clipB),
        clip_name: clipB?.name || 'PNC_DraftB',
        base_clip: clipB?.path || clipInputB || 'Bob_Idle',
        keyframes: [
          { t_sec: 0, easing: 'smoothstep', rotations: [], ik: [] },
          { t_sec: Math.round(dur * 0.5 * 100) / 100, easing: 'smoothstep', rotations: [], ik: [] },
          { t_sec: Math.round(dur * 100) / 100, easing: 'smoothstep', rotations: [], ik: [] },
        ],
      },
      offset_b: offsetB,
      yaw_b_deg: yawBDeg,
      body_a: bodyA,
      body_b: bodyB,
    };
    const res = await api.setDraft(nextDraft, true);
    applyDraftResponse(res);
    setStatusNote('Entered Live 3D Draft Mode (non-destructive)');
  }, [draft, clipA, clipB, clipInputA, clipInputB, offsetB, yawBDeg, bodyA, bodyB, applyDraftResponse]);

  const ensureDraftReady = useCallback(async (): Promise<boolean> => {
    if (useDraftMode) return true;
    await enterDraftFromCurrent();
    return true;
  }, [useDraftMode, enterDraftFromCurrent]);

  const handleRotateBoneCommit = useCallback(
    async (actor: ActorKey, bone: string, eulerDeg: { pitch: number; yaw: number; roll: number }) => {
      await ensureDraftReady();
      const actorDraft = actor === 'actor_b' ? draft.actor_b : draft.actor_a;
      const idx = Math.min(selectedKfIdx, Math.max(0, actorDraft.keyframes.length - 1));
      const existing = (actorDraft.keyframes[idx]?.rotations || []).find((r) => r.bone === bone);
      const res = await api.updateKeyframe(actor, idx, {
        rotation: {
          bone,
          pitch_deg: (existing?.pitch_deg || 0) + eulerDeg.pitch,
          yaw_deg: (existing?.yaw_deg || 0) + eulerDeg.yaw,
          roll_deg: (existing?.roll_deg || 0) + eulerDeg.roll,
          space: gizmoSpace,
        },
      });
      applyDraftResponse(res);
      setStatusNote(`Rotated ${bone} on ${actor === 'actor_a' ? 'Actor A' : 'Actor B'} KF#${idx}`);
    },
    [ensureDraftReady, draft, selectedKfIdx, gizmoSpace, applyDraftResponse]
  );

  const handleIkDragCommit = useCallback(
    async (actor: ActorKey, limb: IkLimb, targetWorld: [number, number, number]) => {
      await ensureDraftReady();
      const actorDraft = actor === 'actor_b' ? draft.actor_b : draft.actor_a;
      const idx = Math.min(selectedKfIdx, Math.max(0, actorDraft.keyframes.length - 1));
      const res = await api.solveIk(actor, idx, limb, targetWorld, true);
      applyDraftResponse(res);
      setStatusNote(`Solved ${limb} IK -> [${targetWorld.join(', ')}]`);
    },
    [ensureDraftReady, draft, selectedKfIdx, applyDraftResponse]
  );

  const handlePlaceBChange = useCallback(
    async (newOff: [number, number, number], newYaw: number) => {
      setOffsetB(newOff);
      setYawBDeg(newYaw);
      if (useDraftMode) {
        const res = await api.setDraft({ ...draft, offset_b: newOff, yaw_b_deg: newYaw }, true);
        applyDraftResponse(res);
      } else if (clipA && clipB) {
        refreshPairMetricsForDiskClips(clipA.path || clipInputA, clipB.path || clipInputB, newOff, newYaw);
      }
    },
    [useDraftMode, draft, clipA, clipB, clipInputA, clipInputB, applyDraftResponse, refreshPairMetricsForDiskClips]
  );

  // Timeline handlers
  const handleAddKeyframe = useCallback(async () => {
    await ensureDraftReady();
    const actorDraft = activeActor === 'actor_b' ? draft.actor_b : draft.actor_a;
    const tNew = Math.round(currentTime * 100) / 100;
    const kfs = [...actorDraft.keyframes, { t_sec: tNew, easing: 'smoothstep', rotations: [], ik: [] }].sort(
      (a, b) => a.t_sec - b.t_sec
    );
    const nextDraft = { ...draft, [activeActor]: { ...actorDraft, keyframes: kfs } };
    const res = await api.setDraft(nextDraft, true);
    applyDraftResponse(res);
    setStatusNote(`Added keyframe at ${tNew.toFixed(2)}s`);
  }, [ensureDraftReady, activeActor, draft, currentTime, applyDraftResponse]);

  const handleDuplicateKeyframe = useCallback(async () => {
    await ensureDraftReady();
    const actorDraft = activeActor === 'actor_b' ? draft.actor_b : draft.actor_a;
    const src = actorDraft.keyframes[selectedKfIdx] || actorDraft.keyframes[0];
    if (!src) return;
    const dup = { ...JSON.parse(JSON.stringify(src)), t_sec: Math.round((src.t_sec + 0.2) * 100) / 100 };
    const kfs = [...actorDraft.keyframes, dup].sort((a, b) => a.t_sec - b.t_sec);
    const res = await api.setDraft({ ...draft, [activeActor]: { ...actorDraft, keyframes: kfs } }, true);
    applyDraftResponse(res);
  }, [ensureDraftReady, activeActor, draft, selectedKfIdx, applyDraftResponse]);

  const handleDeleteKeyframe = useCallback(async () => {
    const actorDraft = activeActor === 'actor_b' ? draft.actor_b : draft.actor_a;
    if (actorDraft.keyframes.length <= 2) return;
    const kfs = actorDraft.keyframes.filter((_, i) => i !== selectedKfIdx);
    const res = await api.setDraft({ ...draft, [activeActor]: { ...actorDraft, keyframes: kfs } }, true);
    setSelectedKfIdx(Math.max(0, selectedKfIdx - 1));
    applyDraftResponse(res);
  }, [activeActor, draft, selectedKfIdx, applyDraftResponse]);

  const handleRetimeKeyframe = useCallback(
    async (actor: ActorKey, idx: number, newT: number) => {
      await ensureDraftReady();
      const res = await api.updateKeyframe(actor, idx, { t_sec: newT }, true);
      applyDraftResponse(res);
    },
    [ensureDraftReady, applyDraftResponse]
  );

  const handleUtility = useCallback(
    async (util: 'mirror' | 'loop' | 'ground_feet' | 'zero_root_xy' | 'copy_ai_spec') => {
      if (util === 'copy_ai_spec') {
        const spec = {
          clip_a: clipA?.name,
          clip_b: clipB?.name || null,
          offset_b: offsetB,
          yaw_b_deg: yawBDeg,
          coupling,
          draft: useDraftMode ? draft : undefined,
        };
        await navigator.clipboard?.writeText(JSON.stringify(spec, null, 2)).catch(() => {});
        setStatusNote('Copied Scene Spec JSON for AI to clipboard!');
        return;
      }
      await ensureDraftReady();
      const actorDraft = activeActor === 'actor_b' ? draft.actor_b : draft.actor_a;
      const updated = { ...actorDraft, [util]: !actorDraft[util] };
      const res = await api.setDraft({ ...draft, [activeActor]: updated }, true);
      applyDraftResponse(res);
      setStatusNote(`Toggled ${util} = ${String(updated[util])} on ${activeActor}`);
    },
    [clipA, clipB, offsetB, yawBDeg, coupling, useDraftMode, draft, ensureDraftReady, activeActor, applyDraftResponse]
  );

  const handleUndo = useCallback(async () => {
    const res = await api.undoDraft();
    applyDraftResponse(res);
    setStatusNote('Undo');
  }, [applyDraftResponse]);

  const handleRedo = useCallback(async () => {
    const res = await api.redoDraft();
    applyDraftResponse(res);
    setStatusNote('Redo');
  }, [applyDraftResponse]);

  const triggerCamera = useCallback((preset: CameraPreset) => {
    setCameraPresetReq((prev) => ({ preset, seq: (prev?.seq || 0) + 1 }));
  }, []);

  // Keyboard shortcuts
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const tag = (e.target as HTMLElement | null)?.tagName;
      if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT') return;
      if (e.code === 'Space') {
        e.preventDefault();
        setIsPlaying((p) => !p);
      } else if (e.code === 'ArrowRight') {
        e.preventDefault();
        setIsPlaying(false);
        setCurrentTime((t) => Math.min(duration, t + 1 / 30));
      } else if (e.code === 'ArrowLeft') {
        e.preventDefault();
        setIsPlaying(false);
        setCurrentTime((t) => Math.max(0, t - 1 / 30));
      } else if (e.key === 'e' || e.key === 'E') {
        setGizmoMode((m) => (m === 'rotate' ? 'select' : 'rotate'));
      } else if (e.key === 'g' || e.key === 'G') {
        setGizmoMode((m) => (m === 'ik' ? 'select' : 'ik'));
      } else if (e.key === 'p' || e.key === 'P') {
        setGizmoMode((m) => (m === 'place_b' ? 'select' : 'place_b'));
      } else if (e.key === 'i' || e.key === 'I') {
        handleAddKeyframe();
      } else if (e.key === 'r' || e.key === 'R') {
        triggerCamera('reset');
      } else if (e.key === 'f' || e.key === 'F') {
        triggerCamera('frame');
      } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'z') {
        e.preventDefault();
        if (e.shiftKey) handleRedo();
        else handleUndo();
      } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'y') {
        e.preventDefault();
        handleRedo();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [duration, handleAddKeyframe, handleUndo, handleRedo, triggerCamera]);

  const activeActorDraft = activeActor === 'actor_b' ? draft.actor_b : draft.actor_a;
  const activeKf = activeActorDraft.keyframes[selectedKfIdx] || activeActorDraft.keyframes[0];
  const currentBoneRot = (activeKf?.rotations || []).find((r) => r.bone === selectedBone) || {
    bone: selectedBone,
    pitch_deg: 0,
    yaw_deg: 0,
    roll_deg: 0,
  };

  return (
    <div className="studio-shell">
      {/* TOP TOOLBAR */}
      <div className="topbar">
        <div className="brand">
          <span>PZ ANIM STUDIO</span>
          <span className="sub">Three.js Build 42 3D Studio</span>
        </div>

        {/* Actor & Gizmo Mode Pills */}
        <div className="toolbar-group">
          <div className="pill-switch">
            <button
              className={activeActor === 'actor_a' ? 'active-a' : ''}
              onClick={() => setActiveActor('actor_a')}
            >
              Actor A
            </button>
            <button
              className={activeActor === 'actor_b' ? 'active-b' : ''}
              onClick={() => setActiveActor('actor_b')}
            >
              Actor B
            </button>
          </div>

          <div className="pill-switch">
            <button className={gizmoMode === 'select' ? 'active' : ''} onClick={() => setGizmoMode('select')}>
              Select
            </button>
            <button className={gizmoMode === 'rotate' ? 'active' : ''} onClick={() => setGizmoMode('rotate')} title="Rotate Selected Bone [E]">
              Rotate [E]
            </button>
            <button className={gizmoMode === 'ik' ? 'active' : ''} onClick={() => setGizmoMode('ik')} title="Drag 3D IK Handles [G]">
              IK [G]
            </button>
            <button
              className={gizmoMode === 'place_b' ? 'active' : ''}
              onClick={() => setGizmoMode('place_b')}
              disabled={!clipB}
              title="Place Actor B Relative to Actor A [P]"
            >
              Place B [P]
            </button>
          </div>

          <button onClick={() => setGizmoSpace((s) => (s === 'world' ? 'local' : 'world'))}>
            Space: {gizmoSpace.toUpperCase()}
          </button>
        </div>

        {/* Camera Presets */}
        <div className="toolbar-group">
          <button onClick={() => triggerCamera('iso')}>PZ Iso</button>
          <button onClick={() => triggerCamera('front')}>Front</button>
          <button onClick={() => triggerCamera('side')}>Side</button>
          <button onClick={() => triggerCamera('back')}>Back</button>
          <button onClick={() => triggerCamera('top')}>Top</button>
          <button onClick={() => triggerCamera('closeup')}>Close-Up</button>
          <button onClick={() => triggerCamera('portrait')} title="1:1 Portrait Crop (Y 0.62-0.99)">Portrait (1:1)</button>
          <button onClick={() => triggerCamera('reset')} title="Reset Camera [R]">Reset</button>
        </div>

        {/* Live Sync & Export */}
        <div className="toolbar-group">
          <span
            className={`live-badge ${liveSyncOn ? '' : 'paused'}`}
            onClick={() => setLiveSyncOn((v) => !v)}
            title="Click to toggle AI/MCP Live Sync"
          >
            {liveSyncOn ? 'LIVE SYNC: ON' : 'LIVE SYNC: PAUSED'}
          </span>
          <button className="primary" onClick={() => setImportOpen(true)} title="Import & Auto-Retarget .fbx / .glb / .bvh">
            Import 3D
          </button>
          <button className="good" onClick={() => setExportOpen(true)}>
            Export to Mod (PH / Core)
          </button>
        </div>
      </div>

      {/* MAIN WORKSPACE */}
      <div className="workspace-middle">
        {/* LEFT INSPECTOR SIDEBAR */}
        <div className="sidebar">
          <div className="sidebar-tabs">
            <div className={`sidebar-tab ${sidebarTab === 'scene' ? 'active' : ''}`} onClick={() => setSidebarTab('scene')}>
              Scene
            </div>
            <div className={`sidebar-tab ${sidebarTab === 'face' ? 'active' : ''}`} onClick={() => setSidebarTab('face')}>
              Face &amp; Speech
            </div>
            <div className={`sidebar-tab ${sidebarTab === 'edit' ? 'active' : ''}`} onClick={() => setSidebarTab('edit')}>
              Pose &amp; IK
            </div>
            <div className={`sidebar-tab ${sidebarTab === 'pair' ? 'active' : ''}`} onClick={() => setSidebarTab('pair')}>
              2-Actor
            </div>
          </div>

          <div className="sidebar-body">
            {sidebarTab === 'scene' && (
              <>
                <div className="card">
                  <h3>
                    Animations Library
                    <span style={{ color: '#4ec6ff' }}>{totalBrowserMatches}</span>
                  </h3>
                  <div className="pill-switch" style={{ width: '100%', marginBottom: 6 }}>
                    <button
                      style={{ flex: 1 }}
                      className={catalogScope === 'mods' ? 'active' : ''}
                      onClick={() => setCatalogScope('mods')}
                    >
                      My Mods
                    </button>
                    <button
                      style={{ flex: 1 }}
                      className={catalogScope === 'vanilla' ? 'active' : ''}
                      onClick={() => {
                        setCatalogScope('vanilla');
                        setSelectedMod('');
                      }}
                    >
                      Vanilla
                    </button>
                    <button
                      style={{ flex: 1 }}
                      className={catalogScope === 'all' ? 'active' : ''}
                      onClick={() => setCatalogScope('all')}
                    >
                      All
                    </button>
                  </div>
                  <div className="row" style={{ marginBottom: 6 }}>
                    <select
                      value={selectedMod}
                      disabled={catalogScope === 'vanilla'}
                      onChange={(e) => setSelectedMod(e.target.value)}
                      title="Filter by Workshop Mod"
                    >
                      <option value="">All Mods ({availableMods.length})</option>
                      {availableMods.map((m) => (
                        <option key={m} value={m}>
                          {m}
                        </option>
                      ))}
                    </select>
                    <select
                      style={{ flex: '0 0 82px' }}
                      value={catalogKind}
                      onChange={(e) => setCatalogKind(e.target.value as 'all' | 'x' | 'xml')}
                      title="Filter by Format"
                    >
                      <option value="all">.x + XML</option>
                      <option value="x">.x Only</option>
                      <option value="xml">XML Only</option>
                    </select>
                  </div>
                  <div className="row" style={{ marginBottom: 6 }}>
                    <input
                      type="text"
                      style={{ flex: 1 }}
                      placeholder="Search any mod animation or XML..."
                      value={searchQuery}
                      onChange={(e) => setSearchQuery(e.target.value)}
                    />
                    <select
                      style={{ flex: '0 0 86px' }}
                      value={catalogSort}
                      onChange={(e) => setCatalogSort(e.target.value as 'newest' | 'oldest' | 'name')}
                      title="Sort Animations"
                    >
                      <option value="newest">Newest</option>
                      <option value="oldest">Oldest</option>
                      <option value="name">A → Z</option>
                    </select>
                    <button
                      style={{ flex: '0 0 auto', padding: '4px 7px' }}
                      onClick={() => setCatalogRefreshNonce((n) => n + 1)}
                      title="Refresh mod animation catalog from disk"
                    >
                      ↻
                    </button>
                  </div>
                  <div className="browser-list" style={{ maxHeight: 290 }}>
                    {catalogItems.map((it) => (
                      <div
                        key={`${it.kind}:${it.path}`}
                        className="browser-item"
                        onClick={() => {
                          // Agnostic preview: auto-detects 2-actor partner if paired, or plays solo 1-actor cleanly
                          loadDiskClips(it.path, '', undefined, undefined, true);
                        }}
                        title={
                          it.kind === 'xml'
                            ? `${it.mod}/${it.actor_set}/${it.state_dir} -> ${it.anim_name}`
                            : `${it.mod} (${it.rel_path || it.name})`
                        }
                      >
                        <div className="browser-item-main">
                          <div className="browser-item-title">
                            <span className={`tag-badge ${it.kind === 'xml' ? 'tag-xml' : it.mod === 'vanilla' ? 'tag-vanilla' : 'tag-mod'}`}>
                              {it.kind === 'xml' ? 'XML' : '.X'}
                            </span>
                            {it.name}
                          </div>
                          <div className="browser-item-sub">
                            {it.mod}
                            {it.kind === 'xml' ? ` · ${it.actor_set}/${it.state_dir} → ${it.anim_name}` : ''}
                            {it.mtime && it.mod !== 'vanilla'
                              ? ` · ${(() => {
                                  const sec = Math.max(0, Math.floor(Date.now() / 1000 - it.mtime));
                                  if (sec < 60) return 'just now';
                                  if (sec < 3600) return `${Math.floor(sec / 60)}m ago`;
                                  if (sec < 86400) return `${Math.floor(sec / 3600)}h ago`;
                                  return `${Math.floor(sec / 86400)}d ago`;
                                })()}`
                              : ''}
                          </div>
                        </div>
                        <div className="browser-actions" onClick={(e) => e.stopPropagation()}>
                          <button onClick={() => loadDiskClips(it.path, clipInputB)} title="Preview on Actor A">A</button>
                          <button onClick={() => loadDiskClips(clipInputA || 'Bob_Idle', it.path)} title="Pair on Actor B">B</button>
                        </div>
                      </div>
                    ))}
                    {catalogItems.length === 0 && (
                      <div style={{ padding: 10, color: '#7a8ca8', textAlign: 'center', fontSize: 11 }}>
                        No matching animations found
                      </div>
                    )}
                  </div>
                </div>

                <div className="card">
                  <h3>Actor A &amp; Actor B</h3>
                  <label className="field-label">Actor A Clip</label>
                  <div className="row">
                    <input type="text" value={clipInputA} onChange={(e) => setClipInputA(e.target.value)} />
                    <button className="primary" style={{ flex: '0 0 auto' }} onClick={() => loadDiskClips(clipInputA, clipInputB)}>
                      Load
                    </button>
                  </div>
                  <label className="field-label">Actor B Clip (Optional Pair)</label>
                  <div className="row">
                    <input type="text" value={clipInputB} onChange={(e) => setClipInputB(e.target.value)} placeholder="e.g. PNC_KissPartner" />
                    <button style={{ flex: '0 0 auto' }} onClick={() => loadDiskClips(clipInputA, clipInputB)}>
                      Pair
                    </button>
                  </div>
                  <div className="row" style={{ marginTop: 6 }}>
                    <div>
                      <label className="field-label">Body A</label>
                      <select value={bodyA} onChange={(e) => setBodyA(e.target.value as BodyType)}>
                        <option value="male">MaleBody.x</option>
                        <option value="female">FemaleBody.x</option>
                        <option value="none">Skeleton Only</option>
                      </select>
                    </div>
                    <div>
                      <label className="field-label">Body B</label>
                      <select value={bodyB} onChange={(e) => setBodyB(e.target.value as BodyType)}>
                        <option value="female">FemaleBody.x</option>
                        <option value="male">MaleBody.x</option>
                        <option value="none">Skeleton Only</option>
                      </select>
                    </div>
                  </div>
                </div>

                <div className="card">
                  <h3>Viewport Display</h3>
                  <label className="chk">
                    <input type="checkbox" checked={showMesh} onChange={(e) => setShowMesh(e.target.checked)} />
                    Skinned 3D Character Mesh
                  </label>
                  <label className="chk">
                    <input type="checkbox" checked={showSkinTexture} onChange={(e) => setShowSkinTexture(e.target.checked)} />
                    In-Game PZ Skin Texture (Face &amp; Body)
                  </label>
                  {showSkinTexture && (
                    <div className="row" style={{ marginBottom: 4 }}>
                      <button
                        className={skinVariant === 'human' ? 'active' : ''}
                        onClick={() => setSkinVariant('human')}
                      >
                        Human Skin
                      </button>
                      <button
                        className={skinVariant === 'zombie' ? 'active' : ''}
                        onClick={() => setSkinVariant('zombie')}
                      >
                        Zombie Skin
                      </button>
                    </div>
                  )}
                  <label className="chk">
                    <input type="checkbox" checked={showSkeleton} onChange={(e) => setShowSkeleton(e.target.checked)} />
                    X-Ray Skeleton Overlay
                  </label>
                  <label className="chk">
                    <input
                      type="checkbox"
                      checked={walkInPreview}
                      onChange={(e) => {
                        setWalkInPreview(e.target.checked);
                        setCurrentTime(0);
                        setIsPlaying(true);
                      }}
                    />
                    Walk-In Approach Preview (2-Actor)
                  </label>
                  <label className="chk">
                    <input type="checkbox" checked={showLabels} onChange={(e) => setShowLabels(e.target.checked)} />
                    Bone Labels
                  </label>
                  <label className="chk">
                    <input type="checkbox" checked={showWireframe} onChange={(e) => setShowWireframe(e.target.checked)} />
                    Mesh Wireframe
                  </label>
                </div>

                {recentClips.length > 0 && (
                  <div className="card">
                    <h3>Recent AI / Studio Clips</h3>
                    <select
                      onChange={(e) => {
                        if (e.target.value) loadDiskClips(e.target.value, clipInputB);
                      }}
                    >
                      <option value="">-- Load recent clip --</option>
                      {recentClips.map((r) => (
                        <option key={r.path} value={r.path}>
                          {r.name} ({r.note || 'edit'})
                        </option>
                      ))}
                    </select>
                  </div>
                )}
              </>
            )}

            {sidebarTab === 'face' && (
              <>
                <div className="card">
                  <h3>
                    Portrait Face &amp; Skin Tone
                    <span style={{ color: '#5be09d' }}>Tone {skinTone}/5</span>
                  </h3>
                  <div className="row" style={{ marginBottom: 6 }}>
                    <button
                      className="primary"
                      onClick={() => {
                        setShowMesh(true);
                        setShowSkinTexture(true);
                        setSkinVariant('human');
                        triggerCamera('portrait');
                      }}
                    >
                      Frame Portrait (1:1)
                    </button>
                    <button
                      onClick={() => setBodyA((b) => (b === 'female' ? 'male' : 'female'))}
                      title="Toggle Male / Female Survivor Mesh"
                    >
                      {bodyA === 'female' ? 'FemaleBody.x' : 'MaleBody.x'}
                    </button>
                  </div>
                  <label className="field-label">Vanilla Skin Tone (1–5)</label>
                  <div className="tone-swatch-row">
                    {SKIN_TONE_SWATCHES.map((sw) => (
                      <button
                        key={sw.tone}
                        className={`tone-swatch ${skinTone === sw.tone ? 'active' : ''} ${sw.darkLabel ? 'dark-label' : ''}`}
                        style={{ backgroundColor: sw.hex }}
                        onClick={() => {
                          setShowSkinTexture(true);
                          setSkinVariant('human');
                          setSkinTone(sw.tone);
                        }}
                        title={`Skin Tone 0${sw.tone}`}
                      >
                        {sw.tone}
                      </button>
                    ))}
                  </div>
                  <label className="chk" style={{ marginTop: 6 }}>
                    <input
                      type="checkbox"
                      checked={autoLoadEmotionClip}
                      onChange={(e) => setAutoLoadEmotionClip(e.target.checked)}
                    />
                    Auto-load matching Emotion / Reflex .x clip
                  </label>
                </div>

                <div className="card">
                  <h3>
                    12 Canonical Feelings
                    <span style={{ color: '#4ec6ff' }}>{currentFeeling.label.toUpperCase()}</span>
                  </h3>
                  <div className="pill-switch" style={{ width: '100%', marginBottom: 5 }}>
                    {(['mild', 'moderate', 'strong'] as FeelingIntensity[]).map((inten) => (
                      <button
                        key={inten}
                        style={{ flex: 1 }}
                        className={feelingIntensity === inten ? 'active' : ''}
                        onClick={() => setFeelingIntensity(inten)}
                      >
                        {inten[0].toUpperCase() + inten.slice(1)}
                      </button>
                    ))}
                  </div>
                  <div className="feeling-grid">
                    {(faceCatalog?.feelings || [DEFAULT_CALM_FEELING]).map((f) => (
                      <button
                        key={f.id}
                        className={`fam-${f.family} ${selectedFeelingId === f.id && !manualUpperOverride ? 'active' : ''}`}
                        onClick={() => {
                          setShowMesh(true);
                          setShowSkinTexture(true);
                          setSkinVariant('human');
                          setSelectedFeelingId(f.id);
                          setManualUpperOverride('');
                          setManualMouthOverride('');
                          setManualBlinkOverride(null);
                          setActiveReflexId(null);
                          setSpeechText(f.sample_line);
                          setStatusNote(`Feeling: ${f.label} (${f.family} · ${feelingIntensity})`);
                          if (autoLoadEmotionClip && f.preview_clip) {
                            void loadDiskClips(f.preview_clip, clipInputB);
                          }
                        }}
                        title={`${f.label} (${f.family}) — Upper: ${f.upper}, Rest: ${f.resting_mouth}, Speak: ${f.speak_half}/${f.speak_wide}`}
                      >
                        {f.label}
                      </button>
                    ))}
                  </div>
                </div>

                <div className="card">
                  <h3>
                    12 Physical &amp; Vocal Reflexes
                    <span style={{ color: activeReflex ? '#ff94b8' : '#8a9bb8' }}>
                      {activeReflex ? activeReflex.label.toUpperCase() : 'READY'}
                    </span>
                  </h3>
                  <div className="reflex-grid">
                    {(faceCatalog?.reflexes || []).map((rx) => (
                      <button
                        key={rx.id}
                        className={activeReflexId === rx.id ? 'active' : ''}
                        onClick={() => {
                          setShowMesh(true);
                          setShowSkinTexture(true);
                          setSkinVariant('human');
                          if (rx.sustained && activeReflexId === rx.id) {
                            setActiveReflexId(null);
                            setStatusNote('Woke up from Sleep');
                            return;
                          }
                          setSpeechRunning(false);
                          setReflexElapsedMs(0);
                          setActiveReflexId(rx.id);
                          setStatusNote(`Reflex: ${rx.label} (${rx.triggers.join(', ')})`);
                          if (autoLoadEmotionClip && rx.preview_clip) {
                            void loadDiskClips(rx.preview_clip, clipInputB);
                          }
                        }}
                        title={`Triggers: ${rx.triggers.join(', ')}`}
                      >
                        {rx.label}
                      </button>
                    ))}
                  </div>
                </div>

                <div className="card">
                  <h3>
                    Consumable Activities (Looping)
                    <span style={{ color: activeActivity ? '#5be09d' : '#8a9bb8' }}>
                      {activeActivity ? activeActivity.label.toUpperCase() : 'IDLE'}
                    </span>
                  </h3>
                  <div className="row" style={{ flexWrap: 'wrap' }}>
                    {(faceCatalog?.activities || []).map((act) => (
                      <button
                        key={act.id}
                        className={activeActivityId === act.id ? 'active' : ''}
                        onClick={() => {
                          setShowMesh(true);
                          setShowSkinTexture(true);
                          setSkinVariant('human');
                          if (activeActivityId === act.id) {
                            setActiveActivityId(null);
                            setStatusNote('Stopped activity');
                            return;
                          }
                          setSpeechRunning(false);
                          setActiveReflexId(null);
                          setActivityElapsedMs(0);
                          setActiveActivityId(act.id);
                          setStatusNote(`Activity: ${act.label} (${act.triggers.join(', ')})`);
                          if (autoLoadEmotionClip && act.preview_clip) {
                            void loadDiskClips(act.preview_clip, clipInputB);
                          }
                        }}
                        title={`Triggers: ${act.triggers.join(', ')}`}
                      >
                        {act.label}
                      </button>
                    ))}
                  </div>
                </div>

                <div className="card">
                  <h3>
                    Word-by-Word Viseme Lip-Sync
                    <span style={{ color: speechRunning ? '#5be09d' : '#8a9bb8' }}>
                      {speechRunning ? 'SPEAKING' : 'IDLE'}
                    </span>
                  </h3>
                  <div className="row" style={{ marginBottom: 4 }}>
                    <button
                      onClick={() => {
                        const line = '*coughs softly* Oh! We have five boxes of food, Mom!';
                        setSpeechText(line);
                        startSpeechPreview(line);
                      }}
                    >
                      Viseme Test (O/E/F/M/A)
                    </button>
                  </div>
                  <label className="field-label">
                    Line (*stage directions* stay silent on {currentFeeling.resting_mouth})
                  </label>
                  <textarea
                    className="speech-input"
                    value={speechText}
                    onChange={(e) => setSpeechText(e.target.value)}
                    placeholder="Type dialogue with optional *stage directions*..."
                  />
                  <label className="field-label">Reveal Speed: {speechWps} words/sec</label>
                  <input
                    type="range"
                    min={6}
                    max={28}
                    step={1}
                    value={speechWps}
                    onChange={(e) => setSpeechWps(Number(e.target.value))}
                  />
                  <label className="chk">
                    <input
                      type="checkbox"
                      checked={showSpeechCursor}
                      onChange={(e) => setShowSpeechCursor(e.target.checked)}
                    />
                    Streaming Cursor (▌)
                  </label>
                  <div className="row" style={{ marginTop: 6 }}>
                    <button className="good" onClick={() => startSpeechPreview()}>
                      Speak ({currentFeeling.label})
                    </button>
                    <button onClick={skipSpeechPreview} disabled={!speechRunning}>
                      Skip
                    </button>
                    <button className="danger" onClick={stopSpeechPreview} disabled={!activeCadence}>
                      Clear
                    </button>
                  </div>
                </div>

                <div className="card">
                  <h3>
                    Manual 3-Layer UV Inspector
                    <span style={{ color: faceAssetsStatus?.ok ? '#5be09d' : '#f4c45d' }}>
                      {faceAssetsStatus ? `${faceAssetsStatus.present}/${faceAssetsStatus.total_expected}` : '...'}
                    </span>
                  </h3>
                  <div className="row">
                    <div>
                      <label className="field-label">Upper ({faceCatalog?.layers.upper.length || 13})</label>
                      <select
                        value={manualUpperOverride}
                        onChange={(e) => {
                          setActiveReflexId(null);
                          setManualUpperOverride(e.target.value);
                        }}
                      >
                        <option value="">Auto ({currentFeeling.upper})</option>
                        {(faceCatalog?.layers.upper || []).map((u) => (
                          <option key={u} value={u}>
                            {u}
                          </option>
                        ))}
                      </select>
                    </div>
                    <div>
                      <label className="field-label">Mouth ({faceCatalog?.layers.mouth.length || 20})</label>
                      <select
                        value={manualMouthOverride}
                        onChange={(e) => {
                          setSpeechRunning(false);
                          setActiveReflexId(null);
                          setManualMouthOverride(e.target.value);
                        }}
                      >
                        <option value="">Auto ({currentFeeling.resting_mouth})</option>
                        {(faceCatalog?.layers.mouth || []).map((m) => (
                          <option key={m} value={m}>
                            {m}
                          </option>
                        ))}
                      </select>
                    </div>
                  </div>
                  <div className="row" style={{ marginTop: 6 }}>
                    <button
                      className={manualBlinkOverride === 'blink' ? 'active' : ''}
                      onClick={() => setManualBlinkOverride((v) => (v === 'blink' ? null : 'blink'))}
                    >
                      Hold Blink
                    </button>
                    <button
                      className={manualBlinkOverride === 'squeeze' ? 'active' : ''}
                      onClick={() => setManualBlinkOverride((v) => (v === 'squeeze' ? null : 'squeeze'))}
                    >
                      Hold Squeeze (&gt;&lt;)
                    </button>
                    <label className="chk" style={{ margin: 0, justifyContent: 'center' }}>
                      <input
                        type="checkbox"
                        checked={autoBlinkOn}
                        onChange={(e) => setAutoBlinkOn(e.target.checked)}
                      />
                      Auto
                    </label>
                  </div>
                  <button
                    style={{ width: '100%', marginTop: 7 }}
                    onClick={async () => {
                      setStatusNote('Regenerating 400 PC_Faces PNGs...');
                      try {
                        const res = await api.regenerateFaceAssets();
                        clearFaceImageCache();
                        setFaceAssetNonce((n) => n + 1);
                        const cat = await api.getFaceCatalog();
                        setFaceCatalog(cat);
                        setFaceAssetsStatus(cat.status);
                        setStatusNote(`Regenerated ${res.count} PC_Faces PNGs`);
                      } catch (err) {
                        setStatusNote(`Regenerate failed: ${String(err)}`);
                      }
                    }}
                  >
                    Regenerate 400 PC_Faces PNGs
                  </button>
                </div>
              </>
            )}

            {sidebarTab === 'edit' && (
              <>
                <div className="card">
                  <h3>
                    Live Draft Editor
                    <span style={{ color: useDraftMode ? '#5be09d' : '#f4c45d' }}>
                      {useDraftMode ? 'ACTIVE' : 'VIEW ONLY'}
                    </span>
                  </h3>
                  {!useDraftMode && (
                    <button className="primary" style={{ width: '100%' }} onClick={enterDraftFromCurrent}>
                      Start Editable Draft from Current Clips
                    </button>
                  )}
                  <label className="field-label">Selected Bone ({activeActor === 'actor_a' ? 'Actor A' : 'Actor B'})</label>
                  <select value={selectedBone} onChange={(e) => setSelectedBone(e.target.value)}>
                    {EDITABLE_BONES.map((b) => (
                      <option key={b} value={b}>{b}</option>
                    ))}
                  </select>

                  {(['pitch_deg', 'yaw_deg', 'roll_deg'] as const).map((axis) => (
                    <div key={axis}>
                      <label className="field-label">
                        {axis.replace('_deg', '').toUpperCase()}: {currentBoneRot[axis]}°
                      </label>
                      <input
                        type="range"
                        min={-90}
                        max={90}
                        step={1}
                        value={currentBoneRot[axis]}
                        onChange={async (e) => {
                          await ensureDraftReady();
                          const nextVal = Number(e.target.value);
                          const res = await api.updateKeyframe(
                            activeActor,
                            selectedKfIdx,
                            {
                              rotation: {
                                ...currentBoneRot,
                                bone: selectedBone,
                                [axis]: nextVal,
                                space: gizmoSpace,
                              },
                            },
                            false
                          );
                          applyDraftResponse(res);
                        }}
                      />
                    </div>
                  ))}
                </div>

                <div className="card">
                  <h3>3D IK Handles (Press G)</h3>
                  <div className="row" style={{ flexWrap: 'wrap' }}>
                    {(['left_arm', 'right_arm', 'left_leg', 'right_leg', 'head_look_at'] as IkLimb[]).map((limb) => (
                      <button
                        key={limb}
                        className={selectedIkLimb === limb && gizmoMode === 'ik' ? 'active' : ''}
                        onClick={() => {
                          setSelectedIkLimb(limb);
                          setGizmoMode('ik');
                        }}
                      >
                        {limb.replace('_', ' ')}
                      </button>
                    ))}
                  </div>
                </div>

                <div className="card">
                  <h3>Save Draft to .x Files</h3>
                  <label className="field-label">Actor A Output Path</label>
                  <input type="text" value={savePathA} onChange={(e) => setSavePathA(e.target.value)} placeholder="/path/to/ClipA.x" />
                  {draft.actor_b.enabled && (
                    <>
                      <label className="field-label">Actor B Output Path</label>
                      <input type="text" value={savePathB} onChange={(e) => setSavePathB(e.target.value)} placeholder="/path/to/ClipB.x" />
                    </>
                  )}
                  <div className="row" style={{ marginTop: 8 }}>
                    <button
                      className="primary"
                      disabled={!useDraftMode || !savePathA.trim()}
                      onClick={async () => {
                        const res = await api.saveDraft(savePathA.trim(), savePathB.trim() || undefined);
                        setStatusNote(`Saved ${res.written_a}`);
                      }}
                    >
                      Save .x Only
                    </button>
                    <button
                      className="good"
                      onClick={() => setExportOpen(true)}
                    >
                      Export to PH / Core
                    </button>
                  </div>
                </div>
              </>
            )}

            {sidebarTab === 'pair' && (
              <>
                <div className="card">
                  <h3>Actor B Placement Relative to Actor A</h3>
                  <div className="row">
                    <div>
                      <label className="field-label">Offset X (+Left)</label>
                      <input
                        type="number"
                        step={0.02}
                        value={offsetB[0]}
                        onChange={(e) => handlePlaceBChange([Number(e.target.value), offsetB[1], offsetB[2]], yawBDeg)}
                      />
                    </div>
                    <div>
                      <label className="field-label">Offset Y (+Up)</label>
                      <input
                        type="number"
                        step={0.02}
                        value={offsetB[1]}
                        onChange={(e) => handlePlaceBChange([offsetB[0], Number(e.target.value), offsetB[2]], yawBDeg)}
                      />
                    </div>
                    <div>
                      <label className="field-label">Offset Z (+Fwd)</label>
                      <input
                        type="number"
                        step={0.02}
                        value={offsetB[2]}
                        onChange={(e) => handlePlaceBChange([offsetB[0], offsetB[1], Number(e.target.value)], yawBDeg)}
                      />
                    </div>
                  </div>
                  <label className="field-label">Actor B Yaw (deg): {yawBDeg}°</label>
                  <input
                    type="range"
                    min={-180}
                    max={180}
                    step={5}
                    value={yawBDeg}
                    onChange={(e) => handlePlaceBChange(offsetB, Number(e.target.value))}
                  />
                  <div className="row" style={{ marginTop: 6 }}>
                    <button onClick={() => handlePlaceBChange([0, 0, -0.28], 180)}>Close Kiss (-0.28)</button>
                    <button onClick={() => handlePlaceBChange([0, 0, -0.24], 180)}>Tight Contact (-0.24)</button>
                    <button onClick={() => handlePlaceBChange([0.42, 0, 0], 0)}>Side-by-Side</button>
                  </div>
                </div>

                <div className="card">
                  <h3>Puppet Opera Coupling Lua</h3>
                  <pre className="diff-box" style={{ margin: 0 }}>
{`coupling = {
    attachTo = "${coupling.attachTo}",
    offsetRight = ${coupling.offsetRight},
    offsetForward = ${coupling.offsetForward},
    offsetZ = ${coupling.offsetZ},
    facingMode = "${coupling.facingMode}",
    disableCollision = true,
    groundedCheck = ${coupling.groundedCheck},
}`}
                  </pre>
                </div>

                {currentPairMetrics && (
                  <div className="card">
                    <h3>Live Frame Contact Metrics</h3>
                    <div className="mono" style={{ fontSize: 11, lineHeight: 1.55 }}>
                      <div>Head Dist: {currentPairMetrics.head_dist}</div>
                      <div className={currentPairMetrics.torso_clipping ? 'metric-warn' : 'metric-ok'}>
                        Torso Clearance: {currentPairMetrics.torso_clearance}
                      </div>
                      <div>A L-Hand -&gt; {currentPairMetrics.a_l_hand_contact?.bone}: {currentPairMetrics.a_l_hand_contact?.dist}</div>
                      <div>A R-Hand -&gt; {currentPairMetrics.a_r_hand_contact?.bone}: {currentPairMetrics.a_r_hand_contact?.dist}</div>
                      <div>B L-Hand -&gt; {currentPairMetrics.b_l_hand_contact?.bone}: {currentPairMetrics.b_l_hand_contact?.dist}</div>
                      <div>B R-Hand -&gt; {currentPairMetrics.b_r_hand_contact?.bone}: {currentPairMetrics.b_r_hand_contact?.dist}</div>
                    </div>
                  </div>
                )}
              </>
            )}
          </div>
        </div>

        {/* CENTER THREE.JS 3D VIEWPORT */}
        <Viewport3D
          clipA={clipA}
          clipB={clipB}
          walkClip={walkClip}
          walkInPreview={walkInPreview}
          walkInSec={WALK_IN_SEC}
          bodyMeshMale={bodyMeshMale}
          bodyMeshFemale={bodyMeshFemale}
          bodyA={bodyA}
          bodyB={bodyB}
          offsetB={offsetB}
          yawBDeg={yawBDeg}
          currentTime={currentTime}
          duration={duration}
          showMesh={showMesh}
          showSkinTexture={showSkinTexture}
          skinVariant={skinVariant}
          skinTone={skinTone}
          faceStateA={faceStateA}
          faceStateB={faceStateB}
          faceAssetNonce={faceAssetNonce}
          speechCaption={speechCaption}
          showSkeleton={showSkeleton}
          showWireframe={showWireframe}
          showLabels={showLabels}
          showOnionSkin={showOnionSkin}
          activeActor={activeActor}
          selectedBone={selectedBone}
          selectedIkLimb={selectedIkLimb}
          gizmoMode={gizmoMode}
          gizmoSpace={gizmoSpace}
          cameraPresetReq={cameraPresetReq}
          pairMetrics={currentPairMetrics}
          coupling={coupling}
          statusNote={statusNote}
          onSelectActorBone={(actor, bone) => {
            setActiveActor(actor);
            setSelectedBone(bone);
          }}
          onSelectIkLimb={(limb) => setSelectedIkLimb(limb)}
          onRotateBoneCommit={handleRotateBoneCommit}
          onIkDragCommit={handleIkDragCommit}
          onPlaceBChange={handlePlaceBChange}
        />
      </div>

      {/* BOTTOM DUAL-ACTOR DOPE-SHEET TIMELINE */}
      <Timeline
        draft={draft}
        isPlaying={isPlaying}
        loop={loopPlay}
        speed={speed}
        currentTime={currentTime}
        duration={duration}
        activeActor={activeActor}
        selectedKfIdx={selectedKfIdx}
        showOnionSkin={showOnionSkin}
        canUndo={canUndo}
        canRedo={canRedo}
        onTogglePlay={() => setIsPlaying((p) => !p)}
        onStepFrame={(delta) => {
          setIsPlaying(false);
          setCurrentTime((t) => Math.max(0, Math.min(duration, t + delta / 30)));
        }}
        onSeek={(t) => {
          setIsPlaying(false);
          setCurrentTime(t);
        }}
        onSetSpeed={setSpeed}
        onToggleLoop={() => setLoopPlay((v) => !v)}
        onToggleOnionSkin={() => setShowOnionSkin((v) => !v)}
        onSelectKeyframe={(actor, idx, tSec) => {
          setActiveActor(actor);
          setSelectedKfIdx(idx);
          setIsPlaying(false);
          setCurrentTime(tSec);
        }}
        onRetimeKeyframe={handleRetimeKeyframe}
        onAddKeyframe={handleAddKeyframe}
        onDuplicateKeyframe={handleDuplicateKeyframe}
        onDeleteKeyframe={handleDeleteKeyframe}
        onChangeEasing={async (easing) => {
          await ensureDraftReady();
          const res = await api.updateKeyframe(activeActor, selectedKfIdx, { easing }, true);
          applyDraftResponse(res);
        }}
        onUndo={handleUndo}
        onRedo={handleRedo}
        onUtility={handleUtility}
      />

      <ImportDrawer
        open={importOpen}
        onClose={() => setImportOpen(false)}
        onImportedPreview={(payload, outputPath, clipName) => {
          setClipA(payload);
          setClipB(null);
          setClipInputA(outputPath);
          setClipInputB('');
          setCurrentTime(0);
          setIsPlaying(true);
          setLoopPlay(true);
          setStatusNote(`Imported & playing ${clipName} (PZ Bip01)`);
          setCatalogRefreshNonce((n) => n + 1);
        }}
        onOpenExport={() => setExportOpen(true)}
      />

      {/* PROJECTHOOMANS EXPORT DRAWER */}
      <ExportDrawer
        open={exportOpen}
        onClose={() => setExportOpen(false)}
        useDraft={useDraftMode}
        clipARef={clipA?.path || clipInputA}
        clipBRef={clipB?.path || clipInputB}
        clipAName={useDraftMode ? draft.actor_a.clip_name : (clipA?.name || 'PNC_CustomA')}
        clipBName={useDraftMode ? draft.actor_b.clip_name : (clipB?.name || '')}
        offsetB={offsetB}
        yawBDeg={yawBDeg}
        coupling={coupling}
      />
    </div>
  );
}
