"""Gives the screenshots from an Xcode test run their own names. Usage: collect_pictures.py RAW OUT"""
import json
import re
import shutil
import sys
from pathlib import Path

raw, out = map(Path, sys.argv[1:3])
out.mkdir(parents=True, exist_ok=True)
for test in json.loads((raw / "manifest.json").read_text()):
    for item in test.get("attachments", []):
        # What was on the screen, in words, when a test failed.
        if "UI hierarchy" in item.get("suggestedHumanReadableName", ""):
            shutil.copy(raw / item["exportedFileName"], out / f"hierarchy-{item['exportedFileName'][:8]}.txt")
            continue
        # Xcode also keeps films and pictures of its own. Only the ones the tests named are wanted: they all say dark or light.
        if not re.search(r"^[a-z][\w-]*-(dark|light)(-(standard|largest)-\d+)?_", item.get("suggestedHumanReadableName", "")):
            continue
        source = raw / item["exportedFileName"]
        # Xcode adds a number and an identifier to the name the test gave.
        name = re.sub(r"_\d+_[0-9A-Fa-f-]{36}(?=\.\w+$)", "", item.get("suggestedHumanReadableName", source.name))
        shutil.copy(source, out / re.sub(r"[^\w.-]", "-", name))
print(len(list(out.glob("*.png"))), "pictures")
