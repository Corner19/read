# Schema Audit Seed

This file records the first-pass compatibility fields for synthetic fixtures. It is intentionally conservative: unknown fields must be preserved instead of rejected.

## Book Source Envelope

Known seed fields:

- `bookSourceName`
- `bookSourceUrl`
- `bookSourceGroup`
- `enabled`
- `enabledExplore`
- `header`
- `loginUrl`
- `searchUrl`
- `searchMethod`
- `searchBody`
- `exploreUrl`
- `exploreMethod`
- `exploreBody`
- `bookInfoUrl`
- `bookUrl`
- `detailUrl`
- `bookInfoMethod`
- `bookInfoBody`
- `tocUrl`
- `tocMethod`
- `tocBody`
- `contentUrl`
- `contentMethod`
- `contentBody`
- `charset`
- `encoding`
- phase-specific charset/encoding keys such as `searchCharset`, `tocEncoding`, and `contentEncoding`
- `contentType`
- `content-type`
- `content_type`
- phase-specific content type keys such as `searchContentType`, `tocContentType`, and `contentContentType`
- `ruleSearch`
- `ruleBookInfo`
- `ruleToc`
- `ruleContent`
- `customOrder`

Policy:

- Store the full object as raw JSON.
- Expose known fields as convenience accessors.
- Re-export the raw JSON unchanged unless a caller explicitly edits a field.
- Import single source objects, arrays, UTF-8 BOM-trimmed payloads, Android-style `sourceUrls` subscription collections with an explicit fetcher, and common wrapper fields such as `bookSources`, `sources`, `data`, and `items` through `BookSourceCollection`.
- Convert Android legacy book-source fields such as `ruleSearchUrl`, `ruleFindUrl`, `serialNumber`, `httpUserAgent`, and `ruleSearch*`/`ruleFind*` rule fields into modern `searchUrl`, `exploreUrl`, `customOrder`, `header`, and nested rule objects while preserving the original raw fields.
- Recover complete prefix items from a truncated top-level source array; report invalid/truncated payloads without a complete source prefix as a book-source import format error instead of surfacing the platform decoder message.
- Reject non-source objects without `bookSourceUrl` instead of silently saving invalid sources.
- Render synthetic search, explore, detail, TOC, and content requests from phase URL templates, method/body/header/charset/content-type fields, runtime URLs, `header`/`headers`, and global `charset`/`encoding`/`contentType`.

## Source Request Rendering

Current implemented behavior:

- Render search request URL variables:
  - `{{key}}`
  - `{key}`
  - `{{keyword}}`
  - `{keyword}`
  - `{encodedKey}`
  - `{keyEncoded}`
  - `{encodedKeyword}`
  - `{keywordEncoded}`
  - `{encodedQuery}`
  - `{queryEncoded}`
  - `{encodedText}`
  - `{textEncoded}`
  - `{encodedWord}`
  - `{wordEncoded}`
  - `{urlEncodedKey}`
  - `{urlEncodedKeyword}`
  - `{urlEncodedQuery}`
  - `{urlEncodedText}`
  - `{urlEncodedWord}`
  - `{{page}}`
  - `{page}`
- Render explore request URL variables:
  - `{{explore}}`
  - `{explore}`
  - `{encodedExplore}`
  - `{exploreEncoded}`
  - `{urlEncodedExplore}`
  - `{{page}}`
  - `{page}`
- Render book detail request URL variables:
  - `{{bookUrl}}`
  - `{bookUrl}`
  - `{{bookURL}}`
  - `{bookURL}`
  - `{{url}}`
  - `{url}`
  - `{encodedBookUrl}`
  - `{bookUrlEncoded}`
  - `{urlEncodedBookUrl}`
  - `{encodedURL}`
  - `{urlEncoded}`
  - `{{page}}`
  - `{page}`
- Render TOC request URL variables:
  - `{{bookUrl}}`
  - `{bookUrl}`
  - `{{bookURL}}`
  - `{bookURL}`
  - `{{tocUrl}}`
  - `{tocUrl}`
  - `{{tocURL}}`
  - `{tocURL}`
  - `{{url}}`
  - `{url}`
  - `{encodedBookUrl}`
  - `{bookUrlEncoded}`
  - `{urlEncodedBookUrl}`
  - `{encodedTocUrl}`
  - `{tocUrlEncoded}`
  - `{urlEncodedTocUrl}`
  - `{encodedURL}`
  - `{urlEncoded}`
  - `{{page}}`
  - `{page}`
- Render content request URL variables:
  - `{{chapterUrl}}`
  - `{chapterUrl}`
  - `{{chapterURL}}`
  - `{chapterURL}`
  - `{{contentUrl}}`
  - `{contentUrl}`
  - `{{contentURL}}`
  - `{contentURL}`
  - `{{url}}`
  - `{url}`
  - `{encodedChapterUrl}`
  - `{chapterUrlEncoded}`
  - `{urlEncodedChapterUrl}`
  - `{encodedContentUrl}`
  - `{contentUrlEncoded}`
  - `{urlEncodedContentUrl}`
  - `{encodedURL}`
  - `{urlEncoded}`
  - `{{page}}`
  - `{page}`
- Read method from `searchMethod`, falling back to `method`, then `GET`.
- Read body from `searchBody`, falling back to `body`.
- Read phase methods and bodies from phase-specific keys before falling back to `method` or `body`.
- If a source-level or phase-specific request body field is a JSON object or array, encode it as JSON and then render template variables.
- Read charset from phase-specific charset/encoding keys such as `searchCharset`, `tocEncoding`, and `contentEncoding`, then inline URL options, then global `charset`/`encoding`, defaulting to `utf-8`.
- Read headers from either an object, an array of `Key: Value` strings, an array of `{name|key|header|field,value|val}` objects, or a newline-delimited `Key: Value` string.
- Merge global `header`/`headers` with phase-specific headers such as `searchHeader`/`searchHeaders`, `bookInfoHeader`/`bookInfoHeaders`, `tocHeader`/`tocHeaders`, and `contentHeader`/`contentHeaders`; phase-specific values win.
- Read content type from phase-specific content-type keys such as `searchContentType`, `tocContentType`, and `contentContentType`, then inline URL options, then global `contentType`/`content-type`/`content_type`; when present, render it as `Content-Type` and append the selected charset if no charset is already present.
- Use `RuleContext(page:)` for URL/body/header templates so `page`, `pageNo`, and zero-based `pageIndex` are available consistently.
- Encoded source request variables use query-value safe percent encoding for characters such as `&`, `=`, `+`, `%`, spaces, and non-ASCII text.
- Parse Android-style URL suffix request options such as `url,{'method':'POST','body':'...','headers':{...},'header':[...],'charset':'gbk','contentType':'application/json'}` during request rendering.
- Inline URL options are render-only; the original Android source JSON remains preserved byte-for-byte through round-trip export.

Deferred until network golden expansion:

- Concurrent scheduling and expanded diagnostics.
- Additional Android URL/body shorthand variants not represented by the inline options fixture.

## Source Pipeline And Cookies

Current implemented behavior:

- Execute rendered `SourceRequest` through a mockable `SourceTransport`.
- Execute real HTTP requests through `URLSessionSourceTransport`.
- Build `URLRequest` values with rendered method, headers, and charset-encoded body bytes.
- Use an ephemeral URLSession configuration with no shared cookie jar; compatibility cookies remain owned by `SourceCookieStore`.
- Configure request/resource timeout values through `URLSessionSourceTransportConfiguration`.
- Decode JSON responses into `JSONValue`.
- Normalize response body bytes to UTF-8 before JSON decoding when response charset is not UTF-8.
- Preserve HTML/XML/text source responses as `JSONValue.string` when JSON decoding fails but the response content type or body shape indicates markup/text, allowing CSS/XPath/regex source rules to parse non-JSON pages while malformed JSON-like bodies still report decoding failures.
- Detect response charset from `HTTPURLResponse.textEncodingName`, then `Content-Type` charset, then request fallback charset.
- `SourceRetryPolicy` retries configured transport errors and retryable HTTP statuses such as 408, 425, 429, and 5xx; the default pipeline remains single-attempt unless a retry policy is supplied.
- Retry attempts are recorded as `retryTransport` or `retryHTTPStatus` trace errors without exposing response body text.
- Transport-layer failures are normalized into `SourcePipelineError.transport` and `SourceFailureKind.transport`, allowing pipeline and search coordinator diagnostics to distinguish network/transport failures from HTTP, decoding, rule, empty-content, and unknown failures.
- Reuse the existing search/detail/TOC/content normalizers after transport.
- Build detail, TOC, content, and explore requests from source templates and runtime URLs through `SourceRequestBuilder`.
- Store `Set-Cookie` values by source id.
- Attach stored cookies to later requests for the same source through the `Cookie` header.
- Persist and restore cookie stores through GRDB.
- Keep same-name cookies isolated across different source ids.
- Store cookie state separately from raw Android compatibility asset JSON.
- Persist Android-style book source variables separately from raw book source JSON in app settings, keyed by source id/source URL, and expose them to source rules as `source.getVariable()`.
- Record request, response, parse, and error trace events.
- Trace records body byte counts but not full body text.
- Trace redacts sensitive headers:
  - `Cookie`
  - `Set-Cookie`
  - `Authorization`
  - `Proxy-Authorization`
  - headers containing `token`
  - headers containing `api-key` or `apikey`
- `SourceTraceFormatter` converts trace events to UI-safe rows with stable ids, phase, source id, title, detail, headers, byte counts, and error flags.
- `SourceTraceFormatter.printableRows` preserves full trace storage while hiding Android debug WebSocket intermediate states `10`, `20`, `30`, and `40` for source debug presentation.
- Directory parsing trace mirrors Android `BookChapterList` milestones, including fetching the TOC list, parsing TOC items, empty chapter-list diagnostics, first-readable-chapter fields, word-count detection, and final TOC count.
- `BookSourceCheckRunner` follows Android source-check gating: search/discovery can find a candidate book, search uses a source-specific `ruleSearch.checkKeyWord` when Android would accept it, but detail/TOC/content checks only continue when `checkInfo` is enabled, and content checks only continue when the TOC/category check is enabled. Final trace summaries use the concrete failure message while managed groups keep Android-style labels such as `域名失效`, `搜索失效`, `搜索正文失效`, and `js失效` for script/rule failures; failed/timeout groups are cleared at the start of each apply like Android `removeInvalidGroups()`, while prompt groups such as `搜索链接规则为空` and `发现规则为空` are only removed when the corresponding check path explicitly cleared them. The source-check settings also preserve Android's `wSourceComment` behavior by clearing old `// Error:` comment blocks on success and writing the newest error block on failure when enabled.
- `ReadUI` exposes `SourceTraceViewer` for read-only trace rows.
- App-shell trace storage can append multiple redacted source/search/add-book/open/switch runs with separator rows and stable unique row ids, keeps an Android `AppLog`-style default 100-row in-memory cap, so later operations do not erase the earlier running trace until the cap is reached; the home and search-results trace sheets can clear accumulated rows for a fresh diagnostic session.

Deferred until network/WebView expansion:

- Concurrency limits, additional platform-specific failure taxonomy, and request trace UI.

## WKWebView Login Bridge

Current implemented behavior:

- `WebLoginCookieBridge` converts a source-scoped `SourceCookieStore` entry into `HTTPCookie` values for a login URL.
- `WebLoginCookieBridge` merges cookies collected from WebView back into the source-scoped cookie store.
- Cookie bridge preserves existing source cookies and adds or updates WebView cookies by name.
- `WKCookieBridge` provides async helpers for setting and reading cookies from a `WKWebsiteDataStore`.
- `ReadUI` exposes `WebLoginViewModel` and a minimal `WebLoginView` backed by `WKWebView`.
- The login view injects initial source cookies and merges cookies after navigation finishes.
- `WebLoginCompletionPolicy` can mark a login flow pending, completed, failed, or manually completed from success URL fragments, failure URL fragments, and required cookie names.
- `WebLoginViewModel` evaluates the completion policy after navigation finishes and exposes a manual completion action for captcha or app-specific login flows.
- `WebLoginViewModel` records redacted `SourceTrace` events for the initial login request, navigation-finished cookie count, completion-state parse result, manual completion, and navigation failure diagnostics.
- `WebLoginCoordinator` forwards `WKWebView` finish, navigation failure, and provisional navigation failure events into the view model without logging page bodies or cookie values.
- Smoke tests validate the offline bridge and view model cookie merge with synthetic `.example.invalid` domains.
- Smoke tests validate URL/cookie completion, failure URL detection, navigation-finished state, manual completion, redacted trace rows, and navigation failure diagnostics.

Deferred until WebView interaction expansion:

- Visual QA of the WKWebView login flow.
- Per-source isolated `WKWebsiteDataStore` policy.
- Captcha/manual auth UX beyond the manual-completion core.
- Trace viewer presentation polish for WebView navigation events.

## TTS Engine Config

Known seed fields:

- `id`
- `name`
- `url`
- `ttsUrl`
- `requestUrl`
- `method`
- `requestMethod`
- `httpMethod`
- `headers`
- `header`
- `body`
- `requestBody`
- `bodyTemplate`
- `contentType`
- `content-type`
- `content_type`
- `charset`
- `encoding`
- `voice`
- `voiceName`
- `voiceId`
- `speed`
- `rate`
- `speechRate`
- `ttsSpeechRate`
- `pitch`
- `speechPitch`
- `ttsPitch`
- `volume`
- `speechVolume`
- `ttsVolume`
- `speaker`
- `speakerName`
- `variables`
- `vars`
- `enabled`
- `isEnabled`
- `enable`

Policy:

- Store the full object as raw JSON.
- Render HTTP requests only from explicit fields.
- Parse `headers` and Android `header` as objects, newline-delimited strings, arrays of `Key: Value` strings, or arrays of `{name|key|header|field,value|val}` objects.
- Render variables in both `{{name}}` and `{name}` forms.
- Built-in variables currently covered by synthetic tests:
  - `text`
  - `speakText`
  - `content`
  - `encodedText`
  - `encodedSpeakText`
  - `speakTextEncoded`
  - `encodedContent`
  - `contentEncoded`
  - `urlEncodedText`
  - `urlEncodedSpeakText`
  - `urlEncodedContent`
  - `voice`
  - `speaker`
  - `voiceName`
  - `voiceId`
  - `speakerName`
  - `speed`
  - `rate`
  - `speechRate`
  - `ttsSpeechRate`
  - `pitch`
  - `speechPitch`
  - `ttsPitch`
  - `volume`
  - `speechVolume`
  - `ttsVolume`
- If `body` is a JSON object or array, encode it as JSON and then render template variables.
- `body`, `requestBody`, and `bodyTemplate` are treated as equivalent request body template inputs for rendering only.
- Encoded text variables use query-value safe percent encoding for characters such as `&`, `=`, `+`, `%`, spaces, and non-ASCII text.
- If `contentType` lacks a charset, append the configured `charset`.
- Preserve unknown fields for Android/iOS round-trip compatibility.
- `TtsEngineManagementViewModel` imports single-object or array JSON, exports Android-compatible JSON arrays, searches by name/URL/voice, toggles Android enabled aliases, edits raw-preserving engine drafts, previews overwrite conflicts, deletes rows, and renders/debugs local test requests without sending network traffic.
- `TtsEngineJSONDocument` provides SwiftUI `.json` file import/export integration for Android-compatible online TTS engine configs.

## Speech Playback Queue

Current implemented behavior:

- `SpeechPlaybackQueue` keeps an ordered utterance list, current index, status, character offset, and progress.
- `SystemSpeechConfig` records system voice identifier/language, rate, pitch, and volume, then builds clamped `SpeechUtterance` values for the future AVSpeechSynthesizer adapter.
- Supported state transitions:
  - start at an index
  - pause
  - resume
  - stop
  - next
  - previous
- `SpeechBackgroundAudioPolicy` records the app-level intent to allow background playback and pause on interruption.
- `SpeechSleepTimerPolicy` supports disabled, after seconds, after utterance count, and current-utterance modes.
- `SpeechPlaybackQueue.advanceActionAfterCurrentUtterance` and `completeCurrentUtterance` decide whether to advance, stop, or finish the queue from the timer policy.
- `SpeechNowPlayingPlan` builds text-safe lock-screen metadata from the current queue item, character progress, playback status, voice, and queue position without storing the full utterance text.
- `SpeechRemoteCommandPlan` computes enabled/disabled play, pause, stop, previous, next, seek backward, and seek forward commands for the future MediaPlayer adapter.
- `SpeechNowPlayingPlan.shouldActivateBackgroundAudio` records whether the app shell should activate background audio from queue status and `SpeechBackgroundAudioPolicy`.

Deferred until iOS app shell:

- AVAudioSession activation, interruption handling, actual MediaPlayer now-playing publication, remote command handler wiring, and entitlement/project settings.
- System voice enumeration through AVSpeechSynthesizer.

## Replace/Purify Rule

Known seed fields:

- `id`
- `name`
- `replaceSummary`
- `group`
- `pattern`
- `replacement`
- `isRegex`
- `isEnabled`
- `enabled`
- `scope`
- `scopes`
- `scopeTitle`
- `scopeContent`
- `excludeScope`
- `excludeScopes`
- `timeoutMillisecond`
- `order`
- `sortOrder`
- `serialNumber`
- `replaceRule`
- `replaceWith`
- `replaceTo`
- `regex`
- `isRegexp`
- `caseInsensitive`
- `ignoreCase`
- `isIgnoreCase`
- `regexIgnoreCase`
- `anchorsMatchLines`
- `multiline`
- `isMultiline`
- `regexMultiline`
- `dotMatchesLineSeparators`
- `dotAll`
- `singleLine`
- `regexDotAll`

Policy:

- Disabled rules must not run.
- Enabled rules run by ascending `order`; equal `order`/`sortOrder` values preserve import order for deterministic output.
- Rules with no scope or `all` run for every scope.
- Rules with string scope such as `content` or `title` run only for that scope.
- Rules with array `scope` or `scopes` aliases are preserved and matched.
- Android `scopeTitle` and `scopeContent` are mapped to `title` and `content` scopes when `scope` is absent.
- `excludeScope` and `excludeScopes` prevent a rule from applying to those scopes, accepting either comma-delimited strings or arrays; when both exist their values are merged.
- Regex and plain replacement rules both execute against synthetic fixtures.
- Regex rules can enable case-insensitive, multiline-anchor, and dot-all matching through Android-compatible boolean flag aliases.
- `PurifyOptions` applies replacement rules for a scope and can run simplified/traditional conversion after replacements.
- Chinese conversion uses ICU transforms `Hant-Hans` and `Hans-Hant`, with a small built-in fallback table when the transform is unavailable.
- `ReplaceGoldenRunner` compares synthetic replace fixtures and returns body diffs through `DiffReport`; legacy `text` diff reports remain decodable.
- `ReplaceRule.id` uses raw `id` when present and otherwise falls back to `order:name-or-pattern` for stable GRDB row identity.

Additional parser subset coverage added in the current compatibility core:

- JSONPath extraction now handles array slices such as `$.items[0:2].title` and `$.items[-2:].title`, index/key unions such as `$.items[0,2].title` and `$['meta']['a','b']`, dot-plus-bracket key selectors such as `$.nested['sections'][1].name`, object wildcard expansion through `$.*.field` and `$[*].field` for dynamic-key maps, plus a simple filter subset such as `$.items[?(@.kind=='book')].title`, `$.items[?(@['kind']!='comic')].title`, `$.items[?(@.rank>=2)].title`, and truthy field checks such as `$.items[?(@.enabled)].title`.
- CSS selector extraction now handles simple descendant/child chains such as `div.card a.detail@href` and `div.card > span.title`, while preserving the existing `@text`, `@html`, `@outerHtml`, and attribute-output suffix behavior.
- CSS selector extraction now accepts multiple class predicates on the same simple selector, such as `article.title.featured`.
- CSS selector extraction now supports simple position filters `:first`, `:last`, and `:eq(n)` on matched synthetic elements, including chained selector scopes such as `ul#rank li:last a@href`.
- CSS selector extraction now supports simple text filters through `:contains(...)`, including attribute output cases such as `a:contains('Rank Three')@href`.
- CSS selector extraction now supports simple `:not(...)` exclusion filters for tag, class, id, and attribute predicates, including attribute output cases such as `a.detail:not(.featured)@href`.
- XPath extraction now handles generic exact and `contains(...)` attribute predicates, such as `//section[@data-kind='summary']` and `//a[contains(@data-role,'prim')]/@href`, while preserving HTML output modes.
- XPath extraction now handles text predicates such as `//li[contains(text(),'Rank Two')]` and filtered attribute output such as `//a[contains(text(),'Rank Three')]/@href`.
- XPath extraction now handles simple `starts-with(@attr, ...)` predicates, `normalize-space(//path)` output functions, and normalized text predicates such as `//p[normalize-space()='...']` and `//p[contains(normalize-space(), '...')]`.
- CSS/XPath text and attribute outputs now decode common HTML entities, including `&amp;`, `&nbsp;`, decimal numeric entities, and hex numeric entities, while `@html` and `@outerHtml` continue to preserve raw markup.
- CSS/XPath text outputs now preserve common HTML line breaks from `<br>` and block closing tags before stripping remaining markup, while `@html` and `@outerHtml` continue to preserve raw markup.
- These paths are covered by `Sources/ReadCompatibilitySmokeTests/Fixtures/golden/parser-subset.seed.json` and remain synthetic compatibility evidence only.

Deferred until Android baseline/golden expansion:

- Full Android simplified/traditional dictionary parity and phrase-level conflict handling.
- Regex timeout enforcement from `timeoutMillisecond`.
- Replacement rule group management, UI editing, and Android import conflict policy.

## Android Backup Envelope

Known seed fields:

- `backupVersion`
- `createdAt`
- `bookSources`
- `ttsEngines`
- `replaceRules`

Accepted aliases:

- Book source arrays: `bookSources`, `bookSource`, `bookSourceList`
- TTS arrays: `ttsEngines`, `httpTTS`, `tts`, `ttsEngineList`
- Replace rule arrays: `replaceRules`, `replaceRule`, `replaceRulesList`

Policy:

- Store the full top-level backup object as raw JSON.
- Preserve unknown top-level fields and unknown nested fields.
- Produce a migration report with imported asset counts and preserved top-level keys.
- Do not include user account data, cookies, tokens, real third-party sources, or copyrighted text in fixtures.

## Android Backup File Set

Observed Android zip backup files from supplemental schema reference:

- `bookshelf.json`
- `bookmark.json`
- `bookGroup.json`
- `bookSource.json`
- `rssSources.json`
- `rssStar.json`
- `readRecord.json`
- `searchHistory.json`
- `sourceSub.json`
- `txtTocRule.json`
- `httpTTS.json`
- `keyboardAssists.json`
- `dictRule.json`
- `servers.json`
- `directLinkUploadRule.json`
- `readConfig.json`
- `shareReadConfig.json`
- `themeConfig.json`
- `coverRule.json`
- `config.xml`
- `videoConfig.xml`
- `replaceRule.json`

Synthetic compatibility file names used by the iOS core package:

- `bookshelf.json`
- `readerAppearance.json`
- `localBook.json`
- `subscriptionSource.json`
- `webDAV.json`

Current implemented behavior:

- Preserve all unknown backup files byte-for-byte.
- `docs/compatibility/android-backup-inventory-audit.json` records the machine-checked Android backup file inventory recognized by the compatibility core.
- `.taskmaster/scripts/android-backup-inventory-audit.py` verifies that the audit inventory matches `AndroidBackupFileName` constants, core/observed/synthetic file sets, parser classification, baseline file-name evidence, and backup parity rows.
- `BackupFileSetGoldenRunner` normalizes synthetic Android backup zip round-trip file names, classifications, parsed flags, and preserved observed-file names for future Android artifact-bound comparison.
- `BackupEnvelopeGoldenRunner` normalizes synthetic Android backup envelope round-trip preservation and migration report counts for future Android artifact-bound comparison.
- Import/export the three Android core compatibility files:
  - book sources
  - online TTS engines
  - replace rules
- Classify backup files as:
  - parsed core compatibility files
  - observed Android files not yet parsed by the compatibility core
  - synthetic compatibility files
  - unknown files
- Expose `preservedObservedAndroidFileNames` so migration diagnostics can distinguish known Android data that was preserved from truly unknown files.
- Parse Android `bookGroup.json` and array-style `bookshelf.json` into `BookshelfBackupSnapshot` groups/books for migration into the local bookshelf tables.
- Parse Android `bookmark.json` entries into raw-preserving reader bookmarks while indexing book, chapter, and position metadata.
- Parse Android `readRecord.json` entries into raw-preserving reader progress rows while indexing book, chapter, position, and last-read time metadata.
- Parse Android `searchHistory.json` string/object entries into raw-preserving search history rows while indexing keyword, source identity, and search time metadata where present.
- Parse Android `sourceSub.json` entries into raw-preserving rule/source subscription rows while indexing name, URL, type, order, auto-update state, update time, and bound source URL.
- Parse Android `rssStar.json` entries into raw-preserving RSS starred article rows while indexing origin, link, title, group, star time, media type, and read position.
- Parse Android `servers.json` entries into raw-preserving server config rows while indexing name, type, order, and WebDAV URL from the embedded config JSON string.
- Parse Android `directLinkUploadRule.json` as a raw-preserving single-object upload rule while indexing upload URL, download URL rule, summary, and compression flag.
- Parse Android `coverRule.json` as a raw-preserving single-object cover search rule while indexing enabled state, search URL, cover extraction rule, and header.
- Parse Android `config.xml` and `videoConfig.xml` as raw-preserving SharedPreferences XML snapshots while indexing preference keys, value types, and counts.
- Parse Android `keyboardAssists.json` entries into raw-preserving keyboard assist rows while indexing type, key, value, and serial number.
- Parse Android `txtTocRule.json` entries into raw-preserving TXT TOC rules while indexing name, regex, example, order, and enabled state.
- Parse Android `dictRule.json` entries into raw-preserving dictionary lookup rules while indexing name, URL rule, show rule, order, and enabled state.
- Parse Android `rssSources.json` as subscription sources while preserving the original backup file bytes for export.
- Parse Android `themeConfig.json` as theme appearance configs and `readConfig.json` / `shareReadConfig.json` as layout appearance configs while preserving original backup file bytes for export.
- Export and restore synthetic iOS compatibility files for already implemented assets:
  - bookshelf groups and shelf books
  - reader appearance configs
  - local TXT/EPUB books
  - subscription sources
  - WebDAV configs
- Extend migration reports with restored counts for bookshelf groups/books, bookmarks, read progress, search history, source subscriptions, RSS starred articles, server configs, direct link upload rules, cover rules, Android preference XML files/entries, keyboard assists, TXT TOC rules, dictionary rules, appearance configs, local books, subscriptions, and WebDAV configs.
- `CompatibilityImportRouter` routes `bookSource.json`, `httpTTS.json`, `replaceRule.json`, Android backup envelope JSON, and Android backup zip data to the correct repository import path.
- When no file name is available, `CompatibilityImportRouter` uses conservative JSON key detection for book sources, TTS engines, and replace rules; ambiguous JSON is rejected instead of being imported as a core asset.

Deferred until Android baseline artifact/source lock:

- Compare the machine-checked inventory against a sanitized real Android backup zip from the locked baseline and update the audit with any new files.
- Import remaining real Android settings payloads after schema evidence is locked.
- Prove bookmark behavior parity, conflict handling, and reader UI integration with artifact-bound Android golden outputs.
- Prove reading progress behavior parity, conflict handling, and reader UI restore behavior with artifact-bound Android golden outputs.
- Prove search history UI behavior parity, search suggestion ordering, and duplicate handling with artifact-bound Android golden outputs.
- Prove source subscription refresh behavior, JavaScript preflight execution, and duplicate merge behavior with artifact-bound Android golden outputs.
- Prove RSS starred article UI behavior, media type handling, and duplicate merge behavior with artifact-bound Android golden outputs.
- Prove Android server config UI behavior, secure credential migration policy, and duplicate merge behavior with artifact-bound Android golden outputs.
- Prove direct link upload execution behavior and cover search execution behavior with artifact-bound Android golden outputs.
- Prove concrete Android settings and video settings behavior mapping from `config.xml` and `videoConfig.xml` with artifact-bound Android golden outputs.
- Prove Android keyboard assist execution, ordering, and UI integration behavior with artifact-bound Android golden outputs.
- Prove TXT TOC rule execution parity against Android's full chapter-splitting pipeline with locked golden output.
- Prove dictionary lookup request/render behavior parity against Android's dictionary rule engine.

## Android Bookmark Backup

Known observed fields:

- `time`
- `bookName`
- `bookAuthor`
- `chapterIndex`
- `chapterPos`
- `chapterName`
- `bookText`
- `content`

Current implemented behavior:

- Store each `bookmark.json` object as raw JSON.
- Preserve unknown bookmark fields during import, GRDB persistence, export, and re-import.
- Expose indexed metadata for book title, author, chapter index, chapter position, chapter name, and created time.
- Create new iOS bookmarks from `ReaderPositionSnapshot` with Android-style `bookName`, `bookAuthor`, `bookUrl`, `chapterIndex`, `chapterPos`, `chapterName`, `bookText`, `content`, and `time` fields.
- Persist generated iOS bookmarks through the same raw-preserving GRDB path used for imported Android `bookmark.json` entries.
- Provide a SwiftUI-backed bookmark management surface for listing, searching, editing, deleting, and merging duplicate raw-preserving bookmark rows.
- Include bookmark counts in migration reports.
- Detect synthetic duplicate bookmarks by normalized book title, author, chapter index, chapter position, chapter title, and selected text.
- Merge duplicate bookmark candidates with `keepLatest`, `keepOldest`, or `keepAll` policy while preserving the kept record's raw Android JSON and reporting conflict metadata.

Deferred until Android baseline artifact/source lock:

- Artifact-bound Android UI behavior parity for current-position bookmark toggling.
- Conflict policy for duplicate bookmarks across devices against locked golden output.
- Golden comparison against real Android backup output.

## Android Read Record Backup

Known observed fields:

- `name`
- `author`
- `durChapterIndex`
- `durChapterPos`
- `durChapterTime`
- `durChapterTitle`

Current implemented behavior:

- Store each `readRecord.json` object as raw JSON.
- Preserve unknown read-record fields during import, GRDB persistence, export, and re-import.
- Expose indexed metadata for book title, author, chapter index, chapter position, chapter title, and last-read time.
- Include read progress counts in migration reports.
- Select the newest read-record for a title/author pair using numeric or text read time metadata.
- Build a synthetic reader resume plan that resolves the stored Android chapter index/title against a normalized chapter list, clamps stale chapter indexes, clamps oversized character offsets against rendered pages, and returns page index/page count/progress for the reader shell.

Deferred until Android baseline artifact/source lock:

- Android reader resume behavior parity against locked golden output.
- Conflict policy for cross-device progress merges.
- Golden comparison against real Android backup output.

## Android Search History Backup

Known observed shapes:

- string array entries such as `"keyword"`
- object entries with `keyword`, `key`, `word`, `query`, or `text`
- optional metadata such as `time`, `createdAt`, `updatedAt`, `date`, `sourceName`, `originName`, `sourceId`, `sourceID`, `sourceUrl`, or `origin`

Current implemented behavior:

- Store each `searchHistory.json` entry as raw JSON, including primitive string entries and object entries.
- Preserve unknown search-history fields during import, GRDB persistence, export, and re-import.
- Expose indexed metadata for keyword, source id, source name, and searched time where present.
- Include search history counts in migration reports.
- Preserve same-keyword search history entries from different sources/timestamps by generating stable composite ids when Android does not provide an explicit `id`.
- Produce synthetic search suggestions by filtering query text, deduplicating normalized keywords case/width/diacritic-insensitively, keeping the newest record for display metadata, and reporting duplicate counts.

Deferred until Android baseline artifact/source lock:

- Android search suggestion ordering and duplicate behavior parity against locked golden output.
- Search UI restore behavior across source/global search surfaces.
- Golden comparison against real Android backup output.

## Android Source Subscription Backup

Known observed fields from the supplemental `RuleSub` schema reference:

- `id`
- `name`
- `url`
- `type`
- `customOrder`
- `autoUpdate`
- `update`
- `updateInterval`
- `silentUpdate`
- `js`
- `showRule`
- `sourceUrl`

Current implemented behavior:

- Store each `sourceSub.json` object as raw JSON.
- Preserve unknown source-subscription fields during import, GRDB persistence, export, and re-import.
- Expose indexed metadata for subscription name, URL, type, custom order, auto-update state, update time, and bound source URL.
- Include source subscription counts in migration reports.

Deferred until Android baseline artifact/source lock:

- Android subscription refresh behavior parity.
- JavaScript preflight and display-rule behavior parity.
- Conflict policy for duplicate source subscriptions across devices.
- Golden comparison against real Android backup output.

## Android RSS Star Backup

Known observed fields from the supplemental `RssStar` schema reference:

- `origin`
- `sort`
- `title`
- `starTime`
- `link`
- `pubDate`
- `description`
- `content`
- `image`
- `group`
- `variable`
- `type`
- `durPos`

Current implemented behavior:

- Store each `rssStar.json` object as raw JSON.
- Preserve unknown RSS-starred article fields during import, GRDB persistence, export, and re-import.
- Expose indexed metadata for origin, link, title, group, star time, media type, and read position.
- Include RSS starred article counts in migration reports.

Deferred until Android baseline artifact/source lock:

- Android starred RSS article UI behavior parity.
- Media type handling for web, image, and video entries.
- Conflict policy for duplicate starred articles across devices.
- Golden comparison against real Android backup output.

## Android Server Config Backup

Known observed fields from the supplemental `Server` schema reference:

- `id`
- `name`
- `type`
- `config`
- `sortNumber`

Current implemented behavior:

- Store each `servers.json` object as raw JSON.
- Preserve unknown server config fields during import, GRDB persistence, export, and re-import.
- Expose indexed metadata for server name, type, sort order, and the WebDAV URL decoded from the embedded `config` JSON string.
- Include server config counts in migration reports.
- Do not start local/remote services or print embedded config values in logs during compatibility import.

Deferred until Android baseline artifact/source lock:

- Android server configuration UI behavior parity.
- Secure credential migration policy for non-empty `Server.WebDavConfig.password` values.
- Conflict policy for duplicate server entries across devices.
- Golden comparison against real Android backup output.

## Android Direct Link Upload Rule Backup

Known observed fields from the supplemental `DirectLinkUpload.Rule` schema reference:

- `uploadUrl`
- `downloadUrlRule`
- `summary`
- `compress`

Current implemented behavior:

- Store `directLinkUploadRule.json` as raw JSON.
- Preserve unknown direct-link upload fields during import, GRDB persistence, export, and re-import.
- Export the Android backup file as a single JSON object instead of an array.
- Expose indexed metadata for upload URL, download URL rule, summary, and compression flag.
- Include direct-link upload rule counts in migration reports.
- Render synthetic direct-link upload requests from `uploadUrl`, method aliases, body aliases, `header`/`headers`, `charset`/`encoding`, file metadata variables, and page variables.
- Plan Android-style multipart upload fields from inline `uploadUrl` body objects by replacing `fileRequest` with a file part and keeping sibling values as text form fields.
- Plan Android `compress=true` upload metadata by appending `.zip` and using `application/zip` unless the original content type is already `application/zip`.
- Extract synthetic direct-link download URLs through `downloadUrlRule` using the shared rule evaluator.

Deferred until Android baseline artifact/source lock:

- End-to-end Android direct-link upload execution against a real upload service.
- Android-bound download-rule parsing parity beyond synthetic responses.
- Golden comparison against real Android backup output.

## Android Cover Rule Backup

Known observed fields from the supplemental `BookCover.CoverRule` schema reference:

- `enable`
- `searchUrl`
- `coverRule`
- `concurrentRate`
- `loginUrl`
- `loginUi`
- `header`
- `jsLib`
- `enabledCookieJar`

Current implemented behavior:

- Store `coverRule.json` as raw JSON.
- Preserve unknown cover-rule fields during import, GRDB persistence, export, and re-import.
- Export the Android backup file as a single JSON object instead of an array.
- Expose indexed metadata for enabled state, search URL, cover extraction rule, and header.
- Include cover rule counts in migration reports.
- Render cover search requests from Android-style `searchUrl`, method, body, headers, and charset fields.
- Expand book name, author, keyword, query, title, and page variables in cover search requests.
- Extract synthetic cover URLs from JSON responses through `coverRule` using the shared rule evaluator.

Deferred until Android baseline artifact/source lock:

- Android cover search execution behavior parity against locked golden output.
- Login/cookie/header/JavaScript library behavior parity.
- Golden comparison against real Android backup output.

## Android SharedPreferences XML Backup

Known observed files from `Backup.kt`:

- `config.xml`
- `videoConfig.xml`

Known observed entry shapes:

- `<string name="...">value</string>`
- `<int name="..." value="..."/>`
- `<long name="..." value="..."/>`
- `<float name="..." value="..."/>`
- `<boolean name="..." value="true|false"/>`
- `<set name="..."><string>...</string></set>`

Current implemented behavior:

- Store each Android SharedPreferences XML file as raw XML.
- Preserve XML bytes during import, GRDB persistence, export, and re-import for UTF-8 Android preference files.
- Parse preference keys, value types, and values into `AndroidPreferenceEntry` rows attached to the file envelope.
- Include Android preference file and entry counts in migration reports.
- Keep behavior mapping separate from raw compatibility import; current implementation does not claim that every Android preference affects an iOS setting.

Deferred until Android baseline artifact/source lock:

- Golden comparison against real Android `config.xml` and `videoConfig.xml` output.
- Field-by-field behavior mapping for Android preferences that have iOS equivalents.
- Secure migration policy for encrypted or sensitive preference values.

## Android Keyboard Assists Backup

Known observed fields from the supplemental `KeyboardAssist` schema reference:

- `type`
- `key`
- `value`
- `serialNo`

Current implemented behavior:

- Store each `keyboardAssists.json` object as raw JSON.
- Preserve unknown keyboard-assist fields during import, GRDB persistence, export, and re-import.
- Expose indexed metadata for assist type, key, value, and serial number.
- Include keyboard assist counts in migration reports.
- Resolve enabled synthetic keyboard assist entries by type, normalized key, serial-number ordering, and value aliases into reader navigation actions.
- Fall back to common hardware-key navigation defaults only when an assist entry omits `value`; unknown explicit values remain non-actions.

Deferred until Android baseline artifact/source lock:

- Android keyboard assist execution behavior parity.
- Ordering and duplicate merge behavior parity.
- UI integration for editing assist entries.
- Golden comparison against real Android backup output.

## Android TXT TOC Rule Backup

Known observed fields:

- `id`
- `name`
- `rule`
- `example`
- `serialNumber`
- `enable`

Current implemented behavior:

- Store each `txtTocRule.json` object as raw JSON.
- Preserve unknown TXT TOC rule fields during import, GRDB persistence, export, and re-import.
- Expose indexed metadata for rule name, regex text, example, serial number, and enabled state.
- Include TXT TOC rule counts in migration reports.
- Apply enabled TXT TOC rules by `serialNumber` order when importing local TXT content.
- Skip disabled rules, continue past non-matching/invalid regex rules, and fall back to the default TXT importer when no Android rule detects chapters.
- `TextTocRuleTXTImporter` returns per-rule diagnostics for disabled, empty, invalid-regex, no-match, and matched attempts, including rule id/name/order and produced chapter count.

Deferred until Android baseline artifact/source lock:

- Android chapter-splitting behavior parity for the full TXT parser against locked golden output.
- Conflict policy for duplicate custom rules.
- Golden comparison against real Android backup output.

## Android Dictionary Rule Backup

Known observed fields:

- `name`
- `urlRule`
- `showRule`
- `sortNumber`
- `enabled`

Current implemented behavior:

- Store each `dictRule.json` object as raw JSON.
- Preserve unknown dictionary rule fields during import, GRDB persistence, export, and re-import.
- Expose indexed metadata for rule name, URL rule, show rule, sort number, and enabled state.
- Include dictionary rule counts in migration reports.
- Render dictionary lookup requests from Android-style `urlRule`, method, body, headers, and charset fields.
- Expand `word`, `key`, `keyword`, `query`, `text`, `page`, `pageNo`, and `pageIndex` variables in dictionary requests.
- Extract synthetic lookup results from JSON responses through `showRule` using the shared rule evaluator.

Deferred until Android baseline artifact/source lock:

- Android dictionary lookup request and content-render behavior parity against locked golden output.
- Conflict policy for duplicate custom rules.
- Golden comparison against real Android backup output.

## WebDAV Config And Client

Known seed fields:

- `id`
- `name`
- `url`
- `baseUrl`
- `webDavUrl`
- `username`
- `user`
- `password`
- `passwd`
- `headers`
- `header`

Current implemented behavior:

- Store WebDAV config as raw JSON and preserve unknown fields.
- Strip `password` and `passwd` before secure iOS persistence when `sanitizedForSecureStorage()` is used.
- Build synthetic PROPFIND, PUT, GET, and DELETE requests from a base URL plus path.
- Merge configured headers into requests.
- Add optional Basic authorization from either raw config credentials or an injected `WebDAVCredential`.
- Parse synthetic WebDAV multistatus XML into href, content length, and last-modified fields.
- Execute through a mockable transport so request shape is testable without contacting a real server.
- Execute through `WebDAVURLSessionTransport`, with URLSession injectable for real network use and URLProtocol-backed tests.
- Store WebDAV credentials behind `WebDAVCredentialStore`; production can use `WebDAVKeychainCredentialStore`, while tests use `WebDAVInMemoryCredentialStore`.
- Save WebDAV configs through a repository secure path that persists sanitized JSON and writes/removes credentials through the injected credential store.
- Produce deterministic backup sync plans with `WebDAVBackupSyncPlanner`, covering local-only upload, remote-only download, identical skip, changed-both conflict, prefer-local/prefer-remote, and keep-both upload paths.
- Classify WebDAV failures into auth, permission, missing resource, conflict, rate limit, server, network, TLS, keychain, and generic transport categories.
- Retry only retryable WebDAV failures through `WebDAVRetryingTransport`; authentication, permission, missing resource, conflict, TLS, and keychain failures are not retried.
- Expose WebDAV conflict decisions through `WebDAVSyncConflictViewModel` and a SwiftUI conflict resolution surface, with choices for manual, local, remote, and keep both.
- Execute WebDAV backup sync plans with `WebDAVBackupSyncService`, covering upload, download, skip, conflict, keep-both upload, and missing-local-data failures.
- Run `ReadWebDAVInteropTests` against a localhost WebDAV-compatible HTTP server to verify real URLSession PUT, PROPFIND, GET, and DELETE behavior without external credentials.

Deferred until app/network stage:

- External WebDAV provider interoperability tests and account-specific QA.

## App Settings

Required groups from PRD:

- reading
- bookshelf
- search
- network
- cache
- tts
- backup
- appearance
- logs
- privacy

Current implemented behavior:

- `AppSettingsEnvelope` stores settings as raw JSON and preserves unknown fields.
- `AppSettingsCatalog` defines grouped settings items with Android keys, iOS keys, parity status, and migration notes.
- Settings search covers title, Android key, iOS key, and migration note text.
- Android-only or blocked settings can carry migration notes; synthetic coverage includes Android floating window behavior, which has no iOS equivalent.
- GRDB persists settings envelopes in `app_settings`.
- Backup file set exports/imports settings through `settings.json`.
- `docs/compatibility/android-settings-key-audit.json` records the current machine-checked synthetic settings key audit.
- `.taskmaster/scripts/android-settings-audit.py` verifies that every `AppSettingsCatalog` Android key and every synthetic SharedPreferences XML key in smoke fixtures is represented in the audit, and keeps the audit status at `SyntheticCoverageOnly` while the Android artifact is unlocked.
- `SettingsGoldenRunner` normalizes synthetic `config.xml` and `videoConfig.xml` preference entries into a golden output shape for future Android artifact-bound comparison.

Deferred until Android settings baseline:

- Exact Android settings key audit from a locked Android backup artifact; the current audit is synthetic coverage only.
- User-facing settings editor UI and conflict merge policy.

## iPad, Accessibility, And Performance

Current implemented behavior:

- `ReadAdaptiveLayoutPolicy` maps phone/iPad widths to stack, sidebar, or three-column navigation plans.
- iPad plans expose external keyboard support and reader column counts.
- `ReadAccessibilityCatalog` defines labels and hints for reader previous/next, TOC, bookmark, TTS, and menu controls.
- Keyboard shortcuts map ArrowLeft, ArrowRight, and Space to reader navigation actions.
- `ReadPerformanceBudgetChecker` flags oversized chapters, rendered page counts, and cache byte usage.

Deferred until app shell and device QA:

- Real iPad split view implementation, Stage Manager/multi-window behavior, Dynamic Type screenshots, VoiceOver audits, Instruments traces, and TestFlight crash statistics.

## Release And Compliance Artifacts

Current implemented behavior:

- Compliance drafts exist under `docs/compliance/`:
  - privacy policy
  - disclaimer
  - copyright/contact route
  - App Review notes
- `ComplianceNotice` records the accepted notice version, timestamp, and locale in `app_settings`.
- `ReadAppRootViewModel` blocks the main app shell until the current compliance notice is accepted.
- `ReadComplianceCatalog` exposes privacy policy, disclaimer, copyright complaint, and support contact entries for Settings and Compliance surfaces.
- TestFlight readiness checklist exists under `docs/release/testflight-checklist.md`.
- `.taskmaster/scripts/parity-regression.py` validates parity matrix structure, status values, compatibility values, validation evidence, and required module coverage.
- `.taskmaster/scripts/testflight-gate.sh` runs PRD validation, Swift build, smoke tests, checkpoint, parity regression, compliance document checks, and fixture URL scan.

Deferred until an iOS app target exists:

- App Store Connect upload, signing, bundle identifiers, app icons, screenshots, localized metadata, and external tester group configuration.
- additional files such as settings, bookshelf data, local metadata, and app configs.

Current implemented behavior:

- Decode Android backup zip data into a file map.
- Encode a file map back to zip data.
- Parse `bookSource.json` as `BookSourceEnvelope` array or single object.
- Parse `httpTTS.json` as `TtsEngineConfig` array or single object.
- Parse `replaceRule.json` as `ReplaceRule` array or single object.
- Parse synthetic `imageCache.json` as opt-in cached image assets without treating it as an Android-observed backup file.
- Preserve unrecognized files byte-for-byte in `AndroidBackupFileSet`.
- Include `preservedFileNames` in `MigrationReport`.
- Include `importedCachedImageCount` in `MigrationReport` when cached images are restored through backup envelope or file-set imports.

Deferred until full backup expansion:

- Remaining app-specific backup payload restore.
- Encrypted or password-protected backup payload handling.
- Conflict policy for merging bookshelf/progress/settings across devices.

## GRDB Persistence

Tables:

- `book_sources`
- `tts_engines`
- `replace_rules`
- `android_backups`
- `android_backup_files`
- `source_cookies`
- `bookshelf_groups`
- `shelf_books`
- `reader_bookmarks`
- `reader_progress`
- `search_history_entries`
- `rule_subscriptions`
- `keyboard_assists`
- `text_toc_rules`
- `dictionary_rules`
- `book_update_queue`
- `book_update_logs`
- `chapter_cache_queue`
- `chapter_cache`
- `reader_appearance_configs`
- `image_cache`
- `local_books`
- `local_book_chapters`
- `subscription_sources`
- `webdav_configs`
- `app_settings`

Policy:

- Store each compatibility asset as `raw_json`.
- Keep only minimal indexed metadata beside raw JSON:
  - book source id/name/url
  - TTS id/name
  - replace rule id/name/order/enabled
  - backup id/created time
- Repository import from Android backup saves backup raw JSON plus extracted book sources, TTS engines, replace rules, and search history.
- Repository export rebuilds an Android-style backup envelope from persisted raw assets:
  - `backupVersion`
  - `createdAt`
  - `bookSources`
  - `ttsEngines`
  - `replaceRules`
  - `searchHistories`
  - `ruleSubscriptions`
  - `keyboardAssists`
- Repository import from Android backup file set stores raw backup files, imports known compatibility assets, and preserves unknown files for later export.
- Repository export to Android backup file set overlays current raw compatibility assets onto preserved backup files.
- `CompatibilityImportRouter` is the single-file import entry point for the three core assets and full backup zip/envelope payloads.
- Cookie store persistence records source id, cookie name, and cookie value separately from raw compatibility assets.
- App settings persistence stores raw settings JSON, including first-launch compliance notice acceptance metadata.
- Android `bookGroup.json` is mapped to bookshelf group id/name/order metadata during file-set import.
- Android array-style `bookshelf.json` is mapped to shelf book title/author/source/book URL/group/order/latest-chapter/read-time metadata during file-set import.
- Android legacy standalone bookshelf JSON entries with `noteUrl` and `bookInfoBean` are imported directly into shelf books without source search, preserving the original raw entry, source identity, update/read timestamps, `useReplaceRule`, `variable`, and current reader progress fields such as `durChapter`, `durChapterPage`, and `chapterListSize`.
- Bookshelf management still accepts manually pasted `read://addBook?url=...`, plain HTTPS book URLs, Android URL-option `origin` links, and Share Extension text payloads containing multiple newline or inline book URLs as deterministic shelf rows for compatibility workflows; app-shell external add-book handoffs now require a matching book source before persistence, matching Android's AddToBookshelf guard and preventing unreadable bare-link books from entering the home bookshelf. Source-backed add-book enrichment follows Android order by trying an explicit `origin` source first, then falling back to enabled base-URL and pattern-matched sources when that load fails.
- Reader close handling honors Android `showAddToShelfAlert` and `BookType.notShelf` semantics: temporary unshelved reader books prompt to join the bookshelf, confirmation clears only the `notShelf` bit and runs the `addBookShelf` source callback, while decline or disabled prompting removes the temporary shelf row after the normal read-end lifecycle.
- Source search results can be added to the bookshelf through `BookshelfSearchResultAddResolver`, which matches the stored source, loads detail/TOC when available, saves enriched shelf metadata, replaces stale TOC rows for the same source on repeated adds, exposes the generated source trace, and falls back to the original search row when detail/TOC loading fails.
- The app shell presents source search results on a standalone results page rather than mixing them into the home bookshelf list; the add-to-bookshelf button state is scoped by result URL/shelf row id, and the same page exposes the accumulated search/add trace.
- Android `bookmark.json` is mapped to raw-preserving reader bookmark rows with book title/author and chapter position indexes.
- Reader-created bookmarks are generated from rendered position snapshots and stored as raw-preserving Android-style bookmark rows.
- Android `readRecord.json` is mapped to raw-preserving reader progress rows with book title/author, chapter index, chapter position, chapter title, and read-time indexes.
- Android `searchHistory.json` is mapped to raw-preserving search history rows with keyword, source identity, and search-time indexes.
- Android `sourceSub.json` is mapped to raw-preserving rule/source subscription rows with name, URL, type, order, auto-update, update-time, and bound source URL indexes.
- Android `keyboardAssists.json` is mapped to raw-preserving keyboard assist rows with type, key, value, and serial-number indexes.
- Android `txtTocRule.json` is mapped to raw-preserving TXT TOC rule rows with name, rule, example, serial number, and enabled metadata.
- Android `dictRule.json` is mapped to raw-preserving dictionary rule rows with name, URL rule, show rule, sort number, and enabled metadata.
- Bookshelf group persistence records id, name, and sort order.
- Shelf book persistence records title, author, source identity, book URL, group id, pinned flag, custom order, latest chapter title, update time, and last-read time.
- Bookshelf management UI can list/search groups and books, filter by group, change sort mode, edit groups/books, pin/unpin, move books, reorder visible books, delete books, and delete groups while moving books to an ungrouped state.
- App-shell bookshelf home can search through source results on a separate results page while keeping the shelf list clean, filter shelf books by group, change shelf sort mode, and switch between list and grid layouts.
- App-shell add-book links and parseable shared text book URL payloads route to Bookshelf and require first-launch compliance acceptance before shelf books are persisted.
- Reader bookmark persistence records raw JSON plus book title, author, chapter index, chapter position, selected text, note content, created time, and chapter name.
- Reader progress persistence records raw JSON plus book title, author, chapter index, chapter position, chapter title, and read time.
- Search history persistence records raw JSON plus keyword, source id, source name, and searched time.
- Rule/source subscription persistence records raw JSON plus name, URL, type, custom order, auto-update state, update time, and bound source URL.
- Keyboard assist persistence records raw JSON plus assist type, key, value, and serial number.
- TXT TOC rule persistence records raw JSON plus name, regex text, example, serial number, and enabled state.
- Dictionary rule persistence records raw JSON plus name, URL rule, show rule, sort number, and enabled state.
- Shelf book queries support custom, title, update time, and last-read sorting with pinned books first.
- Batch operations support group move, pin/unpin, reorder, and delete.
- Book update queue rows record book id, priority, pending/running/succeeded/failed/cancelled status, enqueue/start/finish timestamps, and a short message.
- Queue claiming picks the highest priority pending item, then the oldest enqueue timestamp, and marks it running in one write transaction.
- Book update cancellation marks stale or manually cancelled work without deleting queue history.
- Book update logs record per-book status, old/latest chapter titles, checked timestamp, and a short result message.
- Update logs are queried newest first and can be filtered by book id.
- `BookshelfBookUpdateResolver` refreshes an updatable network shelf book through the source detail and TOC pipeline, preserves user custom metadata, replaces stored TOC rows for the current source, records a per-book update log, and exposes the source trace for the app-shell diagnostics surface.
- The same resolver can update the current shelf list in batch, skipping disabled/local rows before network work, collecting source failures without aborting remaining books, and returning one combined trace for the batch run.
- Batch update options include an Android reader `upToc()` compatibility mode: it reads Android `lastCheckTime` from raw shelf book JSON as a millisecond timestamp, skips near-end checks that ran within 600 seconds, skips rows with more than two remaining chapters based on stored reader progress/chapter counts, persists a refreshed TOC only when the fetched chapter count increases, and writes the new `lastCheckTime` while preserving unknown raw Android fields.
- Chapter cache queue rows record book id, source id, chapter URL/title, priority, pending/running/paused/succeeded/failed/cancelled status, retry count, timestamps, and a short message.
- Chapter cache queue supports enqueue, pause, resume, claim next pending item, finish, retry failed work, and cancellation.
- `BackgroundScheduler` plans book update and chapter cache claims from current queue snapshots without mutating storage.
- `BackgroundSchedulerPolicy` limits concurrent book updates and chapter cache workers independently.
- Chapter cache retry planning uses exponential backoff, max retry guard, and stable ISO-8601 re-enqueue timestamps.
- Stale running book update and chapter cache rows are surfaced as cancellation candidates when they exceed the configured running window.
- Subscription refresh queue rows record source id, priority, status, timestamps, and a short message; scheduler planning applies independent concurrency and stale-running cancellation for subscription refresh work.
- Cached chapter rows record book id, source id, chapter URL/title, content type, text, image URL metadata, cached timestamp, and byte count.
- Offline reading lookup can fetch a cached chapter by book id and chapter URL, or list cached chapters by book/source.
- Cache cleanup supports book/source/time filtering and total byte budget pruning with newest chapters kept first.
- Chapter cache management UI can list/search queue rows, pause/resume/retry/cancel queue work, edit cached text/image URL metadata, delete selected cached chapters by id, and trigger byte-budget pruning.
- Reader appearance persistence stores raw theme/font/layout JSON with kind, id, and name metadata.
- Image cache stores URL-keyed binary payloads as base64 with source id, content type, cached timestamp, and byte count.
- Local book persistence stores TXT/EPUB metadata and ordered chapters separately.
- Subscription source persistence stores raw JSON plus id/name/url/kind/enabled metadata.
- Persistence smoke tests must verify import -> fetch keeps raw JSON unchanged.
- Export smoke tests must verify export -> re-import keeps asset counts and raw asset objects usable.
- Schema evolution must happen through GRDB migrations, not ad hoc file rewrites.

Deferred until network/app scheduler expansion:

- Real source refresh execution that mutates shelf latest-chapter metadata.
- User-facing update notifications and conflict prompts.
- Real chapter download workers, cache queue concurrency limits, and partial-content recovery.
- Binary image cache storage, decoded image memory policy, and comic preloading.
- Backup opt-in for cached bodies and artifact-bound Android cache behavior parity.

## Text Reader Rendering And Interaction

Current implemented behavior:

- `ReaderTextDocument` wraps book title, chapter title, and normalized `SourceChapterContent`.
- `ReaderTextRenderer` paginates text content into deterministic pages using explicit `charactersPerLine` and `linesPerPage` options.
- Render output includes:
  - page index
  - line index
  - page text
  - chapter title
  - page progress
  - rendered-text character start/end offsets
  - original content kind and image URL metadata
- `ReaderPositionSnapshot` captures book/chapter identity, page index/count, character position, progress, author, and read timestamp.
- `ReaderProgressEnvelope(snapshot:bookURL:)` maps a rendered position snapshot to Android-style `readRecord.json` field names such as `durChapterIndex`, `durChapterPos`, `durChapterTitle`, and `durChapterTime`.
- GRDB reader progress persistence can store generated snapshots as well as imported raw Android progress records.
- Empty text still produces one empty page so the reader state is never invalid.
- `ReaderInteractionMapper` maps:
  - paged left/center/right taps to previous page, controls, next page
  - vertical top/center/bottom taps to previous page, controls, next page
  - horizontal swipes in paged mode
  - vertical swipes in scroll mode
- `ReaderPagingState` clamps page movement and tracks control visibility.
- `ReadUI` exposes `TextReaderViewModel` and a minimal `TextReaderView` backed by rendered pages.

Deferred until reader parity expansion:

- TextKit/CoreText pagination parity with Android measured layout.
- Real font metrics, ruby/indent handling, paragraph style parity, and page animation.
- Artifact-bound current-position bookmark toggle behavior, chapter refresh, edit cached chapter UI, and full reader shell polish.

## Reader Theme / Font / Layout Appearance

Known seed fields:

- `id`
- `kind`
- `name`
- `themeName`
- `layoutName`
- `fontName`
- `fontFamily`
- `fontSize`
- `textSize`
- `lineSpacing`
- `lineHeight`
- `paragraphSpacing`
- `pagePadding`
- `padding`
- `textColor`
- `foregroundColor`
- `backgroundColor`
- `bgColor`
- `charactersPerLine`
- `linesPerPage`
- `trimsTrailingWhitespace`
- `preservesBlankLines`
- `fileName`
- `fontFormat`
- `contentType`

Policy:

- Store the full reader appearance object as raw JSON.
- Expose known fields as convenience accessors.
- Preserve unknown fields through import/export and GRDB persistence.
- Convert render-related fields to `ReaderRenderOptions` for the deterministic text renderer.
- `ReaderFontAsset` imports TTF, OTF, WOFF, and WOFF2 font files from Files-style paths or `LocalFolderResource` values.
- Reader font assets preserve display name, file name, format, content type, byte count, raw metadata, and the original binary bytes.
- Reader font assets persist through GRDB in `reader_font_assets`; `ReaderFontAsset.appearanceEnvelope` exposes a matching `ReaderAppearanceKind.font` metadata view for reader selection.
- Android backup `themeConfig.json` entries are imported as `ReaderAppearanceKind.theme`.
- Android backup `readConfig.json` and `shareReadConfig.json` entries are imported as `ReaderAppearanceKind.layout`.

Deferred until Android baseline/golden expansion:

- Full Android theme schema audit for background images, night themes, custom fonts, paragraph indent, status bar, and navigation bar.
- Runtime font registration through CoreText, dynamic type scaling, and per-book appearance overrides.

## Local Book Import

Current implemented behavior:

- `TXTBookImporter` imports UTF-8 TXT data or strings.
- `TXTBookImporter` detects GB18030 and Big5 TXT data through a Foundation encoding pass constrained to common Chinese encodings, then falls back to scored candidate decoding.
- TXT line endings are normalized to `\n`.
- Default TXT chapter detection is conservative and matches headings like `第1章 开始` or `第一章: 开始`.
- `TextTocRuleTXTImporter` can apply imported Android `txtTocRule.json` regex rules to split local TXT chapters before falling back to the default importer.
- TXT TOC import diagnostics preserve selected-rule behavior while exposing failed split reasons for future UI surfaces.
- Content before the first detected heading is preserved as `序章`.
- `TXTImportOptions.maxChapterCharacters` can split oversized synthetic TXT chapters into stable `(<part>/<total>)` title parts, preserve joined body text, and reassign sequential chapter order.
- TXT output is a `LocalBookDocument` with ordered `LocalBookChapter` values and `SourceChapterContent`.
- `EPUBBookImporter` reads EPUB zip data through `ZIPFoundation`.
- EPUB import reads:
  - `META-INF/container.xml`
  - OPF package path
  - metadata title/creator
  - manifest item hrefs
  - spine `itemref` order
  - OPF cover metadata or `cover-image` properties
  - EPUB 3 `nav.xhtml` links for chapter title mapping
  - EPUB 3 `nav.xhtml` `toc`, `landmarks`, `page-list`, and `footnotes` links as ordered navigation metadata
  - nested EPUB 3 `nav.xhtml` TOC section level, parent title, and parent href metadata
  - cover image, navigation, stylesheet, image, and font resources
  - remote manifest resources and remote XHTML `src`/`href` references as metadata only
  - `META-INF/encryption.xml` protection metadata, encrypted resource paths, and encryption algorithm URIs as unsupported detection metadata only
  - XHTML `<body>` text for each spine chapter
- `LocalBookDocument` can carry optional `cover` and `resources` values as `LocalBookResource` entries with path, content type, role, byte count, and binary data.
- `LocalBookDocument` can carry optional `navigationLinks` values with navigation type, title, href, order, optional nested section level, optional parent title, and optional parent href; GRDB local book metadata preserves these links through save/fetch.
- `LocalBookDocument` can carry optional `remoteResources` values with URL, content type, role, reference location, and order; GRDB local book metadata preserves these references without fetching remote content.
- `LocalBookDocument` can carry optional `protectionInfo` values with `META-INF/encryption.xml` detection state, unsupported protection status, source path, encrypted resource paths, algorithm URIs, and stable order; GRDB local book metadata preserves this without attempting decryption or DRM bypass.
- `LocalBookChapter` can carry optional `anchors` values for EPUB `id`/`name` attributes with identifier, source attribute, stable order, and character offset in the normalized reader text; GRDB chapter rows preserve these anchors through save/fetch.
- `LocalBookReaderDestinationResolver` resolves imported EPUB navigation links, including nested fragment sections, into reader jump destinations with chapter index, chapter href/title, page index, character offset, fragment flag, level, and parent metadata, preferring imported anchor offsets before falling back to title-text matching.
- `LocalBookRemoteResourceCachePlanner` builds an offline cache plan for EPUB remote resources without fetching network content, marking resources as cached, pending, or blocked by insecure HTTP, unsupported scheme, unsupported role, or pending-count limits.
- `LocalBookRemoteResourceCacheExecutor` executes pending EPUB remote-resource cache plan entries through an injected fetcher, skips cached/blocked entries, persists fetched bytes through the existing cache repository, and reports status, byte counts, and errors without storing response bodies in logs.
- `LocalBookRemoteResourceURLSessionFetcher` provides an injectable URLSession-backed fetcher for EPUB remote-resource cache execution, issuing GET requests, validating accepted HTTP status, response byte limit, and role-compatible Content-Type before handing bytes to the cache executor; smoke coverage uses `URLProtocol` only, not real network access.
- `LocalBookRemoteResourceRetryingFetcher` wraps any EPUB remote-resource fetcher with a configurable retry policy for retryable HTTP status codes and transport failures while avoiding retries for invalid URLs, oversized responses, and role-incompatible Content-Type failures.
- `LocalFolderBookImporter` imports folder file entries in stable path order, converts `.txt` and `.epub` files into `LocalBookDocument` values, maps image/CSS/font files as folder resources with content type and byte count, skips unsupported files, ignores hidden components, and reports failed book files without aborting the folder.
- `TextTocRuleManagementViewModel` provides a SwiftUI-backed TXT TOC rule surface for Android-compatible import/export, search, enable/disable, edit, delete, and local split diagnostics.
- TXT TOC rule editor drafts preserve unknown raw fields while updating known id/name/rule/example/order/enabled aliases.
- Local books can be persisted through GRDB with separate metadata JSON and ordered chapter rows.

Deferred until local book expansion:

- Layout-level EPUB anchor positioning for complex HTML/CSS beyond normalized-text offsets, real-provider remote-resource QA, and decrypting/rendering encrypted EPUB resources.

## Comic Reader And Image Cache

Current implemented behavior:

- `ComicReaderDocument` can be created from a `SourceImageChapter`.
- `ComicReaderState` tracks current image index, page count, and zoom scale with bounds.
- `ComicReader` returns a deterministic preload window around the current image index.
- `ComicReader.prefetchPlan` marks preload-window image pages as cached or pending from a caller-provided cached URL set.
- `ComicImagePrefetchPlan` exposes pending URLs without coupling the reader model to GRDB or URLSession.
- `ComicImageCacheExecutor` executes comic image prefetch plans through the shared injectable `LocalBookRemoteResourceFetching` path, skips cached pages, persists fetched image bytes to GRDB image cache, and reports saved/skipped/failed entries without logging response bodies.
- Comic image cache execution can reuse `LocalBookRemoteResourceURLSessionFetcher` and `LocalBookRemoteResourceRetryingFetcher`, so URLSession request validation and retry behavior stay in one shared implementation.
- `ComicReaderViewModel` and `ComicReaderView` provide a SwiftUI-backed comic reader core with current-page state, page indicator, cache-state refresh, tap-zone navigation, vertical swipe navigation, RTL direction handling, zoom clamping, and a compile-checked reader surface.
- `ComicReaderScrollConfiguration` centralizes min/max/double-tap zoom policy; `ComicReaderViewModel` applies the configuration when clamping zoom and when toggling double-tap zoom in/out.
- `ComicZoomScrollView` provides an iOS-only `UIScrollView` bridge for zoomable comic page hosting while the macOS package build keeps the SwiftUI fallback path.
- `ComicReaderViewModel` can receive cached image assets, expose the current page image by URL, merge image-backed URLs into the prefetch cache state, and update rendered image assets independently from gesture/page state.
- `ComicCachedImageView` renders decodable cached image bytes through platform image views on Apple platforms and retains the existing placeholder fallback for pending or undecodable pages.
- `ImageMemoryCache` keeps a deterministic byte-limited in-memory cache for `CachedImageAsset` values, updates recency on access, rejects oversized entries, and evicts least-recently-used images first.
- `ImageProgressiveLoader` resolves image pages from memory first, then GRDB disk cache with memory backfill, then reports `networkRequired` so the caller can hand off to the existing injectable fetcher path without mixing network code into UI state.
- `CachedImageSizeDecoder` decodes cached image bytes into pixel dimensions through ImageIO while reporting invalid or unsupported data without logging image bodies.
- `ComicLongImageSlicer` builds deterministic long-image slice plans from decoded image dimensions without coupling the reader model to a concrete image decoder.
- `ComicCachedImageSlicePlanner` bridges cached image assets to long-image slice plans, includes decoded sizes for successful pages, and reports missing-cache or undecodable-image issues for omitted pages.
- Long-image slice plans include source page index/URL, image width, y offsets, slice heights, slice index, and total slice count.
- `CachedImageAsset` stores source id, image URL, content type, binary payload, cached time, and byte count.
- Image cache backup is opt-in: `exportBackup` and `exportBackupFileSet` omit image bytes by default, include them only when `includeImageCache` is true, restore them through `importBackup`/`importBackupFileSet`, and classify `imageCache.json` as synthetic compatibility.
- GRDB image cache supports:
  - save/update by URL
  - fetch by URL
  - list by source id
  - cleanup by source/time
  - total byte count
  - newest-first byte budget pruning
- `ImageCacheDiskPressurePruner` converts normal, warning, and critical disk-pressure levels into deterministic byte targets, reports planned bytes-to-free, and executes pruning through the existing newest-first image cache repository path.

Deferred until comic expansion:

- Device-level UIScrollView gesture tuning against real iPhone/iPad hardware.

## Subscription Sources

Current implemented behavior:

- `SubscriptionSourceEnvelope` preserves raw subscription source JSON and unknown fields.
- Known fields:
  - `id`
  - `name`
  - `title`
  - `sourceName`
  - `url`
  - `sourceUrl`
  - `feedUrl`
  - `sourceGroup`
  - `group`
  - `groupName`
  - `kind`
  - `type`
  - `sourceType`
  - `enabled`
  - `isEnabled`
  - `enable`
- `SubscriptionFeedParser` normalizes synthetic RSS, Atom, and JSON feeds into `SubscriptionFeed` and `SubscriptionItem`.
- Parsed item fields include title, URL, summary, and publish/update timestamp.
- GRDB subscription source persistence stores raw JSON plus query metadata.
- Android backup `rssSources.json` entries are imported as `SubscriptionSourceEnvelope` values, persisted through GRDB, and preserved through backup file-set export.
- Android backup `sourceSub.json` entries are imported as separate `RuleSubscriptionEnvelope` values, persisted through GRDB, and preserved through backup file-set export.
- `ReadUI` exposes `SubscriptionManagementViewModel` and `SubscriptionManagementView` for local subscription source search, enable/disable, import/export, raw-preserving edit/delete, conflict preview, pasted/sample RSS/Atom/JSON feed preview, refreshed item listing, unread filtering, read/unread toggles, and item deletion without network execution.
- GRDB stores parsed subscription feed items with source id, title, URL, summary, publish time, fetch time, read flag, and read timestamp.
- `SubscriptionRefreshService` runs injected/mock fetchers, parses RSS/Atom/JSON through `SubscriptionFeedParser`, persists items, records refresh logs, and refuses disabled sources without sending default network traffic.
- Repeated refreshes update item metadata while preserving existing read state and read timestamps for stable item URLs.
- `subscription_refresh_queue` rows track source id, priority, pending/running/succeeded/failed/cancelled status, enqueue/start/finish timestamps, and short messages.
- `BackgroundScheduler` plans subscription refresh claims and stale-running cancellation alongside book updates and chapter caches.
- `SubscriptionOPMLCodec` imports synthetic OPML outlines into subscription source envelopes, maps nested outline text/category into source groups, preserves outline attributes under `opmlAttributes`, and exports current subscription sources as OPML.

Deferred until subscription expansion:

- Full RSS/Atom namespace handling, feed pagination, real scheduling execution, WebView-required feeds, and source-specific rules.
- Real network refresh execution, subscription item reader/detail surface, and cross-device conflict handling.
- Android rule/source subscription refresh execution and merge behavior with locked golden outputs.

## Book Source Management UI Core

Current implemented behavior:

- `ReadUI` exposes a SwiftUI `BookSourceManagementView`.
- `BookSourceManagementViewModel` loads book sources from `CompatibilityRepository`.
- Import accepts Android-compatible single-object, array, BOM-trimmed, `sourceUrls` subscription-with-fetcher, common wrapped source JSON, and legacy `ruleSearchUrl` / `ruleFindUrl` source JSON through `BookSourceCollection`; it recovers complete prefix items from truncated top-level source arrays, and reports missing `bookSourceUrl` or unrecoverable truncated JSON as invalid source input instead of exposing a Foundation decoding error.
- Export returns an Android-compatible source array JSON.
- `BookSourceJSONDocument` implements SwiftUI `FileDocument` for `.json` import/export.
- The view exposes file importer, file exporter, search, enable toggle, row deletion, and selected-row deletion.
- List rows expose source name, source URL, group, and enabled state.
- Search filters by name, URL, or group.
- Toggle updates the raw `enabled` field and persists it through GRDB.
- Delete removes the raw source row from GRDB.
- `BookSourceEditorDraft` edits name, source URL, group, search URL, and enabled state while preserving all rule fields and unknown Android fields.
- `BookSourceManagementViewModel` can save editor drafts back through GRDB without changing the storage id of an existing row.
- Group summaries count total and enabled sources per group, with an explicit ungrouped bucket.
- Import conflict preview classifies incoming sources as `create` or `overwrite` before persistence.
- Source debug output can render a local search request from `searchUrl` and records method, URL length, header count, and body byte count without executing a network request.
- Android-style source runtime debug is available from the same ViewModel: ordinary keys run search then first-result detail/TOC/content, absolute URLs run detail/TOC/content, `++url` runs TOC/content, and `--url` runs content, with every network request and parser phase stored in `SourceTrace` for the trace viewer.
- `BookSourceManagementView` exposes a New/Edit sheet for source fields, a group summary strip, a conflict confirmation prompt before overwrite imports, and a per-row debug entry point.

Deferred until iOS app shell expansion:

- iCloud/WebDAV import/export flows.
- Full iPhone/iPad visual QA for edit sheet, group summary, import conflict prompt, empty/loading polish, and richer rule debug output presentation.

## Compatibility Import Center UI Core

Current implemented behavior:

- `ReadUI` exposes a SwiftUI `CompatibilityImportCenterView`.
- `CompatibilityImportCenterViewModel` wraps `CompatibilityImportRouter` for user-facing file imports.
- The import center accepts `.json` and `.zip` files through SwiftUI file importer.
- The import center requires an explicit authorized-content confirmation before any user-controlled source, TTS, replace, or backup payload is routed into persistence.
- File selection prepares a non-persistent preview first; the user-facing commit path then applies an `overwrite`, `merge`, `skip`, or `keep both` restore strategy.
- The preview summarizes incoming, new, and conflicting core compatibility assets for book sources, TTS engines, and replace rules.
- The preview also exposes per-asset details with asset type, stable id, display name, and create/overwrite resolution for book sources, TTS engines, and replace rules.
- Imported payloads can route to book sources, TTS engines, replace rules, Android backup envelope JSON, or Android backup zip import paths.
- `CompatibilityImportIngressPayload` routes share-extension data, URL Scheme base64/text payloads, clipboard text, and remote URL payloads through the same compliance-gated preview/commit path.
- Remote URL ingress requires an explicit injected fetcher; the import center does not perform default network fetching.
- URL Scheme import maps `kind=bookSource|tts|replace` hints to Android backup-compatible file names before routing.
- The iOS app scaffold registers `read`, `readios`, and `legado-ios` URL schemes in `Info.plist`.
- `ReadAppRootView` handles opened URLs by routing to the Backup import center; it blocks preview before first-launch compliance acceptance and prepares a non-persistent pending import after acceptance.
- `ReadShareImport` provides a shared app group payload store and URL builder for share-extension handoff without importing automatically.
- The iOS app scaffold includes a native Share Extension target that accepts one text, web URL, or file item, writes the payload to `group.com.huan.read`, and wakes the main app with `read://import?sharedImportID=...`.
- Shared import payloads are removed after the main app successfully prepares an in-memory pending preview.
- Duplicate Android book sources can be preserved with storage-only `#import-copy-N` IDs while retaining the original raw JSON and exportable `bookSourceUrl` fields.
- The latest import result is summarized into non-sensitive count rows for book sources, TTS engines, replace rules, bookmarks, read progress, settings, and WebDAV configs, plus migration-note counts when merge/keep-both strategies emit diffs.
- Ambiguous JSON is reported as an error and is not imported.
- The app shell Backup section hosts the import center alongside WebDAV sync controls.

Deferred until iOS app shell expansion:

- Richer per-row conflict dialogs and visual QA.

## TTS Engine Management UI Core

Current implemented behavior:

- `ReadUI` exposes a SwiftUI `TtsEngineManagementView`.
- `TtsEngineManagementViewModel` loads TTS engines from `CompatibilityRepository`.
- Import accepts Android-compatible single-object or array `httpTTS.json` content.
- Export returns an Android-compatible TTS engine array JSON.
- `TtsEngineJSONDocument` implements SwiftUI `FileDocument` for `.json` import/export.
- The view exposes file importer, file exporter, search, enable toggle, row deletion, selected-row deletion, and local request rendering for test actions.
- List rows expose engine name, URL, method, voice, and enabled state.
- Search filters by name, URL, or voice.
- Toggle updates raw `enabled`, `isEnabled`, and `enable` fields and persists the engine through GRDB.
- Delete removes the raw TTS engine row from GRDB.
- `TtsEngineEditorDraft` edits name, URL, method, body, charset, content type, voice, speed, pitch, volume, and enabled state while preserving unknown Android fields and existing Android-style aliases where present.
- `TtsEngineManagementViewModel` can save editor drafts back through GRDB without changing the storage id of an existing row.
- Import conflict preview classifies incoming engines as `create` or `overwrite` before persistence.
- Request debug output records method, URL length, header count, body byte count, and charset without executing a network request.
- `TtsEngineManagementView` exposes a New/Edit sheet for engine fields, a conflict confirmation prompt before overwrite imports, and a per-row debug entry point.
- The app shell TTS section hosts `TtsEngineManagementView`.

Deferred until iOS app shell expansion:

- Optional real network test execution with user confirmation and visual QA for the edit sheet, import conflict prompt layout, and richer request debugging output presentation.

## Replace Rule Management UI Core

Current implemented behavior:

- `ReadUI` exposes a SwiftUI `ReplaceRuleManagementView`.
- `ReplaceRuleManagementViewModel` loads replace rules from `CompatibilityRepository`.
- Import accepts Android-compatible single-object or array `replaceRule.json` content.
- Export returns an Android-compatible replace rule array JSON.
- `ReplaceRuleJSONDocument` implements SwiftUI `FileDocument` for `.json` import/export.
- The view exposes file importer, file exporter, search, enable toggle, row deletion, selected-row deletion, and local purify-output rendering for test actions.
- List rows expose rule name, pattern, replacement, order, scope, group, regex flag, and enabled state.
- Search filters by name, pattern, replacement, group, or scope.
- Toggle updates raw `enabled` and `isEnabled` fields and persists the rule through GRDB.
- Delete removes the raw replace rule row from GRDB.
- `ReplaceRuleEditorDraft` edits name, pattern, replacement, order, regex flag, enabled flag, scope, and group while preserving unknown Android fields and existing Android-style aliases where present.
- `ReplaceRuleManagementViewModel` can save editor drafts back through GRDB without changing the storage id of an existing row.
- Group summaries count total and enabled rules per group, with an explicit ungrouped bucket.
- Import conflict preview classifies incoming rules as `create` or `overwrite` before persistence.
- Rule-level debug output records scope, skipped reason, changed flag, and sanitized trace lines for a single sample input.
- `ReplaceRuleManagementView` exposes a New/Edit sheet for rule fields, a group summary strip, a conflict confirmation prompt before overwrite imports, and a per-row debug entry point.
- The app shell Purify section hosts `ReplaceRuleManagementView`.

Deferred until iOS app shell expansion:

- Visual QA for the edit sheet, group summary presentation, import conflict prompt layout, and richer rule debugging output presentation.

## Rule Expression Seed

Known parser kinds:

- `defaultRule`
- `css`
- `xpath`
- `jsonPath`
- `regex`
- `javascript`
- `unknown`

Current implemented behavior:

- Detect parser kind from rule text.
- Parse a Codable AST through `RuleTokenizer`:
  - fallback groups separated by `||`
  - concat atoms separated by `&&`
  - replacement filters using `##pattern##replacement`
  - template variables before AST construction
  - parser kind list for all atom expressions
  - escaped operator markers using `\||`, `\&&`, and `\##`
  - top-level operator splitting that ignores `||`, `&&`, and `##` inside quoted/bracketed/grouped expressions
  - JavaScript rules are kept as a single atom so `||` inside JS expressions is not treated as fallback
- Execute a minimal JSONPath subset for synthetic fixtures:
  - `$`
  - `$.field`
  - `$.items[*]`
  - `$.items[*].field`
  - `$.items[0].field`
  - `$.items[-1].field`
  - `$.items[0:2].field`
  - `$.items[-2:].field`
  - `$.items[0,2].field`
  - `$.*.field` and `$[*].field` object/array wildcard selectors
  - `$[0].field`
  - `$['field']` and `$["field"]`
  - `$['items'][0]['title']`
  - `$['meta']['fieldA','fieldB']` key unions
  - `$.object['field'].name` dot-plus-bracket selectors
  - bracket keys containing dots, hyphens, and escaped quotes
  - `$.items[?(@.field=='value')].field` and `$.items[?(@['field']!='value')].field`
  - numeric filters such as `$.items[?(@.rank>=2)].field`
  - truthy field filters such as `$.items[?(@.enabled)].field`
  - `$..field` recursive descent
  - `$..items[0].field` recursive descent with array selectors
- Evaluate a minimal Regex subset:
  - `regex:<pattern>`
  - returns the first capture group when present
  - returns the whole match when no capture group exists
  - intended for text values selected by JSONPath or literal rule context
- Evaluate a minimal CSS subset on synthetic XML-ish markup:
  - `@css:tag`
  - `@css:.class`
  - `@css:#id`
  - `@css:tag.class`
  - `@css:tag#id`
  - `@css:tag[attr]`
  - `@css:tag[attr='value']`
  - `@css:selector@attribute`
  - `@css:selector@text`
  - `@css:selector@html`
  - `@css:selector@outerHtml`
- Evaluate a minimal XPath subset on synthetic XML-ish markup:
  - `//tag`
  - `//tag[@class='value']`
  - `//tag[@id='value']`
  - `//tag[contains(@class,'value')]`
  - `//tag/@attribute`
  - `//tag[@id='value']/@html`
  - `//tag[@id='value']/@outerHtml`
- Evaluate a limited operator subset for synthetic fixtures:
  - `left||right` fallback, returning the first non-empty result.
  - `left&&right` concatenation.
  - `base##pattern##replacement` replacement filter.
  - multiple replacement filters on one atom.
  - JSONPath bracket keys may contain `||`, `&&`, and `##` without being split as operators.
  - `{{var}}` and `{var}` template variables from `RuleContext`.
  - concat default-rule whitespace is preserved, so `field&& literal` keeps the leading separator.
  - `RuleContext(page:)` injects `page`, `pageNo`, and zero-based `pageIndex` variables.
- Evaluate a limited JavaScriptCore subset for synthetic fixtures:
  - `js:<expression>` returns expression output.
  - `@js:<statements>` may set `output` to return a value.
  - `input` and `result` expose the current JSON value.
  - `vars` is seeded from `RuleContext.templateVariables`, including stored values.
  - Android-style `get(key)` and `put(key, value)` helpers are available, and changed string variables persist back to `RuleContext` for later rules.
  - Android-style `book.getVariable(key)` reads stored book variables and `source.getVariable()` reads the persisted source variable supplied by the repository/app shell.
  - `java.ajax`, `java.webView`, `java.file`, and `java.cookie` are explicitly disabled in the compatibility sandbox.
- Return rule debug results through `RuleEvaluator.debugStrings`:
  - evaluated string values on success
  - parser kind list
  - output count
  - captured error string on failure
  - no response body text is included in debug events
- Normalize search results from `ruleSearch.bookList`, `ruleSearch.name`, and `ruleSearch.author`.
- Normalize optional `ruleSearch.kind`.
- `ruleSearch.bookList` accepts JSONPath lists and HTML CSS/XPath list selectors; HTML list selectors are evaluated as element `outerHTML` fragments so per-item `name`, `author`, `kind`, and `bookUrl` rules can run against each selected node.
- Preserve replacement whitespace in `##pattern##replacement` rules.

## Detail / TOC / Content Normalization

Current implemented behavior:

- `ruleBookInfo` fields:
  - `name`, `bookName`, `title`
  - `author`
  - `kind`, `category`
  - `coverUrl`, `coverURL`, `cover`
  - `intro`, `description`
  - `latestChapterTitle`, `latestChapter`, `lastChapter`
  - `updateTime`, `lastUpdateTime`
- `ruleToc` fields:
  - `chapterList`
  - `chapterName`, `name`, `title`
  - `chapterUrl`, `url`
- `ruleToc.chapterList` accepts JSONPath lists and HTML CSS/XPath list selectors; HTML list selectors are converted to per-node `outerHTML` fragments before chapter title/URL rules run.
- `ruleContent` fields:
  - `content`, `text`
  - `nextContentUrl`, `nextUrl`, `nextPage`
  - `image`, `imageUrl`, `imageUrls`, `images`
- `SourcePipeline.readingLoad` executes a detail -> TOC -> content chain and returns:
  - normalized `SourceBookInfo`
  - normalized `[SourceChapter]`
  - selected chapter
  - normalized `SourceChapterContent`
- When no chapter URL is provided, reading load selects the first chapter with a URL.
- When a chapter URL is provided but not present in the TOC, reading load still attempts content loading for that URL with an empty-title synthetic selected chapter.
- `SourceURLResolver` resolves Android-style relative and scheme-relative URLs against source/book/TOC/chapter bases, ignores inline URL-option suffixes on bases, preserves `data:` URLs, drops `javascript` pseudo URLs, and recovers obvious scheme-missing host bases before requests reach URLSession.
- `SourceChapterContent.kind` classifies normalized output as:
  - `text`
  - `image`
  - `mixed`
  - `empty`
- `SourceChapterContent.imageChapter` exposes ordered image pages and next-page URL when image URLs exist.
- `SourceChapterListPage` wraps one TOC page with chapters plus an optional next page URL.
- `SourceExploreNormalizer` uses the same list-rule evaluator for JSONPath and HTML CSS/XPath `exploreList`, `bookList`, tabs, and categories, letting discover item fields normalize from selected HTML node fragments.
- `SourceChapterListPage.merged` combines TOC pages and reindexes chapter order, with optional reverse ordering.
- `SourcePipeline.chapterPages` follows synthetic TOC next-page URLs up to a caller-provided page limit and protects against loops.
- `SourceChapterContent.merged` combines followed chapter pages into one text/image payload.
- `SourcePipeline.contentPages` follows synthetic `nextPageURL` values up to a caller-provided page limit.
- Multi-page content loading preserves an unresolved next URL when the limit stops fetching and clears it after all known pages are consumed.
- Multi-page content loading protects against loops by tracking visited URLs.
- `SourceFailureKind` classifies source failures as HTTP status, decoding, unsupported rule syntax, missing rule, empty content, or unknown.
- `SourceFailure` carries the source identity, source name, message, optional HTTP status code, and classified kind for UI/debug/reporting surfaces.
- `SourcePipeline.validatedContent` detects empty normalized content and records an `emptyContent` trace event.
- `SourcePipeline.classifyFailure` maps pipeline and rule errors into a stable `SourceFailure`.

## Source Golden Output Runner

Current implemented behavior:

- `SourceGoldenOutputRunner` accepts a source, a fixture object, and a source output kind:
  - `search`
  - `detail`
  - `toc`
  - `content`
- Fixture input contract:
  - `input.mockResponse`
  - `androidExpected`
- Normalized outputs are converted to `JSONValue` before comparison.
- `DiffReport` entries classify differences as `field`, `request`, `body`, or `migration` diffs with stable JSON-style paths such as `$.name` or `$.chapters[0].title`.
- Search golden output now emits normalized `bookURL` alongside `name`, optional `author`, and optional `kind`, so Android golden comparison catches missing or mismatched detail links instead of only comparing display labels.
- Current smoke coverage verifies empty diffs for existing source search/detail/TOC/content fixtures, HTML CSS/XPath list selectors for search/TOC/explore node normalization, and a non-empty field diff for a changed expected value.
- Android golden collection planning is machine-checked through `docs/compatibility/android-golden/planned-cases.json` and `.taskmaster/scripts/android-golden-plan.py`.
- Android golden collection bundle export is machine-checked through `.taskmaster/scripts/export-android-golden-bundle.py`, which copies planned synthetic fixtures, creates Android output placeholders, writes bundle metadata, binds the bundle/contract/collector manifest/cases to the locked Android baseline SHA, records per-fixture SHA-256 and per-`androidExpected` canonical JSON SHA-256, and emits registration commands.
- The planned Android golden cases currently map 47 synthetic fixtures to 188 parity rows, including core book-source/TTS/replace-rule round-trip import summaries, multi-source search coordination, source retry/trace diagnostics, source request rendering, advanced source pipeline behavior, source explore/discover normalization, source switch, Android-style TTS, TTS playback/management planning, replace field-alias/scope/conversion fixtures, settings XML parsing, backup migration/reporting/export coverage, backup file classification, migration asset import/preview coverage, bookshelf/update/cache scheduling/execution behavior, local TXT/EPUB import and remote-resource cache behavior, subscription/RSS/OPML refresh behavior, comic reader/image cache behavior, rule operator splitting, and Web login cookie/completion/trace coverage, but they do not prove behavior until output files are collected from the locked Android artifact/source baseline and registered into `docs/compatibility/android-golden/manifest.json`.

Deferred until source pipeline expansion:

- Refresh-current/after/all semantics for already persisted TOC records.
- Empty content recovery policy beyond detection/classification.
- Artifact-bound Android verification for image chapter layout handoff into cache and comic reader flows.

## Multi-Source Search Coordination

Current implemented behavior:

- Search a list of enabled book sources through one pipeline.
- Aggregate successful search hits with source id and source name.
- Capture source failures without aborting the whole search batch.
- `SourceSearchOptions` supports:
  - page number for source request rendering
  - enabled-only filtering
  - source group filtering
  - result deduplication by normalized title/author/kind
  - stable sorting by source custom order or title
- Search hits include source group, source order, and result order for later UI ranking.
- Batch results include skipped source ids for disabled or filtered-out sources.
- Android `SearchActivity` presents search results outside the bookshelf surface, backed by `SearchViewModel.searchBookLiveData`; iOS mirrors this with a standalone `HomeBookSearchResultsView`, so the bookshelf home keeps only the search entry and shelf rows.
- Android `SearchBook` is unique/equal by `bookUrl` while still carrying `origin`/`originName`; iOS keeps URL-based bookshelf duplicate detection for persistence, but scopes the visible add-to-bookshelf button state to the selected source result origin so one source option does not mark sibling origin controls as added.
- Classify current failures:
  - HTTP status
  - JSON decoding
  - transport failures
  - unsupported rule syntax
  - missing rule
  - unknown fallback
- Failure rows now carry a stable `SourceFailureKind` in addition to the legacy message string.
- Skip disabled sources.

Deferred until scheduler expansion:

- True concurrent execution.
- Source-type filtering beyond current enabled/group filters.
- Coordinator-level retry tuning and timeout policy overrides.

## Source Switch And Chapter Matching

Current implemented behavior:

- `SourceSwitchRequest` records current source id, book title, author, current chapter title, and whether the current source is allowed.
- `SourceSwitchCandidate` can be created directly or from a `SourceSearchHit` plus loaded TOC chapters.
- `SourceSwitchMatcher` excludes the current source by default.
- Candidate ranking combines:
  - Android-style per-book source score from `SourceConfig.getBookScore(origin, name, author)`
  - Android-style cumulative source score from `SourceConfig.getSourceScore(origin)`
  - normalized book title score
  - normalized author score
  - chapter match score
  - Android-style current-chapter word count fields when available
  - `sourceOrder` as a deterministic tie-breaker
- `SourceSwitchRankingPreferences` centralizes the score keys shared by the matcher and GRDB repository, matching Android's `origin + name + author` book-score identity while preserving cumulative source scores beyond `-1...1`.
- Chapter matching supports:
  - exact normalized title match
  - same first Arabic chapter number, such as `第001章` and `第1章`
  - Chinese numeral chapter labels such as `第十二章`, `第二十回`, `第一百零二章`, digit-style `第一〇二章`, traditional `第兩百節`, financial numerals such as `第壹佰零贰章`, and full-width digits such as `第０１２章`
  - volume-aware matching such as `第二卷 第十二章`, preferring a candidate with the same volume and chapter, while allowing no-volume candidates as fallback
  - contains/contained normalized title match
  - fallback to the first chapter when no chapter matches
  - missing result when a candidate has no chapters
- The matcher does not perform network requests, mutate bookshelf rows, or claim that an Android source-switch result is behavior-equivalent.
- `SourceSwitchHistoryEntry` records source switch before/after pointers, matched chapter kind, score, and switch time.
- `SourceSwitchRollbackPlan` restores the previous source id, source name, book URL, and chapter pointer from a history entry.
- `CompatibilityRepository.recordSourceSwitch` persists the history entry in GRDB, updates the bookshelf row to the selected source/book URL, and replaces stale cached TOC rows for the selected source.
- `CompatibilityRepository.sourceSwitchHistory` reads persisted source switch entries by book id or globally, and `latestSourceSwitchHistory` exposes the newest entry for one-tap restore-source surfaces.
- `CompatibilityRepository.rollbackSourceSwitch` applies the rollback plan to the bookshelf row.
- `CompatibilityRepository.saveSourceSwitchBookScore` stores per-book user scores as `-1`, `0`, or `1`, adjusts cumulative source score by the delta, and exposes `sourceSwitchRankingPreferences` for automatic source switch sorting.
- `SourceSearchResult` preserves normalized search result `bookURL` values from Android-style `bookUrl`, `bookURL`, `url`, `href`, `detailUrl`, or `detailURL` rules.
- `SourceSwitchCoordinator` skips the current source by default, searches alternate sources, loads detail when `ruleBookInfo` exists, loads TOC pages, classifies candidate failures, and ranks confirmable source-switch candidates through `SourceSwitchMatcher`.
- `ChapterSourceReplacementResolver` mirrors Android single-chapter source replacement by fetching a selected alternate-source chapter, following content pagination, saving the target TOC and cached replacement content, and leaving the shelf book source id/book URL and whole-book source-switch history untouched.
- Reader progress migration mirrors Android `BookHelp.getDurChapter` matching, including numeric chapter remapping, pure-title matching, and cleanup of leading/trailing bracketed chapter-title affixes such as `【加更】`.
- `BookshelfAutoSourceSwitchResolver` mirrors Android reader auto source switch fallback by honoring `autoChangeSource`, searching/ranking alternate sources, validating the matched chapter content before switching, rejecting empty-content candidates, recording normal source-switch history, caching the readable chapter, and migrating reading progress so restore-source rollback remains available.
- `BookshelfBatchSourceSwitchResolver` mirrors Android bookshelf management batch change-source by skipping local/current-source books, precise-searching the selected target source by title/author, loading detail and TOC, recording normal source-switch history, replacing target TOC rows, migrating reading progress, and keeping restore-source rollback available.
- `BookshelfManagementViewModel` and `BookshelfManagementView` expose the batch source-switch path from the bookshelf management surface with enabled-source selection, selected-book validation, completion summary, batch restore-source action, and trace handoff into `ReadSourceTraceStore`.
- `ReadAppShell` wires a reader toolbar action to a single-chapter replacement sheet; selecting a candidate refreshes `TextReaderViewModel` with the replacement chapter content while appending source trace rows.
- `ReadAppShell` also attempts the bookshelf auto source switch resolver when opening a network shelf book fails to load readable content from its current source, then opens the validated replacement chapter and appends the combined trace.
- `ReadUI` exposes `SourceSwitchConfirmationViewModel` and `SourceSwitchConfirmationView` for ranked candidate selection, skipped candidate display, confirm, and restore-source actions.
- Smoke tests exercise source switch score ranking, cumulative source score preservation, default candidate selection, skipped candidate display, confirmation persistence, bookshelf source/book URL update, latest-history preload, chained restore-source rollback, rollback restore, reader document refresh, single-chapter replacement cache behavior, reader auto-switch fallback with content validation, and bookshelf batch source switch/restore management entry/persistence/rollback.

Deferred until Android baseline/golden expansion:

- Android source switch scoring parity against a locked baseline artifact.
- Android source switch confirmation UI behavior parity against a locked baseline artifact.

## Explore / Discover Pipeline

Current implemented behavior:

- Build explore requests through `SourceRequestBuilder.exploreRequest`.
- Preserve raw explore response access through `SourcePipeline.exploreValue`.
- Normalize discover items through `SourceExploreNormalizer`.
- Normalize discover pages through `SourceExplorePage`.
- Normalize page-level section titles from `pageSectionTitle`, `sectionTitle`, `section`, `groupTitle`, or `header`.
- Normalize item-level section titles from `itemSectionTitle`, `sectionTitle`, `section`, `groupTitle`, or `header`.
- Propagate a page section title to items that do not define an item-specific section title.
- Normalize next-page URLs from `nextExploreUrl`, `nextExploreURL`, `nextDiscoverUrl`, `nextUrl`, or `nextPage`.
- Expose single-page discover output through `SourcePipeline.explorePage`.
- Expose multi-page discover merge through `SourcePipeline.explorePages`.
- `SourcePipeline.explorePages` follows synthetic `nextPageURL` values up to a caller-provided page limit.
- Merged discover pages preserve item order and keep an unresolved `nextPageURL` when the page limit stops fetching.
- Normalize multi-tab discover catalogs through `SourceExploreTab`.
- Normalize root and tab-scoped category trees through `SourceExploreCategory`.
- Preserve nested category children with title, URL, style, and child categories.
- Normalize Android-style discover style hints on pages, tabs, categories, and items from `pageStyle`, `tabStyle`, `categoryStyle`, `itemStyle`, `style`, `layout`, `displayStyle`, or `discoverStyle`.
- Accepted rule containers:
  - `ruleExplore`
  - `ruleDiscover`
  - `ruleExploreList`
- Accepted list fields:
  - `exploreList`
  - `bookList`
  - `list`
  - `items`
- Accepted discover catalog fields:
  - tabList/tabs/exploreTabs/discoverTabs
  - categoryList/categories/classifyList/groups
  - categoryChildren/children/childList/subCategories/subCategoryList/subList
- Accepted item fields:
  - title/name/bookName
  - url/bookUrl/href
  - kind/category
  - coverUrl/coverURL/cover
  - intro/description
- Explore context exposes `explore`, `page`, `pageNo`, and zero-based `pageIndex`.

Deferred until discover expansion:

- Android discover UI placement rules beyond normalized style metadata.

Deferred until Android baseline/golden expansion:

- Full Legado Default rules.
- Full Android JavaScript shim parity beyond the covered expression/statement/variable-persistence subset, timeout enforcement, and side-effect APIs.
- Full HTML parsing, CSS selector support, XPath axes/functions, attributes, and Android parser edge cases.
- Android golden verification for the implemented `@Json:` / `@XPath:` / `@CSS:` parser-prefix subset.
- Android golden verification for the implemented `@@` forced-default parser escape subset.
- Full Android Regex edge cases, flags, escaping, and parser precedence.
- Full Android JSONPath filter grammar beyond the covered truthy, equality/inequality, and numeric-comparison subset.
- Full Android JSONPath union grammar beyond the covered index/key union subset.
- Android golden verification for the implemented `@put:{...}` / `@get:{key}` / `@get:key` variable-cache subset.
- Remaining variable edge cases, paging edge cases, nested operator precedence beyond the covered top-level split cases, and full Android edge-case parity for `##`, `&&`, and `||`.
