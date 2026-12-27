"""Every test in the sources has to stand in the results, and none of them failed. Usage: count_tests.py RESULTS.xml TESTS"""
import re
import sys
import xml.etree.ElementTree as xml
from pathlib import Path

results, tests = map(Path, sys.argv[1:3])
cases = [case for suite in xml.parse(results).getroot() for case in suite.iter("testcase")]
bad = {case.get("name") for case in cases if case.find("failure") is not None or case.find("skipped") is not None}
done = {re.split(r"\W", case.get("name"))[0] for case in cases}
asked = set()
for file in tests.rglob("*.swift"):
    asked |= set(re.findall(r"@Test\b(?:(?!@Test\b|\bfunc\b).)*?\bfunc (\w+)", file.read_text(encoding="utf-8"), re.S))
lost = asked - done
print(f"{len(asked)} tests asked for, {len(cases)} done, {len(bad)} failed or left out, {len(lost)} without a result")
for name in sorted(bad | lost):
    print(f"::error::{name} {'failed or was left out' if name in bad else 'has no result'}")
sys.exit(1 if bad or lost or not cases else 0)
