import * as THREE from 'three';
import type { BodyMeshPayload, ClipFrame } from './types';

export interface SkinnedActorRig {
  group: THREE.Group;
  mesh: THREE.SkinnedMesh;
  material: THREE.MeshStandardMaterial;
  skeleton: THREE.Skeleton;
  boneByName: Map<string, THREE.Bone>;
  setMapTexture: (tex: THREE.Texture | null) => void;
  dispose: () => void;
}

/**
 * Build a hardware-accelerated THREE.SkinnedMesh from PZ MaleBody.x / FemaleBody.x payload.
 * Each bone is placed directly under `group` with `matrixAutoUpdate = false`, and updated
 * per-frame with the exact 3x4 affine world pose matrix from `frame.mats[bone]`.
 * Three.js computes `skinMatrix[i] = bone.matrixWorld * boneInverses[i]`.
 */
export function buildSkinnedActorRig(
  payload: BodyMeshPayload,
  tintHex: number,
  textureUrlOrExternal?: string | THREE.Texture | null
): SkinnedActorRig {
  const group = new THREE.Group();
  const geometry = new THREE.BufferGeometry();

  const positions = new Float32Array(payload.vertices);
  geometry.setAttribute('position', new THREE.BufferAttribute(positions, 3));
  if (payload.uvs && payload.uvs.length === payload.vertex_count * 2) {
    geometry.setAttribute('uv', new THREE.BufferAttribute(new Float32Array(payload.uvs), 2));
  }
  geometry.setIndex(payload.triangles);
  geometry.computeVertexNormals();

  const vCount = payload.vertex_count;
  const skinIndices = new Uint16Array(vCount * 4);
  const skinWeights = new Float32Array(vCount * 4);

  for (let vi = 0; vi < vCount; vi++) {
    const raw = payload.weights[vi] || [];
    const sorted = [...raw].sort((a, b) => b[1] - a[1]).slice(0, 4);
    let total = 0;
    for (let k = 0; k < sorted.length; k++) total += sorted[k][1];
    const norm = total > 1e-5 ? 1.0 / total : 1.0;

    for (let k = 0; k < 4; k++) {
      if (k < sorted.length) {
        skinIndices[vi * 4 + k] = sorted[k][0];
        skinWeights[vi * 4 + k] = sorted[k][1] * norm;
      } else {
        skinIndices[vi * 4 + k] = 0;
        skinWeights[vi * 4 + k] = k === 0 && sorted.length === 0 ? 1.0 : 0.0;
      }
    }
  }

  geometry.setAttribute('skinIndex', new THREE.Uint16BufferAttribute(skinIndices, 4));
  geometry.setAttribute('skinWeight', new THREE.Float32BufferAttribute(skinWeights, 4));

  const bones: THREE.Bone[] = [];
  const boneInverses: THREE.Matrix4[] = [];
  const boneByName = new Map<string, THREE.Bone>();

  for (let i = 0; i < payload.skin_bones.length; i++) {
    const bName = payload.skin_bones[i];
    const bone = new THREE.Bone();
    bone.name = bName;
    bone.matrixAutoUpdate = false;
    bone.matrix.identity();
    group.add(bone);
    bones.push(bone);
    boneByName.set(bName, bone);

    const om = payload.offset_matrices[i];
    const inv = new THREE.Matrix4().set(
      om[0], om[1], om[2], om[3],
      om[4], om[5], om[6], om[7],
      om[8], om[9], om[10], om[11],
      0, 0, 0, 1
    );
    boneInverses.push(inv);
  }

  const skeleton = new THREE.Skeleton(bones, boneInverses);

  let ownedTex: THREE.Texture | null = null;
  let initialMap: THREE.Texture | null = null;
  if (typeof textureUrlOrExternal === 'string' && textureUrlOrExternal) {
    ownedTex = new THREE.TextureLoader().load(textureUrlOrExternal);
    ownedTex.colorSpace = THREE.SRGBColorSpace;
    ownedTex.flipY = true;
    initialMap = ownedTex;
  } else if (textureUrlOrExternal && typeof textureUrlOrExternal !== 'string') {
    initialMap = textureUrlOrExternal;
  }

  const material = new THREE.MeshStandardMaterial({
    color: initialMap ? 0xffffff : tintHex,
    map: initialMap,
    alphaTest: initialMap ? 0.1 : 0,
    roughness: initialMap ? 0.78 : 0.62,
    metalness: 0.04,
    side: THREE.DoubleSide,
  });

  const mesh = new THREE.SkinnedMesh(geometry, material);
  mesh.castShadow = true;
  mesh.receiveShadow = true;
  mesh.frustumCulled = false;
  mesh.bind(skeleton, new THREE.Matrix4());
  group.add(mesh);

  const setMapTexture = (tex: THREE.Texture | null): void => {
    const nextAlphaTest = tex ? 0.1 : 0;
    if (material.map !== tex || material.alphaTest !== nextAlphaTest) {
      material.map = tex;
      material.alphaTest = nextAlphaTest;
      material.color.setHex(tex ? 0xffffff : tintHex);
      material.roughness = tex ? 0.78 : 0.62;
      material.needsUpdate = true;
    }
  };

  return {
    group,
    mesh,
    material,
    skeleton,
    boneByName,
    setMapTexture,
    dispose: () => {
      ownedTex?.dispose();
      geometry.dispose();
      material.dispose();
    },
  };
}

export function applyFrameToSkinnedRig(rig: SkinnedActorRig, frame: ClipFrame): void {
  const mats = frame.mats || {};
  for (const [boneName, bone] of rig.boneByName.entries()) {
    const m = mats[boneName];
    if (m && m.length >= 12) {
      bone.matrix.set(
        m[0], m[1], m[2], m[3],
        m[4], m[5], m[6], m[7],
        m[8], m[9], m[10], m[11],
        0, 0, 0, 1
      );
    }
  }
  rig.group.updateMatrixWorld(true);
}
