# Depth model

`DepthAnythingV2Small.mlmodelc` is **not** committed (≈47 MB, CC-BY-NC-4.0).

Fetch and compile it with:

```bash
../scripts/fetch-depth-model.sh
```

The app falls back to flat (2D) output if the model is absent; `depth` and
`screen` modes need it.
