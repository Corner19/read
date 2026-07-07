#!/usr/bin/env python3
import json
import re
import sys
from pathlib import Path
from parity_matrix import parse_matrix_rows

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_PATH = ROOT / "docs/compatibility/android-baseline-evidence.json"
BASELINE_PATH = ROOT / "docs/compatibility/android-baseline.md"
MATRIX_PATH = ROOT / "docs/compatibility/parity-matrix.md"
AUDIT_PATH = ROOT / "docs/release/final-acceptance-audit.md"


def fail(message):
    print(f"android baseline gate failed: {message}", file=sys.stderr)
    sys.exit(1)


def read_text(path):
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        fail(f"missing required file {path.relative_to(ROOT)}")


try:
    evidence = json.loads(read_text(EVIDENCE_PATH))
except json.JSONDecodeError as error:
    fail(f"invalid evidence JSON: {error}")

official_repo = evidence.get("officialRepository", {})
artifact = evidence.get("officialArtifact", {})
policy = evidence.get("policy", {})

head = official_repo.get("head")
if not isinstance(head, str) or not re.fullmatch(r"[0-9a-f]{40}", head):
    fail("officialRepository.head must be a 40-character lowercase SHA-1")

if official_repo.get("sourceTreeUsableAsBehaviorBaseline") is True and artifact.get("artifactLocked") is not True:
    fail("usable source baseline requires artifactLocked=true or explicit source lock policy update")

artifact_locked = artifact.get("artifactLocked") is True
if artifact_locked:
    sha256 = artifact.get("sha256")
    if not isinstance(sha256, str) or not re.fullmatch(r"[0-9a-f]{64}", sha256):
        fail("locked Android artifact/source requires a 64-character lowercase sha256 or baseline fingerprint")
    artifact_type = artifact.get("artifactType", "apk")
    if artifact_type not in {"apk", "source"}:
        fail("locked Android artifact/source requires artifactType apk or source")
    if artifact_type == "source":
        source_repo = artifact.get("sourceRepository")
        source_commit = artifact.get("sourceCommit")
        source_build_inputs = artifact.get("sourceBuildInputs")
        if not isinstance(source_repo, str) or not source_repo.startswith("https://"):
            fail("source lock requires https sourceRepository")
        if not isinstance(source_commit, str) or not re.fullmatch(r"[0-9a-f]{40}", source_commit):
            fail("source lock requires a 40-character lowercase sourceCommit")
        if not isinstance(source_build_inputs, str) or not source_build_inputs.strip():
            fail("source lock requires documented sourceBuildInputs")
else:
    if artifact.get("status") != "Needs Manual Artifact Lock":
        fail("unlocked artifact must keep status as Needs Manual Artifact Lock")
    if policy.get("allowBehaviorCompatible") is not False:
        fail("unlocked artifact must disallow behavior compatibility claims")
    if policy.get("allowEquivalentStatus") is not False:
        fail("unlocked artifact must disallow Equivalent status")

baseline = read_text(BASELINE_PATH)
if head not in baseline:
    fail("android-baseline.md does not contain the locked official repository HEAD")
if artifact.get("status") not in baseline:
    fail("android-baseline.md does not contain the artifact lock status")

audit = read_text(AUDIT_PATH)
if not artifact_locked and "Android behavioral parity is not proven" not in audit:
    fail("final acceptance audit must state Android behavioral parity is not proven while artifact is unlocked")

rows = parse_matrix_rows(MATRIX_PATH, fail)

behavior_yes = [row[0] for row in rows if row[5] == "Yes"]
equivalent = [row[0] for row in rows if row[3] == "Equivalent"]
if policy.get("allowBehaviorCompatible") is not True and behavior_yes:
    fail(f"current baseline policy cannot have Behavior Compatible=Yes rows: {', '.join(behavior_yes)}")
if policy.get("allowEquivalentStatus") is not True and equivalent:
    fail(f"current baseline policy cannot have Equivalent rows: {', '.join(equivalent)}")

print(
    "android baseline gate passed: "
    f"official head {head}, artifact status {artifact.get('status')}, "
    f"artifact type {artifact.get('artifactType', 'unlocked')}, "
    f"{len(rows)} parity rows guarded"
)
