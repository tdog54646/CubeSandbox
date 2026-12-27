#!/usr/bin/env bash
# Optional verification of the model substitution in the guide.
set -euo pipefail
[[ ${RUNNER_ENVIRONMENT:-} == github-hosted && ${RUNNER_ARCH:-} == X64 ]]
model_dir=$(mktemp -d)
(
  cd "$model_dir"
  curl --connect-timeout 15 --max-time 130 --retry 2 -fsSL https://github.com/ggml-org/llama.cpp/releases/download/b13729/llama-b13729-bin-ubuntu-x64.tar.gz -o server.tar.gz
  echo '13beb4f4e63e957da0488131eaf19358097f2870ecb690e42eac845575c65d9e  server.tar.gz' | sha256sum --check
  tar xzf server.tar.gz --strip-components=1
  curl --connect-timeout 15 --max-time 160 --retry 2 -fsSL https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/resolve/23749fefcc72300e3a2ad315e1317431b06b590a/Qwen3-0.6B-Q8_0.gguf -o qwen.gguf
  echo '9465e63a22add5354d9bb4b99e90117043c7124007664907259bd16d043bb031  qwen.gguf' | sha256sum --check
)
export MODEL_NAME=Qwen3-0.6B MODEL_BASE_URL=http://127.0.0.1:18384/v1 MODEL_API_KEY=local
export LD_LIBRARY_PATH="$model_dir:${LD_LIBRARY_PATH:-}"
"$model_dir/llama-server" --host 127.0.0.1 --port 18384 --alias "$MODEL_NAME" --jinja --chat-template-kwargs '{"enable_thinking":false}' -c 4096 -np 1 -t 3 -ngl 0 -m "$model_dir/qwen.gguf" > "$model_dir/server.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for i in {1..35}; do
    kill -0 "$pid" || { tail -15 "$model_dir/server.log"; exit 1; }
    if curl -sf http://127.0.0.1:18384/health >/dev/null; then break; fi
    sleep 1
done
echo 'Live tool selection via AgentScope OpenAIChatModel → local Qwen3-0.6B (CPU)'
PYTHONPATH=sample python -u provider.py 2>"$model_dir/stderr" || { grep -E '^[[:alnum:]]+Error:' "$model_dir/stderr" |cut -c1-125; exit 1; }
sandbox=$(sed -nE 's/^sandbox_id=([a-zA-Z0-9-]+)$/\1/p' "$model_dir/stderr")
[[ $sandbox =~ ^[a-zA-Z0-9-]+$ ]]
code=$(curl -sS -o /dev/null --max-time 8 -w '%{http_code}' "$CUBE_API_URL/sandboxes/$sandbox")
echo "Qwen3 tool sandbox ${sandbox:0:6}…  GET after exit: $code"
test "$code" = 404
