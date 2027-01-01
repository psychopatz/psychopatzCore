import React, { useEffect, useRef, useState } from 'react';
import * as THREE from 'three';
import { OrbitControls } from 'three/examples/jsm/controls/OrbitControls.js';
import { TransformControls } from 'three/examples/jsm/controls/TransformControls.js';
import { applyFrameToSkinnedRig, buildSkinnedActorRig, type SkinnedActorRig } from './skinning';
import { FaceTextureCompositor } from './faceSpeech';
import type {
  ActorKey,
  BodyMeshPayload,
  BodyType,
  CameraPreset,
  ClipFrame,
  ClipPayload,
  FaceOverlayState,
  GizmoMode,
  IkLimb,
  MouthShape,
  PairFrameMetrics,
  PuppetOperaCoupling,
  SkinTone,
  SpeechToken,
} from './types';

export interface SpeechCaptionOverlay {
  tokens: SpeechToken[];
  visibleCount: number;
  isSpeaking: boolean;
  isStage: boolean;
  showCursor: boolean;
  feelingLabel: string;
  intensity: string;
  activeReflexLabel: string | null;
  upper: string | null;
  mouth: string | null;
  blink: 'blink' | 'squeeze' | null;
  onSkip?: () => void;
}

interface Viewport3DProps {
  clipA: ClipPayload | null;
  clipB: ClipPayload | null;
  walkClip: ClipPayload | null;
  walkInPreview: boolean;
  walkInSec: number;
  bodyMeshMale: BodyMeshPayload | null;
  bodyMeshFemale: BodyMeshPayload | null;
  bodyA: BodyType;
  bodyB: BodyType;
  offsetB: [number, number, number];
  yawBDeg: number;
  currentTime: number;
  duration: number;
  showMesh: boolean;
  showSkinTexture: boolean;
  skinVariant: 'human' | 'zombie';
  skinTone: SkinTone;
  faceStateA: FaceOverlayState;
  faceStateB: FaceOverlayState;
  faceAssetNonce: number;
  speechCaption: SpeechCaptionOverlay | null;
  showSkeleton: boolean;
  showWireframe: boolean;
  showLabels: boolean;
  showOnionSkin: boolean;
  activeActor: ActorKey;
  selectedBone: string;
  selectedIkLimb: IkLimb;
  gizmoMode: GizmoMode;
  gizmoSpace: 'world' | 'local';
  cameraPresetReq: { preset: CameraPreset; seq: number } | null;
  pairMetrics: PairFrameMetrics | null;
  coupling: PuppetOperaCoupling | null;
  statusNote: string;
  onSelectActorBone: (actor: ActorKey, bone: string) => void;
  onSelectIkLimb: (limb: IkLimb) => void;
  onRotateBoneCommit: (actor: ActorKey, bone: string, eulerDeg: { pitch: number; yaw: number; roll: number }) => void;
  onIkDragCommit: (actor: ActorKey, limb: IkLimb, targetWorld: [number, number, number]) => void;
  onPlaceBChange: (offsetB: [number, number, number], yawBDeg: number) => void;
}

const KEY_LABEL_BONES = [
  'Bip01_Pelvis',
  'Bip01_Head',
  'Bip01_L_Hand',
  'Bip01_R_Hand',
  'Bip01_L_Foot',
  'Bip01_R_Foot',
];

const IK_BONE_MAP: Record<IkLimb, string> = {
  left_arm: 'Bip01_L_Hand',
  right_arm: 'Bip01_R_Hand',
  left_leg: 'Bip01_L_Foot',
  right_leg: 'Bip01_R_Foot',
  head_look_at: 'Bip01_HeadNub',
};

function colorForSide(actorIdx: number, side: string): number {
  if (actorIdx === 0) {
    if (side === 'left') return 0x4ec6ff;
    if (side === 'right') return 0xff924c;
    if (side === 'head') return 0xfae096;
    return 0xdce4f0;
  }
  if (side === 'left') return 0x78f2a2;
  if (side === 'right') return 0xf576d2;
  if (side === 'head') return 0xc3fcbe;
  return 0xbdd0eb;
}

function sampleFrame(clip: ClipPayload | null, currentTime: number): ClipFrame | null {
  if (!clip || !clip.frames.length) return null;
  const dur = Math.max(clip.duration_sec, 0.01);
  const u = Math.max(0, Math.min(1, currentTime / dur));
  const idx = Math.min(clip.frames.length - 1, Math.round(u * (clip.frames.length - 1)));
  return clip.frames[idx];
}

interface SkeletonVisual {
  group: THREE.Group;
  joints: Map<string, THREE.Mesh>;
  bones: { mesh: THREE.Mesh; parent: string; child: string }[];
  dispose: () => void;
}

function buildSkeletonVisual(
  segments: [string, string, string, number][],
  actorIdx: number,
  actorKey: ActorKey,
  opacity = 0.92,
  isGhost = false
): SkeletonVisual {
  const group = new THREE.Group();
  const joints = new Map<string, THREE.Mesh>();
  const bones: { mesh: THREE.Mesh; parent: string; child: string }[] = [];
  const geometries: THREE.BufferGeometry[] = [];
  const materials: THREE.Material[] = [];

  const jointGeo = new THREE.SphereGeometry(isGhost ? 0.014 : 0.019, 10, 10);
  const boneGeo = new THREE.CylinderGeometry(1, 1, 1, 8);
  geometries.push(jointGeo, boneGeo);

  const jointSet = new Set<string>();
  for (const [p, c, side, rad] of segments) {
    jointSet.add(p);
    jointSet.add(c);
    const col = isGhost ? (actorIdx === 0 ? 0x4ec6ff : 0xc77dff) : colorForSide(actorIdx, side);
    const mat = new THREE.MeshStandardMaterial({
      color: col,
      roughness: 0.4,
      metalness: 0.1,
      transparent: true,
      opacity: isGhost ? 0.28 : opacity,
      depthTest: !isGhost,
    });
    materials.push(mat);
    const cyl = new THREE.Mesh(boneGeo, mat);
    cyl.userData = { actorKey, boneName: c, radius: Math.max(0.008, rad * 0.35) };
    group.add(cyl);
    bones.push({ mesh: cyl, parent: p, child: c });
  }

  for (const bName of jointSet) {
    const mat = new THREE.MeshStandardMaterial({
      color: isGhost ? 0x8ea9cc : 0xf4f8ff,
      emissive: 0x000000,
      roughness: 0.35,
      transparent: true,
      opacity: isGhost ? 0.25 : opacity,
      depthTest: false,
    });
    materials.push(mat);
    const sph = new THREE.Mesh(jointGeo, mat);
    sph.renderOrder = 20;
    sph.userData = { actorKey, boneName: bName, isJoint: true };
    group.add(sph);
    joints.set(bName, sph);
  }

  return {
    group,
    joints,
    bones,
    dispose: () => {
      geometries.forEach((g) => g.dispose());
      materials.forEach((m) => m.dispose());
    },
  };
}

const _vA = new THREE.Vector3();
const _vB = new THREE.Vector3();
const _vMid = new THREE.Vector3();
const _vDir = new THREE.Vector3();
const _upY = new THREE.Vector3(0, 1, 0);
const _quat = new THREE.Quaternion();

function updateSkeletonVisual(
  vis: SkeletonVisual,
  frame: ClipFrame,
  selectedBone: string | null
): void {
  const pos = frame.pos || {};
  for (const [bName, sph] of vis.joints.entries()) {
    const p = pos[bName];
    if (p) {
      sph.visible = true;
      sph.position.set(p[0], p[1], p[2]);
      const mat = sph.material as THREE.MeshStandardMaterial;
      const isSel = selectedBone === bName;
      mat.color.setHex(isSel ? 0xffe066 : 0xf4f8ff);
      mat.emissive.setHex(isSel ? 0xaa7700 : 0x000000);
      sph.scale.setScalar(isSel ? 1.55 : 1.0);
    } else {
      sph.visible = false;
    }
  }
  for (const seg of vis.bones) {
    const pa = pos[seg.parent];
    const pb = pos[seg.child];
    if (!pa || !pb) {
      seg.mesh.visible = false;
      continue;
    }
    seg.mesh.visible = true;
    _vA.set(pa[0], pa[1], pa[2]);
    _vB.set(pb[0], pb[1], pb[2]);
    _vMid.addVectors(_vA, _vB).multiplyScalar(0.5);
    _vDir.subVectors(_vB, _vA);
    const len = _vDir.length();
    if (len < 1e-5) {
      seg.mesh.visible = false;
      continue;
    }
    seg.mesh.position.copy(_vMid);
    _quat.setFromUnitVectors(_upY, _vDir.normalize());
    seg.mesh.quaternion.copy(_quat);
    const r = Number(seg.mesh.userData.radius || 0.012);
    seg.mesh.scale.set(r, len, r);
  }
}

export const Viewport3D: React.FC<Viewport3DProps> = (props) => {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const [boneLabels, setBoneLabels] = useState<{ name: string; x: number; y: number }[]>([]);
  const [portraitGuideOn, setPortraitGuideOn] = useState(false);
  const [gizmoAxes, setGizmoAxes] = useState<{ x: [number, number]; y: [number, number]; z: [number, number] }>({
    x: [22, 0],
    y: [0, -22],
    z: [-14, 14],
  });

  const sceneRef = useRef<THREE.Scene | null>(null);
  const cameraRef = useRef<THREE.PerspectiveCamera | null>(null);
  const controlsRef = useRef<OrbitControls | null>(null);
  const transformRef = useRef<TransformControls | null>(null);
  const gizmoProxyRef = useRef<THREE.Object3D | null>(null);
  const actorARootRef = useRef<THREE.Group | null>(null);
  const actorBRootRef = useRef<THREE.Group | null>(null);
  const rigARef = useRef<SkinnedActorRig | null>(null);
  const rigBRef = useRef<SkinnedActorRig | null>(null);
  const faceCompARef = useRef<FaceTextureCompositor | null>(null);
  const faceCompBRef = useRef<FaceTextureCompositor | null>(null);
  const skelARef = useRef<SkeletonVisual | null>(null);
  const skelBRef = useRef<SkeletonVisual | null>(null);
  const ghostARef = useRef<SkeletonVisual | null>(null);
  const ghostBRef = useRef<SkeletonVisual | null>(null);
  const ikHandlesRef = useRef<Map<IkLimb, THREE.Mesh>>(new Map());
  const floorMarkerBRef = useRef<THREE.Mesh | null>(null);

  const propsRef = useRef(props);
  propsRef.current = props;

  // Initialize Three.js scene once
  useEffect(() => {
    const el = containerRef.current;
    if (!el) return;

    const scene = new THREE.Scene();
    scene.background = new THREE.Color(0x101621);
    sceneRef.current = scene;

    const camera = new THREE.PerspectiveCamera(40, el.clientWidth / Math.max(1, el.clientHeight), 0.05, 60);
    // PZ Isometric +Y UP right-handed camera: looks from (+X, +Y, +Z) toward torso center
    camera.position.set(1.65, 1.38, 1.85);
    camera.up.set(0, 1, 0);
    cameraRef.current = camera;

    const renderer = new THREE.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setSize(el.clientWidth, el.clientHeight);
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    el.appendChild(renderer.domElement);

    const controls = new OrbitControls(camera, renderer.domElement);
    controls.enableDamping = true;
    controls.dampingFactor = 0.08;
    controls.target.set(0, 0.52, 0.15);
    controls.minDistance = 0.35;
    controls.maxDistance = 12;
    controls.update();
    controlsRef.current = controls;

    // Lighting
    const hemi = new THREE.HemisphereLight(0xdbe8ff, 0x263142, 0.9);
    scene.add(hemi);

    const dirLight = new THREE.DirectionalLight(0xfff6e8, 1.35);
    dirLight.position.set(2.5, 4.2, 2.8);
    dirLight.castShadow = true;
    dirLight.shadow.mapSize.set(1024, 1024);
    dirLight.shadow.camera.near = 0.5;
    dirLight.shadow.camera.far = 15;
    const sc = 2.2;
    dirLight.shadow.camera.left = -sc;
    dirLight.shadow.camera.right = sc;
    dirLight.shadow.camera.top = sc;
    dirLight.shadow.camera.bottom = -sc;
    dirLight.shadow.bias = -0.0005;
    scene.add(dirLight);

    const rimLight = new THREE.DirectionalLight(0x6eb8ff, 0.55);
    rimLight.position.set(-2.5, 2.2, -2.5);
    scene.add(rimLight);

    // Ground plane + 1-tile PZ grid
    const floorGeo = new THREE.PlaneGeometry(10, 10);
    const floorMat = new THREE.ShadowMaterial({ opacity: 0.36 });
    const floor = new THREE.Mesh(floorGeo, floorMat);
    floor.rotation.x = -Math.PI / 2;
    floor.receiveShadow = true;
    scene.add(floor);

    const grid = new THREE.GridHelper(4.0, 16, 0x3b4d6b, 0x1e2838);
    grid.position.y = 0.001;
    scene.add(grid);

    // Axis arrows: -Z (Character Forward = Green), +X (Character Left = Cyan)
    const fwdArrow = new THREE.ArrowHelper(new THREE.Vector3(0, 0, -1), new THREE.Vector3(0, 0.004, 0), 0.55, 0x5be09d, 0.11, 0.06);
    const leftArrow = new THREE.ArrowHelper(new THREE.Vector3(1, 0, 0), new THREE.Vector3(0, 0.004, 0), 0.45, 0x4ec6ff, 0.09, 0.05);
    scene.add(fwdArrow, leftArrow);

    // Actor roots
    const actorARoot = new THREE.Group();
    const actorBRoot = new THREE.Group();
    scene.add(actorARoot, actorBRoot);
    actorARootRef.current = actorARoot;
    actorBRootRef.current = actorBRoot;

    // Actor B floor ring marker
    const ringGeo = new THREE.RingGeometry(0.16, 0.21, 32);
    const ringMat = new THREE.MeshBasicMaterial({ color: 0xc77dff, side: THREE.DoubleSide, transparent: true, opacity: 0.7 });
    const floorMarkerB = new THREE.Mesh(ringGeo, ringMat);
    floorMarkerB.rotation.x = -Math.PI / 2;
    floorMarkerB.position.y = 0.005;
    actorBRoot.add(floorMarkerB);
    floorMarkerBRef.current = floorMarkerB;

    // IK Handle spheres
    const ikLimbs: { limb: IkLimb; color: number }[] = [
      { limb: 'left_arm', color: 0x4ec6ff },
      { limb: 'right_arm', color: 0xff924c },
      { limb: 'left_leg', color: 0x5be09d },
      { limb: 'right_leg', color: 0xf4c45d },
      { limb: 'head_look_at', color: 0xff6b9d },
    ];
    const ikGeo = new THREE.OctahedronGeometry(0.036, 0);
    for (const item of ikLimbs) {
      const m = new THREE.Mesh(
        ikGeo,
        new THREE.MeshStandardMaterial({
          color: item.color,
          emissive: item.color,
          emissiveIntensity: 0.35,
          transparent: true,
          opacity: 0.9,
          depthTest: false,
        })
      );
      m.renderOrder = 30;
      m.visible = false;
      m.userData = { isIkHandle: true, limb: item.limb };
      scene.add(m);
      ikHandlesRef.current.set(item.limb, m);
    }

    // TransformControls + proxy
    const proxy = new THREE.Object3D();
    scene.add(proxy);
    gizmoProxyRef.current = proxy;

    const tControls = new TransformControls(camera, renderer.domElement);
    tControls.setSize(0.65);
    const tHelper = tControls.getHelper();
    scene.add(tHelper);
    transformRef.current = tControls;

    let dragStartQuat = new THREE.Quaternion();

    tControls.addEventListener('dragging-changed', (ev) => {
      const dragging = Boolean(ev.value);
      controls.enabled = !dragging;
      const p = propsRef.current;

      if (dragging) {
        dragStartQuat = proxy.quaternion.clone();
      } else {
        if (p.gizmoMode === 'rotate') {
          const qDelta = proxy.quaternion.clone().multiply(dragStartQuat.clone().invert());
          const eu = new THREE.Euler().setFromQuaternion(qDelta, 'XYZ');
          const pitch = THREE.MathUtils.radToDeg(eu.x);
          const yaw = THREE.MathUtils.radToDeg(eu.y);
          const roll = THREE.MathUtils.radToDeg(eu.z);
          if (Math.abs(pitch) + Math.abs(yaw) + Math.abs(roll) > 0.3) {
            p.onRotateBoneCommit(p.activeActor, p.selectedBone, {
              pitch: Math.round(pitch * 10) / 10,
              yaw: Math.round(yaw * 10) / 10,
              roll: Math.round(roll * 10) / 10,
            });
          }
          proxy.quaternion.identity();
        } else if (p.gizmoMode === 'ik') {
          p.onIkDragCommit(p.activeActor, p.selectedIkLimb, [
            Math.round(proxy.position.x * 1000) / 1000,
            Math.round(proxy.position.y * 1000) / 1000,
            Math.round(proxy.position.z * 1000) / 1000,
          ]);
        } else if (p.gizmoMode === 'place_b') {
          const newOff: [number, number, number] = [
            Math.round(proxy.position.x * 1000) / 1000,
            Math.round(Math.max(0, proxy.position.y) * 1000) / 1000,
            Math.round(proxy.position.z * 1000) / 1000,
          ];
          const newYaw = Math.round(THREE.MathUtils.radToDeg(proxy.rotation.y) * 10) / 10;
          p.onPlaceBChange(newOff, newYaw);
        }
      }
    });

    tControls.addEventListener('objectChange', () => {
      const p = propsRef.current;
      if (tControls.dragging && p.gizmoMode === 'place_b' && actorBRootRef.current) {
        actorBRootRef.current.position.set(proxy.position.x, Math.max(0, proxy.position.y), proxy.position.z);
      }
    });

    // Raycast click to select bones or IK handles
    const raycaster = new THREE.Raycaster();
    const pointer = new THREE.Vector2();
    let downX = 0;
    let downY = 0;

    const onPointerDown = (e: PointerEvent) => {
      downX = e.clientX;
      downY = e.clientY;
    };

    const onPointerUp = (e: PointerEvent) => {
      if (Math.hypot(e.clientX - downX, e.clientY - downY) > 5) return;
      if (tControls.dragging) return;
      const rect = renderer.domElement.getBoundingClientRect();
      pointer.x = ((e.clientX - rect.left) / rect.width) * 2 - 1;
      pointer.y = -((e.clientY - rect.top) / rect.height) * 2 + 1;
      raycaster.setFromCamera(pointer, camera);

      const p = propsRef.current;
      if (p.gizmoMode === 'ik') {
        const handleMeshes = Array.from(ikHandlesRef.current.values()).filter((m) => m.visible);
        const hits = raycaster.intersectObjects(handleMeshes, false);
        if (hits.length > 0 && hits[0].object.userData.limb) {
          p.onSelectIkLimb(hits[0].object.userData.limb as IkLimb);
          return;
        }
      }

      const pickables: THREE.Object3D[] = [];
      if (skelARef.current) pickables.push(...Array.from(skelARef.current.joints.values()));
      if (skelBRef.current) pickables.push(...Array.from(skelBRef.current.joints.values()));
      const hits = raycaster.intersectObjects(pickables, false);
      if (hits.length > 0) {
        const ud = hits[0].object.userData;
        if (ud.actorKey && ud.boneName) {
          p.onSelectActorBone(ud.actorKey as ActorKey, String(ud.boneName));
        }
      }
    };

    renderer.domElement.addEventListener('pointerdown', onPointerDown);
    renderer.domElement.addEventListener('pointerup', onPointerUp);

    // Resize observer
    const ro = new ResizeObserver(() => {
      if (!el) return;
      const w = el.clientWidth;
      const h = Math.max(1, el.clientHeight);
      camera.aspect = w / h;
      camera.updateProjectionMatrix();
      renderer.setSize(w, h);
    });
    ro.observe(el);

    // Animation loop
    let rafId = 0;
    let labelTick = 0;
    const projVec = new THREE.Vector3();

    const animate = () => {
      rafId = requestAnimationFrame(animate);
      controls.update();
      renderer.render(scene, camera);

      labelTick++;
      if (labelTick % 4 === 0) {
        // Update corner orientation gizmo axes in camera screen space
        const invCamQ = camera.quaternion.clone().invert();
        const axX = new THREE.Vector3(1, 0, 0).applyQuaternion(invCamQ);
        const axY = new THREE.Vector3(0, 1, 0).applyQuaternion(invCamQ);
        const axZ = new THREE.Vector3(0, 0, 1).applyQuaternion(invCamQ);
        setGizmoAxes({
          x: [axX.x * 24, -axX.y * 24],
          y: [axY.x * 24, -axY.y * 24],
          z: [axZ.x * 24, -axZ.y * 24],
        });

        const p = propsRef.current;
        if (p.showLabels && p.clipA) {
          const f = sampleFrame(p.clipA, p.currentTime);
          if (f) {
            const w = el.clientWidth;
            const h = el.clientHeight;
            const nextLabels: { name: string; x: number; y: number }[] = [];
            for (const b of KEY_LABEL_BONES) {
              const pt = f.pos[b];
              if (!pt) continue;
              projVec.set(pt[0], pt[1], pt[2]).project(camera);
              if (projVec.z < 1) {
                nextLabels.push({
                  name: b.replace('Bip01_', ''),
                  x: (projVec.x * 0.5 + 0.5) * w,
                  y: (-projVec.y * 0.5 + 0.5) * h,
                });
              }
            }
            setBoneLabels(nextLabels);
          }
        } else {
          setBoneLabels((prev) => (prev.length ? [] : prev));
        }
      }
    };
    animate();

    return () => {
      cancelAnimationFrame(rafId);
      ro.disconnect();
      renderer.domElement.removeEventListener('pointerdown', onPointerDown);
      renderer.domElement.removeEventListener('pointerup', onPointerUp);
      faceCompARef.current?.dispose();
      faceCompARef.current = null;
      faceCompBRef.current?.dispose();
      faceCompBRef.current = null;
      tControls.dispose();
      controls.dispose();
      renderer.dispose();
      if (renderer.domElement.parentNode === el) {
        el.removeChild(renderer.domElement);
      }
    };
  }, []);

  // Build / swap Actor A SkinnedMesh (never rebuilds mesh on blink/mouth/tone toggles)
  useEffect(() => {
    const root = actorARootRef.current;
    if (!root) return;
    if (rigARef.current) {
      root.remove(rigARef.current.group);
      rigARef.current.dispose();
      rigARef.current = null;
    }
    const payload = props.bodyA === 'female' ? props.bodyMeshFemale : props.bodyA === 'male' ? props.bodyMeshMale : null;
    if (payload) {
      if (!faceCompARef.current) {
        faceCompARef.current = new FaceTextureCompositor();
      }
      const rig = buildSkinnedActorRig(
        payload,
        0xb8cae0,
        props.showSkinTexture ? faceCompARef.current.texture : null
      );
      root.add(rig.group);
      rigARef.current = rig;
    }
  }, [props.bodyA, props.bodyMeshMale, props.bodyMeshFemale]);

  // Live 256x256 facial texture composite for Actor A (zero mesh rebuild, <0.1ms blit)
  useEffect(() => {
    const rig = rigARef.current;
    if (!rig) return;
    if (!props.showSkinTexture || props.bodyA === 'none') {
      rig.setMapTexture(null);
      return;
    }
    if (!faceCompARef.current) {
      faceCompARef.current = new FaceTextureCompositor();
    }
    const comp = faceCompARef.current;
    rig.setMapTexture(comp.texture);
    if (props.skinVariant === 'human') {
      comp.prewarmOverlays(props.bodyA, props.skinTone, props.faceAssetNonce, {
        uppers: props.faceStateA.upper ? [props.faceStateA.upper] : ['calm'],
        mouths: props.faceStateA.mouth ? [props.faceStateA.mouth] : ['neutral'],
      });
    }
    void comp.update({
      body: props.bodyA,
      skinVariant: props.skinVariant,
      tone: props.skinTone,
      face: props.faceStateA,
      assetNonce: props.faceAssetNonce,
    });
  }, [
    props.bodyA,
    props.bodyMeshMale,
    props.bodyMeshFemale,
    props.showSkinTexture,
    props.skinVariant,
    props.skinTone,
    props.faceStateA.upper,
    props.faceStateA.blink,
    props.faceStateA.mouth,
    props.faceAssetNonce,
  ]);

  // Build / swap Actor B SkinnedMesh
  useEffect(() => {
    const root = actorBRootRef.current;
    if (!root) return;
    if (rigBRef.current) {
      root.remove(rigBRef.current.group);
      rigBRef.current.dispose();
      rigBRef.current = null;
    }
    const payload = props.bodyB === 'female' ? props.bodyMeshFemale : props.bodyB === 'male' ? props.bodyMeshMale : null;
    if (payload) {
      if (!faceCompBRef.current) {
        faceCompBRef.current = new FaceTextureCompositor();
      }
      const rig = buildSkinnedActorRig(
        payload,
        0xd8b4dc,
        props.showSkinTexture ? faceCompBRef.current.texture : null
      );
      root.add(rig.group);
      rigBRef.current = rig;
    }
  }, [props.bodyB, props.bodyMeshMale, props.bodyMeshFemale]);

  // Live 256x256 facial texture composite for Actor B
  useEffect(() => {
    const rig = rigBRef.current;
    if (!rig) return;
    if (!props.showSkinTexture || props.bodyB === 'none') {
      rig.setMapTexture(null);
      return;
    }
    if (!faceCompBRef.current) {
      faceCompBRef.current = new FaceTextureCompositor();
    }
    const comp = faceCompBRef.current;
    rig.setMapTexture(comp.texture);
    void comp.update({
      body: props.bodyB,
      skinVariant: props.skinVariant,
      tone: props.skinTone,
      face: props.faceStateB,
      assetNonce: props.faceAssetNonce,
    });
  }, [
    props.bodyB,
    props.bodyMeshMale,
    props.bodyMeshFemale,
    props.showSkinTexture,
    props.skinVariant,
    props.skinTone,
    props.faceStateB.upper,
    props.faceStateB.blink,
    props.faceStateB.mouth,
    props.faceAssetNonce,
  ]);

  // Build Skeleton & Ghost visuals when clip segments change
  useEffect(() => {
    const rootA = actorARootRef.current;
    if (!rootA) return;
    if (skelARef.current) {
      rootA.remove(skelARef.current.group);
      skelARef.current.dispose();
      skelARef.current = null;
    }
    if (ghostARef.current) {
      rootA.remove(ghostARef.current.group);
      ghostARef.current.dispose();
      ghostARef.current = null;
    }
    if (props.clipA) {
      skelARef.current = buildSkeletonVisual(props.clipA.segments, 0, 'actor_a');
      ghostARef.current = buildSkeletonVisual(props.clipA.segments, 0, 'actor_a', 0.25, true);
      rootA.add(skelARef.current.group, ghostARef.current.group);
    }
  }, [props.clipA?.name]);

  useEffect(() => {
    const rootB = actorBRootRef.current;
    if (!rootB) return;
    if (skelBRef.current) {
      rootB.remove(skelBRef.current.group);
      skelBRef.current.dispose();
      skelBRef.current = null;
    }
    if (ghostBRef.current) {
      rootB.remove(ghostBRef.current.group);
      ghostBRef.current.dispose();
      ghostBRef.current = null;
    }
    if (props.clipB) {
      skelBRef.current = buildSkeletonVisual(props.clipB.segments, 1, 'actor_b');
      ghostBRef.current = buildSkeletonVisual(props.clipB.segments, 1, 'actor_b', 0.25, true);
      rootB.add(skelBRef.current.group, ghostBRef.current.group);
    }
  }, [props.clipB?.name]);

  // Apply Camera Presets
  useEffect(() => {
    if (!props.cameraPresetReq || !cameraRef.current || !controlsRef.current) return;
    const cam = cameraRef.current;
    const ctrl = controlsRef.current;
    const hasB = Boolean(props.clipB);
    const midX = hasB ? props.offsetB[0] * 0.5 : 0;
    const midZ = hasB ? props.offsetB[2] * 0.5 : 0;

    switch (props.cameraPresetReq.preset) {
      case 'iso':
      case 'reset':
        ctrl.target.set(midX, 0.52, midZ);
        cam.position.set(midX + 1.65, 1.38, midZ + 1.65);
        break;
      case 'front':
        ctrl.target.set(midX, 0.52, midZ);
        cam.position.set(midX, 0.65, midZ + 2.1);
        break;
      case 'side':
        ctrl.target.set(midX, 0.52, midZ);
        cam.position.set(midX + 2.1, 0.62, midZ);
        break;
      case 'back':
        ctrl.target.set(midX, 0.52, midZ);
        cam.position.set(midX, 0.65, midZ - 2.1);
        break;
      case 'top':
        ctrl.target.set(midX, 0.45, midZ);
        cam.position.set(midX, 2.8, midZ + 0.01);
        break;
      case 'closeup':
        ctrl.target.set(midX, 0.80, midZ);
        cam.position.set(midX + 0.72, 0.92, midZ + 0.42);
        setPortraitGuideOn(false);
        break;
      case 'portrait':
        ctrl.target.set(0, 0.80, 0);
        cam.position.set(0, 0.80, -0.78);
        setPortraitGuideOn(true);
        break;
      case 'frame':
        ctrl.target.set(midX, 0.55, midZ);
        cam.position.set(midX + 1.4, 1.15, midZ + 1.4);
        setPortraitGuideOn(false);
        break;
      default:
        setPortraitGuideOn(false);
        break;
    }
    if (props.cameraPresetReq.preset !== 'portrait') {
      setPortraitGuideOn(false);
    }
    cam.up.set(0, 1, 0);
    ctrl.update();
  }, [props.cameraPresetReq]);

  // Update per-frame poses, actor B placement, Walk-In approach, IK handles, and TransformControls
  useEffect(() => {
    const rootA = actorARootRef.current;
    const rootB = actorBRootRef.current;
    const inWalkPhase = Boolean(props.walkInPreview && props.clipB && props.walkClip && props.currentTime < props.walkInSec);
    const clipTime = props.walkInPreview && props.clipB ? Math.max(0, props.currentTime - props.walkInSec) : props.currentTime;

    let extraOffAZ = 0;
    let extraOffBZ = 0;
    if (inWalkPhase) {
      const uRaw = Math.max(0, Math.min(1, props.currentTime / Math.max(0.05, props.walkInSec)));
      const u = uRaw * uRaw * (3 - 2 * uRaw);
      const approachDist = 0.44 * (1 - u);
      extraOffAZ = approachDist;
      extraOffBZ = -approachDist;
    }

    if (rootA) {
      rootA.position.set(0, 0, extraOffAZ);
      rootA.updateMatrixWorld(true);
    }
    if (rootB) {
      rootB.visible = Boolean(props.clipB);
      rootB.position.set(props.offsetB[0], props.offsetB[1], props.offsetB[2] + extraOffBZ);
      rootB.rotation.set(0, THREE.MathUtils.degToRad(props.yawBDeg), 0);
      rootB.updateMatrixWorld(true);
    }
    if (floorMarkerBRef.current) {
      floorMarkerBRef.current.visible = Boolean(props.clipB);
    }

    const activeClipA = inWalkPhase && props.walkClip ? props.walkClip : props.clipA;
    const activeClipB = inWalkPhase && props.walkClip ? props.walkClip : props.clipB;
    const sampleT = inWalkPhase ? (props.currentTime % Math.max(0.05, props.walkClip?.duration_sec || 1)) : clipTime;

    const fA = sampleFrame(activeClipA, sampleT);
    const fB = sampleFrame(activeClipB, sampleT);

    if (rigARef.current) {
      rigARef.current.mesh.visible = props.showMesh && Boolean(fA);
      rigARef.current.material.wireframe = props.showWireframe;
      if (fA) applyFrameToSkinnedRig(rigARef.current, fA);
    }
    if (rigBRef.current) {
      rigBRef.current.mesh.visible = props.showMesh && Boolean(fB);
      rigBRef.current.material.wireframe = props.showWireframe;
      if (fB) applyFrameToSkinnedRig(rigBRef.current, fB);
    }

    if (skelARef.current) {
      skelARef.current.group.visible = props.showSkeleton && Boolean(fA);
      if (fA) updateSkeletonVisual(skelARef.current, fA, props.activeActor === 'actor_a' ? props.selectedBone : null);
    }
    if (skelBRef.current) {
      skelBRef.current.group.visible = props.showSkeleton && Boolean(fB);
      if (fB) updateSkeletonVisual(skelBRef.current, fB, props.activeActor === 'actor_b' ? props.selectedBone : null);
    }

    // Onion-skinning ghost (previous frame offset by -0.25s)
    const prevT = Math.max(0, props.currentTime - 0.25);
    if (ghostARef.current) {
      const prevA = sampleFrame(props.clipA, prevT);
      ghostARef.current.group.visible = props.showOnionSkin && Boolean(prevA) && props.currentTime > 0.05;
      if (prevA) updateSkeletonVisual(ghostARef.current, prevA, null);
    }
    if (ghostBRef.current) {
      const prevB = sampleFrame(props.clipB, prevT);
      ghostBRef.current.group.visible = props.showOnionSkin && Boolean(prevB) && props.currentTime > 0.05;
      if (prevB) updateSkeletonVisual(ghostBRef.current, prevB, null);
    }

    // Update IK handles & TransformControls attachment
    const tControls = transformRef.current;
    const proxy = gizmoProxyRef.current;
    const activeFrame = props.activeActor === 'actor_b' && fB ? fB : fA;
    const activeRoot = props.activeActor === 'actor_b' && rootB ? rootB : actorARootRef.current;

    for (const [limb, mesh] of ikHandlesRef.current.entries()) {
      const showIk = props.gizmoMode === 'ik' && Boolean(activeFrame);
      mesh.visible = showIk;
      if (showIk && activeFrame && activeRoot) {
        const bName = IK_BONE_MAP[limb];
        const lp = activeFrame.pos[bName];
        if (lp) {
          const wp = new THREE.Vector3(lp[0], lp[1], lp[2]).applyMatrix4(activeRoot.matrixWorld);
          if (limb === 'head_look_at') {
            wp.add(new THREE.Vector3(0, 0, props.activeActor === 'actor_b' ? -0.25 : 0.25));
          }
          mesh.position.copy(wp);
          mesh.scale.setScalar(props.selectedIkLimb === limb ? 1.4 : 1.0);
        }
      }
    }

    if (tControls && proxy && !tControls.dragging) {
      tControls.setSpace(props.gizmoSpace);
      if (props.gizmoMode === 'select') {
        tControls.detach();
      } else if (props.gizmoMode === 'rotate' && activeFrame && activeRoot) {
        const lp = activeFrame.pos[props.selectedBone];
        if (lp) {
          const wp = new THREE.Vector3(lp[0], lp[1], lp[2]).applyMatrix4(activeRoot.matrixWorld);
          proxy.position.copy(wp);
          proxy.quaternion.identity();
          tControls.setMode('rotate');
          tControls.attach(proxy);
        } else {
          tControls.detach();
        }
      } else if (props.gizmoMode === 'ik') {
        const handle = ikHandlesRef.current.get(props.selectedIkLimb);
        if (handle && handle.visible) {
          proxy.position.copy(handle.position);
          proxy.quaternion.identity();
          tControls.setMode('translate');
          tControls.attach(proxy);
        } else {
          tControls.detach();
        }
      } else if (props.gizmoMode === 'place_b' && props.clipB) {
        proxy.position.set(props.offsetB[0], props.offsetB[1], props.offsetB[2]);
        proxy.rotation.set(0, THREE.MathUtils.degToRad(props.yawBDeg), 0);
        tControls.setMode('translate');
        tControls.attach(proxy);
      } else {
        tControls.detach();
      }
    }
  }, [
    props.clipA,
    props.clipB,
    props.walkClip,
    props.walkInPreview,
    props.walkInSec,
    props.currentTime,
    props.offsetB,
    props.yawBDeg,
    props.showMesh,
    props.showSkeleton,
    props.showWireframe,
    props.showOnionSkin,
    props.activeActor,
    props.selectedBone,
    props.selectedIkLimb,
    props.gizmoMode,
    props.gizmoSpace,
  ]);

  return (
    <div className="viewport-wrap" ref={containerRef}>
      {/* Top-Left HUD */}
      <div className="viewport-hud-left">
        <div style={{ fontWeight: 700, color: '#4ec6ff', fontSize: 13 }}>
          {props.clipA ? props.clipA.name : 'No Clip Loaded'}
          {props.clipB ? ` + ${props.clipB.name}` : ''}
        </div>
        <div style={{ color: '#9bb0cf', fontSize: 10.5, marginTop: 2 }}>
          Active: <b>{props.activeActor === 'actor_a' ? 'Actor A' : 'Actor B'}</b> · Bone: <b>{props.selectedBone}</b>
          {props.gizmoMode === 'ik' ? ` · IK: ${props.selectedIkLimb}` : ''}
        </div>
        {props.statusNote && (
          <div style={{ color: '#5be09d', fontSize: 10.5, marginTop: 2 }}>{props.statusNote}</div>
        )}
      </div>

      {/* Top-Right 2-Actor Alignment & Puppet Opera Coupling HUD */}
      {props.clipB && (
        <div className="viewport-hud-right">
          <div style={{ color: '#4ec6ff', fontWeight: 700, marginBottom: 2 }}>2-ACTOR METRICS &amp; COUPLING</div>
          {props.pairMetrics && (
            <>
              <div>
                Head Dist: <span className="metric-ok">{props.pairMetrics.head_dist ?? '—'}</span>
              </div>
              <div>
                Torso Clear:{' '}
                <span className={props.pairMetrics.torso_clipping ? 'metric-warn' : 'metric-ok'}>
                  {props.pairMetrics.torso_clearance ?? '—'}
                  {props.pairMetrics.torso_clipping ? ' (CLIP!)' : ' OK'}
                </span>
              </div>
              <div>
                Feet Y: A={props.pairMetrics.a_min_foot_y.toFixed(3)} · B={props.pairMetrics.b_min_foot_y.toFixed(3)}
              </div>
            </>
          )}
          {props.coupling && (
            <div style={{ marginTop: 4, borderTop: '1px solid #253145', paddingTop: 4, color: '#c8d6eb' }}>
              PZ Tiles (1.5x): fwd={props.coupling.offsetForward} · right={props.coupling.offsetRight}
              <br />
              facingMode=&quot;{props.coupling.facingMode}&quot;
              {props.walkInPreview && props.currentTime < props.walkInSec ? ' · WALKING IN...' : ''}
            </div>
          )}
        </div>
      )}

      {/* Subtle 1:1 Portrait Crop Frame Guide (active when Portrait preset is selected) */}
      {portraitGuideOn && (
        <div
          style={{
            position: 'absolute',
            left: '50%',
            top: '50%',
            width: 'min(74%, 74vh)',
            aspectRatio: '1 / 1',
            transform: 'translate(-50%, -50%)',
            border: '1.5px dashed rgba(78, 198, 255, 0.65)',
            boxShadow: '0 0 0 9999px rgba(10, 14, 22, 0.32)',
            pointerEvents: 'none',
            zIndex: 4,
          }}
        >
          <div
            style={{
              position: 'absolute',
              top: 6,
              left: 8,
              fontSize: 10,
              fontWeight: 600,
              color: 'rgba(130, 215, 255, 0.85)',
              letterSpacing: '0.04em',
            }}
          >
            1:1 PORTRAIT CROP (Y 0.62–0.99)
          </div>
        </div>
      )}

      {/* Projected Bone Labels */}
      {props.showLabels && boneLabels.length > 0 && (
        <div className="bone-label-layer">
          {boneLabels.map((lbl) => (
            <div key={lbl.name} className="bone-label-tag" style={{ left: lbl.x, top: lbl.y }}>
              {lbl.name}
            </div>
          ))}
        </div>
      )}

      {/* Live Word-by-Word Streaming Speech Caption & Emotive Facial HUD */}
      {props.speechCaption && (props.speechCaption.visibleCount > 0 || props.speechCaption.activeReflexLabel) && (
        <div
          className="speech-caption-bar"
          onClick={() => props.speechCaption?.onSkip?.()}
          title={props.speechCaption.isSpeaking ? 'Click to instant-complete speech' : 'Facial state'}
        >
          <div className="speech-caption-meta">
            <span className="face-pill pill-feeling">
              {props.speechCaption.feelingLabel.toUpperCase()} ({props.speechCaption.intensity.toUpperCase()})
            </span>
            {props.speechCaption.activeReflexLabel && (
              <span className="face-pill pill-reflex">REFLEX: {props.speechCaption.activeReflexLabel.toUpperCase()}</span>
            )}
            <span className={`face-pill ${props.speechCaption.isSpeaking ? 'pill-mouth-active' : ''}`}>
              MOUTH: {(props.speechCaption.mouth || 'neutral').toUpperCase()}
            </span>
            {props.speechCaption.blink && (
              <span className="face-pill pill-blink">{props.speechCaption.blink.toUpperCase()}</span>
            )}
            {props.speechCaption.isStage && <span className="face-pill pill-stage">STAGE (SILENT)</span>}
            {props.speechCaption.tokens.length > 0 && (
              <span style={{ marginLeft: 'auto', color: '#7e93b3', fontSize: 10 }}>
                {props.speechCaption.visibleCount}/{props.speechCaption.tokens.length} words
              </span>
            )}
          </div>
          {props.speechCaption.visibleCount > 0 && (
            <div className="speech-caption-text">
              {props.speechCaption.tokens.slice(0, props.speechCaption.visibleCount).map((tok, i) => (
                <span key={i} className={tok.stage ? 'caption-stage-word' : 'caption-spoken-word'}>
                  {tok.text}{' '}
                </span>
              ))}
              {props.speechCaption.isSpeaking && props.speechCaption.showCursor && (
                <span className="caption-cursor">▌</span>
              )}
            </div>
          )}
        </div>
      )}

      {/* Corner Orientation Gizmo */}
      <svg className="orientation-gizmo" viewBox="-36 -36 72 72">
        <line x1="0" y1="0" x2={gizmoAxes.x[0]} y2={gizmoAxes.x[1]} stroke="#4ec6ff" strokeWidth="2.2" />
        <text x={gizmoAxes.x[0] * 1.25} y={gizmoAxes.x[1] * 1.25 + 3} fill="#4ec6ff" fontSize="8" textAnchor="middle">+X</text>
        <line x1="0" y1="0" x2={gizmoAxes.y[0]} y2={gizmoAxes.y[1]} stroke="#ffe066" strokeWidth="2.2" />
        <text x={gizmoAxes.y[0] * 1.25} y={gizmoAxes.y[1] * 1.25 + 3} fill="#ffe066" fontSize="8" textAnchor="middle">+Y</text>
        <line x1="0" y1="0" x2={gizmoAxes.z[0]} y2={gizmoAxes.z[1]} stroke="#5be09d" strokeWidth="2.2" />
        <text x={gizmoAxes.z[0] * 1.25} y={gizmoAxes.z[1] * 1.25 + 3} fill="#5be09d" fontSize="8" textAnchor="middle">+Z</text>
      </svg>
    </div>
  );
};
