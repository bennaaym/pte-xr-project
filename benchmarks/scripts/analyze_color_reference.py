import pathlib,json,csv
import numpy as np
from PIL import Image
from skimage.color import rgb2lab,deltaE_ciede2000
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle
import argparse

parser = argparse.ArgumentParser(description='Analyze the original Warm hand captures against the assumed reference. Original captures are required locally.')
parser.add_argument('results_dir', type=pathlib.Path,
                    help='Path to the original local benchmark run; measurement data is not bundled.')
folder = parser.parse_args().results_dir.resolve()
required = [folder / ('block-' + block + '-setup.png') for block in ('2-B', '3-C', '4-C', '5-B')]
missing = [path.name for path in required if not path.is_file()]
if missing:
    parser.error('Original captures are not bundled in Git. Point results_dir to the original local run. Missing: ' + ', '.join(missing))
# Coordinates chosen visually in hand interiors, before computing scores. Left-eye view only.
roi={'block-2-B':[(.197,.700),(.384,.660)],'block-3-C':[(.160,.665),(.398,.606)],'block-4-C':[(.218,.715),(.344,.679)],'block-5-B':[(.180,.700),(.375,.665)]}
def linear(x):return np.where(x<=.04045,x/12.92,((x+.055)/1.055)**2.4)
def encoded(x):return np.where(x<=.0031308,12.92*x,1.055*np.maximum(x,0)**(1/2.4)-.055)
w=np.array([.2126,.7152,.0722]);parameters=json.loads((folder/'color-model-parameters.json').read_text());g=linear(np.array(parameters['warm_srgb']))
images={};means={};coords={}
fig,axes=plt.subplots(2,2,figsize=(11,9))
for ax,(name,centers) in zip(axes.flat,roi.items()):
 im=np.asarray(Image.open(folder/(name+'-setup.png')).convert('RGB'))/255.;images[name]=im;h,width=im.shape[:2];means[name]=[];coords[name]=[]
 ax.imshow(im[:,:width//2]);ax.set_title(name.replace('block-','Block '));ax.axis('off')
 for hand,(x,y) in enumerate(centers):
  cx,cy=round(x*width),round(y*h);box=[cx-32,cy-32,cx+32,cy+32];coords[name].append(box)
  patch=im[box[1]:box[3],box[0]:box[2]];assert patch.shape==(64,64,3)
  means[name].append(linear(patch).mean(axis=(0,1)))
  ax.add_patch(Rectangle((box[0],box[1]),64,64,fill=False,edgecolor='#00ffff',linewidth=1.5));ax.text(box[0],box[1]-10,['Left','Right'][hand],color='#00ffff',fontsize=8)
fig.suptitle('Hand-color measurement regions · 64 × 64 pixels each · left-eye capture',fontsize=13)
fig.tight_layout();fig.savefig(folder/'color-measurement-regions.png',dpi=150);plt.close(fig)
results=[]
for pair,(bn,cn) in enumerate([('block-2-B','block-3-C'),('block-5-B','block-4-C')],1):
 for hand in range(2):
  b=means[bn][hand];c=means[cn][hand]
  for strength in [0.,.5,1.]:
   tinted=b*((1-strength)+strength*g);target=tinted*((b@w)/(tinted@w));clipped=np.clip(target,0,1)
   assert np.allclose(target,clipped),'Reference clipped; must document clipping'
   labs=rgb2lab(np.array([encoded(b),encoded(c),encoded(target)]).reshape(1,3,3)).reshape(3,3)
   eb=float(deltaE_ciede2000(labs[0],labs[2]));ec=float(deltaE_ciede2000(labs[1],labs[2]))
   results.append({'pair':pair,'hand':['left','right'][hand],'baseline_capture':bn,'enhanced_capture':cn,'reference_strength':strength,'baseline_deltaE00':eb,'enhanced_deltaE00':ec,'baseline_brightness_error_pct_points':abs(float((b-target)@w))*100,'enhanced_brightness_error_pct_points':abs(float((c-target)@w))*100,'baseline_Y':float(b@w),'enhanced_Y':float(c@w),'enhanced_luminance_change_percent':float((c@w-b@w)/(b@w)*100),'reference_srgb':encoded(target).tolist(),'baseline_srgb':encoded(b).tolist(),'enhanced_srgb':encoded(c).tolist()})
summary={}
for a in [0.,.5,1.]:
 r=[x for x in results if x['reference_strength']==a]
 eb=float(np.mean([x['baseline_deltaE00'] for x in r]));ec=float(np.mean([x['enhanced_deltaE00'] for x in r]))
 summary[str(a)]={'roi_pairs':len(r),'baseline_mean_deltaE00':eb,'enhanced_mean_deltaE00':ec,'relative_error_reduction_percent':(eb-ec)/eb*100 if eb>1e-8 else None,'baseline_brightness_error_pct_points':float(np.mean([x['baseline_brightness_error_pct_points'] for x in r])),'enhanced_brightness_error_pct_points':float(np.mean([x['enhanced_brightness_error_pct_points'] for x in r])),'mean_luminance_change_percent':float(np.mean([x['enhanced_luminance_change_percent'] for x in r]))}
method={'type':'device-capture measurements against an assumed reference; exploratory proxy, not calibrated physical ground truth','main_reference_strength':1.,'reference_definition':'Decode baseline B hand patch sRGB to linear RGB and average. Multiply by linearized room Warm color [1,0.62,0.34]; rescale the result to preserve that patch baseline luminance Y. Compare both B and C to this same target in CIELAB D65 using CIEDE2000.','formula':'b=mean(sRGB_decode(B_ROI)); g=sRGB_decode(warm_color); t=b*((1-alpha)+alpha*g); target=t*Y(b)/Y(t); Y(x)=0.2126 R+0.7152 G+0.0722 B. Main alpha=1; sensitivity alpha=0,0.5.','roi_selection':'Manual anatomical interior matching from displayed images, before computing error; 64x64 pixels each, both hands in left-eye view; no pixels treated as independent participants.','roi_boxes_xyxy':coords,'pairs':[['block-2-B','block-3-C'],['block-5-B','block-4-C']],'sample_size':'4 hand-patch pairs from 4 captures; 1 participant, 1 headset, Warm only','brightness_note':'Baseline brightness error is zero by construction because the target preserves B luminance. This is a preservation criterion, not an independently measured physical illumination target.','limitations':['Screenshots treated as sRGB; display optics and camera color were not calibrated.','Hands/head moved; spatial registration is approximate. Auto-exposure and camera processing were not locked.','Reference chosen for warm-color harmony with brightness preservation; another artistic or physical target can change the ranking.','No claim of absolute color fidelity, perceptual preference, Cool/Neutral improvement, or statistical significance.'],'summary':summary}
(folder/'color-reference-method.json').write_text(json.dumps(method,indent=2));(folder/'color-reference-observations.json').write_text(json.dumps(results,indent=2))
with (folder/'color-reference-results.csv').open('w',newline='') as f:
 writer=csv.DictWriter(f,fieldnames=list(results[0]));writer.writeheader();writer.writerows(results)
print(json.dumps(summary,indent=2))
