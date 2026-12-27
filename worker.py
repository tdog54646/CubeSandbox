"""Linux half of the live Flash test. Only the region and a test ID cross the boundary."""
import contextlib
import io
import json
import os
import re
from pathlib import Path

import requests

from demo import run_in_cube

cases = json.loads(Path("cases.json").read_text())
assert 1 <= len(cases) <= 2
print("DeepSeek Flash: host runs AgentScope and the model API client; KVM runs demo.run_in_cube")
for case in cases:
    assert re.fullmatch("[a-f0-9]{12}", case["case"])
    assert case["region"] in ("east", "west")
    stderr = io.StringIO()
    with contextlib.redirect_stderr(stderr):
        actual = json.loads(run_in_cube(case["region"]))
    sandbox = re.findall(r"^sandbox_id=([a-zA-Z0-9-]+)$", stderr.getvalue(), re.MULTILINE)
    assert len(sandbox) == 1 and actual["region"] == case["region"]
    url = os.environ["CUBE_API_URL"] + "/sandboxes/" + sandbox[0]
    status = requests.get(url, timeout=8).status_code
    print(f"Flash {case['case']}  {sandbox[0][:6]}…  GET after exit: {status}")
    assert status == 404
    print("Worker result:", json.dumps({"case": case["case"], "result": actual, "after_exit": status}))
