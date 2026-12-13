# Character model data: an average adult human, about 1.75 m tall, in a T-pose.
# Units are meters (1.0 == 1 meter). Axes match the engine: +Z up, +X is North and
# the direction the character faces, +Y is the character's left side.
#
# Every body part is a tube: a stack of elliptical rings along the line from
# `start` to `end`, closed with a cap at each end. Parts are rigid and form a
# hierarchy through `parent`; `pivot` is the joint the part will rotate around.
#
# Ring shape: `half_width` is the radius along the part's side axis
# (side = axis x front), `half_depth` the radius along its `front` axis, and
# `shift` moves the ring center along `front`.
#
# Texture atlas: every part owns one rectangle of the texture (pixels, origin at
# the top-left corner of the image). Inside a part's rectangle:
#   - the top edge is the part's `start`, the bottom edge is its `end`,
#   - u goes around the part: back (left edge) -> side -> front (middle)
#     -> other side -> back (right edge),
#   - the caps reuse the top and bottom rows of the rectangle.

from dataclasses import dataclass, replace

Vec3 = tuple[float, float, float]

@dataclass(frozen=True)
class Ring:
    t: float            # 0..1 from `start` to `end`.
    half_width: float   # Meters, along the part's side axis.
    half_depth: float   # Meters, along the part's front axis.
    shift: float = 0.0  # Meters, moves the ring center along the front axis.

@dataclass(frozen=True)
class AtlasRect:
    x: int
    y: int
    width: int
    height: int

@dataclass(frozen=True)
class Part:
    name: str
    parent: str | None
    pivot: Vec3         # Joint position in the model (rest pose).
    start: Vec3
    end: Vec3
    front: Vec3         # Roughly perpendicular to the part's axis.
    segments: int       # Vertices around each ring.
    rings: tuple[Ring, ...]
    atlas: AtlasRect

TEXTURE_WIDTH = 512
TEXTURE_HEIGHT = 512

FORWARD: Vec3 = (1.0, 0.0, 0.0)
UP: Vec3 = (0.0, 0.0, 1.0)

# Joint positions for the left side (+Y); the right side is mirrored.
HIP_Y      = 0.09
HIP_Z      = 0.90
KNEE_Z     = 0.50
ANKLE_Z    = 0.08
SHOULDER_Y = 0.18
SHOULDER_Z = 1.40
ELBOW_Y    = 0.46
WRIST_Y    = 0.71
FINGERS_Y  = 0.88
WAIST_Z    = 1.02
NECK_Z     = 1.42
HEAD_Z     = 1.53
HEIGHT     = 1.75

PELVIS = Part(
    name="pelvis", parent=None,
    pivot=(0.0, 0.0, 0.95), start=(0.0, 0.0, 0.84), end=(0.0, 0.0, 1.06),
    front=FORWARD, segments=12,
    rings=(
        Ring(0.00, 0.13, 0.08),
        Ring(0.35, 0.17, 0.11, -0.01),
        Ring(0.70, 0.17, 0.11),
        Ring(1.00, 0.15, 0.10),
    ),
    atlas=AtlasRect(256, 0, 128, 64),
)

TORSO = Part(
    name="torso", parent="pelvis",
    pivot=(0.0, 0.0, WAIST_Z), start=(0.0, 0.0, WAIST_Z), end=(0.0, 0.0, 1.47),
    front=FORWARD, segments=12,
    rings=(
        Ring(0.00, 0.14, 0.10),
        Ring(0.45, 0.16, 0.12, 0.01),
        Ring(0.75, 0.19, 0.11, 0.01),
        Ring(0.90, 0.20, 0.09),
        Ring(1.00, 0.13, 0.07),
    ),
    atlas=AtlasRect(0, 0, 256, 128),
)

NECK = Part(
    name="neck", parent="torso",
    pivot=(0.0, 0.0, NECK_Z), start=(0.0, 0.0, NECK_Z), end=(0.0, 0.0, 1.56),
    front=FORWARD, segments=8,
    rings=(
        Ring(0.00, 0.060, 0.055),
        Ring(1.00, 0.050, 0.050, 0.01),
    ),
    atlas=AtlasRect(256, 64, 64, 32),
)

HEAD = Part(
    name="head", parent="neck",
    pivot=(0.0, 0.0, HEAD_Z), start=(0.0, 0.0, HEAD_Z), end=(0.0, 0.0, HEIGHT),
    front=FORWARD, segments=12,
    rings=(
        Ring(0.00, 0.040, 0.045, 0.030),
        Ring(0.15, 0.060, 0.075, 0.025),
        Ring(0.40, 0.075, 0.098, 0.010),
        Ring(0.65, 0.078, 0.100),
        Ring(0.85, 0.065, 0.085, -0.005),
        Ring(1.00, 0.025, 0.030, -0.010),
    ),
    atlas=AtlasRect(384, 0, 128, 128),
)

UPPER_ARM_L = Part(
    name="upper_arm_l", parent="torso",
    pivot=(0.0, SHOULDER_Y, SHOULDER_Z), start=(0.0, SHOULDER_Y, SHOULDER_Z), end=(0.0, ELBOW_Y, SHOULDER_Z),
    front=FORWARD, segments=8,
    rings=(
        Ring(0.00, 0.055, 0.055),
        Ring(0.30, 0.050, 0.048),
        Ring(1.00, 0.040, 0.040),
    ),
    atlas=AtlasRect(0, 128, 64, 96),
)

FOREARM_L = Part(
    name="forearm_l", parent="upper_arm_l",
    pivot=(0.0, ELBOW_Y, SHOULDER_Z), start=(0.0, ELBOW_Y, SHOULDER_Z), end=(0.0, WRIST_Y, SHOULDER_Z),
    front=FORWARD, segments=8,
    rings=(
        Ring(0.00, 0.040, 0.040),
        Ring(0.30, 0.042, 0.038),
        Ring(1.00, 0.025, 0.032),
    ),
    atlas=AtlasRect(128, 128, 64, 96),
)

# Palm down: thin vertically (side axis), wide along the front axis.
HAND_L = Part(
    name="hand_l", parent="forearm_l",
    pivot=(0.0, WRIST_Y, SHOULDER_Z), start=(0.0, WRIST_Y - 0.01, SHOULDER_Z), end=(0.0, FINGERS_Y, SHOULDER_Z),
    front=FORWARD, segments=6,
    rings=(
        Ring(0.00, 0.022, 0.032),
        Ring(0.45, 0.020, 0.045),
        Ring(1.00, 0.010, 0.030),
    ),
    atlas=AtlasRect(256, 128, 64, 64),
)

THIGH_L = Part(
    name="thigh_l", parent="pelvis",
    pivot=(0.0, HIP_Y, HIP_Z), start=(0.0, HIP_Y, HIP_Z), end=(0.0, HIP_Y, KNEE_Z),
    front=FORWARD, segments=8,
    rings=(
        Ring(0.00, 0.085, 0.090),
        Ring(0.20, 0.080, 0.085, 0.005),
        Ring(1.00, 0.050, 0.055),
    ),
    atlas=AtlasRect(0, 256, 96, 128),
)

SHIN_L = Part(
    name="shin_l", parent="thigh_l",
    pivot=(0.0, HIP_Y, KNEE_Z), start=(0.0, HIP_Y, KNEE_Z), end=(0.0, HIP_Y, ANKLE_Z - 0.02),
    front=FORWARD, segments=8,
    rings=(
        Ring(0.00, 0.050, 0.055),
        Ring(0.25, 0.052, 0.060, -0.010),
        Ring(1.00, 0.033, 0.035),
    ),
    atlas=AtlasRect(192, 256, 96, 128),
)

# Runs from heel to toes; its front axis points up, so half_depth is the height.
FOOT_L = Part(
    name="foot_l", parent="shin_l",
    pivot=(0.0, HIP_Y, ANKLE_Z), start=(-0.05, HIP_Y, 0.040), end=(0.21, HIP_Y, 0.035),
    front=UP, segments=6,
    rings=(
        Ring(0.00, 0.032, 0.035),
        Ring(0.30, 0.042, 0.038),
        Ring(0.75, 0.048, 0.030, -0.005),
        Ring(1.00, 0.035, 0.020, -0.012),
    ),
    atlas=AtlasRect(384, 128, 64, 64),
)

def mirror_y(v: Vec3) -> Vec3:
    return (v[0], -v[1], v[2])

def mirror_name(name: str) -> str:
    return name[:-2] + "_r" if name.endswith("_l") else name

def mirror_part(part: Part, atlas: AtlasRect) -> Part:
    return replace(
        part,
        name=mirror_name(part.name),
        parent=None if part.parent is None else mirror_name(part.parent),
        pivot=mirror_y(part.pivot),
        start=mirror_y(part.start),
        end=mirror_y(part.end),
        atlas=atlas,
    )

# Parents always come before their children.
PARTS: tuple[Part, ...] = (
    PELVIS,
    TORSO,
    NECK,
    HEAD,
    UPPER_ARM_L,
    FOREARM_L,
    HAND_L,
    mirror_part(UPPER_ARM_L, AtlasRect(64, 128, 64, 96)),
    mirror_part(FOREARM_L, AtlasRect(192, 128, 64, 96)),
    mirror_part(HAND_L, AtlasRect(320, 128, 64, 64)),
    THIGH_L,
    SHIN_L,
    FOOT_L,
    mirror_part(THIGH_L, AtlasRect(96, 256, 96, 128)),
    mirror_part(SHIN_L, AtlasRect(288, 256, 96, 128)),
    mirror_part(FOOT_L, AtlasRect(448, 128, 64, 64)),
)
