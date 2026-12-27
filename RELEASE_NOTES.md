# Substack Library: 1.2.0-beta.8 and unreleased compatibility fix

Current documentation for `main` at `0fae3b9`. This update explains existing behavior; it does not change plugin code, release assets or version numbers.

The latest published release is **1.2.0-beta.8**. It supports real cover artwork throughout BookOrbit widgets and lists, including an account/title-scoped private fallback cache when server artwork is unavailable. Existing server artwork takes priority. Personal cover images and manifests are not bundled.

Saving articles to BookOrbit is manual by default; automatic saving requires an explicit opt-in. Local/server cleanup offers scope and confirmation controls and preserves local annotation data according to the documented flow. Cover caching does not restore missing book files.

**Not yet in the beta.8 release asset:** current main includes the BookOrbit 3.13 list-400 fix, sending the A-Z jump-index flag as text. It is documented under Unreleased in CHANGELOG.md. Installing beta.8 does not install that later commit. A source-branch install must be chosen deliberately; this documentation update does not create a new binary release.

Preserve accounts, caches and sidecars when updating. See the README for the exact dashboard, cleanup and artwork configuration.

See [README](README.md) for setup and the existing changelog, where available, for historical changes. Original author credits and licenses remain applicable.
