"""Validate the version, signing metadata, and IPA before a TestFlight upload."""

import datetime
import glob
import os
import pathlib
import plistlib
import re
import subprocess
import sys
import zipfile


ROOT = pathlib.Path(__file__).resolve().parents[1]
BUNDLE_ID = "com.pellx.treehole"
SEMVER = re.compile(r"^(?P<version>\d+\.\d+\.\d+)(?:\+(?P<build>\d+))?$")


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(message)


def read_pubspec_version() -> tuple[str, str]:
    text = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    match = re.search(r"^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$", text, re.MULTILINE)
    require(match is not None, "pubspec.yaml requires version MAJOR.MINOR.PATCH+BUILD")
    return match.group(1), match.group(2)


def read_export_options() -> dict:
    with (ROOT / "ios/ExportOptions.plist").open("rb") as source:
        return plistlib.load(source)


def requested_version() -> str:
    value = os.environ.get("RELEASE_VERSION", "").strip()
    if value.startswith("v"):
        value = value[1:]
    require(SEMVER.fullmatch(value) is not None, "Release version must be MAJOR.MINOR.PATCH")
    return value


def validate_ref_version(version: str) -> None:
    ref = os.environ.get("GITHUB_REF", "")
    if ref.startswith("refs/tags/"):
        tag = ref.removeprefix("refs/tags/")
        require(tag == f"v{version}", "Git tag must exactly match pubspec version as vMAJOR.MINOR.PATCH")


def check_config() -> None:
    version, _ = read_pubspec_version()
    release_version = requested_version()
    require(release_version == version, "Release version does not match pubspec.yaml")
    validate_ref_version(version)

    export = read_export_options()
    team_id = os.environ.get("TEAM_ID", "").strip()
    require(team_id, "APPLE_TEAM_ID is required")
    require(team_id == export.get("teamID"), "APPLE_TEAM_ID does not match ExportOptions.plist")

    project = (ROOT / "ios/Runner.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
    require("YOUR_TEAM_ID" not in project, "Unresolved team placeholder")
    teams = set(re.findall(r"DEVELOPMENT_TEAM = ([^;]+);", project))
    require(teams == {team_id}, "Xcode DEVELOPMENT_TEAM does not match APPLE_TEAM_ID")

    xcode_version = subprocess.check_output(["xcodebuild", "-version"], text=True)
    match = re.search(r"^Xcode (\d+)(?:\.(\d+))?", xcode_version, re.MULTILINE)
    require(match is not None, "Unable to determine Xcode version")
    require(int(match.group(1)) >= 26, "Xcode 26 or later is required to build this iOS app")


def check_profile(profile_path: str) -> None:
    export = read_export_options()
    with open(profile_path, "rb") as source:
        profile = plistlib.load(source)

    expiration = profile["ExpirationDate"].astimezone(datetime.timezone.utc)
    require(expiration > datetime.datetime.now(datetime.timezone.utc), "Provisioning profile expired")
    require(export["teamID"] in profile.get("TeamIdentifier", []), "Profile team mismatch")
    expected_name = export["provisioningProfiles"].get(BUNDLE_ID)
    require(profile.get("Name") == expected_name, "Profile name mismatch")
    entitlements = profile.get("Entitlements", {})
    require(
        entitlements.get("application-identifier") == f"{export['teamID']}.{BUNDLE_ID}",
        "Profile application identifier mismatch",
    )
    print(f"Profile expires: {expiration.isoformat()}")


def check_ipa() -> None:
    version, build = read_pubspec_version()
    paths = glob.glob(str(ROOT / "build/ios/ipa/*.ipa"))
    require(len(paths) == 1, "Expected exactly one IPA")
    with zipfile.ZipFile(paths[0]) as archive:
        entries = [
            name
            for name in archive.namelist()
            if re.fullmatch(r"Payload/[^/]+\.app/Info.plist", name)
        ]
        require(len(entries) == 1, "Expected one main app")
        info = plistlib.loads(archive.read(entries[0]))

    require(info.get("CFBundleIdentifier") == BUNDLE_ID, "IPA bundle mismatch")
    require(info.get("CFBundleShortVersionString") == version, "IPA marketing version mismatch")
    require(str(info.get("CFBundleVersion")) == build, "IPA build number mismatch")
    print(f"Validated ipa: {BUNDLE_ID} {version} ({build})")


def main() -> None:
    require(len(sys.argv) >= 2, "Expected config, profile or ipa")
    mode = sys.argv[1]
    if mode == "config":
        check_config()
        print(f"Validated config: {BUNDLE_ID} {read_pubspec_version()[0]}")
    elif mode == "profile" and len(sys.argv) == 3:
        check_profile(sys.argv[2])
        print("Validated profile")
    elif mode == "ipa":
        check_ipa()
    else:
        raise SystemExit("Expected config, profile <plist> or ipa")


if __name__ == "__main__":
    main()
