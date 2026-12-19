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
# Optional shape controls per part:
#   - `squareness`: 2.0 makes elliptical rings; higher values make them boxier
#     (superellipse), e.g. the flat-sided walls of a shoe.
#   - `floor`: a model-space height (Z) that no vertex goes below; the part is cut
#     flat there, e.g. a sole standing on the ground.
#
# Texture atlas: every part owns one rectangle of the texture (pixels, origin at
# the top-left corner of the image). Inside a part's rectangle:
#   - the top edge is the part's `start`, the bottom edge is its `end`,
#   - u goes around the part: back (left edge) -> side -> front (middle)
#     -> other side -> back (right edge),
#   - the caps reuse the top and bottom rows of the rectangle.
# Parts that point up (`end` above `start`: pelvis, torso, neck, head) have their
# rectangle rotated 180 degrees (see atlas_rotated). That way every part in the
# image is seen from outside with its upper end at the top, as if the character
# stood with the arms hanging down: a texture can be painted the way it looks.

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
    squareness: float = 2.0
    floor: float | None = None

def atlas_rotated(part: Part) -> bool:
    # assets/scripts/textures.jai has the same list in CHARACTER_ROTATED_KINDS.
    return part.end[2] > part.start[2]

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
KNUCKLES_Y = 0.81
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

# Hand: palm down, so the thumb points forward (+X), the index finger is on the
# +X side and the little finger on the -X side. The palm is thin vertically (its
# side axis) and wide along the front axis. The four fingers lie side by side,
# touching, each a rigid part pivoting on its knuckle; the thumb pivots at its
# base on the front of the palm.
HAND_Z = SHOULDER_Z
PALM_END_Y = KNUCKLES_Y + 0.004

HAND_L = Part(
    name="hand_l", parent="forearm_l",
    pivot=(0.0, WRIST_Y, HAND_Z), start=(0.0, WRIST_Y - 0.01, HAND_Z), end=(0.0, PALM_END_Y, HAND_Z),
    front=FORWARD, segments=8, squareness=3.0,
    rings=(
        Ring(0.00, 0.019, 0.030),         # wrist
        Ring(0.30, 0.016, 0.038),
        Ring(0.65, 0.0135, 0.043),
        Ring(0.85, 0.0110, 0.045),        # across the knuckles, widest
        Ring(1.00, 0.0100, 0.044),        # as thin as the fingers it meets
    ),
    atlas=AtlasRect(256, 128, 64, 64),
)

def finger(name: str, x: float, knuckle_y: float, length: float, half_width: float, atlas: AtlasRect) -> Part:
    z = HAND_Z - 0.0005
    return Part(
        name=name, parent="hand_l",
        # Starts just inside the palm's end, a little thinner than the palm there.
        pivot=(x, knuckle_y, z), start=(x, PALM_END_Y - 0.002, z), end=(x, knuckle_y + length, z),
        front=FORWARD, segments=8, squareness=2.6,
        rings=(
            Ring(0.00, 0.0090, half_width),
            Ring(0.80, 0.0084, half_width * 0.92),
            Ring(1.00, 0.0045, half_width * 0.55),  # rounded fingertip
        ),
        atlas=atlas,
    )

# Side by side across the hand: each finger's x is where its neighbor ends.
INDEX_L  = finger("index_l",   0.0294, KNUCKLES_Y - 0.003, 0.074, 0.0098, AtlasRect(256, 192, 32, 32))
MIDDLE_L = finger("middle_l",  0.0096, KNUCKLES_Y,         0.083, 0.0100, AtlasRect(288, 192, 32, 32))
RING_L   = finger("ring_l",   -0.0100, KNUCKLES_Y - 0.002, 0.077, 0.0096, AtlasRect(320, 192, 32, 32))
LITTLE_L = finger("little_l", -0.0284, KNUCKLES_Y - 0.010, 0.062, 0.0088, AtlasRect(352, 192, 32, 32))

# Front axis up: half_width is horizontal, half_depth vertical.
THUMB_L = Part(
    name="thumb_l", parent="hand_l",
    pivot=(0.024, WRIST_Y + 0.020, HAND_Z - 0.006),
    start=(0.012, WRIST_Y + 0.008, HAND_Z - 0.005), end=(0.062, WRIST_Y + 0.082, HAND_Z - 0.014),
    front=UP, segments=8, squareness=2.4,
    rings=(
        Ring(0.00, 0.017, 0.013),          # fleshy base, inside the palm
        Ring(0.35, 0.014, 0.0115),
        Ring(0.70, 0.0110, 0.0095),
        Ring(0.90, 0.0095, 0.0085),
        Ring(1.00, 0.0050, 0.0050),        # rounded tip
    ),
    atlas=AtlasRect(256, 224, 32, 32),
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

# Shoe: two parts running from heel to toes. Their front axis points up, so
# half_depth is the height and shift raises the ring. The sole stands flat on the
# ground (floor 0.0) and is a little wider than the upper, which sits on it.
SHOE_HEEL_X = -0.065
SHOE_TOE_X  = 0.215
SOLE_TOP_Z  = 0.022

FOOT_L = Part(
    name="foot_l", parent="shin_l",
    pivot=(0.0, HIP_Y, ANKLE_Z), start=(SHOE_HEEL_X + 0.004, HIP_Y, 0.0), end=(SHOE_TOE_X - 0.004, HIP_Y, 0.0),
    front=UP, segments=12, squareness=3.0, floor=SOLE_TOP_Z - 0.006,
    rings=(
        Ring(0.00, 0.020, 0.040, 0.060),  # back of the heel, rounded
        Ring(0.05, 0.032, 0.058, 0.058),  # heel counter
        Ring(0.22, 0.037, 0.062, 0.052),  # ankle collar, highest point
        Ring(0.42, 0.040, 0.058, 0.040),  # instep
        Ring(0.62, 0.044, 0.050, 0.028),  # ball of the foot, widest
        Ring(0.82, 0.041, 0.045, 0.020),  # toe box
        Ring(0.94, 0.032, 0.040, 0.020),
        Ring(1.00, 0.016, 0.030, 0.024),  # toe tip, rounded
    ),
    atlas=AtlasRect(384, 128, 64, 64),
)

SOLE_L = Part(
    name="sole_l", parent="foot_l",
    pivot=(0.0, HIP_Y, ANKLE_Z), start=(SHOE_HEEL_X, HIP_Y, 0.0), end=(SHOE_TOE_X, HIP_Y, 0.0),
    front=UP, segments=12, squareness=4.0, floor=0.0,
    rings=(
        Ring(0.00, 0.020, 0.012, 0.010),
        Ring(0.04, 0.034, 0.012, 0.010),
        Ring(0.25, 0.038, 0.012, 0.010),
        Ring(0.45, 0.040, 0.011, 0.010),  # arch, slightly pinched
        Ring(0.65, 0.048, 0.012, 0.010),
        Ring(0.86, 0.045, 0.012, 0.011),
        Ring(0.96, 0.034, 0.011, 0.013),  # toe spring: the tip curls up a little
        Ring(1.00, 0.018, 0.009, 0.015),
    ),
    atlas=AtlasRect(0, 384, 128, 32),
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
    INDEX_L,
    MIDDLE_L,
    RING_L,
    LITTLE_L,
    THUMB_L,
    mirror_part(UPPER_ARM_L, AtlasRect(64, 128, 64, 96)),
    mirror_part(FOREARM_L, AtlasRect(192, 128, 64, 96)),
    mirror_part(HAND_L, AtlasRect(320, 128, 64, 64)),
    mirror_part(INDEX_L, AtlasRect(384, 192, 32, 32)),
    mirror_part(MIDDLE_L, AtlasRect(416, 192, 32, 32)),
    mirror_part(RING_L, AtlasRect(448, 192, 32, 32)),
    mirror_part(LITTLE_L, AtlasRect(480, 192, 32, 32)),
    mirror_part(THUMB_L, AtlasRect(288, 224, 32, 32)),
    THIGH_L,
    SHIN_L,
    FOOT_L,
    SOLE_L,
    mirror_part(THIGH_L, AtlasRect(96, 256, 96, 128)),
    mirror_part(SHIN_L, AtlasRect(288, 256, 96, 128)),
    mirror_part(FOOT_L, AtlasRect(448, 128, 64, 64)),
    mirror_part(SOLE_L, AtlasRect(128, 384, 128, 32)),
)
