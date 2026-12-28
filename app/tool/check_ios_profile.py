import argparse
import plistlib
import re
from datetime import datetime, timedelta, timezone
from pathlib import Path


def expiry():
    project = Path(__file__).parents[1] / "ios/Runner.xcodeproj/project.pbxproj"
    bundle = re.search(r"PRODUCT_BUNDLE_IDENTIFIER = ([\w.]+);", project.read_text()).group(1)
    candidates = []
    for folder in ["Library/Developer/Xcode/UserData/Provisioning Profiles", "Library/MobileDevice/Provisioning Profiles"]:
        for path in (Path.home() / folder).glob("*.mobileprovision"):
            try:
                data = path.read_bytes()
                profile = plistlib.loads(data[data.index(b"<?xml"):data.index(b"</plist>") + 8])
                identifier = profile["Entitlements"]["application-identifier"]
                if identifier.endswith("." + bundle):
                    candidates.append(profile["ExpirationDate"].replace(tzinfo=timezone.utc))
            except (ValueError, OSError, KeyError, plistlib.InvalidFileException):
                continue
    return max(candidates, default=None)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--event", type=datetime.fromisoformat)
    args = parser.parse_args()
    end = expiry()
    if not end:
        raise SystemExit("No matching local iOS provisioning profile")
    now = datetime.now(timezone.utc)
    print("Latest local profile expires", end.astimezone().isoformat())
    if args.event:
        event = args.event.astimezone(timezone.utc)
        for hours in [168, 24]:
            print("Check", hours, "hours before event", (event - timedelta(hours=hours)).astimezone().isoformat())
        if event >= end:
            raise SystemExit("Profile expires before or at event time")
    if end <= now:
        raise SystemExit("Profile expired")
    if (end - now).total_seconds() <= 7 * 86400:
        print("Less than seven days remaining")
