# Pomelo Brand Design

> - Document type: Brand design
> - Document status: Current
> - Version: 1.0
> - Updated: 2026-11-19
> - Scope: Pomelo brand identity, assets, color, and typography

## Brand character

Pomelo should feel calm, intelligent, editorial, lightweight, and trustworthy.

Avoid generic AI aesthetics, playful EdTech styling, excessive decoration, heavy visual chrome,
literal fruit imagery, and gratuitous gradients.

The interface should foreground sources and learning content rather than AI chrome.

## Identity

The Pomelo identity consists of a lightweight three-part abstract mark and the lowercase
`pomelo` wordmark.

### Primary logo

The default logo on light surfaces is **charcoal (`#20211E`)**:
- charcoal mark
- charcoal lowercase `pomelo` wordmark

For native dark interfaces, the complete lockup may render as a single off-white foreground
without a separate background plate. Preserve the supplied geometry and apply the same color
to the mark and wordmark. Do not use an olive logo or combine an olive mark with a charcoal wordmark.

For normal product UI, prefer composing `assets/brand/mark.svg` with live Geist text for the
wordmark. `assets/brand/logo.svg` is provided as a portable horizontal lockup.

### Standalone mark

`assets/brand/mark.svg` is also always charcoal. Use it for compact product UI, tight spaces,
and other brand-mark-only contexts.

Do not recolor, stretch, rotate, rearrange, add effects to, or redraw the mark.

### App icon

The app icon is the deliberate exception to the charcoal-logo rule.

Use:
- olive (`#6B743B`) background
- warm off-white (`#F7F5EF`) mark

This is the only approved olive treatment of the Pomelo mark. Do not create a white-background /
olive-mark app-icon variant.

Asset: `assets/brand/app-icon.svg`

### Favicon

Use the charcoal small-size mark.

Asset: `assets/brand/favicon.svg`

The favicon contains an optical small-size adjustment so the three forms remain legible at
16–32 px. Do not replace it by mechanically shrinking `mark.svg`.

## Included assets

- `assets/brand/logo.svg` — charcoal horizontal lockup
- `assets/brand/mark.svg` — charcoal standalone mark
- `assets/brand/app-icon.svg` — olive background + off-white mark
- `assets/brand/favicon.svg` — charcoal optical small-size mark

There are intentionally **no olive logo or olive standalone-mark assets**.

## Color

```css
:root {
  --color-charcoal: #20211E;
  --color-olive: #6B743B;
  --color-background: #F7F5EF;
  --color-surface: #EBE6DC;
  --color-muted: #A0A096;
}
```

### Usage

**Charcoal `#20211E`** — primary text, logo, standalone brand mark, high-emphasis UI.

**Olive `#6B743B`** — app-icon background and UI accent. In product UI, use selectively for
primary actions, active states, progress, links, and small highlights.

**Warm off-white `#F7F5EF`** — primary page background and app-icon mark.

**Warm neutral `#EBE6DC`** — secondary surfaces and subtle UI regions.

**Muted gray `#A0A096`** — secondary text, borders, dividers, and low-emphasis controls.

Olive gains strength through restraint. Do not turn the entire interface green.

## Typography

Primary typeface: **Geist**.

Use Geist for both product UI and the live Pomelo wordmark.

Recommended weights:
- Regular 400 — body and most UI text
- Medium 500 — controls, navigation, wordmark, moderate emphasis
- Semibold 600 — occasional stronger emphasis

Fallback:

```css
font-family: "Geist", Arial, sans-serif;
```

Geist is open source. Prefer the project's normal font/package integration rather than
redistributing arbitrary font binaries inside brand assets.

## Visual language

- generous whitespace
- light visual weight
- warm off-white background
- restrained rounded corners
- subtle borders before shadows
- compact, calm navigation
- source content visually dominates surrounding AI UI
- avoid making every content unit a floating card

The mark should remain airy. Do not compress its three forms into a dense stack.

## Concept-board boundary

Brand boards and AI-generated visual explorations are **mood/reference only**. They do not define
exact page composition, hero artwork, component radii, card architecture, shadows, or application
layout.

Only the rules and assets in this document/repository are implementation specifications.

## Implementation rule

Before making frontend styling or visual-system decisions, read this file.

Use the supplied assets. Do not recreate the Pomelo identity with CSS shapes, emoji, an icon
library, or newly generated SVG paths. Apart from the adaptive monochrome dark-interface treatment above, do not introduce additional logo colorways.

Extend the palette with semantic tokens in code when product needs require it, while preserving
the identity rules above.
