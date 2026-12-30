<!-- plugin-news -->
## What’s new in Substack Library 1.2.0-beta.8

BookOrbit widgets and lists now show cover art with a private fallback cache. The title sorting fix remains unreleased.

[Changelog](CHANGELOG.md) · [Release details](RELEASE_NOTES.md) · [Setup and update notes](RELEASE_NOTES.md)
<!-- /plugin-news -->

# Substack Library for KOReader

Read Substack articles, return to the same list, keep an offline library, and save articles to BookOrbit by topic. Designed for touchscreen KOReader, including Android devices such as the Viwoods AiPaper Mini.

This is an independent MIT-licensed fork of **[amanattar/koreader-substack](https://github.com/amanattar/koreader-substack)**, itself based on **[anserina's Substack Reader](https://codeberg.org/anserina/substack.koplugin)**. Their work, original license, and Git history are preserved. See [CREDITS.md](CREDITS.md).

## Read and return

- Open **Tools → Substack Reader** and tap an article.
- Use **Back** to return to the same Substack tab, publication, and list page. The reader's **File browser** button also returns to the list.
- Inside an article, **Tools → Back to Substack list** gives the same return path.
- **Tools → Previous Substack article / Next Substack article** moves through the list you opened. These actions become available after opening an article from a list during the current KOReader session.
- Hold text to highlight or add a note using KOReader's normal controls. Reading position, highlights, and notes stay attached to the same local EPUB when you reopen it.

Only Substack article reader instances get these navigation changes. Normal books keep their existing Back behavior. Closing KOReader, suspending, or reloading does not unexpectedly reopen the list.

## Keep articles offline

Every article you open is saved automatically. Tap the **Library** tab to find it, even after it leaves your Substack inbox. You can also hold a list entry and choose **Save for offline reading** without opening it.

The EPUB and its downloaded images stay at a stable path under `koreader/settings/substack_native/post-ID.epub`. The source and images also remain in the local SQLite database. Reopening uses the existing EPUB instead of downloading or rebuilding it. This preserves the content that KOReader's highlight locations refer to.

- **Inbox**: recent posts from your account.
- **Saved**: bookmarks on Substack; this tab alone does not download every bookmarked post.
- **Following**: publications, with local favourites.
- **Library**: articles downloaded on this device.
- **☰ → Offline mode**: prevents Substack network requests. BookOrbit has its separate upload queue and can still transfer previously queued articles; disconnect Wi-Fi to stop all traffic.
- **Hold an article → Remove local copy**: removes its EPUB, cached source, and images after confirmation; keeps KOReader sidecars.
- **☰ → Clear offline cache**: explicitly removes downloaded articles and cached lists after confirmation. Keep annotations backed up before clearing article copies. Re-downloading edited article content can change highlight locations.

An older `Keep downloads: Off` preference is superseded: this edition always retains opened articles until explicit removal. Existing cached articles and annotation paths are reused. The built-in sample is retained locally but is not included in the account's Library or uploaded to BookOrbit.

## Save to BookOrbit by topic

This feature uses the **existing Kindle Fetch BookOrbit upload queue**. Install and enable [Kindle Fetch](https://github.com/seshakiran/kindlefetch.koplugin), then sign in and choose your destination under **Kindle Fetch → Settings → BookOrbit uploads**. BookOrbit's separate KOReader progress-sync credentials are not upload credentials.

Inside a Substack article, open **Tools → Save to BookOrbit**. You can:

- Save the current article while reading.
- See the suggested topic and choose a different category.
- Check transfer status or retry a failed categorization by choosing Save again.
- Turn **Save automatically on open** on or off. **It defaults to off. This upgrade switches the previous automatic default off once.** New articles stay local until you choose Save to BookOrbit; you can explicitly opt into automatic saving again. The feed's **☰ → BookOrbit** section also controls this setting.

You can assign **Save Substack article to BookOrbit** in KOReader's Gesture manager or QuickMenu. Holding a feed entry also offers **Save to BookOrbit**.

### Remove one article or clear all

Use the same three choices for individual and bulk cleanup:

| Choice | Local EPUB | BookOrbit server copy | KOReader highlights / notes |
| --- | --- | --- | --- |
| Local copies | Removed | Kept | Kept |
| BookOrbit copies | Kept | Permanently deleted | Kept locally |
| Both | Removed | Permanently deleted | Kept locally |

**One article:** hold a Substack feed entry → **Removal options…**. In BookOrbit’s full Substack list, hold an article → **Removal options…** to open the same removal choices. While reading, use **Tools → Save to BookOrbit → Remove this article…**.

**All articles:** Substack **☰ → Clear saved articles…**, or the saved-topic chooser’s **Clear saved articles…**. Choose local, BookOrbit, or both, then review the count and confirm. Bulk cleanup applies to the entire saved library, including when opened from a topic.

Local removal closes an active article through KOReader first, so annotations and reading position flush before its EPUB is unlinked. Re-download the article to read it again. Stable paths and sidecars remain; edited source text can still affect highlight locations.

Server cleanup uses only IDs tracked as Substack imports in the **current Kindle Fetch BookOrbit account/library**. It cancels matching queued imports and clears their upload history, so those IDs cannot silently reappear through queue deduplication. Deleted articles are blocked from automatic re-upload; you may explicitly save them again after removal completes. Other books, other account/library histories, and empty topic collections are retained. If an ID is also tracked by another importer, cleanup asks you to review it in BookOrbit.

Confirmed server removals wait for Wi-Fi and resume after a restart. **BookOrbit → Cleanup status** reports pending, failed, removed and unconfirmed entries; **Retry BookOrbit cleanup** retries failures. The native upload/session worker is paused during each deletion batch. A transfer already in progress must finish before cleanup starts. An earlier ambiguous upload with no confirmed server ID requires manual review in BookOrbit; it is reported rather than counted as deleted. The account needs BookOrbit’s delete-books permission.

Installing this update does not clear any articles by itself. Open a cleanup action and confirm the scope you want.

### Compact BookOrbit shortcuts

With BookOrbit's widget dashboard enabled, a small **Substack icon** in its header opens **Substack Saved Articles**. Continue Reading also has a discreet **Substack icon + link** in its existing bottom margin. Both open All saved articles or a topic, then an article. The original dashboard grid and Continue Reading dimensions are preserved; no article tile or extra grid row is inserted.

The saved list works offline, remembers its topic/page after reading, and opens the existing local EPUB so KOReader keeps its highlights, notes, and progress. Back from a topic's article list returns to the topic chooser.

The dashboard footer gives the arrows separate left/right slots and keeps its page name and dots in a bounded center column. KOReader's inherited menu footer cannot paint or capture taps over this custom dashboard footer. Other menu views retain their native footer behavior.

On this device, exported articles are excluded from the BookOrbit **Recently Added** shelf and the ordinary Recently Added book list. Explicit search, article collections, and On device remain available. The adapter filters cached/offline recent shelves too; fresh server queries refill the filtered pages rather than leaving empty slots. It leaves other dashboard shelves and book data alone.

**Also reading** and **Discover** have compact **Books / Substack** tabs in their existing headers. **Books** is selected by default and excludes tracked Substack exports. **All ›** opens the matching full list, which retains both tabs in the existing toolbar. The main **All books** and **In progress** lists have these tabs too. The filter icon opens BookOrbit’s original sort, status and library choices; List/Grid stays available.

**Also reading stays filled after article reads.** BookOrbit’s hero preview contains only five recently read items. The Books tab fetches its own filtered reading pool during Home’s background refresh, so several Substack reads cannot push your books out of that preview. The most-recent item remains in the hero. The separate pool is cached for offline use; a failed refresh retains the previous dashboard. After upgrading from beta.4, allow one successful online Home refresh to populate the new cache.

The **Substack** tab lists local saved articles, including articles awaiting upload. It pages locally without Wi-Fi and opens the original EPUB through Substack’s saved-list reader flow. Back returns to saved articles; the Topics control opens category choices. Recognized Substack articles in Continue Reading use a Substack cover mark, independent of fetched covers. Tabs and saved lists remain available offline. KOReader’s inherited footer is suppressed in BookOrbit’s custom Home, list and detail views to prevent duplicate controls over the arrows.

The feature is installed by Substack at runtime against BookOrbit 2.x's dashboard interfaces. It adds compact controls without rewriting your saved layout or changing BookOrbit's plugin files. Disabling Substack and restarting removes the adapter. This is a **KOReader/Viwoods dashboard feature**: it does not change the BookOrbit website's global home widgets or create/move a server filesystem library.

Confirmed uploads are organized into private **Substack Saved Articles** and **Substack Saved Articles · Topic** collections. Existing private `Substack`/`Substack · Topic` collections are renamed as articles are reorganized, retaining their IDs and contents. Local articles appear in the saved list even while uploads are pending:


```text
BookOrbit Substack icon / Continue Reading → Substack Saved Articles
├── All saved articles
├── Technology
├── Business & Finance
├── Science
└── …                           Topics containing saved articles
```

Topics use a small **local English keyword classifier** over the title, subtitle, publication, and article text. There is no AI service or external classification request. Unknown topics use **General**. Override a category when the suggestion is wrong. Moving a category updates collection membership without uploading the article again. Newly created EPUBs also contain Substack and topic subject metadata.

Uploads are durable and deduplicated by Kindle Fetch. Saving an already-sent article does not intentionally create another upload. Offline requests remain queued. Interrupted or ambiguous uploads are held for review in Kindle Fetch; the Substack bridge never blindly retries them. Categorization is separate: a category error keeps the confirmed BookOrbit book ID and retries only collection operations.

This sends the saved article EPUB and its embedded images to your configured BookOrbit library. The Substack cookie is never sent to BookOrbit. Highlights and notes remain in KOReader's metadata; this feature does **not** upload annotations or establish cross-device highlight synchronization. Article cards in this adapter reopen the original Substack EPUB. Opening a separately downloaded BookOrbit copy elsewhere is not guaranteed to reuse the Substack sidecar.

## Install or upgrade

1. Fully exit KOReader. Back up the existing `plugins/substack.koplugin` folder privately.
2. Download the install ZIP from this repository's Releases and extract it.
3. Replace `koreader/plugins/substack.koplugin` with the extracted folder. Verify `koreader/plugins/substack.koplugin/main.lua` exists, with no doubled folder name.
4. Keep `koreader/settings` in place: it contains your session, downloads, and annotations.
5. Restart KOReader and open **Tools → Substack Reader**. Use **☰ → Open sample article** to test reading and returning without an account.

On Viwoods Android, use USB **File Transfer / MTP** with the device awake. Its restricted ADB connection may not support normal shell or file-copy commands. KOReader's data directory can differ on other Android installations.

To roll back, exit KOReader and restore your old plugin folder. Back up the settings and article library first: older versions delete generated EPUBs when opening the feed or closing an article.

## Connect your account

The session-file convention is unchanged from both upstream projects.

1. Sign in to [substack.com](https://substack.com/) in your own browser.
2. In developer tools, open **Application → Storage → Cookies → https://substack.com** and copy the Value of **`substack.sid`**.
3. Save only that value, on one line, to `koreader/settings/substack_cookie.txt` while KOReader is closed.
4. Reopen the feed with Wi-Fi enabled and tap refresh.

The value grants access to your account. Keep it out of chat, repositories, logs, and shared backups. This plugin has no password form. Read [local data and privacy](docs/PRIVACY.md).

## Compatibility and validation

Version **1.2.0-beta.3** is based on amanattar's **v1.1.0-beta.3**. Automated checks run the Lua 5.1 plugin against simulated KOReader UI/device APIs, real SQLite, real temporary files, and real ZIP/XML inspection. They cover deferred article/list navigation, Android-style Back, the file-browser return path, previous/next, persisted list state, offline reuse, sidecar flush order, topic inference, and BookOrbit queue/collection behavior.

Dashboard integration was checked against the actual BookOrbit 2.0.0 source read from the originating Viwoods, including tabs, local article paging and unchanged grid positions in all layout column counts, presets, and orientations. Compact controls and the separated footer pass 140 geometry cases plus fit checks through the installed BoardUI stack builders across narrow/wide screens and density scales. The modern server path uses the advertised `catalogBooksQuery` exclusion API. Older servers use bounded local filtering and repagination; catalogs over 10,000 matching entries require a server update. A server/network error is not replaced with an unfiltered page.

BookOrbit collection requests were checked against its upstream controller and the reading stack's pinned revision `c0759ea1bf6bd591f40ee0f82e7f109e480ef264`. Tests use a simulated BookOrbit server and fictional articles. They do not replace a live device reading/highlight check or a live BookOrbit upload. Category recognition is heuristic, not guaranteed. Substack's unofficial endpoints can change.

See [testing and building](CONTRIBUTING.md), [release notes](CHANGELOG.md), and [credits](CREDITS.md).

### Book covers in BookOrbit

The BookOrbit adapter queues covers for its separate reading pool as well as ordinary dashboard shelves. Available artwork is shown in widgets, Discover, and catalog list/grid views. Books without server artwork get a compact, readable title cover in all those views; this is a local display fallback, not recovered publisher artwork. Substack articles use the Substack icon. No book file, highlight, note, layout, or server cover is rewritten by this adapter.

### Verified artwork cache

Version 1.2.0-beta.8 can use a private, manually matched cover cache when server artwork is unavailable, including old catalog records with missing source files. Native server covers take priority. Cache entries must match the BookOrbit server/account and exact book title; only fixed filenames inside `cache/bookorbit/matched-covers/` are accepted. The private manifest is `settings/bookorbit_matched_covers.json` (version 1, account `scope`, and `records` keyed by book ID with `title` and `filename`). Cover assets and personal manifests are not included in this public repository or releases. This cache supplies artwork only and does not repair incomplete or missing book files.
