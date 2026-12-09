# PTE XR benchmark code

Python analysis/reporting code and GDScript debugger helpers used for the December 5, 2026 Quest 3S comparison. This branch contains benchmark code and usage documentation. Measurement files, reports, screenshots and device logs remain local and are not versioned here.

The app's runtime scripts, scenes and export settings are unchanged. `.gdignore` excludes this directory from Godot's project resource scan.

## Files and languages

| File | Purpose |
| --- | --- |
| `scripts/make_comparison_report.py` | Rebuild the historical HTML report and difference tables from local saved data; Python standard library only. |
| `scripts/analyze_color_reference.py` | Calculate CIEDE2000 and brightness metrics from the original captured hand patches. |
| `scripts/export_color_luts.gd` | Export the app's original lookup tables and color parameters offline. LUT images were not used for the reported captured-color scores. |
| `archive/20261205/run_comparison.py` | Historical A/B/C sequence, runtime state checks, capture and log collection. |
| `archive/20261205/debug_control.gd` | Historical localhost Godot debugger bridge using a JSON command file. |
| `archive/20261205/verify_and_restore_comparison.py` | Historical data checks, APK hash check, debugger disconnection and normal app restart. |

## Comparison design

| Condition | PTE | Color enhancement |
| --- | --- | --- |
| A | Off; room and XR tracking retained | Off |
| B | On | Off |
| C | On | On |

The collector uses A/B/C/C/B/A, two 30-second blocks per condition. Runtime state checks, screenshots and transitions occur outside the timed windows. The room uses the Warm preset; foveation is temporarily fixed at level 3. See [the historical session notes](archive/README.md) for the actual existing app methods invoked and restoration procedure.

The color analysis compares original and enhanced hand captures to an assumed Warm target that preserves each baseline patch's luminance. It reports CIEDE2000, brightness error and sensitivity to alternative reference strengths. Baseline brightness error is zero by construction. This is an exploratory reference-based metric, not calibrated physical color accuracy. Manually matched patches, camera exposure, pose variation and runtime settings must be considered when interpreting results.

## Regenerate the historical report offline

From the repository root, using Python 3 (the original run used Python 3.12):

```sh
python3 benchmarks/scripts/make_comparison_report.py /path/to/original/run
```

The input directory must contain the original `comparison-summary.json`, `comparison-info.json`, `comparison-readings.csv`, `color-reference-method.json`, and `restoration-check.json`. On the original workstation, this is the `PTE-XR-Research/benchmark-results/20261205-031155-comparison` folder under the Desktop.

The command rewrites that directory's HTML report, difference CSV and block summary from saved observations. It does not access the headset. The report template includes details specific to the December 5 experiment and its recorded restoration checks; it is not a generic report template for arbitrary new runs or a check of the device's current state.

To export the resulting HTML to PDF with an installed LibreOffice:

```sh
libreoffice --headless --convert-to pdf \
  --outdir /path/to/original/run \
  /path/to/original/run/PTE-XR-Comparison-Report.html
```

## Reproduce the color analysis

Provide a local directory containing `color-model-parameters.json` and the original `block-2-B-setup.png`, `block-3-C-setup.png`, `block-4-C-setup.png`, and `block-5-B-setup.png` files:

```sh
python3 -m venv benchmarks/.venv
benchmarks/.venv/bin/python -m pip install -r benchmarks/requirements.txt
benchmarks/.venv/bin/python benchmarks/scripts/analyze_color_reference.py /path/to/original/run
```

The pixel regions and pairings are specific to those four original captures. New captures require new anatomical matching and a separately defined protocol. The analysis writes numeric results and an annotated region image to the supplied directory; it does not modify the source captures.

For optional offline LUT export, set `PTE_BENCHMARK_RESULTS` to an existing absolute output directory and run Godot with the repository as its project path and `benchmarks/scripts/export_color_luts.gd` as its script. Use the same app revision for matching parameters. This export does not connect to a Quest.

## Live-session scripts and provenance

The scripts under `archive/20261205/` contain process/object IDs specific to the historical app session. They are guarded against accidental execution and require adaptation and fresh ID discovery before reuse. Setting their opt-in environment variable alone does not make the old IDs valid. Read [archive/README.md](archive/README.md) first.

The original measured app used Godot 4.7.2, OpenXR Vendors 5.1.0, source commit `961e01665aef9806a188bcef64461aeaa346845c`, and package `com.pte.research.ptexr.snehacutout`. The existing installed debug APK was controlled in memory, without editing app source or rebuilding it.

Packaging changes are limited to configurable paths, clear missing-input errors and opt-in guards around historical device scripts. Calculation formulas are retained. `source-manifest.json` records original/published script hashes and the adaptations. No device scripts were executed when preparing this branch.
