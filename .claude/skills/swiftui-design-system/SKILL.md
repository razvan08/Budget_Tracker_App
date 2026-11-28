---
name: swiftui-design-system
description: Design system-ul aplicației (Liquid Glass + neon, dark-first) — tokens, componente, animații, haptics și reguli de charturi. Folosește-l când creezi sau modifici orice ecran, componentă, widget sau chart.
---

# Design system „Neon Glass”

## Direcție
Dark-first, fundaluri mesh-gradient animate lent (indigo/negru), suprafețe Liquid Glass, accente neon. Senzația dorită: un HUD futurist, dar calm. Mișcarea are sens (confirmă acțiuni, arată relații), nu e decor.

## Tokens (`App/DesignSystem/Tokens.swift`)
| Token | Valoare | Folosire |
|---|---|---|
| `Neon.cyan` | `#00E5FF` | accent principal, buget OK |
| `Neon.magenta` | `#FF3DF5` | accent secundar, highlight |
| `Neon.lime` | `#B6FF3B` | economii, sub buget |
| `Neon.amber` | `#FFB020` | atenție, ≥ 80% din buget |
| `Neon.red` | `#FF3B5C` | depășire |
| `Surface.bg` | mesh indigo `#0B0620` → negru | fundal ecrane |
| `Radius.card` | 28 · `Radius.chip` 14 | colțuri |
| `Spacing` | 4 / 8 / 12 / 16 / 24 / 32 | grilă 4pt |

Fiecare categorie are o culoare din paletă (derivată determinist din id), folosită consecvent în liste, charturi și widget-uri.

## Componente (creează-le în `App/DesignSystem/` și reutilizează-le)
- `NeonBackground`: `MeshGradient` 3×3 animat (6–10 s, `repeatForever`). Static dacă `reduceMotion` e activ.
- `GlassCard`: `.glassEffect(.regular, in: .rect(cornerRadius: Radius.card))`, padding 20. Grupuri de carduri în `GlassEffectContainer`.
- `AmountText`: font rounded, heavy, `monospacedDigit()`, `contentTransition(.numericText(value:))`, formatat prin `MoneyFormatter` (RON: „1.234,56 lei”).
- `BudgetRing`: inel cu gradient unghiular cyan → magenta. Trece pe amber la 80% și pe red la 100%. Animat cu spring la apariție.
- `CategoryChip`, `MerchantAvatar` (inițiale + culoarea categoriei), `EmptyState` (SF Symbol animat cu `.symbolEffect`).

## Animații și haptics
- Spring standard: `.spring(response: 0.4, dampingFraction: 0.75)`. Pentru elemente mici (chips): `.snappy`.
- Navigare listă → detaliu: `matchedTransitionSource` + `.navigationTransition(.zoom(...))`.
- Haptics prin `.sensoryFeedback`:
  - `.success` la salvare;
  - `.warning` la depășire de buget;
  - `.selection` la scrub în chart;
  - `.increase` la tastatura numerică.
- **Obligatoriu:** `@Environment(\.accessibilityReduceMotion)`. Dacă e activ: fără mesh animat, fără zoom, doar fade.

## Charturi (Swift Charts)
- Linie sau arie pentru trend (`.interpolationMethod(.catmullRom)`, gradient sub linie).
- Bare pentru comparații. `SectorMark` cu `innerRadius` pentru distribuție, cu selecție prin `chartAngleSelection`.
- Selecție: `chartXSelection` + `RuleMark` + adnotare glass cu suma. Feedback `.selection`.
- Axe discrete (alb 40%), fără grid dens. Sumele pe axă în format scurt („1,2k”).
- Fiecare chart are `accessibilityLabel` și un `accessibilityChartDescriptor` pentru VoiceOver.
- Tap pe un element → drill-down (categorie → comerciant → produs).

## Text
- Doar prin `String(localized:)` sau literal `Text("…")` (intră automat în `Localizable.xcstrings`), în română.
- Datele se formatează cu `Date.FormatStyle` și locale `ro_RO`.
