#!/usr/bin/env python3
import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
MANIFEST_PATH = ROOT / "docs/compatibility/android-golden/manifest.json"

HEX40 = re.compile(r"[0-9a-f]{40}")
HEX64 = re.compile(r"[0-9a-f]{64}")
DATE = re.compile(r"\d{4}-\d{2}-\d{2}")


def fail(message):
    print(f"android artifact evidence gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")
    except json.JSONDecodeError as error:
        fail(f"invalid JSON in {path.relative_to(ROOT)}: {error}")


def require_non_empty_string(value, field):
    if not isinstance(value, str) or not value.strip():
        fail(f"{field} must be a non-empty string")


def validate_discovery(evidence):
    checked_at = evidence.get("checkedAt")
    if not isinstance(checked_at, str) or not DATE.fullmatch(checked_at):
        fail("checkedAt must be YYYY-MM-DD")

    discovery = evidence.get("latestDiscovery")
    if not isinstance(discovery, dict):
        fail("latestDiscovery must be present")
    for field in [
        "repository",
        "githubLatestRelease",
        "githubReleases",
        "downloadPage",
        "manualArtifactCandidates",
        "unavailableManualArtifactLeads",
        "notes",
    ]:
        if field not in discovery:
            fail(f"latestDiscovery.{field} must be present")

    repository = discovery.get("repository", {})
    if repository.get("head") != evidence.get("officialRepository", {}).get("head"):
        fail("latestDiscovery.repository.head must match officialRepository.head")

    releases = discovery.get("githubReleases", {})
    if releases.get("available") is True and not isinstance(releases.get("releaseCount"), int):
        fail("latestDiscovery.githubReleases.releaseCount must be an integer when releases are available")

    candidates = discovery.get("manualArtifactCandidates")
    if not isinstance(candidates, list):
        fail("latestDiscovery.manualArtifactCandidates must be an array")
    for index, candidate in enumerate(candidates):
        if not isinstance(candidate, dict):
            fail(f"latestDiscovery.manualArtifactCandidates[{index}] must be an object")
        channel = candidate.get("channel")
        if channel not in {"github-releases-page", "coolapk", "google-play", "lanzou-beta"}:
            fail(f"latestDiscovery.manualArtifactCandidates[{index}].channel is invalid")
        require_non_empty_string(candidate.get("href"), f"latestDiscovery.manualArtifactCandidates[{index}].href")
        if candidate.get("requiresManualDownload") is not True:
            fail(f"latestDiscovery.manualArtifactCandidates[{index}] must require manual download")
        if candidate.get("requiresChecksumCapture") is not True:
            fail(f"latestDiscovery.manualArtifactCandidates[{index}] must require checksum capture")
        if candidate.get("autoLockable") is not False:
            fail(f"latestDiscovery.manualArtifactCandidates[{index}] cannot be auto lockable")

    unavailable = discovery.get("unavailableManualArtifactLeads")
    if not isinstance(unavailable, list):
        fail("latestDiscovery.unavailableManualArtifactLeads must be an array")
    for index, candidate in enumerate(unavailable):
        if not isinstance(candidate, dict):
            fail(f"latestDiscovery.unavailableManualArtifactLeads[{index}] must be an object")
        channel = candidate.get("channel")
        if channel not in {"github-releases-page", "coolapk", "google-play", "lanzou-beta"}:
            fail(f"latestDiscovery.unavailableManualArtifactLeads[{index}].channel is invalid")
        require_non_empty_string(candidate.get("href"), f"latestDiscovery.unavailableManualArtifactLeads[{index}].href")
        if candidate.get("available") is not False:
            fail(f"latestDiscovery.unavailableManualArtifactLeads[{index}] must have available=false")
        require_non_empty_string(
            candidate.get("unavailableReason"),
            f"latestDiscovery.unavailableManualArtifactLeads[{index}].unavailableReason",
        )


def validate_unlocked(artifact, policy, manifest):
    if artifact.get("status") != "Needs Manual Artifact Lock":
        fail("unlocked artifact must keep status Needs Manual Artifact Lock")
    if artifact.get("sha256") is not None:
        fail("unlocked artifact must not have sha256")
    if artifact.get("apkUrl") is not None:
        fail("unlocked artifact must not have apkUrl")
    require_non_empty_string(artifact.get("releaseEvidence"), "officialArtifact.releaseEvidence")

    if policy.get("allowBehaviorCompatible") is not False:
        fail("unlocked artifact must keep allowBehaviorCompatible=false")
    if policy.get("allowEquivalentStatus") is not False:
        fail("unlocked artifact must keep allowEquivalentStatus=false")

    if manifest.get("status") != "Awaiting Android Artifact":
        fail("unlocked artifact requires manifest status Awaiting Android Artifact")
    baseline = manifest.get("baseline", {})
    if baseline.get("artifactSha256") is not None:
        fail("unlocked artifact requires null manifest baseline.artifactSha256")
    if baseline.get("artifactType") is not None:
        fail("unlocked artifact requires absent/null manifest baseline.artifactType")
    if manifest.get("cases"):
        fail("unlocked artifact cannot have Android golden cases")


def validate_locked(official_repo, artifact, policy, manifest):
    if artifact.get("status") != "Locked":
        fail("locked artifact must keep status Locked")
    artifact_type = artifact.get("artifactType")
    if artifact_type not in {"apk", "source"}:
        fail("locked artifact requires artifactType apk or source")
    sha256 = artifact.get("sha256")
    if not isinstance(sha256, str) or not HEX64.fullmatch(sha256):
        fail("locked artifact/source requires a 64-character lowercase sha256 or baseline fingerprint")
    require_non_empty_string(artifact.get("releaseEvidence"), "officialArtifact.releaseEvidence")
    locked_at = artifact.get("lockedAt")
    if not isinstance(locked_at, str) or not DATE.fullmatch(locked_at):
        fail("officialArtifact.lockedAt must be YYYY-MM-DD")
    require_non_empty_string(artifact.get("lockedBy"), "officialArtifact.lockedBy")

    if artifact_type == "apk":
        if not artifact.get("apkUrl") and not artifact.get("localArtifactName"):
            fail("APK lock requires apkUrl or localArtifactName")
    else:
        source_repo = artifact.get("sourceRepository")
        source_commit = artifact.get("sourceCommit")
        source_inputs = artifact.get("sourceBuildInputs")
        if not isinstance(source_repo, str) or not source_repo.startswith("https://"):
            fail("source lock requires https sourceRepository")
        if not isinstance(source_commit, str) or not HEX40.fullmatch(source_commit):
            fail("source lock requires a 40-character lowercase sourceCommit")
        require_non_empty_string(source_inputs, "officialArtifact.sourceBuildInputs")

    baseline = manifest.get("baseline", {})
    if baseline.get("repositoryHead") != official_repo.get("head"):
        fail("manifest baseline.repositoryHead must match officialRepository.head")
    if baseline.get("artifactSha256") != sha256:
        fail("manifest baseline.artifactSha256 must match officialArtifact.sha256")
    if baseline.get("artifactType") != artifact_type:
        fail("manifest baseline.artifactType must match officialArtifact.artifactType")
    if manifest.get("status") == "Awaiting Android Artifact":
        fail("locked artifact cannot keep manifest status Awaiting Android Artifact")

    verified = manifest.get("status") == "Golden Outputs Verified"
    policy_allows = (
        policy.get("allowBehaviorCompatible") is True
        or policy.get("allowEquivalentStatus") is True
    )
    if policy_allows and not verified:
        fail("behavior/equivalent policy cannot be enabled before Golden Outputs Verified")
    if not verified:
        if policy.get("allowBehaviorCompatible") is not False:
            fail("pre-verification artifact lock must keep allowBehaviorCompatible=false")
        if policy.get("allowEquivalentStatus") is not False:
            fail("pre-verification artifact lock must keep allowEquivalentStatus=false")


def main():
    parser = argparse.ArgumentParser(
        description=(
            "Verify that Android baseline evidence, artifact lock fields, "
            "policy flags, and Android golden manifest baseline are coherent."
        )
    )
    parser.parse_args()

    evidence = read_json(EVIDENCE_PATH)
    manifest = read_json(MANIFEST_PATH)
    if manifest.get("schemaVersion") != 1:
        fail("manifest schemaVersion must be 1")

    validate_discovery(evidence)

    official_repo = evidence.get("officialRepository", {})
    head = official_repo.get("head")
    if not isinstance(head, str) or not HEX40.fullmatch(head):
        fail("officialRepository.head must be a 40-character lowercase SHA-1")

    artifact = evidence.get("officialArtifact", {})
    policy = evidence.get("policy", {})
    if artifact.get("artifactLocked") is True:
        validate_locked(official_repo, artifact, policy, manifest)
        state = f"locked:{artifact.get('artifactType')}"
    else:
        validate_unlocked(artifact, policy, manifest)
        state = "unlocked"

    print(f"android artifact evidence gate passed: state={state}, manifest_status={manifest.get('status')}")


if __name__ == "__main__":
    main()
