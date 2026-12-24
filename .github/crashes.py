"""Prints where the app stopped, from the crash reports of a test run, and keeps the reports. Usage: crashes.py OUT FOLDER...

Fails when the app itself crashed. `SimMetalHost` draws for the Simulator on the Mac; when that stops, the app is stopped with it.
An iPhone has no such helper, so this alone is no fault of the app, but its own report is printed as well."""
import json
import shutil
import sys
from pathlib import Path

out = Path(sys.argv[1])
seen = set()
ours = 0
for folder in map(Path, sys.argv[2:]):
    for file in sorted(folder.rglob("*.ips")) if folder.is_dir() else []:
        try:
            # The first line is about the report, the rest is the report.
            head, body = file.read_text().split("\n", 1)
            report = json.loads(body)
        except ValueError:
            continue
        program = report.get("procName")
        if program not in ("Volund", "SimMetalHost"):
            continue
        why = json.dumps((report.get("exception", {}), report.get("termination", {}), report.get("asi", {})))
        if program == "Volund" and "Connection to SimMetalHost" not in why:
            ours += 1
        out.mkdir(parents=True, exist_ok=True)
        shutil.copy(file, out / file.name)
        images = report.get("usedImages", [])
        thread = report["threads"][report.get("faultingThread", 0)]
        name = lambda f: images[f["imageIndex"]].get("name", "?") if f.get("imageIndex", -1) < len(images) else "?"
        lines = [f"{name(f)}  {f.get('symbol', hex(f.get('imageOffset', 0)))}  {f.get('sourceFile', '')}:{f.get('sourceLine', '')}" for f in thread["frames"][:40]]
        # The same crash is printed once.
        if tuple(lines[:12]) in seen:
            continue
        seen.add(tuple(lines[:12]))
        print("\nCRASH of", program, report.get("captureTime"), why[:800])
        print("on", thread.get("queue") or thread.get("name") or "a thread without a name")
        print("\n".join("  " + line for line in lines))
print(len(seen), "different crashes,", ours, "reports of the app itself")
sys.exit(1 if ours else 0)
