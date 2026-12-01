#!/usr/bin/env bash
# Starts a vision model on this machine for the readers that use one
# (tool/second_reader.py, tool/third_reader.py), replacing the one that is
# running: llama.cpp's server, which downloads the model on first use.
#
#   tool/start_vision_model.sh <model on Hugging Face>
#
# LLAMA_BUILD and LLAMA_SHA256 name the llama.cpp release to use and the
# checksum its download must have. The server's log goes to server.log.
set -euo pipefail
model=$1

if [ ! -d llama ]; then
  curl -sSfL -o llama.tar.gz "https://github.com/ggml-org/llama.cpp/releases/download/$LLAMA_BUILD/llama-$LLAMA_BUILD-bin-ubuntu-x64.tar.gz"
  echo "$LLAMA_SHA256  llama.tar.gz" | sha256sum -c -
  mkdir llama && tar -xzf llama.tar.gz -C llama
fi
bin=$(find llama -name llama-server -type f | head -1)
export LD_LIBRARY_PATH="$(dirname "$bin"):${LD_LIBRARY_PATH:-}"

if pgrep -x llama-server > /dev/null; then
  pkill -x llama-server
  for i in $(seq 1 30); do
    pgrep -x llama-server > /dev/null || break
    sleep 1
  done
fi

started=$(date +%s)
nohup "$bin" -hf "$model" --host 127.0.0.1 --port 8080 -t "$(nproc)" -c 8192 --reasoning-budget 0 --no-webui >> server.log 2>&1 &
for i in $(seq 1 240); do
  if curl -sf http://127.0.0.1:8080/health > /dev/null; then
    echo "$model ready after $(( $(date +%s) - started ))s"
    exit 0
  fi
  if ! pgrep -x llama-server > /dev/null; then break; fi
  sleep 5
done
tail -40 server.log
exit 1
