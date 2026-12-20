# Credits

**Substack Library for KOReader** is maintained in this fork by [seshakiran](https://github.com/seshakiran).

This edition starts from **[amanattar/koreader-substack](https://github.com/amanattar/koreader-substack)**, version **v1.1.0-beta.3**, commit `a34fcde807be91caf15a20fc65cb5796c11184cf`. Thank you to **[amanattar](https://github.com/amanattar)** for the native EPUB reader, feed UI, storage, tests, and release tooling. Its Git history and MIT license are retained.

This fork adds persistent article EPUBs, automatic return to the list, per-article Back handling, previous/next navigation, a local Library tab, and optional BookOrbit export into private topic collections. The BookOrbit bridge uses the installed [Kindle Fetch](https://github.com/seshakiran/kindlefetch.koplugin) native upload queue rather than bundling its credentials or client implementation. Local topic rules, the bridge, and the runtime BookOrbit saved-article dashboard adapter are original changes in this fork. The adapter calls the installed BookOrbit interfaces; it does not bundle or replace BookOrbit’s implementation.

The earlier fork's attribution follows, preserved to identify **anserina**, the original plugin author, and the other projects involved.

**Substack Native is a fork of [Substack Reader for KOReader](https://codeberg.org/anserina/substack.koplugin) by [anserina](https://codeberg.org/anserina).**

The starting point is [version 1.0.3, 6 January 2026](https://codeberg.org/anserina/substack.koplugin/commit/3263b4133b4bc6aa6d86bd4f17d1b3f104b965de). All 13 files in the starting installation matched the corresponding files in that Codeberg revision byte for byte.

## What came from upstream

- The original plugin, its Substack API approach, session-file convention, settings, storage schema, subscription favourites and dispatcher action.
- The upstream README acknowledges Gemini via Antigravity and points to [NHagar’s substack_api](https://github.com/NHagar/substack_api). These are acknowledgements from the original project.

## What this edition changes

amanattar’s fork replaced the custom article viewer with temporary EPUBs in KOReader’s normal book reader. It adds a touchscreen feed, a local Downloads view, optional retention, individual removal, a sample article, network safeguards, tests and packaging. The plugin retains the upstream identifier `substack` for upgrades.

[KOReader](https://github.com/koreader/koreader) provides the application, fonts, icons, widgets, SQLite interface, networking libraries and archive writer at runtime. [ZenOS](https://github.com/xZenLabs/zen-os) inspired the earlier feed design. This distribution contains no ZenOS modules or artwork. Both projects retain their own licenses.

## Licensing

The upstream [LICENSE.txt](LICENSE.txt) is preserved verbatim, including the unfilled copyright line. The attribution above identifies the upstream author without guessing a legal name or filling in that line on their behalf. Changes in this fork are offered under the same MIT terms. Keep the copyright and permission notice with copies or substantial portions of the software. Please also retain these credits.

The license is for the plugin. Articles, photographs, subscription material and third-party trademarks remain with their respective rights holders.
