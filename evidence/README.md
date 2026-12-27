# AgentScope on CubeSandbox

[Actions run](https://github.com/tdog54646/CubeSandbox/actions/runs/52098722376/job/161095005489) · [Tested code](https://github.com/tdog54646/CubeSandbox/tree/041240f7771b84726f33b2a8744685bd60a6c828) · [Selected worker and client logs](AgentScope-live.log)

## Deployment

A disposable Ubuntu 24.04 host with an AMD EPYC 7763 ran the v0.9.1 single-node release. The worker verified the release archive, mounted XFS at `/data/cubelet` and built a Python-capable template from the official `sandbox-code` image.

![Release checksum and template readiness on the KVM worker](AgentScope-deployment.jpg)

## Tool execution

The worker ran the unmodified example on the cluster host for both regions. For the error paths it used temporary copies with a malformed quantity and a 35-second sleep. The deadline is 15 seconds for the guest command. Total process time includes creating and deleting the sandbox. After each call, the worker looked up that sandbox in CubeAPI and received HTTP 404.

![Regional totals, CLI failures and six sandbox cleanup checks](AgentScope-live.jpg)

## DeepSeek Flash

The AgentScope client ran on macOS with `DeepSeekChatModel`. The API key was only used to call DeepSeek. For this test, a local adapter forwarded the region chosen by the model and a test ID to the worker. The worker called the original `demo.run_in_cube` from the sample and checked cleanup. The corresponding result was returned to the waiting client for the final API request. A normal installation with direct access to CubeAPI and CubeProxy needs no adapter.

Two client requests selected `east`. Both worker calls returned 5 units and 2650 cents. The initial client-side request counter watched the wrong HTTP library, so that trace is excluded from the end-to-end result. For case `6fc008ec2d20`, both API calls returned HTTP 200, the agent recorded one successful tool call and the final JSON matched the sandbox result. The [log](AgentScope-live.log) includes both worker results and the verified client trace for that case.

The public workflow can rerun the worker side from the saved region arguments. It has no model key and does not call the hosted model itself.
