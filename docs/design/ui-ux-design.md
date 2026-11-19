# Pomelo UI/UX Design

> - Document type: UI/UX design
> - Document status: Draft
> - Version: 0.1
> - Updated: 2026-11-19
> - Scope: Global UI/UX principles for the macOS application

## Design principles

Pomelo is a lightweight, low-friction thought-capture tool designed to integrate naturally into the user's workflow.

- **Keyboard-first, voice-native:** Prioritize keyboard-driven interaction while treating voice as a first-class input method. Text and voice share one capture interface.
- **Minimal interruption:** Capture should feel immediate and require minimal context switching.
- **Content-first:** User input takes priority over controls, decoration, and secondary information.
- **Progressive disclosure:** Keep the primary interface minimal; surface advanced options only when needed.
- **Native by default:** Follow macOS conventions and prefer native components and behaviors.

## Visual language

- **Typography:** Follow the type guidance in [Brand design](brand-design.md); use native macOS typography where system controls call for it.
- **Color:** Use the brand palette for identity and branded surfaces. Keep the daily Quick Capture bubble neutral and lightweight, using system semantic colors where appropriate.
- **Layout:** Favor clarity, consistent spacing, and restrained visual density.
- **Appearance:** Support Light and Dark Mode.

Detailed component styles, measurements, and design tokens will be established as features are implemented.

## Liquid Glass

Pomelo adopts Apple's Liquid Glass design language where appropriate.

- Prefer native SwiftUI / AppKit materials and components.
- Use glass primarily for suitable interactive surfaces and controls, rather than indiscriminately applying transparency.
- Prioritize content readability and contrast over visual effects.
- Respect system appearance and accessibility settings.
- Provide compatible alternatives for macOS versions that do not support newer Liquid Glass APIs.

Specific material treatments will be validated during UI implementation.

## Interaction and motion

- Support efficient keyboard navigation and predictable focus behavior.
- Keep text and voice input within the same capture workflow.
- Provide clear feedback for input, processing, success, and failure.
- Use subtle, purposeful transitions rather than decorative animations.
- Respect system Reduce Motion preferences.

## Accessibility

Core interfaces should support keyboard accessibility, VoiceOver, readable contrast, and relevant macOS accessibility preferences.

Accessibility should be considered during implementation and verified through feature-level testing.

## Design references

- [Apple Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/)
- [Apple — Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)
- [Apple — Designing for macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos)

## Document boundaries

This document defines global UI/UX principles.

- **Brand identity:** [Brand design](brand-design.md)
- **Feature-specific interactions and layouts:** `../features/<feature>/product-design.md`
- **Implementation details:** The corresponding `../features/<feature>/development-design.md`

Update this document when a design decision becomes a reusable convention across the product.
