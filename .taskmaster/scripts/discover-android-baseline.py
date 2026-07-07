#!/usr/bin/env python3
import argparse
import base64
import json
import re
import sys
import urllib.error
import urllib.request
from datetime import date
from html.parser import HTMLParser
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"

REPOSITORY_API = "https://api.github.com/repos/gedoor/legado"
LATEST_RELEASE_API = "https://api.github.com/repos/gedoor/legado/releases/latest"
RELEASES_API = "https://api.github.com/repos/gedoor/legado/releases?per_page=20"
DOWNLOAD_PAGE = "https://gedoor.github.io/download"
MAINTAINER_RELEASE_API = "https://api.github.com/repos/gedoor/release"
MAINTAINER_RELEASE_BRANCH = "release"
MAINTAINER_RELEASE_CDN_META = "https://data.jsdelivr.com/v1/package/gh/gedoor/release@release"
MAINTAINER_RELEASE_CDN_BASE = "https://cdn.jsdelivr.net/gh/gedoor/release@release"

ANDROID_SOURCE_SIGNALS = {
    "settings.gradle",
    "settings.gradle.kts",
    "build.gradle",
    "build.gradle.kts",
    "gradlew",
    "app",
}


class LinkParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links = []
        self._current = None
        self._del_depth = 0

    def handle_starttag(self, tag, attrs):
        if tag == "del":
            self._del_depth += 1
            return
        if tag != "a":
            return
        attributes = dict(attrs)
        href = attributes.get("href")
        if href:
            self._current = {"href": href, "text": "", "struckThrough": self._del_depth > 0}
            self.links.append(self._current)

    def handle_data(self, data):
        if self._current is not None:
            text = data.strip()
            if text:
                self._current["text"] += text

    def handle_endtag(self, tag):
        if tag == "a":
            self._current = None
        elif tag == "del" and self._del_depth > 0:
            self._del_depth -= 1


def fail(message):
    print(f"android baseline discovery failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def request(url, timeout):
    request = urllib.request.Request(
        url,
        headers={
            "Accept": "application/vnd.github+json, text/html;q=0.9, */*;q=0.8",
            "User-Agent": "read-ios-baseline-discovery",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            body = response.read()
            return response.status, body, None
    except urllib.error.HTTPError as error:
        return error.code, error.read(), None
    except urllib.error.URLError as error:
        return None, b"", str(error.reason)


def request_json(url, timeout):
    status, body, error = request(url, timeout)
    if error:
        return {"url": url, "statusCode": status, "error": error}
    try:
        data = json.loads(body.decode("utf-8"))
    except json.JSONDecodeError as decode_error:
        return {"url": url, "statusCode": status, "error": f"invalid JSON: {decode_error}"}
    return {"url": url, "statusCode": status, "data": data}


def request_text(url, timeout):
    status, body, error = request(url, timeout)
    if error:
        return {"url": url, "statusCode": status, "error": error}
    return {"url": url, "statusCode": status, "text": body.decode("utf-8", errors="replace")}


def repository_summary(timeout):
    repo = request_json(REPOSITORY_API, timeout)
    if repo.get("error"):
        return {"url": REPOSITORY_API, "error": repo["error"], "statusCode": repo.get("statusCode")}
    data = repo.get("data", {})
    default_branch = data.get("default_branch") or "main"
    commit = request_json(f"{REPOSITORY_API}/commits/{default_branch}", timeout)
    contents = request_json(f"{REPOSITORY_API}/contents?ref={default_branch}", timeout)
    tags = request_json(f"{REPOSITORY_API}/tags?per_page=100", timeout)

    head = None
    if isinstance(commit.get("data"), dict):
        head = commit["data"].get("sha")

    root_entries = []
    if isinstance(contents.get("data"), list):
        root_entries = sorted(item.get("name") for item in contents["data"] if isinstance(item, dict) and item.get("name"))

    signals = sorted(set(root_entries) & ANDROID_SOURCE_SIGNALS)
    tag_names = []
    if isinstance(tags.get("data"), list):
        tag_names = [item.get("name") for item in tags["data"] if isinstance(item, dict) and item.get("name")]

    return {
        "url": REPOSITORY_API,
        "htmlUrl": data.get("html_url"),
        "statusCode": repo.get("statusCode"),
        "defaultBranch": default_branch,
        "head": head,
        "updatedAt": data.get("updated_at"),
        "pushedAt": data.get("pushed_at"),
        "rootEntries": root_entries,
        "sourceTreeSignals": signals,
        "sourceTreeUsableAsBehaviorBaseline": bool(signals),
        "tagsObserved": tag_names[:20],
    }


def latest_release_summary(timeout):
    release = request_json(LATEST_RELEASE_API, timeout)
    status_code = release.get("statusCode")
    data = release.get("data")
    if release.get("error"):
        return {"url": LATEST_RELEASE_API, "statusCode": status_code, "error": release["error"], "assets": []}
    if status_code == 404:
        return {"url": LATEST_RELEASE_API, "statusCode": status_code, "available": False, "assets": []}
    if not isinstance(data, dict):
        return {"url": LATEST_RELEASE_API, "statusCode": status_code, "available": False, "assets": []}

    assets = []
    for asset in data.get("assets", []) or []:
        if not isinstance(asset, dict):
            continue
        name = asset.get("name") or ""
        assets.append(
            {
                "name": name,
                "browserDownloadUrl": asset.get("browser_download_url"),
                "size": asset.get("size"),
                "contentType": asset.get("content_type"),
                "isApk": name.lower().endswith(".apk"),
            }
        )

    return {
        "url": LATEST_RELEASE_API,
        "statusCode": status_code,
        "available": True,
        "htmlUrl": data.get("html_url"),
        "tagName": data.get("tag_name"),
        "publishedAt": data.get("published_at"),
        "assets": assets,
    }


def release_asset_summary(asset, source, release=None):
    name = asset.get("name") or ""
    summary = {
        "name": name,
        "browserDownloadUrl": asset.get("browser_download_url"),
        "size": asset.get("size"),
        "contentType": asset.get("content_type"),
        "isApk": name.lower().endswith(".apk"),
        "source": source,
    }
    if release:
        summary["releaseTagName"] = release.get("tag_name")
        summary["releaseHtmlUrl"] = release.get("html_url")
        summary["releasePublishedAt"] = release.get("published_at")
        summary["releaseDraft"] = release.get("draft")
        summary["releasePrerelease"] = release.get("prerelease")
    return summary


def releases_summary(timeout):
    releases = request_json(RELEASES_API, timeout)
    status_code = releases.get("statusCode")
    data = releases.get("data")
    if releases.get("error"):
        return {"url": RELEASES_API, "statusCode": status_code, "error": releases["error"], "releases": [], "assets": []}
    if not isinstance(data, list):
        return {"url": RELEASES_API, "statusCode": status_code, "available": False, "releases": [], "assets": []}

    release_items = []
    assets = []
    for release in data:
        if not isinstance(release, dict):
            continue
        release_assets = []
        for asset in release.get("assets", []) or []:
            if not isinstance(asset, dict):
                continue
            summary = release_asset_summary(asset, "github-releases-list", release)
            release_assets.append(summary)
            assets.append(summary)
        release_items.append(
            {
                "tagName": release.get("tag_name"),
                "htmlUrl": release.get("html_url"),
                "publishedAt": release.get("published_at"),
                "draft": release.get("draft"),
                "prerelease": release.get("prerelease"),
                "assets": release_assets,
            }
        )

    return {
        "url": RELEASES_API,
        "statusCode": status_code,
        "available": True,
        "releaseCount": len(release_items),
        "releases": release_items,
        "assets": assets,
    }


def jsdelivr_hash_to_sha256(value):
    if not isinstance(value, str) or not value:
        return None
    try:
        digest = base64.b64decode(value, validate=True)
    except Exception:
        return None
    if len(digest) != 32:
        return None
    return digest.hex()


def maintainer_release_summary(timeout):
    commit = request_json(f"{MAINTAINER_RELEASE_API}/commits/{MAINTAINER_RELEASE_BRANCH}", timeout)
    metadata = request_json(MAINTAINER_RELEASE_CDN_META, timeout)

    commit_data = commit.get("data") if isinstance(commit.get("data"), dict) else {}
    files = metadata.get("data", {}).get("files") if isinstance(metadata.get("data"), dict) else []
    apk_candidates = []
    if isinstance(files, list):
        for item in files:
            if not isinstance(item, dict):
                continue
            name = item.get("name") or ""
            if not name.lower().endswith(".apk"):
                continue
            version_match = re.search(r"_(\d+\.\d+\.\d+)\.apk$", name)
            apk_candidates.append(
                {
                    "channel": "historical-maintainer-release",
                    "name": name,
                    "href": f"{MAINTAINER_RELEASE_CDN_BASE}/{name}",
                    "repository": "https://github.com/gedoor/release",
                    "branch": MAINTAINER_RELEASE_BRANCH,
                    "commit": commit_data.get("sha"),
                    "commitHtmlUrl": commit_data.get("html_url"),
                    "commitDate": (
                        commit_data.get("commit", {})
                        .get("committer", {})
                        .get("date")
                    ),
                    "version": version_match.group(1) if version_match else None,
                    "size": item.get("size"),
                    "sha256": jsdelivr_hash_to_sha256(item.get("hash")),
                    "requiresManualDownload": True,
                    "requiresLocalApkIntake": True,
                    "requiresChecksumCapture": True,
                    "autoLockable": False,
                    "note": (
                        "Maintainer-owned historical release repository candidate. "
                        "It is not the current download-page GitHub Releases asset; "
                        "download locally, validate the APK container, and review before lock."
                    ),
                }
            )

    return {
        "url": MAINTAINER_RELEASE_API,
        "repository": "https://github.com/gedoor/release",
        "branch": MAINTAINER_RELEASE_BRANCH,
        "statusCode": commit.get("statusCode"),
        "commit": commit_data.get("sha"),
        "commitHtmlUrl": commit_data.get("html_url"),
        "commitDate": commit_data.get("commit", {}).get("committer", {}).get("date"),
        "cdnMetadataUrl": MAINTAINER_RELEASE_CDN_META,
        "cdnStatusCode": metadata.get("statusCode"),
        "apkCandidates": apk_candidates,
    }


def download_page_summary(timeout):
    page = request_text(DOWNLOAD_PAGE, timeout)
    if page.get("error"):
        return {"url": DOWNLOAD_PAGE, "statusCode": page.get("statusCode"), "error": page["error"], "links": []}

    parser = LinkParser()
    parser.feed(page.get("text", ""))
    relevant = []
    for link in parser.links:
        href = link["href"]
        if re.search(r"(github|coolapk|lanzou|lanzoui|play\.google)", href, re.IGNORECASE):
            relevant.append({
                "text": link["text"],
                "href": href,
                "struckThrough": link.get("struckThrough") is True,
            })

    return {"url": DOWNLOAD_PAGE, "statusCode": page.get("statusCode"), "links": relevant}


def manual_artifact_candidates(download_page):
    candidates = []
    unavailable = []
    for link in download_page.get("links", []):
        href = link.get("href") or ""
        text = link.get("text") or ""
        channel = None
        note = None
        lower_href = href.lower()
        if "github.com/gedoor/legado/releases" in lower_href:
            channel = "github-releases-page"
            note = "Official download page link; API discovery currently found no APK assets to hash automatically."
        elif "coolapk.com/apk/io.legado.app.release" in lower_href:
            channel = "coolapk"
            note = "Official download page link; requires manual APK capture and local SHA-256 verification."
        elif "play.google.com/store/apps/details?id=io.legado.play.release" in lower_href:
            channel = "google-play"
            note = "Official download page link; APK extraction requires an approved workflow and local SHA-256 verification."
        elif re.search(r"lanzou|lanzoui|lanzoub", lower_href):
            channel = "lanzou-beta"
            note = "Official download page beta mirror link; requires manual APK capture and local SHA-256 verification."

        if channel:
            lead = {
                "channel": channel,
                "text": text,
                "href": href,
                "requiresManualDownload": True,
                "requiresChecksumCapture": True,
                "autoLockable": False,
                "note": note,
            }
            if link.get("struckThrough") is True:
                lead["available"] = False
                lead["unavailableReason"] = "Official download page marks this link as unavailable with strikethrough text."
                unavailable.append(lead)
            else:
                candidates.append(lead)
    return candidates, unavailable


def build_discovery(timeout, checked_at):
    repository = repository_summary(timeout)
    release = latest_release_summary(timeout)
    releases = releases_summary(timeout)
    download_page = download_page_summary(timeout)
    maintainer_release = maintainer_release_summary(timeout)
    manual_candidates, unavailable_leads = manual_artifact_candidates(download_page)
    release_assets = [
        {**asset, "source": "github-latest-release"}
        for asset in (release.get("assets") or [])
    ] + (releases.get("assets") or [])
    lockable_apks = [
        asset for asset in release_assets
        if asset.get("isApk") and asset.get("browserDownloadUrl")
    ]
    official_release_available = release.get("available") is True
    official_releases_list_available = releases.get("available") is True
    source_usable = repository.get("sourceTreeUsableAsBehaviorBaseline") is True

    notes = []
    if not official_release_available:
        notes.append("Official GitHub latest release API did not expose a downloadable release.")
    elif not lockable_apks:
        notes.append("Official GitHub latest release exists but no APK asset was found.")
    if not official_releases_list_available:
        notes.append("Official GitHub releases list did not expose release metadata.")
    elif not [
        asset for asset in (releases.get("assets") or [])
        if asset.get("isApk") and asset.get("browserDownloadUrl")
    ]:
        notes.append("Official GitHub releases list exposed no APK asset candidates.")
    if not source_usable:
        notes.append("Official repository root did not expose Android build source signals.")
    if lockable_apks:
        notes.append("APK candidate found; lock it with lock-android-artifact.py after checksum verification.")
    if maintainer_release.get("apkCandidates"):
        notes.append(
            "Maintainer-owned historical APK candidate(s) found in gedoor/release; "
            "review version staleness and run local APK intake before any lock."
        )

    return {
        "checkedAt": checked_at,
        "repository": repository,
        "githubLatestRelease": release,
        "githubReleases": releases,
        "downloadPage": download_page,
        "maintainerReleaseRepository": maintainer_release,
        "manualArtifactCandidates": manual_candidates,
        "unavailableManualArtifactLeads": unavailable_leads,
        "historicalMaintainerApkCandidates": maintainer_release.get("apkCandidates", []),
        "lockableOfficialApkCandidates": lockable_apks,
        "lockableOfficialApkFound": bool(lockable_apks),
        "officialSourceTreeUsable": source_usable,
        "notes": notes,
    }


def update_evidence(discovery, checked_at):
    evidence = read_json(EVIDENCE_PATH)
    evidence["checkedAt"] = checked_at

    repository = discovery["repository"]
    official_repository = evidence.setdefault("officialRepository", {})
    if repository.get("defaultBranch"):
        official_repository["defaultBranch"] = repository["defaultBranch"]
    if repository.get("head"):
        official_repository["head"] = repository["head"]
    official_repository["tagsObserved"] = repository.get("tagsObserved", [])
    official_repository["sourceTreeUsableAsBehaviorBaseline"] = discovery["officialSourceTreeUsable"]
    if discovery["officialSourceTreeUsable"]:
        official_repository["notes"] = (
            "Automated discovery found Android build source signals. "
            "Use lock-android-artifact.py source mode only after build inputs are documented."
        )
    else:
        official_repository["notes"] = (
            "Automated discovery did not find Android build source signals in the official repository root, "
            "so the repository identifies the target but is not treated as a behavior source baseline."
        )

    artifact = evidence.setdefault("officialArtifact", {})
    artifact["artifactLocked"] = artifact.get("artifactLocked") is True
    if not artifact["artifactLocked"]:
        artifact["status"] = "Needs Manual Artifact Lock"
        if discovery["lockableOfficialApkFound"]:
            names = ", ".join(asset["name"] for asset in discovery["lockableOfficialApkCandidates"])
            artifact["releaseEvidence"] = (
                f"Official GitHub release APK candidate(s) discovered on {checked_at}: {names}. "
                "Manual checksum capture and lock-android-artifact.py are still required."
            )
        else:
            artifact["releaseEvidence"] = (
                f"Official sources were rechecked by discover-android-baseline.py on {checked_at}; "
                "no lockable current official GitHub APK artifact or buildable official source baseline was found. "
                "Historical maintainer-owned APK candidates, if present, are recorded separately and require review."
            )

    evidence["latestDiscovery"] = discovery
    write_json(EVIDENCE_PATH, evidence)


def parse_args():
    parser = argparse.ArgumentParser(
        description="Discover current official Android Legado baseline evidence without locking behavior parity."
    )
    parser.add_argument("--write", action="store_true", help="Update android-baseline-evidence.json with discovery data.")
    parser.add_argument("--timeout", type=float, default=20.0, help="Network timeout in seconds.")
    parser.add_argument("--checked-at", default=date.today().isoformat(), help="Evidence date, default: today.")
    return parser.parse_args()


def main():
    args = parse_args()
    discovery = build_discovery(args.timeout, args.checked_at)
    if args.write:
        update_evidence(discovery, args.checked_at)
    print(json.dumps(discovery, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
