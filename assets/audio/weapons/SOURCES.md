# Weapon audio — sources, processing, licenses

All files: Ogg Vorbis, 48 kHz, libvorbis `-q:a 5`, metadata stripped.
Gunshots are stereo (width reduced, see below); everything else is mono.

## Sources and licenses

| Tag | Source | License |
|-----|--------|---------|
| **FFSL** | "The Free Firearm Sound Library" — Prepared SFX Library (OpenGameArt). 96 kHz / 24-bit stereo field recordings, several takes per file; mapping from `Prepared Master Sheet.csv`. | CC0 1.0 |
| **GRS** | "Gun Reload Sounds" (OpenGameArt): `gunreload1.wav` (pistol reload), `assaultriflereload1_0.wav` (rifle reload), `shotguncock_0.wav` (pump). 44.1 kHz / 16-bit, effectively mono, source is clipped in its loudest hits. | CC0 1.0 |
| **PROC** | Procedurally synthesized with numpy for this project (original work). | CC0 1.0 (dedicated by the project) |

Nothing else was used. In particular the separate "gunshots" pack in the download folder was **not**
used (its embedded license is CC-BY).

Times below are positions in the source file (seconds). Each FFSL file holds several takes; the
**first** take was used. Onset detection: first sample above (take peak − 30 dB), cut 1 ms before it,
so every gunshot transient starts at ≈1 ms (verified after encoding: −20 dB point at 1.0–2.0 ms).

## Gunshots — recorded (FFSL, "near distance")

Common processing: soxr resample 96 → 48 kHz, high-pass 30 Hz, stereo width ×0.6 (mid/side; helps
3D positioning), 0.5 ms fade-in, raised-cosine fade-out over the last 35 %, peak-normalized to −1 dBFS
(peaks after Vorbis encoding: −0.6 … −1.2 dBFS).

| Output | Weapon (source) | Source range | Length |
|--------|-----------------|--------------|--------|
| shot_pistol_std.ogg | Walther PPQ 9 mm — `Walther PPQ/X_39P.wav` | 1.406–2.806 | 1.40 s |
| shot_pistol_heavy.ogg | 1911 .45 — `1911/A_42P.wav` | 0.940–2.540 | 1.60 s |
| shot_smg_light.ogg | Carl Gustav M45, single — `Carl Gustav M45/G_31P.wav` | 0.309–1.609 | 1.30 s |
| shot_smg_compact.ogg | PPSh, single — `PPSh/P_30P.wav` | 0.968–2.268 | 1.30 s |
| shot_rifle_std.ogg | AK-47, single — `AK-47/C_28P.wav` | 0.610–2.410 | 1.80 s |
| shot_rifle_tactical.ogg | AR-15 — `AR-15/D_32P.wav` | 0.703–2.503 | 1.80 s |
| shot_rifle_carbine.ogg | Norinco SKS — `SKS/U_14P.wav` | 3.576–5.276 | 1.70 s |
| shot_shotgun_pump.ogg | Benelli Nova 12 ga — `Nova/O_21P.wav` | 0.430–2.430 | 2.00 s |
| shot_shotgun_semi.ogg | Charles Daly (CD) 12 ga — `CD/H_21P.wav` | 0.463–2.463 | 2.00 s |
| shot_sniper.ogg | Tikka T3 .30-06 — `Tikka/W_29P.wav` | 0.576–3.076 | 2.50 s |
| shot_sniper_scoped.ogg | Savage 10 .300 BLK — `Savage 10 .300 Blackout/T_27P.wav` | 0.950–3.250 | 2.30 s |

Note: the Charles Daly is a *pump* shotgun in the master sheet; it is used for `shot_shotgun_semi`
only because it was requested — it is a different 12-gauge timbre, not a semi-auto recording.

## Gunshots — distant (FFSL, "mid distance")

Processing: as above but high-pass 40 Hz, low-pass 6 kHz + 9 kHz (gentle air-absorption tilt),
width ×0.8, fade-out over the last 40 %, −1 dBFS. The natural slap echoes in these recordings are kept.

| Output | Source | Source range | Length |
|--------|--------|--------------|--------|
| dist_pistol.ogg | `Walther PPQ/X_31P.wav` | 1.084–3.584 | 2.50 s |
| dist_rifle.ogg | `AK-47/C_31P.wav` | 0.337–2.837 | 2.50 s |
| dist_shotgun.ogg | `Nova/O_17P.wav` | 0.692–3.192 | 2.50 s |
| dist_sniper.ogg | `Tikka/W_24P.wav` | 0.753–3.253 | 2.50 s |
| dist_smg.ogg (extra) | `Carl Gustav M45/G_20P.wav` | 0.347–2.147 | 1.80 s (next take starts ~1.9 s after the first) |

In dist_rifle.ogg the loudest peak is an early reflection ~19 ms after the direct sound; the direct
transient still starts at ~1 ms.

## Suppressed pistol — DERIVED (not a recording of a suppressor)

**shot_pistol_silenced.ogg** (0.50 s, peak −11 dBFS ≈ 10 dB below the other shots)
- Base: Ruger Mark III .22 near — `Ruger Mark III/R_35P.wav` 0.480–0.980 (FFSL).
- High-pass 120 Hz, low-pass 2.5 kHz applied twice (~24 dB/oct), stereo width ×0.3,
  tail shortened with an exponential envelope (τ = 70 ms after the first 4 ms).
- + PROC "pfft" gas layer: white noise band-passed ~350–2000 Hz, 2 ms attack, τ = 35 ms, −7 dB.
- + mechanical slide click: GRS `gunreload1.wav` 0.200–0.225, high-pass 1.5 kHz, −9 dB, placed at +12 ms.
- Fade-out over last 40 %.

## Mechanical sounds — recorded (GRS), mono

Segments were located by envelope/onset analysis (1 ms RMS, onset = +9 dB jump). Common processing:
high-pass 60 Hz (unless noted), 1 ms fade-in, raised-cosine fade-out over last 20–30 %.
Peaks: −3 dBFS (dry_fire / draw / holster −4, switch_click −6).

| Output | Source + range | What is in it / extra processing | Length |
|--------|----------------|----------------------------------|--------|
| mag_out_pistol.ogg | gunreload1.wav 0.060–0.330 | mag-release clicks (onsets 0.070, 0.128, 0.151, 0.182, 0.204) + mag sliding out | 0.27 s |
| mag_in_pistol.ogg | gunreload1.wav 0.775–1.115 | mag insert (0.781/0.803) and seating clacks (0.935, 0.952, 1.010) | 0.34 s |
| slide_release.ogg | gunreload1.wav 1.250–1.578 | slide slam (onset 1.292); LP 9 kHz to soften clipping in the source | 0.33 s |
| mag_out_rifle.ogg | assaultriflereload1_0.wav 0.140–0.420 | release click (0.151) + mag drop clack (0.25–0.29) | 0.28 s |
| mag_in_rifle.ogg | assaultriflereload1_0.wav 1.035–1.190 | insertion slam (1.045/1.061) + latch click (1.091) | 0.155 s |
| charging_handle.ogg | assaultriflereload1_0.wav 1.192–1.556 | pull (1.203/1.226) + bolt slam home (1.278) | 0.36 s |
| shotgun_pump.ogg | shotguncock_0.wav 0.047–0.474 | full rack: back stroke 0.05–0.17, forward 0.18–0.46; LP 10 kHz (source clipped) | 0.43 s |
| shell_insert.ogg | gunreload1.wav 0.928–1.010 | double clack (0.935/0.952), slowed to 0.85× (pitch + time) for a chunkier shell-into-tube sound; HP 80 Hz | 0.096 s |
| bolt_cycle.ogg | shotguncock_0.wav 0.046–0.474 | the pump rack sped up to 1.2× (pitch + time), HP 300 Hz, LP 11 kHz → lighter bolt-action cycle | 0.36 s |
| dry_fire.ogg | gunreload1.wav 0.680–0.745 | single isolated click (onset 0.685, ~22 ms decay); HP 200 Hz | 0.065 s |
| switch_click.ogg | assaultriflereload1_0.wav 0.148–0.190 | single click (onset 0.151); HP 1.2 kHz for a UI-ish tick | 0.042 s |

## Draw / holster — recorded click + SYNTHESIZED cloth layer

| Output | Content | Length |
|--------|---------|--------|
| draw_weapon.ogg | GRS gunreload1.wav 0.180–0.205 click (HP 800 Hz) at 0 ms, then a **synthesized** cloth/leather swish at +25 ms (numpy white noise, band-pass 700–4500 Hz, asymmetric hump envelope with random amplitude flutter, 240 ms, −8 dB rel.) | 0.30 s |
| holster_weapon.ogg | **synthesized** swish (band-pass 500–3500 Hz, 260 ms, −8 dB rel.) then GRS gunreload1.wav 0.126–0.150 click (HP 300 Hz / LP 6 kHz) at +235 ms | 0.34 s |

## Procedural (PROC) — original work, CC0

| Output | Synthesis | Length |
|--------|-----------|--------|
| shell_casing_1.ogg | 3 bounces at 0 / 0.105 / 0.175 s (amps 1, 0.45, 0.2). Each bounce: 4 inharmonic sine partials (~3.6–9 kHz, ratios ≈1 : 1.47 : 1.93 : 2.61, randomized ±1 %), exponential decay τ 12–70 ms (higher partials faster), 0.4 ms noise tick; HP 1.5 kHz. Seed 101. Peak −6 dBFS. | 0.48 s |
| shell_casing_2.ogg | same model, 4 bounces at 0 / 0.135 / 0.215 / 0.26 s, base ~3.3 kHz. Seed 202. | 0.48 s |
| shell_casing_3.ogg | same model, 3 bounces at 0 / 0.09 / 0.15 s, base ~3.2 kHz. Seed 303. | 0.48 s |
| impact_concrete.ogg | noise HP 900 Hz + peak EQ +8 dB @ 2.6 kHz, τ 12 ms; 140 Hz sine thump τ 18 ms; ~20 random 4 ms high-passed noise grains (debris) over 0.33 s | 0.38 s |
| impact_metal.ogg | 5 inharmonic partials 1.18 / 2.87 / 4.65 / 6.12 / 8.35 kHz, τ 180–40 ms, slight downward pitch glide; HP noise tick τ 4 ms | 0.70 s |
| impact_flesh.ogg | LP 900 Hz noise thud τ 22 ms + 95 Hz sine τ 35 ms + band-pass 750 Hz (Q 1.5) noise "squelch" with 38 Hz amplitude wobble, τ 50 ms | 0.22 s |
| impact_dirt.ogg | low-passed noise thump τ 30 ms + 80 Hz sine; ~50 random 1–3 ms noise grains (HP 2 kHz / LP 9 kHz) over 0.37 s (falling grit) | 0.42 s |
| bullet_whiz.ogg | 0.6 ms N-wave crack (HP 500 Hz) + white noise through a time-varying band-pass (Q 6, centre 4.7 kHz falling exponentially to ~1 kHz, Doppler-like), 30 ms attack, τ 70 ms decay | 0.40 s |

## Suggested in-game levels (starting points)

Mechanical sounds are normalized to −3 dBFS, i.e. as loud as gunshots in the file. In game play them
~12–20 dB below gunshots (e.g. `volume_db = -14`, `unit_size = 1.5`, `max_distance = 30`).
Shell casings −12 dB, `unit_size = 1`. Impacts `unit_size = 2–3`, `max_distance = 80`.

## Reproducibility

Build scripts (Python 3 + numpy + ffmpeg/soxr/libvorbis) were kept outside the repository
(`audio_tools/build_shots.py`, `build_mech.py`, `build_synth.py`); all random generators use fixed seeds.
