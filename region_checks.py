"""Exercise report(..., deepseek=True) with scripted model decisions on real MicroVMs."""

import asyncio
import contextlib
import io
import json
import os
import re
import time
from unittest.mock import patch

import demo
import requests


def check_region(selected):
    stderr = io.StringIO()
    with (
        patch.object(demo, "deepseek_flash", return_value=demo.FixedCallModel(selected)) as model,
        contextlib.redirect_stderr(stderr),
    ):
        try:
            reply = asyncio.run(demo.report("east", deepseek=True))
        except RuntimeError as exc:
            assert selected == "west" and str(exc) == "The model selected a different region"
            print("PASS: scripted west selection rejected for east request")
        else:
            assert selected == "east"
            assert json.loads(reply) == {"region": "east", "units": 5, "revenue_cents": 2650}
            print("PASS: scripted east selection returned the real guest summary", reply)
    model.assert_called_once_with()
    ids = re.findall(r"^sandbox_id=([a-zA-Z0-9-]+)$", stderr.getvalue(), re.MULTILINE)
    assert len(ids) == 1
    url = os.environ["CUBE_API_URL"] + "/sandboxes/" + ids[0]
    for _ in range(20):
        status = requests.get(url, timeout=5).status_code
        if status == 404:
            break
        time.sleep(0.5)
    print(f"Scripted {selected} {ids[0][:6]}…  GET after exit: {status}")
    assert status == 404
    return ids[0]


assert not os.getenv("DEEPSEEK_API_KEY")
print("AgentScope regression checks: scripted model, real KVM guests; no model API calls")
east = check_region("east")
west = check_region("west")
assert east != west
