# Decisions

## Speech recognition

FluidAudio v0.18.5 is pinned by commit. Its local-file APIs let both speech backends run independently of model downloads. The runtime is configured for CPU and Apple Neural Engine. The build disables optional FluidAudio traits. SwiftPM may still fetch a pinned upstream binary artifact during dependency resolution even though the application does not link it.

The two English candidates are Parakeet Unified 0.6B in the 320 ms tier and Nemotron Speech Streaming 0.6B in the 560 ms tier. Parakeet TDT batch recognition and Nemotron 3.5 Transcribe Lite serve different workloads. The on-device bake-off uses the same audio and benchmark loop for both streaming candidates.

## Insertion and cleanup

The first build uses Accessibility selected-text writes with explicit draft recovery. This avoids temporarily publishing dictation to the system clipboard or simulating keystrokes at a destination that might have changed. Compatibility with individual editors is an acceptance item.

The first smart-cleanup pass handles clear hesitations and preserves literal text, digits and negation. The larger cleanup milestone covers spoken corrections, grammar and local MLX model evaluation. Live mode previews words in the overlay because unfinished text can trigger changes in the target app and make cancellation unsafe.

## Model licenses

The model manifest records the exact files and integrity data. Neither weights nor evaluation audio ship with the app. Treat NVIDIA’s Nemotron checkpoint and the Core ML conversion under the NVIDIA Open Model License. The conversion card lists that license in its metadata, while the prose license paragraph says Apache 2.0. NVIDIA’s original model card confirms its own terms. Continue using the upstream terms when evaluating or distributing the converted model. Parakeet Unified is listed as CC BY 4.0 by its converter.

- [FluidAudio source and license](https://github.com/FluidInference/FluidAudio/tree/84f3724aa6fd7b53cb90360270acdf0276665fb4)
- [Parakeet Unified Core ML conversion](https://huggingface.co/FluidInference/parakeet-unified-en-0.6b-coreml/tree/d32e972dd4315f1dc3f6be28fb2aab0ab3e80358)
- [Nemotron Core ML conversion](https://huggingface.co/FluidInference/nemotron-speech-streaming-en-0.6b-coreml/tree/0651794847e50f9687bcaa096c3f8ec696ac6fc4)
- [NVIDIA checkpoint and governing terms](https://huggingface.co/nvidia/nemotron-speech-streaming-en-0.6b)
