import asyncio
import os

from agentscope.credential import OpenAICredential
from agentscope.message import UserMsg
from agentscope.model import OpenAIChatModel

from demo import build_agent

model = OpenAIChatModel(
    credential=OpenAICredential(
        api_key=os.environ["MODEL_API_KEY"], base_url=os.environ["MODEL_BASE_URL"]
    ),
    model=os.environ["MODEL_NAME"],
    parameters=OpenAIChatModel.Parameters(temperature=0, max_tokens=220),
    stream=False,
)
agent = build_agent(model)
reply = asyncio.run(agent.reply(UserMsg("User", "Report sales for east.")))
print(reply.get_text_content())

# Inspect the tool observation independently of model wording.
import json

results = [r for m in agent.state.context for r in m.get_content_blocks("tool_result")]
print("Tool calls:",len(results), [(r.name, r.state) for r in results])
assert len(results) == 1 and results[0].state=="success" and results[0].name == "summarize_sales"
actual = json.loads(results[0].output[0].text)
print("Verified tool result:", actual)
assert actual == {"region":"east","units":5,"revenue_cents":2650}
