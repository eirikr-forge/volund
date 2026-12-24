"""Prints what to try for the test iPhone, one "device runtime" a line, best first, from `simctl list runtimes -j`.

An iPhone 12 counts most, then iOS 26, then the newest iOS. One Mac can have the same iOS twice, once for ordinary iPhones and
once for a special model, so the first line may be refused and the next one has to be tried. The other iPhones have the same
screen as an iPhone 12, 390 by 844 points.
"""
import json
import sys

DEVICES = ["iPhone-12", "iPhone-13", "iPhone-14", "iPhone-16e", "iPhone-17e"]
PREFIX = "com.apple.CoreSimulator.SimDeviceType."

runtimes = [r for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS" and r.get("isAvailable", True)]
version = lambda r: [int(part) for part in r["version"].split(".")]
runtimes.sort(key=lambda r: (version(r)[0] == 26, version(r)), reverse=True)
print("iOS on this Mac:", ", ".join(r["version"] for r in runtimes) or "none", file=sys.stderr)


def takes(runtime, device):
    """Whether this iOS says it runs on the device. One that says nothing is tried as well."""
    known = [d["identifier"] for d in runtime.get("supportedDeviceTypes") or []]
    return not known or PREFIX + device in known


for device in DEVICES:
    for runtime in runtimes:
        if takes(runtime, device):
            print(PREFIX + device, runtime["identifier"])
