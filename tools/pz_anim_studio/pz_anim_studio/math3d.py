"""Pure-Python 3D math for Project Zomboid skeletal animation (column-vector convention).

Coordinate system (verified against vanilla Bob_*.x and MaleBody.x):
  +X = character's LEFT
  +Y = UP (feet ~0.065, pelvis ~0.505, head top ~0.991)
  +Z = character's FORWARD (facing direction)

Quaternion convention (internal):
  q = (w, x, y, z) representing a standard right-handed column-vector rotation (v' = R(q) * v).
  Note: DirectX ASCII .x AnimationKey(0) stores the conjugate quaternion (w, -x, -y, -z).
  Conversion is handled strictly at the xformat.py read/write boundary.
"""

from __future__ import annotations

import math
from typing import Sequence

Vec3 = tuple[float, float, float]
Quat = tuple[float, float, float, float]  # (w, x, y, z)
Mat3 = tuple[tuple[float, float, float], tuple[float, float, float], tuple[float, float, float]]
Mat4 = tuple[
    tuple[float, float, float, float],
    tuple[float, float, float, float],
    tuple[float, float, float, float],
    tuple[float, float, float, float],
]

EPS = 1e-9
QUAT_ID: Quat = (1.0, 0.0, 0.0, 0.0)
VEC3_ZERO: Vec3 = (0.0, 0.0, 0.0)
VEC3_ONE: Vec3 = (1.0, 1.0, 1.0)


# --- Vec3 ---

def v_add(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def v_sub(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def v_scale(a: Vec3, s: float) -> Vec3:
    return (a[0] * s, a[1] * s, a[2] * s)


def v_dot(a: Vec3, b: Vec3) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def v_cross(a: Vec3, b: Vec3) -> Vec3:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def v_len(a: Vec3) -> float:
    return math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


def v_dist(a: Vec3, b: Vec3) -> float:
    return v_len(v_sub(a, b))


def v_norm(a: Vec3) -> Vec3:
    l = v_len(a)
    if l < EPS:
        return (0.0, 0.0, 0.0)
    return (a[0] / l, a[1] / l, a[2] / l)


def v_lerp(a: Vec3, b: Vec3, t: float) -> Vec3:
    return (
        a[0] + (b[0] - a[0]) * t,
        a[1] + (b[1] - a[1]) * t,
        a[2] + (b[2] - a[2]) * t,
    )


# --- Quat (w, x, y, z) ---

def q_norm(q: Quat) -> Quat:
    n = math.sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3])
    if n < EPS:
        return QUAT_ID
    return (q[0] / n, q[1] / n, q[2] / n, q[3] / n)


def q_conj(q: Quat) -> Quat:
    return (q[0], -q[1], -q[2], -q[3])


def q_neg(q: Quat) -> Quat:
    return (-q[0], -q[1], -q[2], -q[3])


def q_dot(a: Quat, b: Quat) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]


def q_mul(a: Quat, b: Quat) -> Quat:
    aw, ax, ay, az = a
    bw, bx, by, bz = b
    return (
        aw * bw - ax * bx - ay * by - az * bz,
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
    )


def q_rot_vec(q: Quat, v: Vec3) -> Vec3:
    # v' = q * (0, v) * q^-1
    w, x, y, z = q
    vx, vy, vz = v
    tx = 2.0 * (y * vz - z * vy)
    ty = 2.0 * (z * vx - x * vz)
    tz = 2.0 * (x * vy - y * vx)
    return (
        vx + w * tx + (y * tz - z * ty),
        vy + w * ty + (z * tx - x * tz),
        vz + w * tz + (x * ty - y * tx),
    )


def q_slerp(a: Quat, b: Quat, t: float) -> Quat:
    a = q_norm(a)
    b = q_norm(b)
    d = q_dot(a, b)
    if d < 0.0:
        b = q_neg(b)
        d = -d
    if d > 0.9995:
        return q_norm((
            a[0] + (b[0] - a[0]) * t,
            a[1] + (b[1] - a[1]) * t,
            a[2] + (b[2] - a[2]) * t,
            a[3] + (b[3] - a[3]) * t,
        ))
    theta0 = math.acos(max(-1.0, min(1.0, d)))
    sin0 = math.sin(theta0)
    theta = theta0 * t
    s0 = math.cos(theta) - d * math.sin(theta) / sin0
    s1 = math.sin(theta) / sin0
    return q_norm((
        a[0] * s0 + b[0] * s1,
        a[1] * s0 + b[1] * s1,
        a[2] * s0 + b[2] * s1,
        a[3] * s0 + b[3] * s1,
    ))


def q_angle_deg(a: Quat, b: Quat) -> float:
    d = abs(q_dot(q_norm(a), q_norm(b)))
    d = max(0.0, min(1.0, d))
    return math.degrees(2.0 * math.acos(d))


def q_from_axis_angle(axis: Vec3, angle_rad: float) -> Quat:
    ax = v_norm(axis)
    if v_len(ax) < EPS:
        return QUAT_ID
    half = 0.5 * angle_rad
    s = math.sin(half)
    return q_norm((math.cos(half), ax[0] * s, ax[1] * s, ax[2] * s))


def q_from_euler_deg(pitch_deg: float = 0.0, yaw_deg: float = 0.0, roll_deg: float = 0.0) -> Quat:
    """Intrinsic YXZ (yaw around +Y, pitch around +X, roll around +Z) in character world space.

    Anatomical intuition when facing +Z (+X=left, +Y=up):
      +yaw   = turn/rotate LEFT (counter-clockwise from above)
      +pitch = tilt/nod FORWARD/DOWN (around +X left axis)
      +roll  = tilt RIGHT ear toward right shoulder (around +Z forward axis)
    """
    qy = q_from_axis_angle((0.0, 1.0, 0.0), math.radians(yaw_deg))
    qx = q_from_axis_angle((1.0, 0.0, 0.0), math.radians(pitch_deg))
    qz = q_from_axis_angle((0.0, 0.0, 1.0), math.radians(roll_deg))
    return q_norm(q_mul(q_mul(qy, qx), qz))


def q_from_two_vectors(u: Vec3, v: Vec3) -> Quat:
    """Shortest-arc quaternion rotating unit vector u onto unit vector v."""
    u = v_norm(u)
    v = v_norm(v)
    if v_len(u) < EPS or v_len(v) < EPS:
        return QUAT_ID
    d = v_dot(u, v)
    if d >= 1.0 - 1e-7:
        return QUAT_ID
    if d <= -1.0 + 1e-7:
        # 180-degree rotation around any orthogonal axis
        orth = v_cross((1.0, 0.0, 0.0), u)
        if v_len(orth) < 1e-4:
            orth = v_cross((0.0, 1.0, 0.0), u)
        return q_from_axis_angle(orth, math.pi)
    c = v_cross(u, v)
    return q_norm((1.0 + d, c[0], c[1], c[2]))


def q_to_mat3(q: Quat) -> Mat3:
    w, x, y, z = q_norm(q)
    return (
        (1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y - w * z), 2.0 * (x * z + w * y)),
        (2.0 * (x * y + w * z), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z - w * x)),
        (2.0 * (x * z - w * y), 2.0 * (y * z + w * x), 1.0 - 2.0 * (x * x + y * y)),
    )


def mat3_to_q(m: Mat3) -> Quat:
    m00, m01, m02 = m[0]
    m10, m11, m12 = m[1]
    m20, m21, m22 = m[2]
    tr = m00 + m11 + m22
    if tr > 0.0:
        s = math.sqrt(tr + 1.0) * 2.0
        w = 0.25 * s
        x = (m21 - m12) / s
        y = (m02 - m20) / s
        z = (m10 - m01) / s
    elif m00 > m11 and m00 > m22:
        s = math.sqrt(max(EPS, 1.0 + m00 - m11 - m22)) * 2.0
        w = (m21 - m12) / s
        x = 0.25 * s
        y = (m01 + m10) / s
        z = (m02 + m20) / s
    elif m11 > m22:
        s = math.sqrt(max(EPS, 1.0 + m11 - m00 - m22)) * 2.0
        w = (m02 - m20) / s
        x = (m01 + m10) / s
        y = 0.25 * s
        z = (m12 + m21) / s
    else:
        s = math.sqrt(max(EPS, 1.0 + m22 - m00 - m11)) * 2.0
        w = (m10 - m01) / s
        x = (m02 + m20) / s
        y = (m12 + m21) / s
        z = 0.25 * s
    return q_norm((w, x, y, z))


# --- Mat4 (column-vector) ---

def mat4_from_trs(t: Vec3, q: Quat, s: Vec3 = VEC3_ONE) -> Mat4:
    R = q_to_mat3(q)
    return (
        (R[0][0] * s[0], R[0][1] * s[1], R[0][2] * s[2], t[0]),
        (R[1][0] * s[0], R[1][1] * s[1], R[1][2] * s[2], t[1]),
        (R[2][0] * s[0], R[2][1] * s[1], R[2][2] * s[2], t[2]),
        (0.0, 0.0, 0.0, 1.0),
    )


def mat4_mul(A: Mat4, B: Mat4) -> Mat4:
    return tuple(
        tuple(
            A[i][0] * B[0][j] + A[i][1] * B[1][j] + A[i][2] * B[2][j] + A[i][3] * B[3][j]
            for j in range(4)
        )
        for i in range(4)
    )  # type: ignore[return-value]


def mat4_to_trs(m: Mat4) -> tuple[Vec3, Quat, Vec3]:
    t: Vec3 = (m[0][3], m[1][3], m[2][3])
    sx = math.sqrt(m[0][0] ** 2 + m[1][0] ** 2 + m[2][0] ** 2)
    sy = math.sqrt(m[0][1] ** 2 + m[1][1] ** 2 + m[2][1] ** 2)
    sz = math.sqrt(m[0][2] ** 2 + m[1][2] ** 2 + m[2][2] ** 2)
    sx = sx if sx > EPS else 1.0
    sy = sy if sy > EPS else 1.0
    sz = sz if sz > EPS else 1.0
    R: Mat3 = (
        (m[0][0] / sx, m[0][1] / sy, m[0][2] / sz),
        (m[1][0] / sx, m[1][1] / sy, m[1][2] / sz),
        (m[2][0] / sx, m[2][1] / sy, m[2][2] / sz),
    )
    # Check determinant for reflection
    det = (
        R[0][0] * (R[1][1] * R[2][2] - R[1][2] * R[2][1])
        - R[0][1] * (R[1][0] * R[2][2] - R[1][2] * R[2][0])
        + R[0][2] * (R[1][0] * R[2][1] - R[1][1] * R[2][0])
    )
    if det < 0.0:
        sx = -sx
        R = (
            (-R[0][0], R[0][1], R[0][2]),
            (-R[1][0], R[1][1], R[1][2]),
            (-R[2][0], R[2][1], R[2][2]),
        )
    return t, mat3_to_q(R), (sx, sy, sz)


def mat4_from_xfile_row_major(vals: Sequence[float]) -> Mat4:
    """Convert DirectX .x 16-float row-major matrix to column-vector Mat4 (transpose)."""
    return (
        (vals[0], vals[4], vals[8], vals[12]),
        (vals[1], vals[5], vals[9], vals[13]),
        (vals[2], vals[6], vals[10], vals[14]),
        (vals[3], vals[7], vals[11], vals[15]),
    )


def mat4_to_xfile_row_major(m: Mat4) -> list[float]:
    """Convert column-vector Mat4 to DirectX .x 16-float row-major matrix (transpose)."""
    return [
        m[0][0], m[1][0], m[2][0], m[3][0],
        m[0][1], m[1][1], m[2][1], m[3][1],
        m[0][2], m[1][2], m[2][2], m[3][2],
        m[0][3], m[1][3], m[2][3], m[3][3],
    ]


# --- Easing curves ---

def ease(u: float, curve: str = "smoothstep") -> float:
    u = max(0.0, min(1.0, u))
    c = (curve or "smoothstep").lower()
    if c == "linear":
        return u
    if c in ("ease_in", "quad_in"):
        return u * u
    if c in ("ease_out", "quad_out"):
        return 1.0 - (1.0 - u) * (1.0 - u)
    if c in ("smootherstep", "quint"):
        return u * u * u * (u * (u * 6.0 - 15.0) + 10.0)
    if c == "sine":
        return 0.5 - 0.5 * math.cos(math.pi * u)
    if c == "overshoot":
        s = 1.70158
        u1 = u - 1.0
        return 1.0 + (s + 1.0) * (u1 ** 3) + s * (u1 ** 2)
    # default smoothstep
    return u * u * (3.0 - 2.0 * u)


# --- Analytical 2-Bone IK ---

def solve_two_bone_ik(
    root_pos: Vec3,
    mid_pos: Vec3,
    end_pos: Vec3,
    target_pos: Vec3,
    pole_hint: Vec3 | None = None,
) -> tuple[Quat, Quat]:
    """Compute world-space delta rotations (q_delta_root, q_delta_mid) to place end_pos at target_pos.

    Returns world delta rotations to apply to the upper bone (root->mid) and lower bone (mid->end)
    starting from their current world pose (root_pos, mid_pos, end_pos).
    """
    u_vec = v_sub(mid_pos, root_pos)
    l_vec = v_sub(end_pos, mid_pos)
    L1 = v_len(u_vec)
    L2 = v_len(l_vec)
    if L1 < 1e-5 or L2 < 1e-5:
        return QUAT_ID, QUAT_ID

    to_target = v_sub(target_pos, root_pos)
    dist = v_len(to_target)
    if dist < 1e-5:
        return QUAT_ID, QUAT_ID

    # Clamp reachable distance with tiny epsilon to avoid singular full-straight lock
    min_d = abs(L1 - L2) + 1e-4
    max_d = (L1 + L2) - 1e-4
    d = max(min_d, min(max_d, dist))
    dir_t = v_scale(to_target, 1.0 / dist)

    # Determine bend plane normal from pole_hint (or current bend plane)
    if pole_hint is not None:
        # pole_hint is a world direction vector pointing where the elbow/knee should bend
        proj = v_sub(pole_hint, v_scale(dir_t, v_dot(pole_hint, dir_t)))
        if v_len(proj) < 1e-4:
            proj = v_cross(dir_t, (0.0, 1.0, 0.0))
            if v_len(proj) < 1e-4:
                proj = v_cross(dir_t, (1.0, 0.0, 0.0))
        bend_dir = v_norm(proj)
    else:
        cur_mid_off = v_sub(mid_pos, root_pos)
        proj = v_sub(cur_mid_off, v_scale(dir_t, v_dot(cur_mid_off, dir_t)))
        if v_len(proj) < 1e-4:
            proj = v_cross(dir_t, (0.0, 1.0, 0.0))
        bend_dir = v_norm(proj)

    # Law of cosines for shoulder/hip angle alpha from dir_t toward bend_dir
    cos_alpha = max(-1.0, min(1.0, (L1 * L1 + d * d - L2 * L2) / (2.0 * L1 * d)))
    sin_alpha = math.sqrt(max(0.0, 1.0 - cos_alpha * cos_alpha))

    desired_u_dir = v_norm(v_add(v_scale(dir_t, cos_alpha), v_scale(bend_dir, sin_alpha)))
    desired_mid = v_add(root_pos, v_scale(desired_u_dir, L1))
    clamped_target = v_add(root_pos, v_scale(dir_t, d))
    desired_l_dir = v_norm(v_sub(clamped_target, desired_mid))

    # Delta world rotation for upper bone
    q_delta_upper = q_from_two_vectors(v_norm(u_vec), desired_u_dir)

    # Where lower bone points after applying q_delta_upper to upper bone
    l_after_upper = q_rot_vec(q_delta_upper, v_norm(l_vec))
    q_delta_lower_world = q_from_two_vectors(l_after_upper, desired_l_dir)

    return q_norm(q_delta_upper), q_norm(q_delta_lower_world)
