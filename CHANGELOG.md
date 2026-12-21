# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- CPU power draw in the Processor section (AMD socket power, read from the
  integrated GPU's SMU without root). Set `cpuPowerCap` to show a gauge.

### Changed

- The GPU card shows just the model (*RX 7900 XTX*), and both headline
  cards reserve one line for the name, so they're shorter.

### Removed

- GPU fan speed, secondary GPUs, and unrecognised sensors (e.g. USB
  controllers) from the panel.

## [1.2.2]

### Fixed

- The status badge pads the dot and label as a whole, so neither crowds
  its edges.

## [1.2.1]

### Changed

- Tighter spacing between the CPU and GPU readings on the bar.

## [1.2.0]

### Added

- Panel redesign: CPU and GPU headline cards show the hardware name (from
  `/proc/cpuinfo` and `lspci`), the live reading, a gauge, and the session
  peak, under a *Normal / Warm / Hot* status pill.
- Every detail row has a slim gauge, scaled to that sensor's critical point,
  and shows its session peak. Press `R` in the panel to reset peaks.
- GPU power draw (against its power cap) and fan speed.
- Secondary GPUs (e.g. the iGPU beside a discrete card) are listed by name.
- Loading and "no sensors found" states.
- Bar: CPU/GPU icons, a hover tooltip, middle-click to refresh, and a
  stacked layout on vertical bars.
- Settings in `shell.json`: `unit` (Celsius/Fahrenheit), `icons`,
  `interval`, `cpuHot`, `gpuHot`.

### Changed

- Friendlier labels: `Tccd1` becomes *CCD 1*, drives are *NVMe 1/2*, memory
  modules are *DIMM 1/2*. Each drive shows one composite reading instead of
  every per-die sensor.
- Gauges animate smoothly between readings, and refreshes update rows in
  place instead of rebuilding them.

### Fixed

- Temperature detection only reads `temp*` channels, so a GPU without a named
  temperature channel can no longer pick up a voltage as its temperature.
- GPU rows now honour their own critical thresholds for highlighting.

## [1.1.2]

### Fixed

- Escape (and Tab panel switching) work again in the thermal panel on
  Omarchy 4.5. The panel now hands its content to `KeyboardPanel` as lazy
  `content` and focuses it through `loadedContent`, which is how 4.5 routes
  keyboard focus. With the old eager children, keys never reached the panel,
  so it could only be closed by clicking.
- The panel content is built the first time it opens, not at shell startup
  on every monitor.
- Sensor labels and values render as plain text, so markup-shaped chip or
  channel names are never interpreted as rich text.
- Uses the namespaced `Commons.Color` fallback that Omarchy 4.5 uses.

## [1.1.1]

### Fixed

- Bounded `sensors -j` output so a malformed or unusually large run can no
  longer accumulate in the long-lived shell process: the command now runs
  under a 5-second timeout and its output is capped at 256 KiB.
- Capped the number of detail rows (256) and label length (64 characters)
  parsed from sensor output, without ever blocking CPU/GPU headline detection.
- Kept the last-good readings when parsing fails instead of blanking the bar.

## [1.1.0]

### Changed

- Renamed the detail panel title from "Temperatures" to "Thermals".
- Widened the bar's open-panel underline so it spans both temperature values.
- Removed the chip-name subtitles (e.g. `k10temp-pci-00c3`) from the CPU and
  GPU panel section headers.

### Removed

- Network-adapter temperature sensors are no longer shown; they added noise
  without useful signal.

## [1.0.0]

### Added

- CPU and GPU temperature bar widget for the Omarchy bar.
- Detailed thermal panel shown on click.
- Sensor readings via lm_sensors (AMD, Intel, and other sensors).
