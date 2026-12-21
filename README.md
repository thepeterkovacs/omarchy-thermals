# Thermals

An [Omarchy](https://omarchy.org) bar widget that shows your CPU and GPU
temperatures at a glance, with a detailed thermal panel on click.

- **Bar**: CPU package temperature and GPU hotspot, side by side, with small
  CPU/GPU icons. It turns the bar's urgent color when things get too hot.
  Hover for a tooltip, middle-click to refresh right away.
- **Panel** (click the widget):
  - Headline cards for the CPU and GPU, showing the hardware name (e.g.
    *Ryzen 7 7800X3D*, *RX 7900 XTX*), the live reading, a gauge, and the
    session peak.
  - A *Normal / Warm / Hot* status pill.
  - Every other sensor as a row with a slim gauge scaled to that sensor's own
    critical point, plus its peak this session. Rows cover CPU cores/CCDs; GPU
    hotspot, edge, and memory; CPU and GPU power draw; NVMe/SATA drives;
    DIMMs; and motherboard sensors.
  - Readings close to their critical threshold are highlighted.
  - Press `R` to reset peaks, `Esc` to close.

Reads temperatures from [`lm_sensors`](https://github.com/lm-sensors/lm-sensors)
(`sensors -j`) and works with AMD and Intel CPUs and GPUs out of the box.

## Screenshots

The widget sits on the bar; clicking it opens the full thermal panel.

![Thermals on the Omarchy bar with the panel open](screenshots/desktop.png)

## Requirements

- Omarchy 4.5 or newer (Quickshell-based shell)
- `lm_sensors` installed and configured (`sudo sensors-detect`, then verify with
  `sensors`)

> **Note on NVIDIA GPUs:** discrete NVIDIA cards do not expose temperatures
> through `lm_sensors`, so their GPU reading will show `--`. AMD and Intel GPUs
> are fully supported.

## Install

```bash
omarchy plugin add https://github.com/thepeterkovacs/omarchy-thermals --enable
```

Or clone it into your plugins directory manually:

```bash
git clone https://github.com/thepeterkovacs/omarchy-thermals \
  ~/.config/omarchy/plugins/io.github.thepeterkovacs.thermals
omarchy restart shell
```

Then place it on the bar (if it isn't already):

```bash
omarchy plugin enable io.github.thepeterkovacs.thermals right
```

## Configuration

All settings are optional and go on the widget's entry in
`~/.config/omarchy/shell.json`. The file hot-reloads on save:

```json
{
  "id": "io.github.thepeterkovacs.thermals",
  "unit": "fahrenheit",
  "icons": false,
  "interval": 5,
  "cpuHot": 85,
  "gpuHot": 90,
  "cpuPowerCap": 162
}
```

| Setting    | Default     | Meaning                                              |
|------------|-------------|------------------------------------------------------|
| `unit`     | `"celsius"` | `"celsius"` or `"fahrenheit"`                        |
| `icons`    | `true`      | Show CPU/GPU icons next to the bar readings          |
| `interval` | `3`         | Seconds between sensor reads (1–60)                  |
| `cpuHot`   | `90`        | CPU °C that turns the bar urgent (warm 15° below)    |
| `gpuHot`   | `95`        | GPU hotspot °C that turns the bar urgent             |
| `cpuPowerCap` | unset    | CPU power limit in W; draws a gauge for CPU power    |

Thresholds are always given in °C, whatever `unit` is set to.

## License

[MIT](LICENSE)
