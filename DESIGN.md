---
name: kitko
description: Unofficial Android map client for geocaching.com — a field instrument with plain Material 3 chrome.
colors:
  primary-trail: "#3B6939"
  primary-container-sprout: "#BCF0B4"
  surface: "#F7FBF1"
  surface-container-highest: "#E0E4DB"
  on-surface: "#191D17"
  on-surface-variant: "#424940"
  error: "#BA1A1A"
  error-container: "#FFDAD6"
  on-error-container: "#93000A"
  trail-green: "#388E3C"
  clay-orange: "#E65100"
  slate-blue: "#303F9F"
  signal-red: "#D32F2F"
  sky-blue: "#0288D1"
  heather-purple: "#7B1FA2"
  moss-olive: "#827717"
  stone-grey: "#616161"
  found-ink: "#1B5E20"
  selection-ring: "#E53935"
  user-location-blue: "#1E88E5"
  icon-ink: "#1A3520"
  icon-green-light: "#8DAB37"
  icon-green-deep: "#89A336"
  icon-stripe: "#35722C"
  icon-gold-light: "#FCCF65"
  icon-gold-deep: "#F5B039"
  icon-cream: "#FEF9E8"
  icon-k: "#A0C894"
  icon-red: "#F4473E"
typography:
  headline:
    fontFamily: "Roboto (system)"
    fontSize: "28sp"
    fontWeight: 400
    lineHeight: 36
  title:
    fontFamily: "Roboto (system)"
    fontSize: "22sp"
    fontWeight: 400
    lineHeight: 28
  title-small:
    fontFamily: "Roboto (system)"
    fontSize: "14sp"
    fontWeight: 500
    lineHeight: 20
  body:
    fontFamily: "Roboto (system)"
    fontSize: "16sp"
    fontWeight: 400
    lineHeight: 24
  body-small:
    fontFamily: "Roboto (system)"
    fontSize: "12sp"
    fontWeight: 400
    lineHeight: 16
  label:
    fontFamily: "Roboto (system)"
    fontSize: "12sp"
    fontWeight: 500
    lineHeight: 16
    letterSpacing: "0.5sp"
rounded:
  pill: "999px"
  sheet: "16px"
  marker: "12px"
  card: "12px"
  circle: "50%"
spacing:
  xs: "4px"
  sm: "8px"
  md: "16px"
  lg: "24px"
  xl: "32px"
components:
  button-filled:
    backgroundColor: "{colors.primary-trail}"
    textColor: "{colors.surface}"
    rounded: "{rounded.pill}"
    padding: "0 24px"
    height: "40px"
  pin-traditional:
    backgroundColor: "{colors.trail-green}"
    textColor: "#FFFFFF"
    width: "34px"
    height: "38px"
  cluster-badge:
    backgroundColor: "{colors.trail-green}"
    textColor: "#FFFFFF"
    rounded: "{rounded.circle}"
    size: "40px"
  sheet-card:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.sheet}"
    padding: "0 16px"
  overlay-pill:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.pill}"
    padding: "0 10px"
    height: "30px"
  status-marker:
    backgroundColor: "#F3E3DA"
    textColor: "{colors.on-error-container}"
    rounded: "{rounded.marker}"
    padding: "4px 8px"
  list-row:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    padding: "16px"
  app-icon:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.circle}"
  welcome-pin:
    backgroundColor: "{colors.primary-trail}"
    textColor: "{colors.surface}"
---

# Design System: Kitko

## Overview

**Creative North Star: "The Field Instrument"**

An instrument first, a brand second. The map is the working surface: OpenStreetMap vector tiles, 2 dp white-edged teardrop pins, and a bottom card that can be peeked at or pulled up. Everything the map is not — login, search, account, settings — is Material 3 with one seed, the map's own green, so the chrome is the same instrument rather than a framework default.

The colour system is where the craft sits. Nothing is decorative: a pin's fill says what kind of cache it is, a white face badge says whether you found it, and the scheme's green appears only on actions and selection, never as a type fill. The result is a warm, plain instrument: the welcome screen may joke ("Gotta' Cache 'em All!"), the field screens do not.

The mood is warm and playful at the human moments — welcome, sign-in, the licence and about pages — and factual everywhere the user is reading cache truth or working the map. The welcome screen's rotated, italic headline, the smiley and sad faces and the joke are deliberate: this is a hobby app, and the lightness is the point. Do not sterilise them in a polish pass. A confirmed rejection: no skeuomorphic outdoor theming (no wood, leather, compass roses or faux paper). Gear motifs come from Material and the pin geometry, not from texture.

**Key Characteristics:**
- Map-first; UI floats over it in small, precise pieces.
- Material 3 baseline untouched in-app; custom craft concentrated in the map layer.
- Colour is data: cache type, logged status, error. Never mood.
- One 30 dp pill vocabulary for the cache loading pill. The map's `©` credit is a bare 20 dp copyright icon with no surface.
- Touch first: 48 dp targets even where the drawn shape is 34 dp.

## Colors

A neutral Material 3 baseline, interrupted by a saturated eight-hue cache-type palette that only the map and list glyphs may use.

### Primary

- **Trail Primary**: the scheme seeded from the Traditional-cache green, so the app stops wearing Flutter's default shade. It carries filled buttons (log in, retry), the selected navigation pill, focus rings, selection, and the map's centre-on-me control. It is never a cache-type fill, and it is the only accent any control over the map may wear: types keep their own hues, and the two greens must not be mistaken for each other.
- **Sprout Container**: the matching primaryContainer, for selected destinations and tonal fills. It is a light tint, never a fill for a primary action.

### Secondary

None in use. The scheme generates secondary and tertiary greens; the app leaves them alone. One accent, one data palette (below).

### Tertiary — the cache-type palette

Every fill is dark enough to carry a white glyph at 3:1 or better.

- **Trail Green** (#388E3C): Traditional caches, and the found face.
- **Clay Orange** (#E65100): Multi-caches.
- **Slate Blue** (#303F9F): Mystery, Letterbox and Earthcache.
- **Signal Red** (#D32F2F): Event, CITO, Mega and Giga caches, and the sad face for a logged Did Not Find.
- **Sky Blue** (#0288D1): Virtual, Webcam and the globe type.
- **Heather Purple** (#7B1FA2): the map-pin and test-tube types.
- **Moss Olive** (#827717): the paw-print and crosshair types.
- **Stone Grey** (#616161): the flag type and any unknown type.
- **Selection Ring** (#E53935): the 4 dp ring on the pin the user has open. Brighter than Signal Red on purpose, so selection reads as state, not type.

### Neutral

- **Map Surface**: every floating pill, the card sheet, the map controls — the scheme's surface, faintly green. Over the map it reads as warm paper, which is why the map layer has no tinted variant.
- **Surface Highest**: the archived marker background and quiet fills inside the card.
- **Ink**: body text and the glyph on map controls.
- **Quiet Ink**: secondary facts — distance lines, log dates, section headers, premium notices.
- **Error Container** on **Error Ink**: the rate-limit banner and the Did Not Find chip text. Error colour is reserved for site refusal and cache state, never for decoration.
- **Found Ink** (#1B5E20): the text on the green-tinted "You found this" marker in light theme, darker than Trail Green so it passes 4.5:1 on its own tint. Dark theme uses the scheme's primary green.
- **User Location Blue** (#1E88E5): the current-fix dot and its direction cone, and nothing else.
- **User Location Grey** (#9E9E9E): the dot at a known position without a fresh fix, and nothing else.

### Brand mark & icon palette

The logo is the one place outside the map allowed its own richer greens and
gold. `assets/branding/logo_mark.svg` is the single source of truth (transparent,
711×785 viewBox with 64 padding, no background). The detailed construction and
editing notes live in `assets/branding/README.md`.

- **Ink** `#1A3520`: outlines, ticks, dial letters and needle outline. Slightly
  deeper than `on-surface`.
- **Kitko green gradient** `#8DAB37 → #89A336`: lid lip, box front and light
  diagonal stripes. Dark stripes `#35722C`; lid interior `#5B7C2E` / `#5C7D2D`;
  box support `#5D812E`; K fill `#A0C894`.
- **Kitko gold** `#FCCF65 → #FBBD45 → #F5B039`: compass case rim. Chosen
  brighter and less brown at the dark end than a default metallic gradient.
- **Compass cream** `#FEF9E8 → #FBF3DD`: dial face, with shade `#E7DCBA` at 75%;
  needle white `#FEF7E3`, shade `#E9E0C2`, red `#F4473E` / `#DC3B32`.
- **Icon background:** the app light-mode `surface` `#F7FBF1` for the circular
  app icon, so the launcher icon and the app chrome agree. Debug builds use the
  error container `#FFDAD6` so the debug launcher icon is distinct.
- **Welcome pin:** follows `colorScheme.primary` — dark green in light mode,
  light green in dark mode — with the same SVG mark inside.

**The One Mark Rule.** `assets/branding/logo_mark.svg` is the only logo file.
Backgrounds (the `#F7FBF1` app-icon circle, the welcome surface) are applied by
the host, never baked into a second SVG.

### Named Rules

**The Type Owns the Fill Rule.** A pin's fill means cache type. Status is a face badge, never a recoloured pin, never a coloured chip on the map.

**The Map Owns the Accent Rule.** The accent is the map's green. It appears on actions and selection, and never as a cache-type fill; a type colour is data, the accent is a command. Exactly one control over the terrain wears it: centre-on-me.

**The One Weight Rule.** A logged-state marker is a 12% tint of its own colour. No marker fills solid, so no single state shouts above the cache name.

## Typography

**Display Font:** Roboto, via the system (Flutter's default font family, no custom face bundled).
**Body Font:** the same Roboto.

**Brand mark font:** the compass dial inside the logo uses bundled Merriweather
Bold (`assets/fonts/Merriweather-Bold.ttf`, SIL OFL), with its licence in
`assets/fonts/Merriweather-OFL.txt`; the welcome wordmark uses Stardos Stencil.

**Character:** The system face, unmodified. The app borrows Material's type scale rather than owning one: sizes come from `Theme.of(context).textTheme` roles, so the app follows the user's system font size. Only two deliberate departures exist: the welcome screen's rotated, italic, heavy headline, and the 16 sp bold count inside a cluster bubble.

### Hierarchy

- **Headline** (400, 28 sp, 36 line): the welcome screen's one line and settings/page titles where Material would use headlineMedium.
- **Title** (400, 22 sp, 28 line): the cache name in the card header, the account hub's big numbers.
- **Title Small** (500, 14 sp, 20 line): section headers, log types, licence group names.
- **Body** (400, 14 sp, 20 line): cache descriptions and normal UI copy.
- **Supporting** (400, 14 sp, 20 line): distances, log dates, attribution, and helper lines. They use `bodySmall`, raised in the app theme so no readable text drops to 12 sp.
- **Prominent** (400, 16 sp, 24 line): field values, log text, search results, and the Map / List switch.
- **Label** (500, 12 sp, 16 line, 0.5 sp tracking): chips and short labels. The Map / List switch is the one control that uses the prominent size instead.

### Named Rules

**The Role Rule.** Pick a `textTheme` role; do not hand-set a font size. The two exceptions above are the only ones, and both are pinned by tests.

**The sp Rule.** Type is sized in sp so the system font-scale setting works. Nothing may be laid out with fixed line boxes that clip at 1.3× text size.

**The One Date Rule.** Every date the app shows reads `05/03/2026` on a day-first device and `03/05/2026` on a US one: two-digit day, two-digit month, four-digit year, in the device's own order. The site's own text is read with that same order; text that names no date is shown as it came.

## Layout

The map fills the screen edge to edge under the system bars; it scrolls when the user pans, it does not resize. Chrome stacks in the corners: the filter button at the top-right, the Map / List switch at the top centre, loading pill and `©` credit bottom-left, compass above the locate button bottom-right, rate-limit banner above the credit. The pin card is a `DraggableScrollableSheet` that opens at 20% of the screen height, can be dragged to 92%, and is capped below the system bars.

**Loaded map areas.** The map keeps up to 2,000 unique caches and 2,000 areas loaded during the session. When full, it drops the oldest area not on screen and not holding the open card. At each settle, stored pins in view show before any request. A partly cached view keeps those pins and shows the loading pill for missing ground. A fully covered view older than 10 minutes shows old pins and refreshes quietly with no loading pill. A failed quiet refresh keeps pins and shows no error card. At zoom 12 and below, clusters include every filtered retained cache across loaded areas and send no search. Above zoom 12, markers stay within 1.5 times the visible view. Opening a cache from another tab adds its pin and loads the caches around it.

List view covers the map with Map Surface and shows every retained loaded cache as standard list rows, nearest first. Content starts 8 dp below the Map / List switch. The filter button stays at the top-right. Compass, locate button, credit, loading pill, rate-limit banner and pin card are hidden while List is open; a failed search card stays above it. Android Back returns to the map. The switch keeps its view across tab switches; a fresh launch opens on the map. On a Basic account, a Premium-only row whose coordinates the site withheld stays in List with a `~` distance estimated from its order in the search answer. It has no pin.

Screens outside the map follow Material: 16 dp page gutters (8 dp on the search field's top edge), 8 dp between related rows, 16 dp inside cards, list rows at the Material default 72 dp three-line height when a log date is present. The app is built for compact width (phone); nothing has been designed for expanded width, so a tablet gets the phone layout with more map.

**Density:** generous in lists, tight over the map. Floating pieces are 30 dp (pills) or 48 dp (round controls), except the Map / List switch pill, which is at least 36 dp and grows with its 16 sp text. The `©` credit is a bare 20 dp icon on a 48 dp touch target. Nothing over the map is larger than it needs to be, because it covers data.

## Elevation & Depth

A hybrid, split by surface layer. Inside the app, depth is tonal Material 3: surfaces separated by `surfaceContainer` steps, no custom shadows. Over the map, elevation is real and limited to three values: the card sheet at 8, the small pills and round controls at 3, and the pin's own `drawShadow` at 3 blur — drawn once for the silhouette, not per-layer. The pin's white 2 dp outline, the cluster's white 2 dp ring and the status face's black12 hairline do the separating work that a shadow would otherwise do, because a shadow on a map looks like dirt.

### Shadow Vocabulary

- **Sheet** (`Material elevation: 8`): the cache card, the only large raised surface in the app.
- **Overlay** (`Material elevation: 3`): loading pill, rate-limit banner, locate button, compass, filter button, Map / List switch. The map's `©` credit is a bare 20 dp Material copyright icon with no surface or elevation.
- **Pin** (`canvas.drawShadow(_, Colors.black, 3, false)`): the teardrop silhouette on the map.
- **Badge** (`BoxShadow(black26, blur 2)`): the white status face and cluster bubble, so they lift off a busy map.

### Named Rules

**The Floating Over the Map Rule.** Elevation is allowed only for things the map must sit underneath. In-app screens are tonal and flat; if a list row needs a shadow to read, the spacing is wrong.

## Shapes

Teardrop pins and pills. The pin silhouette is a 28 dp circle with a 9 dp tail on a 15 dp base, unioned into one path so a single 2 dp white outline follows the point; the tip lands on the coordinate, and the tap box is 48×48 centred on it. Clusters are 40 dp circles with a 2 dp white ring and a bold count. Overlay pills are fully rounded (radius = half the height), the card sheet is 16 dp on its top corners only, and status markers are 12 dp rounded rectangles. Material's standard 12 dp card radius applies inside the card and nowhere over the map.

### Named Rules

**The Point Rule.** A pin's tail tip is the coordinate. Never centre a marker box on the location; align `Alignment.topCenter` to the drawn tip.

**The One Outline Rule.** The pin's colour and its white outline share one path. A second stroked shape inside it (the selection ring) is the only exception.

## Components

Material 3 components, untouched, plus a hand-drawn map layer. The feel: native and quiet in the app, precise and small over the map.

### Buttons

- **Shape:** Material filled button — fully rounded (20 dp radius), 40 dp high.
- **Primary:** Trail Primary fill, on-primary text, 24 dp horizontal padding. Used for "Log in to Geocaching", the log-out confirmation and the error card's retry. A retry inside a row or a sheet is a text button instead: only the sole action on an otherwise empty screen earns the filled treatment.
- **Text/Icon buttons:** plain Material, used for the card's close, the search field's clear, and the AppBar's reload on the login screen.
- **Value pill:** a value that leaves the app puts the value itself in a tonal filled button, 40 dp high, with the external-link icon at its end. It is secondary emphasis, so it never competes with Log cache. The row around it is not a tap target.
- **Destructive:** the sign-out row uses `colorScheme.error` for icon and label, as text — there is no destructive filled button.

### Chips and Markers

- **Markers:** 12 dp rounded rectangles, 8×4 dp padding, 14 dp icon, Label text. Every logged-state marker has the same weight: a 12% tint of its own colour over Map Surface. Found (Trail Green tint, Found Ink text), Did Not Find (Signal Red tint, Error Ink), disabled (error tint, Error Ink); archived is the only quiet one (Surface Highest / Quiet Ink).
- **Order matters:** found beats Did Not Find; only a real DNF log renders the red marker.
- **Settings sections:** the same header as everywhere (`titleSmall`, Quiet Ink), grouping rows into Account and App.

### Cards / Containers

- **Corner Style:** 16 dp on the top two corners of the map sheet; 12 dp for Material `Card` elsewhere.
- **Background:** Map Surface. The card's header is pinned and stays opaque while the body scrolls under it.
- **Shadow Strategy:** the sheet is the one elevation-8 surface (see Elevation).
- **Header:** the drag handle, the title and one action: Close. There is no expand/collapse button; the sheet is dragged open and shut, and a scrolled body returns to its top before a downward drag collapses it.
- **The peek owns the identity:** title, then one row carrying the type glyph with its status face, the type name and that type's help button, and the distance as Label Large text in Quiet Ink at the row's right edge. The body never repeats the type. The peek shows only what the pin already carries: nothing that needs its own fetch appears there.
- **Opened cards:** the last 20 opened cards keep their details, first log page and first gallery for the current session. Reopening one makes no request. The 21st opened card drops the oldest whole card. Sign-out clears them.
- **Internal Padding:** 16 dp horizontal, 8 dp drag-handle top, 8 dp under the last peek row; the title row sits directly on the type row so the peek stays short.
- **My logs:** once the site says the user has a log on this cache, a square
  tonal history button joins Log cache on its right, with the Phosphor Fill
  `clockCounterClockwise` icon. It opens a full-screen
  `My logs` list: one row per own log with the type's icon and name, the date
  in the device's own date order (`05/03/2026`), one line of text, and Edit and
  Delete. Delete asks once. Edit opens
  the log form filled with that log and labelled `Save changes`; photos are
  shown and can be added, removed or recaptioned, and a log whose date cannot be
  read offers Delete only.
- **Body rhythm:** The body opens with the `Log cache` button from the first frame: a full-width filled button above Code and Coordinates, because logging is what the card exists to serve. It never waits for the page fetch. While that fetch runs, the space below the divider is a skeleton of fact cells and text bars, never a spinner row, so nothing shifts when the content lands. Code and Coordinates follow as rows you can act on. Each value is a tonal pill with the external-link icon at its end: the code opens the cache on the site, the coordinates open the pair in a map app. A plain copy button sits beside each pill, outside it, and holds a check for a moment after a copy. The row itself is not a tap target. Waypoints follow the same rule: the waypoint's coordinate pill opens the map app and a copy button sits beside it. Facts follow as the two-column grid, Size and Favourites first, then Difficulty and Terrain, then Owner and Placed. A fact the page does not carry leaves its own cell empty, so its partner never moves, and Favourites falls back to the count the search result already holds. A pair with neither fact is dropped. Description text always reads at the card's own body style: inline `font-size` declarations are dropped from the cached HTML, so a description that pasted 10 px or 24 px text reads like every other one, while bold, italic, colour, links and images survive. Every section after the first is opened by a full-bleed 1 dp hairline (`outlineVariant`) with 8 dp above it and the header's 16 dp below; each section's count rides in its header (`Photos · 12`, `Logs · 510 total`), never on a line of its own.

### Dialogs

- **Compact dialogs:** short notices and pickers use the shared `CompactDialog` instead of Material's full-size alert defaults. The title is `titleMedium` at weight 600, the content is `bodyMedium`, horizontal padding is 12 dp, title top padding is 12 dp, and content and action spacing is 4 dp. Map data, cache help and Cache Type use it. Map data uses `bodySmall` in a compact wrap. Cache Type keeps its 16 dp side padding and grid spacing. Attribution links stay 48 dp touch targets.

### Inputs / Fields

- **Style:** Material `TextField` with an outline border, 16 dp page gutter, a type-aware prefix icon (tag for a GC code, travel icon for a TB code, magnifier otherwise) and a clear action once there is text.
- **Hint:** the hint appears once, in the field. The helper line exists only while typing, to name what the text looks like (GC code, trackable code, place), except an empty field with history shows `Search a place, GC or TB code. Results open on the map.` there.
- **Empty state:** icon, title, one example, and where the results go. The same component serves the first visit ("Search geocaching.com") and no results.
- **Search history:** saved on Enter and when a cache, trackable or place row is opened from its results. Newest first, 10 terms, trimmed, deduped ignoring case, persistent, and cleared on logout, session expiry or `Clear`. An empty field with history shows the `Recent searches` list with `Clear` as the body instead of the centered empty state. While typing, matching terms (case-insensitive contains, not the exact term) stay stacked above results while loading and after results land. Tapping a term fills the field and searches at once.
- **Focus / Error:** Material defaults; error is a text notice row in `colorScheme.error`, not a red field.

### The log form

A full-screen route from the card's `Log cache` button, not a sheet: the form
needs the keyboard and a pinned action, and the map must not sit under it.

- **Opening:** the cache strip (type glyph, name, code), then one quiet loading
  line while the site's log page is fetched. The fields appear only after the
  page answers. A failed fetch is one error card with Retry; a page with no types
  says so and offers only Close.
- **Rhythm:** a hairline closes the cache strip so the identity reads as a
  header, not as the first field. 8 dp inside a section, 24 dp between them.
  The form is a 560 dp column, centred, so a wide screen keeps phone proportions.
  The action bar sits in the body, above the keyboard.
- **Type grid:** the site's own list, two columns, each tile at least 56 dp with
  a Phosphor Fill icon, its label in Title Small, and a check on the selected
  tile. The selected tile is the only saturated field on the screen: Sprout
  Container fill with a 1.5 dp Trail Primary border. Found it keeps the green
  smiley and Did Not Find the red sad face; every other icon is Quiet Ink. In
  dark mode those two faces are lifted toward white, because the trail green
  falls to 2.4:1 on the dark container. Above 1.3x text the grid becomes one column.
- **The problem tile:** type 45 is the one tile for a problem and reads
  `Report a problem`; the site's other problem type, 7, folds into it, so one
  tile carries both. Tapping it opens the reason sheet: five reasons, then
  `Should be archived`, which posts the reviewer log. Four reasons write the
  site's own sentence into the log; `Other` and `Should be archived` write
  nothing and leave the box to the cacher. An empty box carries the site's
  guidance for the type.
- **The reason row:** once a reason is picked, a 48 dp row above the box names it,
  with `Change` at its end. The archive reason wears `errorContainer` and
  `onErrorContainer`; nothing else on the form does. A pick that would overwrite
  text the cacher typed asks first; a sentence a reason wrote is replaced or
  cleared silently.
- **As the owner:** owner-only types sit in their own grid under a hairline
  `As the owner` label, after the main tiles, in the site's order.
- **Date:** a 56 dp row, Material date picker, 2000 to today. A past day is
  noon; today keeps the current time.
- **Log text:** a formatting row (bold, italic, two lists, link)
  over an outlined 12 dp editor at least 180 dp tall, Body style,
  with the app's own Quiet Ink placeholder `Tell your story`, replaced by the
  site's guidance when the selected type reports a problem. The editor grows;
  the page scrolls.
- **Favourite:** one switch row, only for a find on a Premium or Charter account
  with points left. Quiet Ink heart, the balance in the helper.
- **Photos:** the count sits in the section header (`Photos · 3`). 96 dp square
  tiles, 12 dp corners, a remove button with a 48 dp target and a pencil
  badge for a named photo, and an outlined `Add photo` tile. The source sheet
  offers camera and gallery. Ten is the limit. Editing a log shows its existing
  photos too: new ones upload after saving, changed captions save to the
  existing photo, and removed ones are deleted.
- **Trackables:** one row per trackable carried: Quiet Ink tag, name, code, and
  a dropdown for Do nothing, Visit or Drop. The first twenty come from the log
  page; the rest load on demand. A failure leaves the section out and never
  blocks the post.
- **Action bar:** surface with a top hairline, one full-width 48 dp filled
  button that names the action (`Post find`, `Post DNF`, `Post note`, `Post log`),
  and one message line above it for progress, refusal, the unknown result or a
  partial photo upload.
- **Failures:** the site's sentence when it gives one; a timeout or 5xx says the
  log may have been posted and never retries by itself; a dead session offers
  Sign in, and tapping it saves the draft, closes the form and runs the app's
  expiry path, so the welcome screen is never left under an open form; a failed
  photo keeps the posted log and retries only the photos that never uploaded,
  or the captions that did not save; a
  session that dies during the upload offers Sign in instead of a retry that
  cannot work, and returns the posted type. A
  typed log is saved per cache and restored; photos are not.

### Navigation

- **Bottom `NavigationBar`**, 72 dp high plus the system inset, three destinations in fixed order: Search, Map, Account. Material defaults apart from the height, Material icons (`Icons.search`, `map_outlined`/`map`, `person_outline`/`person`). The map tab is the default and stays mounted in an `IndexedStack`, so tab switches never lose position.
- **App bars:** per-screen Material, title only (Search, Account, Settings, Licences). Sign in carries its hint as the bar's `bottom` subtitle (bodySmall, Quiet Ink) instead of a floating line over the page.

### Signature Components

**The cache pin.** 34×38 dp drawn shape, one unioned path, type colour, 2 dp white outline, 3 blur silhouette shadow, an 18 dp white type glyph centred in the circle, an optional white status face at the top-right (11–14 dp, half the glyph), and a red 4 dp ring plus 1.5 dp white core when selected. The tap box is 48×48 and never draws.

**The status face.** A white circle with a Phosphor Fill smiley (Trail Green, found) or sad face (Signal Red, Did Not Find), sized to half the glyph it sits on, clamped 11–14 dp, or to an explicit size where it stands alone (the log faces strip uses 22 dp, a log row's face 16 dp), with a black12 hairline and a 2 blur shadow. It is the only way status appears on the map or in a list. Inside the card it drops the shadow, and a log that is neither a find nor a DNF swaps the glyph — notepad for a note, wrench for maintenance, speech bubble for anything else — all in Quiet Ink, so colour stays the answer and shape carries the kind.

**The access mark.** A Premium-only cache is named in a list row by a small Quiet Ink pill under `Type · Code`, with a 14 dp icon and a black26 blur 2 shadow: a crown and `Premium` for a Premium account, a lock and `Premium only` for a Basic one. Its pin carries the crown at the top-right when no logged status owns that corner. The card keeps the lock because the details are shut. The locked block shows the heading `Geocaching Premium Members Only` on two lines between a top skeleton strip and a bottom skeleton strip. Both strips are single-column and fade toward the lock. Below the heading is the link `Get Premium on geocaching.com`, which opens the Geocaching payments page. No body copy and no raw URL are shown. The crown says the cache is premium, not that you cannot open it. It never promises a position a basic account does not have. A Basic-account Premium row in List shows its estimated distance with a leading `~` and has no pin.

**The overlay pill.** 30 dp high, fully rounded, Map Surface, elevation 3, 10 dp horizontal padding, Label text, carrying a 14 dp 2 dp-stroke spinner and the word "Loading". Bottom-left. The map's `©` credit is a bare 20 dp Material copyright icon with no surface behind it, on a 48 dp touch target; it sits on the pill's centre line, 8 dp left of the pill. There is no location spinner; the dot carries lock state.

**The Map / List switch.** A 36 dp minimum visual pill that grows with its text, fully rounded, Map Surface, elevation 3, inside two 48 dp touch segments at the top centre. Labels `Map` and `List` in Prominent 16 sp. The selected segment uses `surfaceContainerHighest` with Ink and weight 600. The unselected segment is transparent with Quiet Ink. It never wears Trail Primary, so locate stays the only green control over the map.

**The filter.** A 40 dp Map Surface funnel button with an outlined Material funnel icon sits inside a 48 dp touch target at the top-right. It opens a bottom sheet titled `Filter`. When a filter is active the button uses the selected surface tone, shows the active group count, and reports it to screen readers. The sheet has only these rows: Cache Type, Difficulty, Terrain, Status, Found and Premium. Premium is available to Basic and Premium accounts alike. Cache Type opens a compact 2-column grid of every known type without count numbers. The grid tiles match the filter chips' height and fit on a phone without scrolling, and each selected tile carries a check mark. `Select all`, `Deselect all` and `Done` sit in the dialog actions. Difficulty and Terrain are 1.0 to 5.0 range sliders in 0.5 steps. Status has Active, Disabled and Archived chips. Found and Premium use All, Yes and No chips. `Clear` resets the draft and keeps the sheet open. `Apply` closes it and narrows both map pins and List. Defaults show all types, all statuses, the full ranges, Found All and Premium All. A cache with an unknown difficulty, terrain or status stays only while that row is at its default. The filter stays local to loaded caches and LoadedCacheStore stays unfiltered, so clearing needs no request. When a filter hides every loaded cache, List says `No caches match this filter` and offers `Clear filter`. Offline-log and Owned rows are omitted.

**The user dot and cone.** A 16 dp dot with a 2.5 dp white border and a black26 shadow. It is User Location Blue after a fix newer than 10 seconds, and User Location Grey at a known position without a fresh fix. No known position means no dot. A direction cone is a 46 dp radius, 56 degree wedge behind the dot, fading from 34 to 4 percent blue alpha. It appears only with a blue dot and a reliable compass heading, turns with heading and map rotation, and hides quietly when the compass is absent or unreliable. No calibration prompt.

**The app mark.** The teardrop silhouette itself, drawn at 112 dp in the scheme primary, is the welcome screen's hero. No stock glyph stands in for the app.

**The cluster.** A 40 dp circle: Map Surface fill, a 3 dp ring in the dominant type's colour, the count in Ink at 16 sp bold. Colour is the ring, not the disc, so a dense area reads as a pattern of types instead of a wall of them.

**The rate-limit banner.** Error container, 12 dp radius, 48 dp tall. It fades out over 150 ms after its five seconds; nothing else on the map animates on a timer.

**The log faces.** The Logs section opens with a row of the newest ten logs as 22 dp status faces (smiley Trail Green for a find, sad face Signal Red for a Did Not Find, Quiet Ink notepad for a note, Quiet Ink wrench for maintenance — needs or owner — and a Quiet Ink speech bubble for any other activity), newest on the left, shadowless on the card's surface, under a `Recent logs` label in Label Large Quiet Ink in an 84 dp column, centred on the strip; the site's total is in the section header as `510 total`, so no line is spent on it; `No logs yet` when the cache has none. A quiet `…` follows the last face when older logs exist beyond the ten; when the strip is the whole logbook the quiet word `oldest` follows instead, so the row always says which way time runs. Faces rather than counts, because ten faces say "nine finds and one miss" without arithmetic. Each log row leads with its own face at 16 dp and reads type in Title Small at weight 600, comment, then `author · date`; an inset hairline opens the first entry and closes the last, and the entries themselves are parted by space, so the list reads as one block: the full-bleed rule above stays the only section break. When the site holds more logs than are loaded, `Show 25 more` sits under the last row, appends the next 25 and goes when every log is loaded; there is no load-all, because a long logbook is read as a sample, not a record.

**The photo grid.** Square tiles inside the 16 dp gutters, 8 dp gaps, 12 dp corners, six tiles at most; the sixth carries a black54 scrim with `+N` when the gallery holds more. The row fits the gallery: one photo spans the width at a 16:9 crop, two share it, three or more sit three a row. Tiles load the full picture, never the site's thumbnail, decoded at the tile's own pixels × the device ratio.

**Icons, one language per job.** Phosphor Fill for content (cache types, status faces, section marks, places, trackables); Material for chrome (navigation, app bars, close, chevrons, external links). A row never mixes the two.

## Do's and Don'ts

### Do:

- **Do** keep the map's own palette for cache data: fill = type, ring = selection, face = status, blue dot = current you, grey dot = last known you, cone = facing.
- **Do** mark a Premium-only cache with the crown for a Premium account and the lock with `Premium only` for a Basic one, and never guess a position the site withheld.
- **Do** keep touch targets at 48 dp or more, with at least 8 dp of separation between map controls.
- **Do** size type through `textTheme` roles in sp, and check the layout at 1.3× system font scale.
- **Do** use Map Surface (`surface`) for anything floating over the map, so the map shows through the gaps and not through the components.
- **Do** honour system insets on the sheet and the bottom bar; the card's collapsed stop must stay above the navigation bar.
- **Do** keep OpenFreeMap, OpenMapTiles and OSM attribution visible: the bare `©` credit stays, and the About page keeps the ODbL and copyright links.
- **Do** say plainly that the app is unofficial and not affiliated with Groundspeak wherever identity is claimed.

### Don't:

- **Don't** add skeuomorphic outdoor theming: no wood, leather, faux paper, compass roses or gear textures. The confirmed anti-reference.
- **Don't** use the Material primary on the map or as a cache-type colour.
- **Don't** recolour a pin or invent a chip to show found/DNF; the white face badge is the only status signal on the map and in list rows.
- **Don't** add a second shadow scale or a glow; elevation values are 3, 8 and the pin's 3 blur, nothing else.
- **Don't** hand-pick font sizes per screen; the welcome headline and the cluster count are the only exceptions.
- **Don't** redesign the pin geometry ad hoc: 34×38 shape, 28 dp circle, 9 dp tail, 15 dp base, 2 dp outline and a 48 dp tap box are settled and test-pinned.
- **Don't** give the account's Found/DNF lists status faces: those lists are homogeneous, so the face would be noise.
