"""Prints the identifier of the newest iOS 26 runtime from `simctl list runtimes -j`, or else the newest iOS there is."""
import json
import sys

runtimes = [r for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS" and r.get("isAvailable", True)]
if not runtimes:
    sys.exit("No iOS runtime on this Mac")
version = lambda r: [int(part) for part in r["version"].split(".")]
best = max(runtimes, key=lambda r: (version(r)[0] == 26, version(r)))
print("iOS on this Mac:", ", ".join(r["version"] for r in runtimes), "- testing on", best["version"], file=sys.stderr)
print(best["identifier"])
