#!/usr/bin/env python3
"""Validate a signed App Store archive without accessing signing credentials."""
import argparse
import dataclasses
import datetime
import pathlib
import plistlib
import subprocess
import tempfile


def validate_profile(profile, entitlements, team, bundle, now=None):
    now = now or datetime.datetime.now(datetime.timezone.utc)
    expiry = profile.get("ExpirationDate")
    if not isinstance(expiry, datetime.datetime):
        raise ValueError("Provisioning profile has no expiration date")
    if expiry.replace(tzinfo=datetime.timezone.utc) <= now:
        raise ValueError("Provisioning profile has expired")
    if team not in profile.get("TeamIdentifier", []):
        raise ValueError("Provisioning profile belongs to another team")
    if profile.get("ProvisionedDevices") is not None or profile.get("ProvisionsAllDevices"):
        raise ValueError("A development, ad hoc or enterprise profile cannot prove App Store distribution")
    profile_entitlements = profile.get("Entitlements", {})
    app_id = profile_entitlements.get("application-identifier", profile_entitlements.get("com.apple.application-identifier"))
    expected_ids = [f"{prefix}.{bundle}" for prefix in profile.get("ApplicationIdentifierPrefix", [])]
    if app_id not in expected_ids:
        raise ValueError("The profile application identifier does not match its declared prefix and bundle")
    for values, label in [(profile_entitlements, "profile"), (entitlements, "signature")]:
        if values.get("get-task-allow") or values.get("com.apple.security.get-task-allow"):
            raise ValueError(f"The {label} permits debugger attachment")
        identifier = values.get("application-identifier", values.get("com.apple.application-identifier"))
        if identifier != app_id:
            raise ValueError(f"The {label} application identifier does not match the requested team and bundle")
        if values.get("com.apple.developer.team-identifier") != team:
            raise ValueError(f"The {label} team entitlement does not match")
    if "OSX" in profile.get("Platform", []) and not entitlements.get("com.apple.security.app-sandbox"):
        raise ValueError("Mac App Store apps must enable App Sandbox")


def command(*arguments):
    result = subprocess.run(arguments, capture_output=True, check=False)
    if result.returncode:
        raise ValueError(f"{arguments[0]} could not validate the supplied archive")
    return result


def single_product(products):
    candidates = list(products)
    if len(candidates) != 1:
        raise ValueError("Expected exactly one exported application or package")
    return candidates[0]


def exported_app(path, temporary):
    """Locate the main app without selecting nested extensions or helpers."""
    if path.suffix == ".xcarchive":
        return single_product((path / "Products/Applications").glob("*.app"))
    if path.is_dir() and path.suffix != ".app":
        path = single_product(
            item for item in path.iterdir() if item.suffix in {".pkg", ".ipa", ".app"}
        )
    if path.suffix == ".app":
        return path
    if path.suffix == ".ipa":
        command("ditto", "-x", "-k", str(path), str(temporary))
        return single_product((temporary / "Payload").glob("*.app"))
    if path.suffix == ".pkg":
        expanded = temporary / "package"
        command("pkgutil", "--expand-full", str(path), str(expanded))
        return single_product(expanded.rglob("Payload/*.app"))
    raise ValueError("Expected a signed app, archive, IPA or installer package")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=pathlib.Path, help="Signed app, archive or App Store export")
    parser.add_argument("--team", required=True, help="Expected paid Apple Developer team identifier")
    parser.add_argument("--bundle", help="Expected application bundle identifier")
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory() as directory:
            app = exported_app(args.archive, pathlib.Path(directory))
            check_signature(app, args.team, args.bundle)
            if args.bundle:
                for product in embedded_products(app, args.bundle):
                    check_signature(product.path, args.team, product.identifier)
    except (ValueError, OSError, KeyError, plistlib.InvalidFileException) as error:
        parser.exit(1, f"App Store provisioning validation failed: {error}\n")


@dataclasses.dataclass(frozen=True)
class _EmbeddedProduct:
    path: pathlib.Path
    identifier: str


def embedded_products(app, bundle):
    """Every PadBuddy companion needs its own distribution profile."""
    contents = app / "Contents" if (app / "Contents").is_dir() else app
    widget = single_product((contents / "PlugIns").glob("*.appex"))
    yield _EmbeddedProduct(widget, f"{bundle}.RecentPadsWidget")
    if contents == app:
        watch = single_product((app / "Watch").glob("*.app"))
        yield _EmbeddedProduct(watch, f"{bundle}.watchkitapp")


def check_signature(app, team, expected_bundle):
    contents = app / "Contents" if (app / "Contents").is_dir() else app
    with (contents / "Info.plist").open("rb") as stream:
        bundle = plistlib.load(stream)["CFBundleIdentifier"]
    if expected_bundle and bundle != expected_bundle:
        raise ValueError("Exported app has an unexpected bundle identifier")
    command("codesign", "--verify", "--deep", "--strict", str(app))
    signature = command("codesign", "-dvv", str(app)).stderr.decode(errors="replace")
    authorities = ("Authority=Apple Distribution:", "Authority=3rd Party Mac Developer Application:")
    if not any(line.startswith(authorities) for line in signature.splitlines()):
        raise ValueError("The app needs an App Store distribution signature, not a development or ad hoc signature")
    entitlements = plistlib.loads(command("codesign", "-d", "--entitlements", ":-", str(app)).stdout)
    profiles = [contents / "embedded.provisionprofile", contents / "embedded.mobileprovision"]
    profile_path = next((path for path in profiles if path.is_file()), None)
    if profile_path is None:
        raise ValueError("The signed app has no embedded distribution provisioning profile")
    profile = plistlib.loads(command("security", "cms", "-D", "-i", str(profile_path)).stdout)
    validate_profile(profile, entitlements, team, bundle)
    print(f"Verified offline App Store signing/profile checks for {bundle} and team {team}.")


if __name__ == "__main__":
    main()
