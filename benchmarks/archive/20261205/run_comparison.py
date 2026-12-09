"""Historical December 5 device-session script. Read benchmarks/archive/README.md first."""
import os

if os.environ.get('PTE_ENABLE_ARCHIVED_DEVICE_SCRIPTS') != '1':
    raise SystemExit('Archived session script: process/object IDs and setup are specific to December 5. Read benchmarks/archive/README.md before adapting it.')

import subprocess,pathlib,json,time,datetime,re,csv,statistics,shutil
root=pathlib.Path(os.environ['PTE_ROOT']);base=root/'benchmark-tools';adb=str(root/'tools/android-sdk/platform-tools/adb');pkg='com.pte.research.ptexr.snehacutout'
out=root/'benchmark-results'/datetime.datetime.now().strftime('%Y%m%d-%H%M%S-comparison');out.mkdir()
ids={'runtime':61069068705,'color':61052291488,'mask':60532197761,'camera':60498643327,'left':60565752195,'right':60616083846,'viewport':36842767945,'xr':'-9223372026251574956'}
def read(*args):return subprocess.check_output([adb,*args],text=True,timeout=20)
def send(messages,name):
 c={'id':name+'-'+str(time.time_ns()),'messages':messages};tmp=base/'command.tmp';tmp.write_text(json.dumps(c));tmp.replace(base/'command.json')
 return c

def inspect(name):
 offset=(base/'debug-messages.jsonl').stat().st_size
 send([['scene:inspect_object',[v]] for v in ids.values()],name)
 deadline=time.monotonic()+5;state={}
 while time.monotonic()<deadline:
  time.sleep(.15)
  with (base/'debug-messages.jsonl').open() as f:f.seek(offset);lines=f.readlines()
  for line in lines:
   try:r=json.loads(line)
   except:continue
   if r['kind']=='received' and r['data'][0]=='scene:inspect_object' and r['data'][2]:
    v=r['data'][2];state[str(v[0])]={p[0]:p[-1] for p in v[2]}
  if len(state)==len(ids):break
 named={k:state.get(str(v),{}) for k,v in ids.items()};(out/(name+'.json')).write_text(json.dumps(named,indent=2));return named

def number(v,k):
 m=re.match(r'-?[\d.]+',v.get(k,''));return float(m[0]) if m else None

def parse(text,mode,block):
 result=[]
 for line in text.splitlines():
  m=re.match(r'(\d\d-\d\d \d\d:\d\d:\d\d\.\d+)\s+(\d+)\s+\d+\s+\w\s+VrApi\s*:\s*(.*)',line)
  if not m or 'FPS=' not in m[3]:continue
  v=dict(re.findall(r'(?:^|,)([^,=]+)=([^,]+)',m[3]));fps=v.get('FPS','').split('/')
  if len(fps)!=2:continue
  row={'mode':mode,'block':block,'device_time':m[1],'fps':float(fps[0]),'refresh_hz':float(fps[1])}
  for source,dest in {'App':'app_gpu_ms','TW':'timewarp_gpu_ms','Stale':'stale_frames','Tear':'screen_tears','GPU%':'gpu_fraction','CPU%':'cpu_fraction','Temp':'battery_c','PLS':'power_level','SF':'resolution_scale','Prd':'prediction_ms'}.items():row[dest]=number(v,source)
  row['foveation']=v.get('Fov','');cl=re.search(r',CPU\d+/GPU=(\d+)/(\d+),([\d.]+)/([\d.]+)MHz',m[3])
  for i,key in enumerate(['cpu_level','gpu_level','cpu_mhz','gpu_mhz'],1):row[key]=float(cl[i]) if cl else None
  result.append(row)
 return result

pid=read('shell','pidof',pkg).strip();assert pid=='15836',pid
assert 'mWakefulness=Awake' in read('shell','dumpsys','power')
meta={'started_at':datetime.datetime.now().astimezone().isoformat(),'pid':pid,'sequence':['A','B','C','C','B','A'],'measurement_seconds_per_block':30,'mode_definitions':{'A':'PTE off via XRRuntime._disable_mesh_passthrough: no passthrough layer, depth or masks; VR scene and tracking retained','B':'PTE on via XRRuntime._on_session_begun; color disabled via PassthroughColor.end_session; filter reset, LUTs released and color update loop stopped','C':'PTE and color restarted via XRRuntime._on_session_begun; nonzero tint verified'},'settings':'WARM preset; foveation level 3, dynamic foveation false; render-target multiplier 1.0 and viewport scale 1.0; original scene assets; original debug APK','instructions':'Seated, face same room area, both hands in front; subject controlled pose, no prerecorded motion','source_commit':subprocess.check_output(['git','-C',str(root/'project'),'rev-parse','HEAD'],text=True).strip(),'blocks':[]}
rawfile=(out/'comparison-raw.log').open('wb');proc=subprocess.Popen([adb,'logcat','-v','threadtime','-T','1','--pid='+pid,'-s','VrApi:I','godot:I','*:S'],stdout=rawfile,stderr=subprocess.PIPE)
rows=[]
try:
 send([['scene:live_node_call',[3,'apply_preset',1]],['scene:live_node_call',[1,'set_indexed',{'nodepath':'_openxr:foveation_dynamic'},False]],['scene:live_node_call',[1,'set_indexed',{'nodepath':'_openxr:foveation_level'},3]]],'consistent-settings');time.sleep(1)
 print(json.dumps({'status':'started','folder':str(out)}),flush=True)
 for i,mode in enumerate(meta['sequence'],1):
  commands=[['scene:live_node_call',[1,'_disable_mesh_passthrough']]]
  if mode!='A':commands.append(['scene:live_node_call',[1,'_on_session_begun']])
  send(commands,f'block-{i}-{mode}');time.sleep(3)
  if mode=='B':send([['scene:live_node_call',[2,'end_session']]],f'block-{i}-color-off');time.sleep(1)
  state=inspect(f'block-{i}-{mode}-before')
  assert state['xr'].get('foveation_dynamic') is False,state['xr']
  assert state['xr'].get('foveation_level')==3,state['xr']
  if mode=='A':
   assert state['runtime'].get('Members/_passthrough') is None
   assert state['runtime'].get('Members/_environment_depth') is None
   assert state['mask'].get('visible') is False
   assert state['viewport'].get('transparent_bg') is False
   assert state['xr'].get('environment_blend_mode')==0
  else:
   assert state['runtime'].get('Members/_passthrough') is not None
   assert state['mask'].get('Members/environment_depth_active') is True
   assert state['mask'].get('visible') is True
   assert state['left'].get('visible') is True or state['right'].get('visible') is True,'Hands not tracked in view'
   assert state['xr'].get('environment_blend_mode')==2
   if mode=='B':assert state['color'].get('Members/_extension') is None and state['color'].get('Members/_warm_lut') is None
   if mode=='C':assert state['color'].get('Members/_extension') is not None and abs(state['color'].get('Members/_visible_tint',0))>.01
  with (out/f'block-{i}-{mode}-setup.png').open('wb') as f:subprocess.run([adb,'exec-out','screencap','-p'],stdout=f,check=True,timeout=15)
  time.sleep(5)
  start_offset=(out/'comparison-raw.log').stat().st_size;start=time.monotonic()
  print(json.dumps({'block':i,'mode':mode,'phase':'measuring','seconds':30}),flush=True)
  for _ in range(30):time.sleep(1)
  end_offset=(out/'comparison-raw.log').stat().st_size
  with (out/'comparison-raw.log').open('rb') as f:f.seek(start_offset);data=f.read(end_offset-start_offset).decode(errors='replace')
  (out/f'block-{i}-{mode}-measured.log').write_text(data)
  r=parse(data,mode,i);rows.extend(r)
  meta['blocks'].append({'block':i,'mode':mode,'elapsed':time.monotonic()-start,'samples':len(r),'first_sample':r[0]['device_time'] if r else None,'last_sample':r[-1]['device_time'] if r else None,'state_verified':True})
  inspect(f'block-{i}-{mode}-after')
  assert len(r)>=27,'Insufficient active samples'
  assert 'mWakefulness=Awake' in read('shell','dumpsys','power'),'Headset slept'
  print(json.dumps({'block':i,'mode':mode,'samples':len(r),'fps':statistics.mean(x['fps'] for x in r),'gpu_ms':statistics.mean(x['app_gpu_ms'] for x in r)}),flush=True)
except Exception as exc:
 meta['error']=repr(exc);print(json.dumps({'error':repr(exc)}),flush=True)
finally:
 send([['scene:live_node_call',[1,'_disable_mesh_passthrough']],['scene:live_node_call',[3,'apply_preset',0]],['scene:live_node_call',[1,'set_indexed',{'nodepath':'_openxr:foveation_dynamic'},True]],['scene:live_node_call',[1,'_on_session_begun']]],'restore-normal')
 time.sleep(3);inspect('restored-state')
 proc.terminate();proc.wait(timeout=5);rawfile.close()
 meta['ended_at']=datetime.datetime.now().astimezone().isoformat();meta['source_status_after']=subprocess.check_output(['git','-C',str(root/'project'),'status','--porcelain'],text=True)
 (out/'comparison-info.json').write_text(json.dumps(meta,indent=2))
 if rows:
  with (out/'comparison-readings.csv').open('w',newline='') as f:w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
 summary={}
 for mode in ['A','B','C']:
  selected=[r for r in rows if r['mode']==mode];metrics={}
  for key in selected[0] if selected else []:
   values=[r[key] for r in selected if isinstance(r[key],(int,float))]
   if values:metrics[key]={'mean':statistics.mean(values),'min':min(values),'max':max(values),'sum':sum(values),'n':len(values)}
  summary[mode]=metrics
 (out/'comparison-summary.json').write_text(json.dumps(summary,indent=2));shutil.copy(base/'debug-messages.jsonl',out/'debug-verification.jsonl')
 print(json.dumps({'status':'finished','folder':str(out),'error':meta.get('error'),'samples':len(rows)}),flush=True)
