# MKTHOT Native macOS Workbench

Pure Swift 6 + SwiftUI macOS application (macOS 13+, zero WebKit, zero Electron, zero third-party Swift dependencies).

## Run & Test

```bash
swift test --disable-sandbox
swift run --disable-sandbox MKTHOTApp

# Or build a double-clickable desktop/dist/MKTHOT.app bundle:
./scripts/build-app.sh
```

By default, `MKTHOTApp` reads `../app/content/research-cases/` relative to the repository root and stores your local annotations, topics, and mobile imports in `../app/var/workbench-private/workspace.json` (`0600` permissions, ignored by Git).

You can override paths via environment variables:
- `MKTHOT_REPOSITORY_ROOT`: custom repository root
- `MKTHOT_PRIVATE_DIR`: custom private workspace directory
