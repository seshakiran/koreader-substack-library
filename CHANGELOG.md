# Changelog

<!-- plugin-release-ec5fba160b7ebf0c4df1 -->
## Substack Library 1.2.0-beta.8

BookOrbit widgets and lists now show cover art with a private fallback cache. The title sorting fix remains unreleased.

[Release details](RELEASE_NOTES.md)
<!-- /plugin-release-ec5fba160b7ebf0c4df1 -->

# Release notes

## Unreleased

- Fix "400" errors on All Books and other title-sorted lists with BookOrbit 3.13: send the A–Z jump-index flag as text, which the server accepts, instead of a number.

## v1.2.0-beta.8 — Verified real artwork offline

- Use privately supplied, matched real cover images when server thumbnails are unavailable, throughout widgets, Discover and list/grid views.
- Keep native server covers first, isolate cached artwork by account and exact title, and reject paths outside the fixed local cover folder.
- Preserve Substack logos, title fallbacks, reading data and dashboard layout. Personal cover assets and manifests remain outside public releases.

## v1.2.0-beta.7 — Covers throughout BookOrbit

- Queue covers for the separate Also reading pool and Finished this year widgets.
- Use an adaptive title cover in dashboard widgets and catalog rows/grids when artwork is absent or unavailable; preserve real artwork.
- Draw the Substack logo directly for article list/grid covers instead of decoding a placeholder filename.
- Preserve book files, annotations, metadata and the existing dashboard layout.

## v1.2.0-beta.6 — Manual server saving and scoped article cleanup

- Make BookOrbit saving manual by default and migrate the earlier automatic preference off once; retain an explicit opt-in toggle.
- Add one-article and Clear All flows for local copies, BookOrbit copies, or both, with confirmation counts.
- Preserve local highlights and notes; close and flush an open reader before removing its EPUB.
- Cancel pending Substack uploads before local removal. Scope server deletion to tracked IDs in the current account/library, preserve other imports and block shared-ID deletion.
- Persist removal intent, retry interrupted/failed requests, handle no-content success and verified already-absent items, and suppress automatic re-upload after deletion.
- Pause the upload/session queue during deletion batches and recheck shared references between batches. Report ambiguous uploads without server IDs for review.
- Add removal status/retry controls and tests for local/server/both cleanup, queue/storage failures, account isolation, worker coordination, retries and annotation flush order.

## v1.2.0-beta.5 — Keep Also reading filled with books

- Fix Books in Also reading becoming empty after several Substack reads: the server’s five-item mixed preview was being filtered without refilling displaced books.
- Fetch a separate reading-book pool during the existing background Home refresh, excluding tracked articles before pagination. Cache it with the dashboard for offline use.
- Keep the actual most-recent item in the Continue Reading hero and avoid duplicating a book hero in Also reading.
- Preserve the last cached dashboard if the separate book fetch fails; keep exact filtered totals and the existing older-server pagination fallback.
- Add regressions for an all-article preview, displaced older books, offline serialization, cache retention, destination isolation, hero deduplication and native API/data hook wiring.

## v1.2.0-beta.4 — Substack identity and separate reading tabs

- Use a small Substack mark in the Home shortcut and Continue Reading link, and a persistent branded cover for recognized articles.
- Add compact Books/Substack tabs to Also Reading, Discover, All books and In Progress. Books is the default; Substack opens the local saved library, including pending uploads, with native paging and offline access.
- Keep tabs inside existing section headings and list toolbars. Preserve the dashboard grid, list capacity and native List/Grid control; the filter button still opens sort, status and library choices.
- Open article cards through the original saved-article navigation so Back, next/previous, stable EPUB paths and highlights continue to work.
- Exclude tracked articles from Books lists with complete server pagination or bounded legacy repagination. Keep Recent filtering.
- Suppress inherited KOReader footer paint/input over list and detail views as well as Home, resolving the In Progress overlap.
- Test tab switching, local paging/search, cover identity, article dispatch, API parameter isolation, offline controls and geometry using the installed BookOrbit 2.0.0 UI.

## v1.2.0-beta.3 — Compact Substack shortcuts and footer separation

- Remove the full-width saved-articles tile and keep the original dashboard grid, tile positions, and sizes. Clean up the old tile if a custom layout retained it.
- Add a small bookmark button in the existing header and a discreet Substack link inside Continue Reading’s existing bottom margin.
- Give footer arrows separate side columns, with the page label and dots bounded in the center.
- Prevent KOReader’s inherited menu footer from painting or intercepting taps over the custom dashboard; delegate normally in other views.
- Add 140 geometry cases and fit audits using the originating Viwoods BookOrbit UI code, plus checks that every original grid position remains unchanged.

## v1.2.0-beta.2 — BookOrbit saved article home

- Add a Substack Saved Articles tile to BookOrbit 2.x Home through a runtime adapter, preserving custom layout settings and installed BookOrbit files.
- Open topics and saved lists offline, restore the selected topic after reading, and reuse the original EPUB and annotation paths.
- Exclude tracked Substack exports from the device’s Recently Added shelf/list, including cached shelves. Use server-side exclusions or bounded legacy repagination for complete pages and totals.
- Rename existing private Substack collections to Substack Saved Articles while retaining collection IDs and memberships.
- Add dashboard, pagination, migration, topic navigation, and annotation-preservation tests, including compatibility checks against the originating Viwoods BookOrbit 2.0.0 layout.

Scope: this adapter changes the KOReader BookOrbit interface on the device. It does not modify the BookOrbit website or move server-library files.

## v1.2.0-beta.1 — Substack Library fork

- Return Android Back, the file-browser button, and a Tools action to the same Substack list after KOReader closes and saves the article.
- Add previous/next article actions for the current reading list.
- Keep stable local EPUBs, sources, and images. Preserve sidecars and reuse existing EPUBs rather than rebuilding them.
- Add a Library tab and hold actions for offline saving. Restore the last list, publication, and page.
- Add a BookOrbit section, reading action, and gesture action. Reuse Kindle Fetch's upload queue and organize confirmed uploads into private Substack/topic collections.
- Add local category inference, manual overrides, and categorization retry without re-upload. Automatic saving on open can be disabled.
- Add deferred navigation, offline retention, sidecar ordering, topic, queue, and private collection regression scenarios.
- Preserve attribution to amanattar and anserina, original MIT notices, and upstream Git history.

Validation uses Lua 5.1 simulations with real SQLite, ZIP/XML, and file checks. Physical-device reading/highlight behavior and live BookOrbit export still require verification.

## v1.1.0-beta.3

- Fixed the ☰ menu opening behind the feed and appearing only after leaving Substack.
- Fixed the Post limit dialog opening behind the feed.
- Added tests that tap the menu in portrait and landscape and check that dialogs appear above the feed and close cleanly.
- Reading statistics remain excluded by default. This update requires no changes to your account or downloads.

## v1.1.0-beta.2

- Substack posts, downloads and the sample article now skip KOReader’s built-in reading statistics by default, including book counts, reading time and pages.
- Choose **Substack Reader → ☰ → Exclude from statistics → Off** to include posts from the next open, subject to KOReader’s own setting.
- Previously recorded statistics, other books, highlights and reading progress are unaffected.
- Tested the tracking behavior with the stock KOReader v2026.07.2 statistics plugin, simulated reading sessions and an isolated SQLite database. Physical device verification is still pending.

## v1.1.0-beta.1

First standalone beta of this fork. Based on [anserina’s v1.0.3](https://codeberg.org/anserina/substack.koplugin/commit/3263b4133b4bc6aa6d86bd4f17d1b3f104b965de).

- Read posts in KOReader’s EPUB reader with normal reading controls, highlights, dictionary and a table of contents built from headings.
- Browse Inbox, Saved and Following with touch navigation, local stars and cached indicators. Try the included offline sample.
- Reopen older posts from Downloads. Hold to remove one. Turn off future downloads or images independently.
- Remove temporary books after closing and clean up abandoned files on the next feed launch.
- Limit network destinations and response sizes. Keep session data out of image requests and new settings.
- Retain the existing plugin folder, session-file location, shortcut identifier and compatible cache tables. Replace the old folder when upgrading.

### Known limitations

The service uses unofficial endpoints. Live account access needs testing on a physical reader. A membership may return a preview or no article. No support for interactive embeds, audio, video, posting, commenting or changing server bookmarks. Downloads are snapshots. Re-fetch edited posts manually.

Network operations are synchronous. Images can slow down large posts. The beta allows up to 12 image attempts per article, 2 MiB per image and 6 MiB of images in total. API responses are limited to 6 MiB each. The post limit controls list length, not total disk usage. Text-only reading and clearing the cache can help on small devices.
