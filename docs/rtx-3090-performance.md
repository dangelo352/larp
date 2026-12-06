# RTX 3090 frame pacing

This patch was built locally from the v1.1.6 source at `c048b3a`. The test machine used an RTX 3090 and the Series S profile at 1920×1080. The changes are opt-in.

## What changed

- `LARP_KEEP_WARM_PIPELINES=1` keeps graphics pipeline state objects alive after prewarm. Loading a cached driver blob can still require creating a live D3D12 pipeline object. Keeping the object resident avoids that creation when a draw first uses it. This increases system memory use and can extend the initial prewarm.
- With warm retention enabled, the first draw queues an optional quad-mask variant and can use the base pipeline while the variant builds. Required graphics and compute pipelines still use the existing wait paths, including the full waits for one-time and previously deferred graphics pipelines.
- Gameplay pipeline waits and uncached pipeline creations at or above 50 ms are logged separately. These messages help identify cases where compilation contributes to a hitch.
- On this machine, setting the existing `LARP_FG_PACE_MADE=0` option improved the measured swap-chain submission cadence with FSR 2×. It paces from the title present. Try the upstream default on other systems and compare in the same scene.

## Reproduce the test setup

1. [Build the patched executable from source](../README.md#building-from-source) and place it in your existing LARP installation. Reuse the pipeline cache for the same title build, GPU, and driver. A cold or invalidated cache can still take time to warm up.
2. Set these options in the shell that starts LARP.

   ```powershell
   $env:LARP_KEEP_WARM_PIPELINES = '1'
   $env:LARP_PIPELINE_WAIT_MS = '0'
   $env:LARP_FG_PACE_MADE = '0'
   $env:LARP_RESOLUTION = '1920x1080'
   $env:LARP_DISPLAY_MODE = 'borderless'
   $env:LARP_DLSS_PRESET = 'K'
   ```

3. Launch with `--console series-s`. In F10, set the frame rate to 30, upscaler to DLSS Performance, Reflex to On, and frame generation to 2× with the FSR frame generator. This produces a target of 60 displayed FPS from 30 rendered FPS. Compare the same route with frame generation Off if moving objects appear doubled.

The initial timing samples below used an 8 ms pipeline wait budget. Use `0` if faces, hair, or lighting turn black. This allows a newly needed pipeline to finish without dropping the first draw to the budget. Restart LARP to rebuild one-time lighting and character passes. The upstream report describes how a missed draw can leave those passes incomplete. [Upstream issue #335](https://github.com/gamingwithhomie/larp/issues/335)

## Observed results

- The warm-cache run reported 84,052 cache hits at startup. Counts vary by cache, driver, and title build.
- In short camera sweeps, the measured 95th-percentile gap between swap-chain submissions was about 25.7 ms with GPU-completion pacing and 18.5 ms with title-present pacing. Both runs averaged around 60 submissions per second. This is a submission measurement. Monitor scanout and other routes can behave differently.
- In a roughly three-minute gameplay sample, the typical 95th-percentile rendered frame interval was 33.7 ms and the longest interval was 98.2 ms. Earlier gameplay still had much longer hitches without a logged pipeline wait. The patch reduces a specific source of stutter and residual frame-time spikes remain.
