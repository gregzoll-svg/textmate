# Changelog

All notable changes to this TextMate fork are documented here.

## 3.10.2

### Settings and appearance

- Reworked Settings to follow current macOS behavior and visual conventions.
- Added a dedicated Appearance pane with theme previews and descriptions.
- Added Automatic, Light, and Dark appearance choices; Automatic lists every theme alphabetically.
- Added theme installation and an explicit, centered **Apply** button.
- Added a dedicated Bundles pane with alphabetical browsing, descriptions, installation status, and persistent selections.
- Added bundle installation and editing directly from Settings.
- Removed the obsolete Software Update pane and abandoned self-update workflow.
- Modernized Settings icons, menu colors, selection behavior, spacing, and accessibility contrast.

### Bundle Editor

- Moved bundle management out of the main menu and into Settings while retaining full bundle editing.
- Reorganized the Bundle Editor into a three-column browser and right-side editing workspace.
- Positioned bundle metadata above the editor while keeping all three navigation levels visible.
- Automatically sizes the browser columns so navigating deeper never pushes the first column offscreen.
- Added consistent property-panel and editor trailing padding.
- Added a compact 1000 × 680 point default window with standard macOS window controls and a 940 × 520 point minimum.
- Preserved user-resized window and split positions.

### Bundles and themes

- Added and repaired the COBOL bundle using the FnCtrlOption TextMate grammar.
- Added stable bundle-item metadata and validated all COBOL grammar expressions.
- Alphabetized theme and bundle lists.
- Ensured installed bundle selections remain persistent.

### Modernization and maintenance

- Updated application and bundle versions to 3.10.2.
- Upgraded every application XIB to current Interface Builder metadata.
- Removed legacy fixed-frame layout markers from application XIBs.
- Replaced deprecated `std::iterator` inheritance with explicit iterator traits.
- Replaced deprecated `vfork` and insecure `mktemp` usage.
- Replaced C++ variable-length arrays with standard containers.
- Replaced obsolete Launch Services URL-opening code.
- Removed the deprecated CrashReporter linker marker.
- Fixed legacy null-construction diagnostics.

### Build verification

- Builds and signs successfully with the project’s `ninja TextMate` target.
- Remaining deployment-target linker notices originate from the locally installed Cap’n Proto libraries rather than TextMate source.
