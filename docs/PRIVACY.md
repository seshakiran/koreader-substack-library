# Local data and privacy

The plugin reads `substack_cookie.txt` from KOReader's settings directory. This plain-text session value may grant access to your Substack account. Never commit it, send it in chat, or share a device backup containing it.

Substack requests use the inherited HTTPS client and its destination checks. Image requests do not carry the session cookie. No analytics or maintainer account server is used.

## Data retained on your reader

Paths below are relative to KOReader's settings directory.

| Path | Purpose |
| --- | --- |
| `substack_cookie.txt` | Your Substack session, read when opening the feed. |
| `substack_settings.json` | Preferences, favourites, last list/publication/page, automatic BookOrbit saving. |
| `substack_*_cache.json`, `substack_pub_posts_cache/` | Selected list metadata for offline browsing. |
| `substack_cache.sqlite3` | Saved article text, metadata, and images. SQLite may create journal files. |
| `substack_native/post-*.epub` | Persistent article EPUBs; keep the same paths to preserve reading state and highlight targets. |
| `substack_native/*.sdr/` | Possible KOReader annotations and reading positions, depending on your metadata settings. |
| `substack_bookorbit.json` | BookOrbit destination/account binding, article path, topic, upload book ID, and categorization status. Contains no login token or Substack session. |
| `kindlefetch_bookorbit.json` | Managed by Kindle Fetch, not this plugin: its BookOrbit native session and durable upload queue. Treat as sensitive. |

Normal article close/reload and feed cleanup no longer delete completed EPUBs. The cleanup sweep removes only incomplete `.epub.part` writes. Individual removal and clearing the offline cache remove article files after confirmation but leave KOReader annotations in place. An edited article downloaded later may change highlight locations.

KOReader can store reading metadata elsewhere, depending on its configured metadata location. Preserve that metadata with your articles. Local deletion is not secure erasure.

## Optional BookOrbit transfer

When Kindle Fetch has a configured BookOrbit upload account/library, automatic saving on article open defaults to on. Disable it in **Substack Reader → ☰ → BookOrbit**. Manual saving is available inside articles, via list actions, and as a gesture action.

The existing Kindle Fetch uploader sends the saved EPUB and embedded images to your configured BookOrbit server. The bridge creates private Substack Saved Articles and topic collections and adds the confirmed uploaded book to them. It never sends Substack session cookies to BookOrbit or to a classifier. It does not reuse public/shared collections for private articles.

Category inference uses local keyword rules. There is no remote AI service. Choosing another topic changes collection membership; it does not intentionally re-upload the file. The bridge stores no BookOrbit password or token and leaves native session renewal to Kindle Fetch.

Substack's **Offline mode** blocks Substack requests only. Kindle Fetch's already queued BookOrbit transfers have their own network lifecycle. Disable Wi-Fi to stop all transfers.

Highlights/notes remain in KOReader metadata. EPUB export does not synchronize annotations with BookOrbit or other devices.

## BookOrbit dashboard adapter

The optional adapter reads local saved-article metadata to display compact header/Continue Reading shortcuts and topics. It reads the existing BookOrbit export association IDs to suppress those articles in the device’s Recently Added views. Newer servers receive these IDs in an authenticated exclusion query; older servers return regular catalog pages for local filtering. No Substack cookie or annotation content is included in this query.

The saved list opens the original local EPUB paths; it does not move or regenerate article files or sidecars. Local saved lists remain usable without a network connection. The adapter changes no server library locations and no BookOrbit website preferences. Existing private collection names are migrated through BookOrbit’s API.

## Sign out or hand over the device

1. Disable automatic BookOrbit saving and review pending jobs in Kindle Fetch before removing files they reference.
2. Back up your EPUBs and annotations privately. Clear local Substack downloads if desired.
3. Exit KOReader and remove `substack_cookie.txt` to sign out locally. Check legacy settings and backups too.
4. Review BookOrbit's uploaded copies/collections separately; local cleanup does not remove server copies.
5. If a session was exposed, revoke it through the relevant service. Removing a local file does not revoke a remote session.
