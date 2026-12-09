import csv, html, json, pathlib, statistics

import argparse

parser = argparse.ArgumentParser(description='Regenerate the December 5 report from saved benchmark measurements; no headset access.')
parser.add_argument('results_dir', type=pathlib.Path,
                    help='Path to the original local benchmark run; measurement data is not bundled.')
folder = parser.parse_args().results_dir.resolve()
s = json.loads((folder/'comparison-summary.json').read_text())
color = json.loads((folder/'color-reference-method.json').read_text())
restore = json.loads((folder/'restoration-check.json').read_text())
meta = json.loads((folder/'comparison-info.json').read_text())
assert all(restore['startup_checks'].values())
assert restore['source_status_after'] == ''
assert not meta.get('error')
rows = list(csv.DictReader((folder/'comparison-readings.csv').open()))
assert len(rows) == len({r['device_time'] for r in rows}) == 180

metrics = [
    ('Frame rate (FPS; higher is better)', 'fps', 1, 2),
    ('Reported app GPU time (ms)', 'app_gpu_ms', 1, 3),
    ('TimeWarp GPU time (ms)', 'timewarp_gpu_ms', 1, 3),
    ('Repeated frames per second', 'stale_frames', 1, 2),
    ('GPU utilization (%)', 'gpu_fraction', 100, 1),
]
metric_rows = ''.join('<tr><td>'+label+'</td>'+''.join(f'<td>{s[m][key]["mean"]*scale:.{dp}f}</td>' for m in 'ABC')+'</tr>' for label,key,scale,dp in metrics)
metric_rows += '<tr><td>Repeated frames in 60 reports (total)</td>'+''.join(f'<td>{s[m]["stale_frames"]["sum"]:.0f}</td>' for m in 'ABC')+'</tr>'
delta_rows = []
delta_csv = []
for label,key,dp in [('Frame rate (FPS)','fps',2),('App GPU time (ms)','app_gpu_ms',3),('TimeWarp GPU time (ms)','timewarp_gpu_ms',3),('Repeated frames/second','stale_frames',2)]:
    cells=[]
    for a,b in [('A','B'),('B','C')]:
        delta=s[b][key]['mean']-s[a][key]['mean']; pct=delta/s[a][key]['mean']*100
        cells.append(f'<td>{delta:+.{dp}f} ({pct:+.2f}%)</td>')
        delta_csv.append({'metric':label,'comparison':b+' minus '+a,'absolute_difference':delta,'percent_difference':pct})
    delta_rows.append('<tr><td>'+label+'</td>'+''.join(cells)+'</tr>')
with (folder/'comparison-differences.csv').open('w',newline='') as f:
    writer=csv.DictWriter(f,fieldnames=list(delta_csv[0]));writer.writeheader();writer.writerows(delta_csv)
block_summary=[]
for block in range(1,7):
    selected=[r for r in rows if int(r['block'])==block]
    block_summary.append({'block':block,'mode':selected[0]['mode'],'samples':len(selected),**{m:statistics.mean(float(r[m]) for r in selected) for m in ['fps','app_gpu_ms','timewarp_gpu_ms','stale_frames']}})
(folder/'block-summary.json').write_text(json.dumps(block_summary,indent=2))
c=color['summary']['1.0']
sensitivity=''.join(f'<tr><td>{label}</td><td>{color["summary"][strength]["baseline_mean_deltaE00"]:.2f}</td><td>{color["summary"][strength]["enhanced_mean_deltaE00"]:.2f}</td></tr>' for strength,label in [('1.0','Full Warm shift (main assumption)'),('0.5','Half Warm shift'),('0.0','Keep original hand color')])
doc=f'''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>PTE XR — Quest 3S comparison</title>
<style>
@page {{size:A4; margin:12mm 15mm;}}
body {{font-family:Arial,sans-serif; font-size:9.25pt; line-height:1.10; color:#203340; margin:0;}}
h1 {{font-size:21pt; color:#145365; margin:3px 0 7px;}}
h2 {{font-size:11.5pt; color:#145365; margin:9px 0 4px;}}
p {{margin:3px 0;}}
table {{width:100%; border-collapse:collapse; font-size:8.8pt; margin:4px 0;}}
td,th {{padding:3px; border-bottom:1px solid #d2dce0; vertical-align:top;}}
th {{background:#e8f0f3; text-align:left;}}
.kicker {{font-size:8.5pt; color:#58727e; font-weight:bold;}}
.note {{padding:7px; background:#edf4f6; border-left:3px solid #277e92;}}
.small {{font-size:8.4pt; color:#4c616d;}}
.pagebreak {{page-break-before:always;}}
code {{font-family:monospace; font-size:8.2pt;}}
a {{color:#145365;}}
</style></head><body>
<p class="kicker">QUEST 3S · 5 DECEMBER 2026 · EXPLORATORY MEASUREMENTS · 1 / 2</p>
<h1>PTE XR benchmark comparison</h1>
<p class="note"><b>All three requested comparisons now have results.</b> Performance was measured on the existing installed app. Color was measured from headset captures against an explicitly assumed Warm target; physical color accuracy remains unvalidated.</p>
<p><b>A:</b> PTE off, room and XR tracking retained. <b>B:</b> PTE on, color enhancement off. <b>C:</b> PTE and color enhancement on. The room used its existing Warm preset throughout.</p>

<h2>1. Frame rendering — measured on the Quest</h2>
<p>Two 30-second blocks per condition: <b>A → B → C → C → B → A</b>. Means below use 60 approximately one-second reports per condition. Display refresh was 72 Hz throughout.</p>
<table width="100%" cellpadding="3" cellspacing="0"><tr><th width="52%">Metric</th><th width="16%">A · PTE off</th><th width="16%">B · PTE</th><th width="16%">C · Enhanced</th></tr>{metric_rows}</table>
<p class="small">TimeWarp is the headset compositor’s view correction. Repeated frames are the runtime’s “Stale” count. GPU times and repeated frames are better when lower. FPS values are short-window runtime reports; the display remained at 72 Hz. <a href="https://developers.meta.com/vr/documentation/android-apps/spatial-sdk/ts-logcat-stats/">Metric definitions</a>.</p>

<table width="100%" cellpadding="3" cellspacing="0"><tr><th width="40%">Observed difference</th><th width="30%">PTE: B − A</th><th width="30%">Enhancement: C − B</th></tr>{''.join(delta_rows)}</table>
<p><b>Reading the result:</b> PTE-on conditions had lower frame rates and more repeated frames. With enhancement, reported app GPU time was 0.125 ms higher and TimeWarp was 0.223 ms higher. The app GPU difference is small relative to block variation: C’s two block means were 12.903 and 13.502 ms.</p>
<p class="small"><b>Attribution limit:</b> runtime resolution scale and reported GPU levels differed between A and B/C (details on page 2). These are observed system results; they do not establish an isolated, fixed-resolution feature cost.</p>

<h2>2. Color — captured hands versus an assumed target</h2>
<p>The target shifts each baseline hand patch toward the room’s Warm color while preserving its original luminance. Four matched hand-patch pairs from four captures were compared; lower error is better.</p>
<table width="100%" cellpadding="3" cellspacing="0"><tr><th width="52%">Mean error against assumed target</th><th width="24%">B · Original PTE</th><th width="24%">C · Enhanced PTE</th></tr>
<tr><td>Color difference (CIEDE2000 / ΔE00)</td><td>{c['baseline_mean_deltaE00']:.2f}</td><td>{c['enhanced_mean_deltaE00']:.2f}</td></tr>
<tr><td>Brightness error (percentage points of linear white)</td><td>0.000*</td><td>{c['enhanced_brightness_error_pct_points']:.3f}</td></tr></table>
<p><b>Result:</b> color error was <b>{c['relative_error_reduction_percent']:.1f}% lower</b> under this assumption, while measured hand-patch luminance was <b>{abs(c['mean_luminance_change_percent']):.1f}% lower</b> on average. This supports a closer match to that chosen Warm target, with imperfect brightness preservation.</p>
<p class="small">*Baseline brightness error is zero by construction because the target preserves B’s luminance. These are screenshot measurements, not calibrated through-lens measurements or proof of a preferred appearance.</p>
<p class="small"><b>App restored:</b> Neutral preset, PTE, depth and color processing active; dynamic foveation restored. The installed APK matches the original file. Project source is clean; no app rebuild, reinstall or GitHub push was used for this comparison.</p>

<p class="kicker" style="page-break-before:always">METHODS, ASSUMPTIONS &amp; EVIDENCE · 2 / 2</p>
<h1>How this test was performed</h1>

<h2>3. How PTE and enhancement were switched off</h2>
<p>The existing debug APK was controlled temporarily through Godot’s debugger. Existing functions were invoked in memory; project scripts and scene files were not edited.</p>
<p><b>A — PTE off:</b> <code>XRRuntime._disable_mesh_passthrough()</code> stopped environment-depth processing, disabled color processing, hid the hand/body cutout masks and switched OpenXR to opaque rendering. Opaque mode stops the passthrough layer. The room and XR tracking remained active. <a href="https://godotvr.github.io/godot_openxr_vendors/api/class_openxrfbpassthroughextension.html">Vendor API behavior</a>.</p>
<p><b>B — PTE on, enhancement off:</b> restarted PTE with <code>_on_session_begun()</code>, then called <code>PassthroughColor.end_session()</code>. This reset the color filter, released its lookup tables and stopped the color update loop; depth and cutout masks stayed active.</p>
<p><b>C — enhanced PTE:</b> restarted the normal PTE session, including color processing. Active depth, visible masks, loaded color tables and a nonzero tint were verified. State snapshots before and after every block confirmed A/B/C settings.</p>

<h2>4. Protocol and performance limitations</h2>
<p>One participant and one Quest 3S; seated, hands held in front, facing the same area. Six blocks provided 180 reports, recorded 03:12:26–03:16:32 CET on the device. Captures, switching and inspection were outside timed windows, followed by a five-second settling period. Hand/head pose was manually maintained and changed between captures.</p>
<p>Foveation was temporarily fixed at level 3, with dynamic foveation off. Godot’s render-target multiplier and viewport scale were 1.0. GPU frequency was 640 MHz and battery temperature 36 °C throughout. Runtime power level was 0 (normal).</p>
<p><b>Uncontrolled runtime differences:</b> reported resolution scale SF was 0.80–1.00 in A, 0.50 in B and 0.50–0.51 in C. SF is submitted versus recommended framebuffer resolution; exact eye-buffer dimensions were not independently logged. Reported GPU level was 5 in A and 2 in B/C despite the same recorded GPU frequency; CPU frequency varied. <a href="https://developers.meta.com/vr/documentation/android-apps/spatial-sdk/ts-logcat-stats/">Runtime definitions</a>.</p>
<p>TimeWarp stayed enabled for normal viewing. Reported app GPU time can include compositor preemption, so App and TimeWarp are not added as independent costs. Only two blocks per condition were recorded; samples are correlated, not 60 independent trials. No significance test or per-frame p95/p99 claim is made. <a href="https://developers.meta.com/horizon/documentation/unreal/po-per-frame-gpu/">Meta GPU timing guidance</a>.</p>

<h2>5. Assumed color reference and sensitivity</h2>
<p>From the left eye only, manually matched 64 × 64-pixel interior patches on each hand were selected before calculating scores. Pairs were B2→C3 and B5→C4. Captures were treated as sRGB. Let <b>b</b> be the baseline patch’s mean linear RGB and <b>g</b> the linearized Warm color (1.00, 0.62, 0.34):</p>
<p class="note"><code>t = b × [(1 − α) + αg]; target = t × Y(b) / Y(t)</code><br><code>Y(x) = 0.2126R + 0.7152G + 0.0722B</code><br>Main reference: α = 1. Both captured B and C patch means were compared with this same target in CIELAB D65 using <a href="https://www.hajim.rochester.edu/ece/sites/gsharma/ciede2000/">CIEDE2000</a>.</p>
<table width="100%" cellpadding="3" cellspacing="0"><tr><th width="60%">Alternative assumed target</th><th width="20%">B · ΔE00</th><th width="20%">C · ΔE00</th></tr>{sensitivity}</table>
<p class="small">The ranking depends on the chosen target. Brightness error is mean |Y(observed) − Y(target)| × 100; the 10.4% darkening is the mean relative change per patch pair. Camera auto-exposure was not locked, patch registration was approximate, and camera/display color was not calibrated. Warm only was tested; no claim is made about Cool, Neutral, physical color fidelity or user preference.</p>

<h2>6. Reproduction and restoration</h2>
<p class="small">Godot 4.7.2; OpenXR Vendors 5.1.0; source commit <code>{meta['source_commit'][:12]}</code>; package <code>com.pte.research.ptexr.snehacutout</code>. After restoring normal settings, the temporary connection was removed and the original app restarted. Startup logs confirmed Neutral, color and depth active; APK SHA-256 matched the existing build.</p>
<p class="small">Evidence saved beside this report: <b>comparison-readings.csv</b>, <b>comparison-differences.csv</b>, raw block logs, before/after state files, <b>color-reference-method.json</b>, <b>color-reference-results.csv</b>, <b>color-measurement-regions.png</b>, and <b>restoration-check.json</b>. This comparison supersedes the earlier single-condition report’s pending comparisons.</p>
</body></html>'''
path=folder/'PTE-XR-Comparison-Report.html'
path.write_text(doc)
print(path)
