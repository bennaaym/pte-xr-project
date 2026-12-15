"""Historical December 5 device-session script. Read benchmarks/archive/README.md first."""
import os

if os.environ.get('PTE_ENABLE_ARCHIVED_DEVICE_SCRIPTS') != '1':
    raise SystemExit('Archived session script: process/object IDs and setup are specific to December 5. Read benchmarks/archive/README.md before adapting it.')

import csv, datetime, hashlib, json, pathlib, shutil, statistics, subprocess, time

root = pathlib.Path(os.environ['PTE_ROOT'])
out = root / 'benchmark-results/20261205-031155-comparison'
adb = str(root / 'tools/android-sdk/platform-tools/adb')
package = 'com.pte.research.ptexr.snehacutout'
def run(*args):
    return subprocess.check_output(args, text=True, timeout=30).strip()
def device(*args):
    return run(adb, '-s', os.environ['PTE_QUEST_SERIAL'], *args)

checks = []
for path in sorted(out.glob('block-*-before.json')) + sorted(out.glob('block-*-after.json')):
    state = json.loads(path.read_text())
    mode = path.name.split('-')[2]
    xr, color, runtime, mask = (state[k] for k in ('xr', 'color', 'runtime', 'mask'))
    assert xr['foveation_dynamic'] is False
    assert xr['foveation_level'] == 3
    assert xr['render_target_size_multiplier'] == 1
    assert state['viewport']['scaling_3d_scale'] == 1
    if mode == 'A':
        assert xr['environment_blend_mode'] == 0
        assert runtime['Members/_passthrough'] is None
        assert runtime['Members/_environment_depth'] is None
        assert mask['visible'] is False
    else:
        assert xr['environment_blend_mode'] == 2
        assert runtime['Members/_passthrough'] is not None
        assert mask['Members/environment_depth_active'] is True
        assert mask['visible'] is True
    if mode in ('A', 'B'):
        assert color['Members/_extension'] is None
        assert color['Members/_warm_lut'] is None
    else:
        assert color['Members/_extension'] is not None
        assert color['Members/_warm_lut'] is not None
        assert color['Members/_visible_tint'] > .01
    checks.append(path.name)
restored = json.loads((out / 'restored-state.json').read_text())
assert restored['xr']['foveation_dynamic'] is True
assert restored['xr']['environment_blend_mode'] == 2
assert restored['mask']['Members/environment_depth_active'] is True
assert restored['color']['Members/_extension'] is not None
assert restored['color']['Members/_visible_tint'] == 0
rows = list(csv.DictReader((out / 'comparison-readings.csv').open()))
assert len(rows) == 180
summary = json.loads((out / 'comparison-summary.json').read_text())
for mode in 'ABC':
    selected = [r for r in rows if r['mode'] == mode]
    assert len(selected) == 60
    for metric in ('fps', 'app_gpu_ms', 'timewarp_gpu_ms', 'stale_frames'):
        assert abs(statistics.mean(float(r[metric]) for r in selected) - summary[mode][metric]['mean']) < 1e-10
report = {'checked_at': datetime.datetime.now().astimezone().isoformat(),
          'state_snapshots_verified': checks, 'performance_samples_verified': len(rows),
          'normal_runtime_state_verified_before_restart': True}
report['reverse_before_cleanup'] = device('reverse', '--list')
report['old_app_pid'] = device('shell', 'pidof', package)
package_path = device('shell', 'pm', 'path', package).splitlines()[0].removeprefix('package:')
report['installed_apk_sha256'] = device('shell', 'sha256sum', package_path).split()[0]
report['local_apk_sha256'] = hashlib.sha256((root / 'builds/quest-remote-deploy.apk').read_bytes()).hexdigest()
assert report['installed_apk_sha256'] == report['local_apk_sha256'] == '7095b429e6acaa43b09e7557457d875de368c5e75c22bc6d93d6367d701d1665'
device('reverse', '--remove', 'tcp:6007')
device('shell', 'am', 'force-stop', package)
report['launch_result'] = device('shell', 'am', 'start', '-n', package + '/com.godot.game.GodotAppLauncher')
time.sleep(12)
report['new_app_pid'] = device('shell', 'pidof', package)
assert report['new_app_pid'] != report['old_app_pid']
report['reverse_after_cleanup'] = device('reverse', '--list')
assert not report['reverse_after_cleanup']
logs = device('logcat', '-d', '-v', 'threadtime', '--pid=' + report['new_app_pid'], '-s', 'godot:I', '*:S')
(out / 'restored-app-startup.log').write_text(logs + '\n')
report['startup_checks'] = {name: text in logs for name, text in {
    'neutral_preset': '[Lighting] Applied NEUTRAL preset',
    'color_ready': '[PTE Color] Adaptive passthrough lighting ready.',
    'depth_active': '[XR] Environment depth active.'
}.items()}
report['source_status_after'] = run('git', '-C', str(root / 'project'), 'status', '--porcelain')
assert report['source_status_after'] == ''
shutil.copyfile(root / 'benchmark-tools/debug-messages.jsonl', out / 'debug-verification.jsonl')
(out / 'restoration-check.json').write_text(json.dumps(report, indent=2))
print(json.dumps(report, indent=2))
