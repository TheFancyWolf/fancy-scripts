# Prints a QA run's results.json in short form: python3 summary.py <run-id> [--all]
import json, sys, os
here = os.path.dirname(os.path.abspath(__file__))
r = json.load(open(os.path.join(here, "out", sys.argv[1], "results.json")))
keep = ("totals", "refused", "aborted", "resume_from", "ext_diff_after", "tone_left", "stray_script_errors",
        "monitoring_fx_before", "monitoring_fx_after", "suite_load_errors", "runner_error")
for k in keep:
    if k in r and r[k] not in (None, [], {}): print(f"{k}: {r[k]}")
for c in r["cases"]:
    if c["status"] != "pass" or "--all" in sys.argv:
        msg = (c.get("message") or "").replace("\n", " | ")[:700]
        print(f"- {c['status']:7} {c['suite']}/{c['name']} ({c.get('seconds', 0):.1f}s) {msg}")
        if c.get("script_errors"): print("    script errors:", c["script_errors"])
        if "--all" in sys.argv and c.get("notes"): print("    notes:", c["notes"])
