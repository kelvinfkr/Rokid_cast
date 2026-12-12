#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

PACKAGE="/tmp/DepthAnythingV2SmallF16.mlpackage"
TARBALL="/tmp/DepthAnythingV2SmallF16.mlpackage.tar.gz"
DEST="Resources/DepthAnythingV2Small.mlmodelc"

MIRROR="https://hf-mirror.com/mrgnw/depth-anything-v2-coreml/resolve/main/DepthAnythingV2SmallF16.mlpackage.tar.gz"
UPSTREAM="https://huggingface.co/mrgnw/depth-anything-v2-coreml/resolve/main/DepthAnythingV2SmallF16.mlpackage.tar.gz"

if [ ! -d "$PACKAGE" ]; then
    echo "Downloading Depth Anything V2 Small (CC-BY-NC-4.0)..."
    curl -L --fail -o "$TARBALL" "$MIRROR" || curl -L --fail -o "$TARBALL" "$UPSTREAM"
    tar -xzf "$TARBALL" -C /tmp
fi

swift tools/compile_model.swift "$PACKAGE" "$DEST"
echo
echo "Model ready: $DEST"
echo "Licence: CC-BY-NC-4.0 — non-commercial use only."
