# Signalwise design system: dark dashboard

Owner decision, 2026-12-19, from five reference pictures (dark widget dashboards). It replaces the native look of
1.1.0. Signalwise is always dark, whatever the system appearance. Tokens live in
`Signalwise/Design/DesignSystem.swift`, symbols in `Glyphs.swift`, tiles and controls in `Components.swift`, data
displays in `Instruments.swift`. Views never use literal colours or font sizes.

## Surfaces

| Element | Value |
| --- | --- |
| Window | black, `.hiddenTitleBar`, 30 pt strip for the window buttons, 14 pt margins (`WindowSurface` also tints the title bar) |
| Tiles | `#1C1C1E`, lit from above to `#232326`, hairline edge (white 13 % to 5 %), 20 pt continuous corners, 10 pt apart |
| Cards in a tile | `#2C2C2F`, 12 pt corners |
| Wells (segmented tracks, search in Settings) | `#0E0E10` |
| Unlit dots and segments | `#3A3A3D` |
| Top bar | 36 pt buttons, 11 pt corners; Scan Now is mint on dark mint, Pause red on dark red (yellow when paused), the rest grey |
| Right column | 320 pt: the connection tile, then the inspector tile with Advice, Channels and Details |
| Table rows | 28 pt, hairlines between rows (hidden beside a highlighted row), selection mint at 15 % |

No Liquid Glass and no window translucency. About stays MaclovingKit's `MaclovingAbout`, never restyled; it follows
the system appearance.

## Type

Words use the system font. Readings use its monospaced cut, which has slashed zeros. All sizes scale with the Text
Size setting.

| Size | Roles |
| --- | --- |
| 10 pt, tracked capitals | labels above readings (`Overline`) |
| 11 pt | captions, table headers, axes (monospaced numbers) |
| 12 pt monospaced | numbers in table cells and lists |
| 13 pt | body, tile titles (semibold), controls |
| 15 pt | page titles, secondary readings (monospaced) |
| 30 pt monospaced | the one big number on a tile |

Minus signs are U+2212.

## Colour

Bright colours only mark live data or state.

| Role | Colour |
| --- | --- |
| Text | `#F5F5F7`, `#A4A4AB`, `#8A8A91` (brighter with Increase Contrast) |
| Good, live, main action, selection | mint `#1CF29A` |
| Fair, busy, suggestion | yellow `#FFD60A` |
| Location, permission | orange `#FF9F0A` |
| Poor, crowded, weak security, warning | red `#FF5A50` |
| Signal meters | lime `#C6FF1A`; the connected network's meter is mint |
| Keyboard focus | cyan `#64D2FF` |

Tests check that text colours reach 4.5:1 on tiles and that the twelve network colours reach 3:1. Colour is never the
only cue: names label the chart, weak security has an open lock, loads have counts, the verdict is a word.

## Data displays

- `DotArcGauge`: outer dots are signal (-95 to -40 dBm), inner dots signal above noise (0 to 50 dB), in the verdict's colour.
- `CapsuleMeter`: six segments, lit to the value.
- `LoadMatrix`: a column per 20 MHz channel, dots for overlapping networks, coloured by load; green marks the
  quietest channel, white your own.
- `SignalCapsules`: the latest readings, each spanning from the one before it.
- `ShareBar`: one split bar with a counted legend.
- Channel chart: bright edges over fills that fade to nothing; a glow (two wide faint strokes, no blur) on the
  connected, selected or pointed-at network; hazard stripes over the radar-detection channels; the load strip under
  the plot.
- Signal graph: end dots with a halo. Pointing at it shows a dashed cursor and every line's reading at that moment.
- Warnings in Advice have hazard stripes and a red wash; their button has cut corners.

Offscreen review renders show everything except hover, animation and the system's own menus.
