---
title: "Shipping a Flutter Windows Companion via GitHub Releases (ZIP + MSIX) and WinGet Schema 1.28.0"
tags: flutter,windows,winget,github
published: false
---

When building a cross-platform Flutter utility (`Jibun Windows Companion`), the fastest way to stall Windows adoption is asking everyday users to run `flutter build windows` or install SDK toolchains locally. They expect a predictable installer archive, clear integrity hashes, and standard package manager metadata.

With **`v1.0.6.1` (`windows-companion-1.0.6.1`)**, we shipped version-pinned Windows distribution artifacts directly via GitHub Releases alongside a clean WinGet manifest targeting Schema `1.28.0`.

Release artifacts and download links are live on GitHub:
https://github.com/kanta13jp1/my_web_app/releases/tag/windows-companion-1.0.6.1

## Version-Pinned URLs and Package Verification

Rolling tags such as `-latest` are convenient for humans browsing a release page, yet automated package managers require immutable release URLs so every manifest hash remains reproducible over time:

- **Immutable Release Tag**: Publishing `windows-companion-1.0.6.1` gives WinGet a permanent archive URL (`jibun-windows-companion.zip` at `42,105,283 bytes`, verified SHA-256 checksum, plus `.msix` and `.cer` test-signing artifacts).
- **Declared Runtime Dependencies**: Rather than assuming target machines already carry native C++ runtimes, the manifest explicitly declares `Microsoft.VCRedist.2015+.x64` under Schema `1.28.0` and passes local `winget validate`.
- **Three-Step User Onboarding**: Instead of handing users a raw `.msix` bundle without context, our step-by-step companion guide walks through verifying the ZIP contents, trusting the certificate in a scoped user store when testing MSIX, and launching offline storage safely.

## Keeping Web Parity Without Blocking Offline Desktop Use

Desktop users often organize cleanup lists, budgets, and reading notes on trains or planes without waiting for cloud round-trips. Keeping local SQLite/JSON persistence intact on Windows while optionally syncing back to web workflows keeps the companion responsive and self-contained.

Right now, the WinGet community PR (`microsoft/winget-pkgs#494847`) is prepared cleanly while direct downloads from the immutable `v1.0.6.1` release tag serve early testers immediately.

For indie Windows apps built with Flutter or Electron, which distribution format do your users prefer in practice—portable ZIP, MSIX, Inno Setup EXE, or `winget install`?
