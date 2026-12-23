# Sums up Android's own checks of the app (lint) in a few lines for the build's notes.
# usage: python3 lint-summary.py app/build/reports/lint-results-release.xml
import sys
import xml.etree.ElementTree as ET
from collections import Counter, OrderedDict

try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as e:  # no report: lint did not run
    print("::warning title=lint::no report (%s)" % str(e)[:200])
    sys.exit(0)

issues = root.findall("issue")
sev = Counter(i.get("severity", "?") for i in issues)
first = OrderedDict()
for i in sorted(issues, key=lambda i: {"Fatal": 0, "Error": 1, "Warning": 2}.get(i.get("severity"), 3)):
    key = i.get("id", "?")
    if key not in first:
        loc = i.find("location")
        where = ""
        if loc is not None:
            where = loc.get("file", "").split("/app/")[-1] + (":" + loc.get("line") if loc.get("line") else "")
        first[key] = (i.get("severity"), (i.get("message") or "")[:160], where)
counts = Counter(i.get("id", "?") for i in issues)
print("::notice title=lint::%d findings: %s" % (len(issues), ", ".join("%s %d" % kv for kv in sev.most_common())))
for key, (s, msg, where) in list(first.items())[:12]:
    level = "warning" if s in ("Fatal", "Error") else "notice"
    print("::%s title=lint %s (%s x%d)::%s %s" % (level, key, s, counts[key], where, msg.replace("\n", " ")))
