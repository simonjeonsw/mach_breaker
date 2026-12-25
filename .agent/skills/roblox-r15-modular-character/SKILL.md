---
name: roblox-r15-modular-character
description: Universal Modular Stylized R15 Character & Skin Pipeline for Roblox Avatar Auto-Setup and retargetable animation rosters. Enforces A-Pose symmetry, Helmet+Emissive Visor heads, shared master proportion retargeting, 15-part segmented hard-surface binding, mandatory KineticCore mesh/material separation, and safe <10,742 triangle budgets.
---

# Roblox R15 Modular Character & Skin Pipeline (Universal Stage 3 Standard)

## Purpose & Applicability
Use this skill whenever generating, sculpting, or normalizing playable Roblox R15 characters and archetype rosters in Blender for **Roblox Avatar Auto-Setup (`Development Avatar` / `R15` preset)** or direct 15-part R15 assembly. Designed so an entire multi-archetype roster (e.g., Vanguard, Zephyr, Colossus, and future archetypes) shares **100% of one R15 animation library** with zero foot-sliding or skin-clipping.

## 1. Mandatory Pose & Anatomy Contract (Avatar Auto-Setup Safe)
1. **Strict Symmetrical Upright A-Pose (NEVER I-Pose)**:
   - Arms angled downward **`32°–42°`** from horizontal (natural A-Pose), palms facing inward/slightly forward, elbows slightly relaxed with clear negative space between torso flanks and upper arms (`>= 0.06m` clearance).
   - Legs straight and slightly apart (`hip stance width ~18–24%` of character width) with clear inner-thigh separation (`>= 0.04m` gap at crotch/knees/ankles) so Avatar Auto-Setup never fuses left/right leg cages.
   - **Never** use I-Pose (arms glued to sides) or extreme hunched/asymmetric stances — both cause Auto-Setup limb mis-segmentation.
2. **Clear, Distinct Neck Separation**:
   - Explicitly model a distinct dark inner-suit neck cylinder + collar ring separating the Head/Helmet from the UpperTorso shoulders so Auto-Setup reliably locates the `Neck` joint and head rotation never clips shoulder pauldrons.
3. **Non-Overlapping Limbs (Front & Side Views)**:
   - Every limb (UpperArm, LowerArm, Hand, UpperLeg, LowerLeg, Foot) must have an unambiguous silhouette from the front (`-Y`) and side (`+X`) orthographic views.
   - All decorative gear (aero-fins, shoulder pauldrons, calf shock pistons, kinetic gauntlets) must attach cleanly to a SINGLE owning limb segment with clear mechanical clearance across elbow, shoulder, hip, knee, and ankle hinge zones.
4. **Solid Watertight Footwear**:
   - Running cleats, piston boots, and aero-blade heels MUST be solid, closed, manifold volumes planted flat on `Z = 0.0`. Never model thin open-ended curved strips for blade soles.

## 2. Helmet + Emissive Visor Head Strategy
- **Why**: Full realistic faces require 5-part eyeball/mouth meshes plus 17-pose FACS blendshapes (costing `3,000+` extra triangles and fragile rigging overhead), while still looking muddy on mobile screens.
- **Standard**: Design iconic athletic aero-helmets paired with a dedicated, clean-topology **Emissive Visor** sub-mesh (`Visor` material slot).
  - Supports instant facial/mood expression swaps (e.g., calm scanline, focused slit, overdrive flare, victory pulse) via lightweight texture/color tinting or decal swap with **zero facial bone overhead**.
  - Keeps head silhouette sharp, futuristic, and 100% consistent across diverse archetypes.

## 3. Single Master R15 Base Proportion System
To guarantee **100% animation retargeting (`r15Retargetable: true`, `hipHeightNormalization: "r15_auto_scale"`)** across every archetype in the roster:
- Derive all archetypes from ONE parameterized **Master R15 Proportion Rig Spec** anchored to `boundingBoxStuds` in `06_ASSET_HANDOFF.json` (`studToMeterRatio = 0.28`):
  - **Shared Normalized Joint Height Ratios** (fraction of total height `H`):
    - Sole contact: `0.00 H`
    - Ankle pivot: `0.065 H`
    - Knee pivot: `0.275 H`
    - Hip / Pelvis center: `0.505 H`
    - Waist split (`LowerTorso` / `UpperTorso`): `0.575 H`
    - Shoulder pivot: `0.785 H`
    - Neck base: `0.825 H`
    - Head center / crown: `0.905 H` -> `1.000 H`
  - **Parameterized Archetype Build Modifiers** (loaded from JSON profile, never hardcoded):
    - `shoulderWidthRatio`, `chestDepthRatio`, `waistTaperRatio`, `limbThicknessRatio`, `headScaleRatio`, `pauldronScale`, `gauntletScale`, `bootScale`.
    - Optional gear module toggles: `aero_fins`, `kinetic_gauntlets`, `calf_pistons`, `visor_style` (`sport_wrap`, `aero_sweep`, `heavy_slit`).
- Result: Agile Sprinter (`Zephyr`, `5.85 studs`), Balanced All-Rounder (`Vanguard`, `6.20 studs`), Heavyweight Titan (`Colossus`, `6.80 studs`), and all future archetypes play identical `anim_sprint_*` clips seamlessly.

## 4. Hard-Surface 15-Part Segmented Binding & Joint Clearances
- **Under-Suit Joint Architecture**:
  - Wrap articulated joint spheres/cylinders (neck, shoulders, elbows, wrists, waist, hips, knees, ankles) in matte **Dark Slate (`#101622`)** technical under-suit geometry.
  - Mount rigid stylized outer armor plates (chest cuirass, shoulder pauldrons, bicep/forearm cuffs, thigh plates, shin greaves, cleats) over the under-suit with deliberate `0.008m–0.015m` visual panel seams at flexion axes.
- **Skinning Rule (When Skinned FBX/GLB Is Exported)**:
  - Max **4 bone weights per vertex**, strictly normalized (`sum == 1.0`).
  - Hard-surface armor plates receive `1.0` rigid weight to their owning R15 bone so armor plates never rubber-bend during sprints.

## 5. Mandatory `KineticCore` Mesh & Material Separation
- Every playable character MUST isolate its diegetic energy conduits (chest capacitor core + spine overdrive vents + optional heel thruster emitters) into a **dedicated mesh object and material named `"KineticCore"`**.
- **Runtime Contract**: `EntityVisualAdapter.SetVisualColor()` locates descendants named `"KineticCore"` (or matching material tag) and dynamically tints the core across gameplay stages (Ignition Cobalt -> Rhythm Lock Solar Gold -> Overdrive Crimson-Gold Plasma) **without overwriting** the character's primary PBR body armor or visor materials.
- Verify in Blender export that `"KineticCore"` persists as a distinct named mesh node inside the final normalized `.glb` (and has its origin baked to `(0, 0, 0)` alongside the body mesh so uniform scaling never drifts).

## 6. Safe Triangle Budget & Fast Skin Production Rule
- **Safe Character Triangle Budget**:
  - Target **`6,000–9,500` triangles** (hard operational ceiling **`<= 10,000` tris**).
  - Stays safely beneath BOTH **Roblox Avatar Auto-Setup's `10,742` triangle limit** AND the project's `12,000` cap, preserving ample headroom for Auto-Setup per-limb triangle sub-caps (Head, Torso, Arms, Legs) and zero decimation artifacts.
- **Fast Skin Production (Palette-Swappable Material Slots)**:
  - Strictly assign faces into clean semantic material slots:
    1. `ArmorBase` (60% neutral ceramic/white shell)
    2. `UnderSuit` (Dark Slate joints & compression suit)
    3. `ArchetypePrimary` (30% faction/archetype color)
    4. `AccentTrim` (secondary metallic/trim highlights)
    5. `VisorEmissive` (helmet visor glass/LED)
    6. `KineticCore` (runtime-tintable chest & spine energy core)
  - New unlockable/shop skins require **zero re-modeling** — simply swap the palette JSON dictionary or Roblox `SurfaceAppearance` / `MaterialVariant` overrides.
