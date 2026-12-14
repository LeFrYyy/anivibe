"""Preserve App Group metadata in an IPA built without an Apple signing identity."""
import plistlib
from pathlib import Path
import subprocess
import sys
import tempfile


def prepare(app):
    widget = app / "PlugIns/AnivibeWidgetExtension.appex"
    group = None
    with tempfile.TemporaryDirectory() as tmp:
        for bundle, target in [(widget, "AnivibeWidget"), (app, "Anivibe")]:
            info = plistlib.loads((bundle / "Info.plist").read_bytes())
            identifier = info["AnivibeAppGroup"]
            if not identifier.startswith("group.") or (group and group != identifier):
                raise ValueError("Invalid or mismatched App Group")
            group = identifier
            if int(info["DTSDKName"].removeprefix("iphoneos").split(".")[0]) < 26:
                raise ValueError("Liquid Glass requires iOS SDK 26 or newer")
            template = Path("Config", target + ".entitlements").read_bytes()
            entitlements = plistlib.loads(template)
            key = "com.apple.security.application-groups"
            if entitlements[key] != ["$(ANIVIBE_APP_GROUP)"]:
                raise ValueError("Unexpected group declaration")
            entitlements[key] = [group]
            output = Path(tmp, "groups.plist")
            output.write_bytes(plistlib.dumps(entitlements))
            subprocess.run(["codesign", "--force", "--sign", "-", "--entitlements", str(output),
                            str(bundle)], check=True)
            signed = subprocess.check_output(["codesign", "--display", "--xml", "--entitlements", "-", str(bundle)])
            if plistlib.loads(signed)[key] != [group]:
                raise ValueError("Missing embedded App Group")
            print(target, info["DTSDKName"], group)


if __name__ == "__main__":
    prepare(Path(sys.argv[1]))
