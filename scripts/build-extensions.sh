#!/usr/bin/env sh
# Compile les extensions livrées (et celles de test) en WebAssembly, puis
# copie chaque module à côté de son manifest.toml (extension.wasm).
# Prérequis : rustup target add wasm32-unknown-unknown
set -eu
cd "$(dirname "$0")/../extensions"
cargo build --release --target wasm32-unknown-unknown
out=target/wasm32-unknown-unknown/release
for pair in archive:ext_archive omdb:ext_omdb sleeptimer:ext_sleeptimer \
            tests/crash:test_crash tests/loop:test_loop tests/memory:test_memory tests/sneaky:test_sneaky; do
  dir=${pair%%:*}; lib=${pair##*:}
  cp "$out/$lib.wasm" "$dir/extension.wasm"
  echo "$dir/extension.wasm"
done
