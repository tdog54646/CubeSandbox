"""Check the example CLI on the real disposable cluster, including after errors."""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from importlib.metadata import version
from pathlib import Path

import requests


def run(case, region, folder, expected=None):
    start = time.monotonic()
    proc = subprocess.run(
        [sys.executable, str(folder / "demo.py"), "--region", region],
        text=True, capture_output=True, timeout=100,
    )
    duration = time.monotonic() - start
    ids = re.findall(r"^sandbox_id=([a-zA-Z0-9-]+)$", proc.stderr, re.MULTILINE)
    if len(ids) != 1:
        print("CLI status", proc.returncode, "sandbox count", len(ids))
        print("Error markers", re.findall(r"\w+(?:Error|Exception|Timeout)\b", proc.stderr)[-4:])
        raise RuntimeError("Each call must create one sandbox")
    url = os.environ["CUBE_API_URL"] + "/sandboxes/" + ids[0]
    for _ in range(20):
        status = requests.get(url, timeout=5).status_code
        if status == 404:
            break
        time.sleep(0.5)
    print(f"{case:<13} {ids[0][:6]}…  {duration:5.1f}s  GET after exit: {status}")
    assert status == 404, "sandbox still present"
    if expected:
        if proc.returncode:
            print("Error markers", re.findall(r"\w+(?:Error|Exception|Timeout)\b", proc.stderr)[-4:])
        assert proc.returncode == 0
        result = json.loads(proc.stdout)
        print("  AgentScope:", result)
        assert result == expected
    else:
        assert proc.returncode != 0 and not proc.stdout.strip()
        message = re.search(r"Sales analysis failed \((\w+)\)", proc.stderr)
        assert message
        print("  CLI failed as expected:", message.group(1))
        if case.startswith("json-"):
            assert message.group(1) == "ValueError"
        if case == "deadline":
            assert 14 < duration < 30
    return ids[0]


print(f"Python {sys.version.split()[0]} | AgentScope {version('agentscope')} | Cube SDK {version('cubesandbox')}")
print("Agent.reply → FunctionTool → CubeSandbox → files.write + commands.run")
sample = Path("sample")
ids = [
    run("east", "east", sample, {"region": "east", "units": 5, "revenue_cents": 2650}),
    run("west", "west", sample, {"region": "west", "units": 4, "revenue_cents": 1400}),
]
with tempfile.TemporaryDirectory() as tmp:
    demo = Path(tmp) / "faults"
    shutil.copytree(sample, demo)
    (demo / "sales.csv").write_text("region,units,unit_cents\neast,oops,1\n")
    ids.append(run("malformed CSV", "east", demo))
    (demo / "sales.py").write_text("import time\ntime.sleep(35)\n")
    ids.append(run("deadline", "east", demo))
    shutil.copyfile(sample / "sales.csv", demo / "sales.csv")
    for name, payload in (
        ("null", "null"),
        ("array", "[]"),
        ("number", "42"),
        ("string", '"east"'),
    ):
        (demo / "sales.py").write_text(f"print({payload!r})\n")
        ids.append(run(f"json-{name}", "east", demo))
assert len(set(ids)) == 8
print("PASS — two sales summaries, six error paths, eight distinct sandboxes removed")
print("PASS: four non-object JSON values rejected as ValueError and cleaned up")

subprocess.run(
    [sys.executable, "-u", "region_checks.py"],
    env={**os.environ, "PYTHONPATH": "sample"},
    check=True,
)
