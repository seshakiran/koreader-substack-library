# Testing and building

The source project includes the editable `substack.koplugin/` directory, offline checks in `tests/`, and a packaging script in `tools/`. There is no build step on the reader. To install from source, copy only the plugin directory as explained in the [README](README.md).

## Local checks

From the extracted source directory, use a Python 3.12 environment with Lupa’s Lua 5.1 binding.

```sh
python3 -m venv .venv
. .venv/bin/activate
python -m pip install -r tests/requirements.txt
python tests/run.py
python tools/build.py
```

On Windows, use `.venv\Scripts\activate` to activate the environment. The tests run offline after dependencies are installed. They compile the Lua files, drive the feed using simulated taps and swipes, exercise the real plugin request logic with simulated TLS peers and HTTP responses, run the SQL against in-memory SQLite and inspect generated ZIP and XML data. KOReader widgets, fonts, device events and its archive bindings are simulated.

The packaging script uses Python’s standard library. It reads the version from `_meta.lua` and creates an install ZIP, source ZIP and SHA-256 checksums under `dist/`. It packages an explicit list of files. If adding a module, update the list. Build from the source project, never from a live device directory.

For optional checks against an installed BookOrbit snapshot (no settings required):

```sh
SUBSTACK_BOOKORBIT_PLUGIN=/path/to/bookorbit.koplugin python tests/run.py
```

This also exercises the real board store and dense layout with no grid changes across 2/4/6 columns, every preset, and both orientations. It also runs compact-control/arrow-label fit audits through the real BoardUI stack builders. The default test suite uses a simulated API contract for CI.

## Before a release

- Test **Tools → Substack Reader → Open sample article** on a clean KOReader installation with no other third-party plugins.
- Tap **☰** while the feed is open. Check **Post limit → Cancel**, reopen the menu and close it. No dialog should remain after leaving the feed. Repeat in landscape.
- With KOReader statistics enabled, read the sample long enough to exceed your minimum page time. Close it and verify it added no statistics. Check that a regular book still counts. Turn **Exclude from statistics** off and reopen the sample to check opt-in tracking. Restore the default and verify earlier totals remain intact.
- On a device you control, connect a test account. Open a post from each tab, check a heading, highlight text, add a note, use Back to return to the list, open a second article, then reopen the first and check the saved annotations.
- Reopen from Library offline. Check that the EPUB remains at the same path on close, highlights and reading position survive, Back returns to the same list, and a normal book remains unchanged.
- Verify a failed refresh preserves a previously cached list. Check single removal, clearing all downloads and a restart.
- Test optional BookOrbit saving with a configured Kindle Fetch account: automatic/manual save, private root/topic collections, offline enqueue, duplicate save, category override, and interrupted categorization. Do not publish device settings.
- Record the hardware, KOReader version and results in the release notes. Keep any unverified platform marked as such.
- Review the archive contents and preserve the [license](LICENSE.txt) and [upstream credits](CREDITS.md). Attach the installer and checksums to a release. The source project can be hosted on GitHub or Codeberg.

## Reporting issues

Include the device, firmware, KOReader version, plugin version, steps, expected result and actual result. Say whether the offline sample works. Reproduce with fictional data when possible. Do not post session values, settings files, database files, private URLs, article contents or complete crash logs.
