# Kitko mark

`logo_mark.svg` is the single source of truth for the Kitko logo. It has no
background. It is used by the welcome screen, the README and the pubspec asset.
There is no second `logo.svg`.

The mark renders at 711 × 785. `art` is translated `(0, -28.5)`; the visible
art sits at x 220–803, y 184–841 (583 × 657). The viewBox adds 64 padding on
every side so the mark keeps breathing room when used as an icon.

## How it is built

Layer order matters. Do not reorder these groups:

1. `open-lid` — outside lid slab, dark green.
2. `box-support` — back box shape and inner side lines.
3. `box-lines` — the two lid side edges. These pass behind the compass.
4. `clock-case` / `clock-face` — gold compass case and cream face.
5. `lid-front` — the green lip rim. This sits in front of the compass top so it
   hides the gold and the black face outline.
6. `hour-marks`, `dial-numerals`, `clock-hands` — ticks, letters, needle.
7. `box-front` — green box face, diagonal stripes and highlights.
8. `box-outline` — box border and dark top edge bar.
9. `lettering` — the green stencil K.

### Geometry

- **Box front:** x 227–796 (569 wide), y 540–862 (322 tall), corners r≈40,
  outline stroke 14. Top edge bar `M233 533 H790 V545 H233`.
- **Box back edge / shoulders:** x 299–726 (427 wide) at y 457, shoulders down
  to the front corners at y 540. Back stays narrower than front for perspective.
- **K:** `translate(512.5 701) scale(1.067) translate(-512.5 -721)`, fill
  `#a0c894`, stroke width 10. Centred in the box.
- **Lid lip:** bottom edge is **569 wide, exactly the box front width**
  (x 227–796, y 283). Lip sides slant inward at ~23.4° from vertical — the same
  magnitude as the lid sides, opposite direction. Top of band at y 220, rounded
  top corners, outline stroke 14, highlight `#b3cd64` at 60% opacity, stroke 7.
- **Open lid:** outer `x 227–796, y 283 → x 301–724, y 462`; inner fill
  `x 270.2–752.8, y 284 → x 340–685, y 461`.
- **Lid side lines:** from hinge `(299,457)` / `(726,457)` to lip corners
  `(227,283)` / `(796,283)`.
- **Compass groups:** `translate(0,76) translate(512 231) scale(1.12)
  translate(-512 -231)`. Case r=213, face r=181, stroke 14. Face highlight is
  clipped to `faceClip` (r=174) and uses `#e7dcba` at 75%.
- **Top contact:** the lip stroke bottom edge is tangent to the top of the
  cream face (radius 174 × 1.12). The black face outline tucks under the lip;
  the white curve stays visible. Do not move the compass against the lip alone.
- **Needle:** `clock-hands` adds `rotate(11.3 512 389)` so the needle points NE
  (45°). Pivot r=27.
- **Ticks:** all in `hour-marks`, stroke 11, round caps.
  - Cardinal ticks N/W/E/S: outer endpoint at radius 181 (inside the ring
    stroke, 174–188) so the outer end joins cleanly; inner endpoint at radius
    153 with the round cap facing the letters. Paths: `M512 209V237`,
    `M331 390H359`, `M693 390H665`, `M512 543V571`.
  - Diagonal ticks: half length, 45° from vertical, outer radius 181 to inner
    radius 166.25. Paths: `M384 262 394.4 272.4`, `M640 262 629.6 272.4`,
    `M384 518 394.4 507.6`, `M640 518 629.6 507.6`.
  - There are no dots. Do not shorten ticks or leave a gap at the ring.
- **Dial letters:** Merriweather Bold 700, font-size 61, `text-anchor="middle"`.
  Positions: N `(512, 298)`, W `(405, 412)`, E `(630.9, 412)`, S `(512, 524)`.
  W is nudged inward because it is wider than E; keep W/E ink gaps to the tick
  ends even if the font changes.

## Palette

Current SVG colours:

| Role | Colour |
| --- | --- |
| Ink (outline, ticks, letters, needle outline) | `#1a3520` |
| Green gradient (lid lip, box front, light stripes) | `#8dab37` → `#89a336` |
| Dark stripes | `#35722c` |
| Open lid dark / inner | `#5b7c2e` / `#5c7d2d` |
| Box support | `#5d812e` |
| Lid rim highlight (60%) | `#b3cd64` |
| Box highlights (25% / 12%) | `#b9c76b` / `#b3c462` |
| Gold rim | `#fccf65` → `#fbbd45` (48%) → `#f5b039` |
| Face cream | `#fef9e8` → `#fbf3dd` |
| Face shade (75%) | `#e7dcba` |
| K fill | `#a0c894` |
| Needle red / dark red | `#f4473e` / `#dc3b32` |
| Needle white / shade | `#fef7e3` / `#e9e0c2` |

## Font

Merriweather Bold is bundled at `assets/fonts/Merriweather-Bold.ttf` with its
OFL licence at `assets/fonts/Merriweather-OFL.txt` (registered in `pubspec.yaml`
and `LicenseRegistry` in `lib/main.dart`). The SVG uses
`font-family="Merriweather"`. Render previews with a fontconfig that includes
`assets/fonts`, or use a Flutter golden with the bundled font.

## App icon and welcome pin

- **App icon:** background is the app light-mode surface `#F7FBF1`, with the
  logo centred. Android launcher icons are wired in `android/app/src/main/res`:
  adaptive background `@color/ic_launcher_background` (`#F7FBF1`), adaptive
  foreground mipmaps with the logo at 48% of the 108dp canvas (fits the 72dp
  visible circle), and legacy square/round PNGs at 72% of the icon height.
  Regenerate from `logo_mark.svg` if the mark changes; keep no baked white
  square. Debug builds override the adaptive background color and legacy PNGs
  to the error container `#FFDAD6` in `android/app/src/debug/res`, so the debug
  launcher icon has a pale red background. The splash logo
  `drawable-xxhdpi/launch_logo.png` uses the same mark, so the S stays hidden
  behind the box front there too.
- **Welcome screen:** pin fill is `colorScheme.primary` — darker green in light
  mode, lighter green in dark mode. The welcome background is the theme surface
  (`#F7FBF1` in light mode). The pin contains `logo_mark.svg`.

## Editing notes / things we learned the hard way

- Keep one SVG only. Do not recreate `logo.svg` with a white background.
- Preserve the SVG aspect ratio when exporting PNGs (do not pass both `-w` and
  `-h` to `rsvg-convert`); the viewBox is 711 × 785, not square.
- The lip bottom edge must stay equal to the box front width (569).
- Do not make the lid narrower than the compass or match the lip sides to the
  lid side direction — it starts to look like a cap/toaster.
- Do not set the box back edge equal to the front width (569): the back must
  stay narrower (427) or the box reads wider at the back.
- Do not make the lip depth as deep as the box depth; the current inward 23.4°
  lip is the restored version.
- Keep the compass top tucked under the lip so gold is hidden and only the
  single lip stroke shows, with the cream curve still visible below.
- The ticks join the ring by overlapping into the ring stroke. Do not make them
  tangent with a rounded cap floating on the edge, and do not replace the
  diagonal half-ticks with dots.
- Keep N/W/E/S tick lines; do not remove them when restyling the dial.
- Do not clip the dial letters to the ring (that cut W/E/N too hard). They sit
  inside the face.

## Verification

Render a preview/check with `rsvg-convert -w 512 -b white` and the font setup,
or a scratch golden. Check the top lip contact, the W/E tick gaps, tick joins,
and the mark bounds (about 583 × 657).
