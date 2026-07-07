# App Review Notes Draft

## Product Positioning

The app is an iOS-compatible reader inspired by Android Legado workflows. It imports user-provided reading rules and local files, but it does not ship with third-party sources or copyrighted content.

## Content Boundary

- No built-in book catalog.
- No default third-party source list.
- No public marketplace for sources.
- No DRM, paywall, or captcha bypass.
- Test fixtures use `.example.invalid` domains and synthetic text only.

## JavaScript Boundary

The compatibility layer uses a restricted JavaScriptCore sandbox for user-imported rule expressions. Unsafe bridge APIs such as network, WebView, file, and cookie side effects are blocked in the current compatibility sandbox.

## Web Login Boundary

WKWebView login support exists so users can authenticate to sources they are allowed to access. Cookies are source-scoped and trace output redacts sensitive headers.

## Network Boundary

The app allows arbitrary network loads because Android-compatible, user-imported book sources can target user-controlled HTTP or HTTPS endpoints that are not known at build time. The app does not bundle source URLs, does not provide a source marketplace, and does not bypass paywalls, DRM, or captcha.

## Backup And Sync

WebDAV is user-configured. The app acts as a client for user-owned endpoints and does not provide a bundled content service.

## Third-Party Dependencies

Swift Package Manager dependencies and their license/privacy manifest notices are listed in `docs/compliance/third-party-notices.md` and checked by `.taskmaster/scripts/third-party-compliance-audit.py`.

## Share Extension Boundary

The share extension stores one user-selected text or file payload in the local app group and opens the main app import flow. Shared web URLs open the main app bookshelf add flow. The main app still requires the authorized-content confirmation before anything is persisted.

## Review Checklist

- Privacy policy draft exists.
- Disclaimer draft exists.
- Privacy manifest exists.
- Third-party notices draft exists.
- ATS usage is documented for user-provided source compatibility.
- Share extension import remains local, compliance-gated, and non-automatic.
- Copyright/contact route is documented.
- TestFlight build must pass compatibility smoke tests, PRD validation, parity regression, and sensitive fixture scan.
