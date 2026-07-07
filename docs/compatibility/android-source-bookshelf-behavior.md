# Android Source / Bookshelf Behavior Notes

Date: 2026-07-07

This note records the local Android Legado code paths used to align the iOS
source, bookshelf, add-to-shelf, source-switch, restore-source, and trace flows.
It is an implementation index, not a behavior-equivalence claim. Behavior
compatibility still depends on locked Android golden outputs.

## Android Reference Paths

| Area | Android path | Observed behavior |
| --- | --- | --- |
| Source callback events | `/tmp/legado-team/app/src/main/java/io/legado/app/model/SourceCallBack.kt` | Defines `ADD_BOOK_SHELF`, `DEL_BOOK_SHELF`, `START_READ`, `SAVE_READ`, `END_READ`, and button callback events used by book info and reader surfaces. |
| Book info source actions | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/info/BookInfoActivity.kt` | Copy/share/custom/author/title actions route through `SourceCallBack.callBackBtn` before the default UI action. |
| Reader add-to-shelf | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/read/ReadBookActivity.kt` | Adding a reader-only book to shelf triggers `SourceCallBack.ADD_BOOK_SHELF`; reader exit triggers `END_READ`. |
| Reader source switch | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/read/ReadBookViewModel.kt` | `changeTo` migrates the current `Book`, inserts target TOC, resets reader state, reloads content, and posts source-changed events. |
| Reader auto source switch | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/read/ReadBookViewModel.kt` | When enabled, searches alternate enabled sources, loads detail/TOC/content, takes the first readable candidate, then calls `changeTo`. |
| Whole-book source switch UI | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/changesource/ChangeBookSourceDialog.kt` | Selecting a search candidate loads target TOC, then calls back to `changeTo`; file-class sources skip TOC parsing. |
| Source switch candidate actions | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/changesource/ChangeBookSourceAdapter.kt`, `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/changesource/ChangeBookSourceViewModel.kt`, `/tmp/legado-team/app/src/main/java/io/legado/app/help/config/SourceConfig.kt` | Candidate rows expose good/bad score toggles. Long-press menu can top/bottom/edit/disable/delete a source. `SourceConfig.setBookScore` stores per-book score and updates cumulative source score for ranking. |
| Single-chapter source replacement | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/changesource/ChangeChapterSourceDialog.kt` | Loads a candidate source TOC for the selected book and swaps only the selected chapter content. |
| Source management sorting/filtering/group management | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/source/manage/BookSourceActivity.kt`, `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/source/manage/BookSourceViewModel.kt`, `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/source/manage/BookSourceSort.kt`, `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/source/manage/GroupManageDialog.kt`, `/tmp/legado-team/app/src/main/java/io/legado/app/data/entities/BookSourcePart.kt`, `/tmp/legado-team/app/src/main/java/io/legado/app/data/dao/BookSourceDao.kt` | Source lists can filter enabled/disabled/login/no-group/explore/group rows, sort by default/name/URL/weight/update/enabled/respond, reverse most sort directions, optionally group by source domain with invalid hosts last, split multi-group strings for group menus, assign no-group sources to a new group, rename a group across matching sources, and remove a group from matching sources. |
| Search result bookshelf state | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/search/SearchViewModel.kt` | Search result rows are considered already on shelf when the current shelf contains `name-author`, bare `name` for blank-author rows, or `bookUrl`; the check is not scoped to the result source. |
| Bookshelf group membership | `/tmp/legado-team/app/src/main/java/io/legado/app/data/entities/Book.kt`, `/tmp/legado-team/app/src/main/java/io/legado/app/data/entities/BookGroup.kt`, `/tmp/legado-team/app/src/main/java/io/legado/app/data/dao/BookDao.kt`, `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/manage/BookshelfManageActivity.kt` | Books store `group` as a `Long`; user groups are bitmask values, filters use `(group & :group) > 0`, move overwrites the group value, add ORs the selected group, and remove ANDs with the inverse. |
| Book identity/custom metadata preservation | `/tmp/legado-team/app/src/main/java/io/legado/app/help/book/BookExtensions.kt` | `Book.updateTo` carries reading position, group/order, `customCoverUrl`, `customIntro`, `customTag`, `canUpdate`, `readConfig`, and non-conflicting variables onto the replacement book. `Book.sync` keeps current progress, `canUpdate`, and `readConfig` during refresh. |
| Bookshelf batch source switch | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/manage/BookshelfManageViewModel.kt` | Skips local/current-source books, precise-searches the selected target source by title/author, optionally loads detail, loads TOC, calls `migrateTo`, and waits `batchChangeSourceDelay` between attempted books. |
| Bookshelf update flag | `/tmp/legado-team/app/src/main/java/io/legado/app/ui/book/manage/BookshelfManageViewModel.kt` | Batch toggling `canUpdate` updates selected books and clears the Android `updateError` type bit when updates are disabled. |
| Source JavaScript rules | `/tmp/legado-team/app/src/main/java/io/legado/app/model/analyzeRule/AnalyzeRule.kt` | `evalJS` binds `src`, `result`, `baseUrl`, `book`, `chapter`, and rule variables; `book.getVariable(key)` falls back through book/rule data. |
| Trace symbols | `/tmp/legado-team/app/src/main/java/io/legado/app/constant/AppPattern.kt` | Android debug lines use symbols such as `⇒`, `◇`, `┌`, `└`, and `≡` for printable trace rows. |
| App log storage | `/tmp/legado-team/app/src/main/java/io/legado/app/constant/AppLog.kt` and `/tmp/legado-team/app/src/main/java/io/legado/app/ui/about/AppLogDialog.kt` | `AppLog.put` ignores null messages, keeps newest entries first, trims the in-memory list around 100 entries, optionally shows a toast, writes debug logs only when `recordLog` enables `putDebug`, and exposes a clear action in the log dialog. |

## iOS Coverage Index

| Area | iOS implementation | Current validation |
| --- | --- | --- |
| Source callbacks | `BookshelfSourceActionCallbackResolver`, `BookshelfReaderLifecycleResolver`, `SourceCallbackExecutor` | `Bookshelf source action callback resolver`, reader lifecycle smoke coverage |
| Search result add-to-shelf | `BookshelfSearchResultAddResolver`, `HomeSearchResultsView`, `BookshelfManagementViewModel` | `Bookshelf search result add resolver`; result-row primary add state uses Android-style `bookUrl` / title-author / title bookshelf containment, while the source-origin menu remains scoped by source-origin ID so sibling source options do not all flip together. |
| Link/manual add-to-shelf | `BookshelfSourceLinkResolver`, `BookshelfHomeView` link sheet | `Bookshelf source link migration TOC`, app-shell add-book handoff smoke coverage |
| Source management sorting/filtering/group management | `BookSourceManagementViewModel`, `BookSourceManagementView` | `BookSourceManagementViewModel` smoke coverage now locks Android-style enabled/disabled/login/no-group/explore/group filters, weight/update/respond/enabled sorting direction, domain grouping with invalid hosts last, split multi-group summaries, no-group-to-new-group assignment, group rename, and group deletion. |
| Bookshelf group membership | `CompatibilityRepository`, `BookshelfManagementViewModel`, `BookshelfManagementView` | `Bookshelf group membership compatibility` smoke coverage locks single-group strings, comma/semicolon multi-group strings, Android numeric bitmask membership, add/remove membership actions, group filtering/counts, and delete-group migration without changing the current storage schema. |
| Reader add-to-shelf prompt | `BookshelfAddToShelfPromptResolver`, `HomeTextReaderContainer` | `Bookshelf add-to-shelf prompt resolver`, reader lifecycle smoke coverage |
| Source switch history/rollback | `CompatibilityRepository.recordSourceSwitch`, `rollbackSourceSwitch`, `BookshelfSourceRestoreResolver` | `Source switch golden fixture`, `Bookshelf source restore resolver` |
| Source switch candidate actions | `SourceSwitchConfirmationViewModel`, `SourceSwitchConfirmationView` | `Source switch confirmation` smoke coverage locks per-book score persistence, cumulative source score updates, source-order top/bottom actions, source edit/disable/delete, current-source delete auto-switch, and trace publication for scoring and source ordering. |
| Reader restore-source | `HomeTextReaderContainer.restoreBookSource` | `SmokeReaderTests` reader restore coverage |
| Bookshelf restore-source | `BookshelfHomeView.rollbackSourceSwitch`, `BookshelfManagementViewModel.restoreBooks` | `Bookshelf management batch source switch` smoke coverage |
| Reader auto source switch | `BookshelfAutoSourceSwitchResolver`, `HomeTextReaderContainer.readerAutoSourceSwitchAttempt` | `Bookshelf auto source switch resolver`; reader load failure smoke coverage |
| Bookshelf batch source switch | `BookshelfBatchSourceSwitchResolver`, `BookshelfManagementView` source picker | `Bookshelf batch source switch resolver`, `Bookshelf management batch source switch` |
| Single-chapter replacement | `ChapterSourceReplacementResolver`, reader replacement sheet | `Chapter source replacement resolver`, reader smoke coverage |
| Restore-source fallback chapter context | `SourceSwitchHistoryEntry`, `BookshelfSourceRestoreResolver` | Source-switch history stores the previous and target chapter title, URL, index, and base URL so restore-source can rebuild a readable fallback chapter when the old TOC cache has already been evicted. |
| Saved TOC chapter base URL | `SourceChapter.baseURL`, `CompatibilityRepository.saveShelfBookChapters`, `BookshelfSavedChapterContentResolver`, `SourcePipeline.content` | Saved chapter rows preserve the TOC response base URL and use it when reopening relative chapter links from cached/stored TOC rows, preventing bare relative paths from reaching transport. |
| Bookshelf update/custom metadata preservation | `BookshelfBookUpdateResolver`, `CompatibilityRepository.saveShelfBook` | `Bookshelf book update resolver` now locks preservation of `customCoverURL`, `customIntro`, `customTag`, `canUpdate`, `readConfig`, `variable`, pinned/order/read-time metadata, and unknown Android raw fields while refreshing source-owned title/author/kind/cover/intro/word/latest/TOC fields. |
| Source/book URL repair | `BookshelfBookURLRepairResolver`, `BookshelfHomeView.readerDestination` | `Bookshelf book URL repair resolver`; app-shell open path composes repair with cached/switch fallbacks |
| Source JavaScript rules | `JavaScriptRuleSandbox`, `RuleExpression`, `SourceContentNormalizer` | `JavaScript shim golden fixture`, `Source JavaScript chapterList rule`, book-variable update smoke coverage |
| Source/book operation trace viewer | `SourceTraceFormatter`, `ReadSourceTraceStore`, `SourceTraceViewer` | `Rule debug trace and source trace viewer`, app-shell trace smoke coverage; the store mirrors Android's practical 100-row cap for source/book operation traces, ignores empty runs, supports clear, honors `recordLog` through `logs.traceEnabled`, drops raw-page snapshots whose visible run rows were evicted by the cap, and deliberately does not claim to be Android's full global exception `AppLog`. |

## Alignment Rules

- Keep source/search/detail/TOC/content work on the shared `SourcePipeline`.
- Link/manual add-to-shelf mirrors Android order: an explicit Android URL-option `origin` is tried first, then an enabled base-URL source, then enabled `bookUrlPattern` sources; iOS `read://addBook` also maps query `sourceID`, `sourceUrl`, `bookSourceUrl`, or `origin` to the same explicit-origin step.
- Keep bookshelf mutations in `CompatibilityRepository` or narrow resolvers; UI views should orchestrate only.
- Preserve raw Android JSON and unknown fields when switching, adding, importing, or repairing books.
- When Android behavior mutates source/book identity, record normal source-switch history so restore-source remains available.
- Keep trace rows body-safe: record request metadata, phase markers, failures, and counts, but not full response bodies or credentials.
- Do not mark `Behavior Compatible = Yes` for these rows until locked Android golden outputs prove the matching behavior.
