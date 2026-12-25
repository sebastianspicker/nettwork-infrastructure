# Nettwork brand assets

<!-- markdownlint-disable MD013 -->

The look comes from the things Nettwork documents: racks, ports, cables, and link
lights, in navy and teal.

## Mark and wordmark

The mark is a lowercase `n` whose opening is a network socket. In the wordmark the
two `t` share one crossbar, like a patch cable between two ports. Both are drawn as
outlines and need no font.

| File | Use |
| --- | --- |
| `nettwork-mark.svg` | Source of the mark, full-bleed square |
| `nettwork-wordmark.svg` | Wordmark alone |
| `nettwork-lockup.svg` | Mark and wordmark on light backgrounds |
| `nettwork-lockup-dark.svg` | Mark and wordmark on dark backgrounds |
| `NettworkIconMaster.png` | Opaque 1024×1024 export of the mark for the app icon |

Keep clear space of a quarter of the mark's height around it. Use the mark alone
below 20 px. Do not add text, a border, or effects to the mark, do not recolor it, and
do not round the PNG master: Apple applies the icon mask at runtime.

## Palette

| Asset | Light | Dark | Purpose |
| --- | --- | --- | --- |
| `AccentColor` | `#007178` | `#18E7E0` | Controls, links, and the current selection |
| `BrandNavy` | `#07163F` | `#0B1E4B` | Brand field and drawings of hardware |
| `BrandTeal` | `#007178` | `#18E7E0` | Brand mark and selected connectivity |
| `LaunchBackground` | `#F7F9FC` | `#07163F` | Adaptive iOS launch surface |
| `Surface` | `#FFFFFF` | `#112149` | Raised surfaces where system material is unsuitable |
| `StatusReady` | `#1E7A46` | `#46C884` | Confirmed and synchronized state |
| `StatusPending` | `#0063B8` | `#68B5FF` | Loading and synchronization state |
| `StatusOffline` | `#A94608` | `#FFB277` | Offline and degraded state |
| `StatusConflict` | `#B02A37` | `#FF7B86` | Rejected or conflicting state |
| `StatusReserved` | `#6A45A5` | `#C89BFF` | Reserved resources and planned work |

The mark itself is `#18E7E0` on `#07163F`. Teal is the only color for things that can
be pressed or are selected. Green marks an active link and nothing decorative. Never
communicate a status by color alone; pair it with text, an icon, or a shape. The
browser demo keeps the same values in `site/tokens.css`.

## Type

Interfaces use the system font. Identifiers such as cable labels, addresses, and rack
units use the system monospaced font, so `0`, `O`, `1`, and `l` stay distinct.

## Catalog

`NettworkApp/Resources/Assets.xcassets` is shared by the iPhone/iPad and native macOS
targets. `AppIcon.appiconset` contains every required iPhone, iPad, Mac, and App
Store rendition. `NettworkMark.imageset` is the reusable in-app square mark.
The named color sets supply light and dark variants.

After changing `nettwork-mark.svg`, export it as the 1024×1024 PNG master and
regenerate the PNG renditions:

```sh
bash scripts/generate-app-icons.sh
```

Validate catalog references, JSON, dimensions, opacity, colors, and vectors:

```sh
bash scripts/validate-assets.sh
```

Full compilation through `actool`, simulator appearance, system masking, and
App Store validation still require the generated Xcode project and full Xcode.
