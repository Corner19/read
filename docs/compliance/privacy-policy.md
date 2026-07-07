# Privacy Policy Draft

This app is a reading tool and compatibility engine. It does not provide built-in third-party book sources, copyrighted book text, or a public source marketplace.

## Data Processed

- User-imported book sources, TTS engines, replace rules, subscriptions, WebDAV settings, reader settings, and local book metadata.
- Reading progress, bookshelf groups, cache metadata, and diagnostic traces generated inside the app.
- Cookies or login state only when the user manually signs in to a source they control or are allowed to use.

## Data Storage

- Compatibility assets are stored locally in SQLite/GRDB.
- Raw imported JSON is preserved for Android/iOS round-trip compatibility.
- Share extension payloads are temporarily stored in the local app group only long enough for the main app to prepare an import preview.
- WebDAV synchronization uses user-provided endpoints and credentials. The core package provides a Keychain-backed credential store abstraction for iOS/macOS app integration.

## Data Sharing

- No bundled server receives reading content or imported source rules by default.
- User-configured WebDAV endpoints receive only data the user explicitly backs up or syncs.
- Diagnostic traces must redact Cookie, Set-Cookie, Authorization, token, and API key headers.

## User Control

- Users can import, export, delete, and back up their compatibility assets.
- Users are responsible for only importing sources and local files they have the legal right to use.
