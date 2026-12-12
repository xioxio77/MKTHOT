# Security & Privacy Policy

MKTHOT is designed from the ground up as a **local-first, zero-telemetry** research workbench.

## Built-In Security & Privacy Guarantees

1. **Zero Telemetry & Zero Forced Cloud**: Neither `MKTHOTApp` (`desktop/`) nor the static Web reader (`site/`) sends analytics, crash reports, or private notes to any server.
2. **Strict Private Storage Isolation**:
   - All Mac annotations, topics, brainstorms, and mobile imports stay in `app/var/workbench-private/workspace.json` (gitignored, enforced by `app/scripts/repository-policy.mjs`).
   - File persistence (`AtomicJSONStore.swift`) enforces POSIX `0600` permissions, lock files, `fsync`, and atomic replacement.
3. **Copyright & Public Artifact Boundary**:
   - `site/tools/validate-projection.mjs --scan-public-artifacts` scans every generated file in `site/public/` and `site/dist/` (including `.gz` archives) by filename and SHA-256 digest to guarantee that zero `local-study` visuals, local filesystem paths, or internal notes ever leak into public builds.
4. **Symlink & Path-Traversal Defenses**:
   - Both Swift (`CaseRepository`, `DOCXImageReader`, `WorkbenchPaths`) and Node (`v2-validate.mjs`, `project-content.mjs`) reject symbolic links and directory traversal attempts outside permitted roots.

## Reporting a Vulnerability or Rights Concern

- **Security vulnerabilities**: Please open a [Private Security Advisory](https://github.com/xioxio77/MKTHOT/security/advisories/new) on GitHub rather than filing a public issue.
- **Copyright / attribution requests**: If you represent a rights holder and believe any public visual or reference should be adjusted or removed, please open an issue or security advisory with the exact case slug and URL; verified requests are handled promptly.
