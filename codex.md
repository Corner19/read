# Project: Read Compatibility Kit

This project is managed from `.taskmaster/docs/prd.md` and starts with compatibility audit before UI work.

## Core Goal

Implement an iOS-compatible foundation for Android Legado / 阅读 parity, starting with:

- Book source compatibility
- TTS engine compatibility
- Replace / purify rule compatibility
- Round-trip preservation of known and unknown fields
- Golden behavior tests with synthetic fixtures

Do not add built-in book sources, copyrighted content, DRM bypasses, captcha bypasses, cookies, tokens, or account data.

## Tech Stack

- Swift Package Manager
- Swift 6.2.3 currently verified locally
- SQLite through GRDB
- Core modules:
  - `ReadCompatibility`
  - `ReadSourceEngine`
  - `ReadSpeech`
  - `ReadPurify`
  - `ReadData`

## Taskmaster

Tasks are stored in `.taskmaster/tasks/tasks.json`.

The local TaskMaster CLI can read the tasks with:

```bash
taskmaster list
```

The local AI-backed `parse-prd` command currently needs missing provider keys, so the 57 tasks were seeded manually from the accepted implementation plan.

## Test Commands

Use these commands before marking any compatibility task complete:

```bash
.taskmaster/scripts/checkpoint-compatibility.sh
```

Equivalent expanded commands:

```bash
python3 ~/.codex/skills/prd-taskmaster/script.py validate-prd --input .taskmaster/docs/prd.md
swift build
swift run ReadCompatibilitySmokeTests
```

`swift test` is not the current gate because this local Swift toolchain does not expose `XCTest` or `Testing`; the smoke-test executable is the active test harness.

## Development Rules

- Keep compatibility logic testable before adding iOS UI.
- Store raw Android JSON and preserve unknown fields.
- Prefer round-trip tests for schema work.
- Prefer golden fixtures for behavior parity.
- Use synthetic or anonymized fixtures only.
- Keep changes scoped to the current TaskMaster task and checkpoint.
