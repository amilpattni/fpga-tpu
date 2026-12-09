"""Export finishing constants and Python-reference vectors from the integer model."""
import hashlib
import json
from pathlib import Path
import torch
from torchvision.datasets import MNIST
from integer import integer_scores

ROOT=Path(__file__).resolve().parents[1]
checkpoint=ROOT/'artifacts/mnist-integer.pt'
p=torch.load(checkpoint,map_location='cpu',weights_only=True)
assert p['format_version']==1
checkpoint_hash=hashlib.sha256(checkpoint.read_bytes()).hexdigest()
weight_manifest=json.loads((ROOT/'hardware/mem/weights_8x8/manifest.json').read_text())
if weight_manifest['checkpoint_sha256']!=checkpoint_hash:
    raise ValueError('Weight ROMs belong to another checkpoint; rerun export_weights.py first.')
mult=int(p['hidden_multiplier']); shift=int(p['hidden_shift'])
assert 0<mult<2**31 and 1<=shift<=63
out=ROOT/'hardware/mem/finish_8'
out.mkdir(parents=True,exist_ok=True)
def hex_file(name,values,width):
    (out/name).write_text(''.join(f'{v & ((1<<width)-1):0{width//4}x}\n' for v in values))
biases=[]
for key,size in [('hidden_bias',64),('output_bias',16)]:
    b=p[key].tolist()+[0]*max(0,size-len(p[key]))
    for g in range(size//8): biases.append(sum((int(b[g*8+c])&0xffffffff)<<(32*c) for c in range(8)))
hex_file('biases.hex',biases+[0]*(16-len(biases)),256)
(out/'constants.svh').write_text(f'parameter longint unsigned MULTIPLIER = {mult},\nparameter int SHIFT = {shift},\n')
# Real image dot products and exact expected finishing outputs, plus boundary cases.
data=MNIST(ROOT/'data',train=False,download=False)
pixels=data.data[:16].reshape(-1,784).to(torch.int64)
a=pixels@p['hidden_weight'].to(torch.int64).T
b=a+p['hidden_bias'].to(torch.int64)
h=((b.clamp_min(0)*mult+(1<<(shift-1)))>>shift).clamp(0,255)
o=h@p['output_weight'].to(torch.int64).T
scores=integer_scores(pixels.to(torch.uint8),p).to(torch.int64)
assert torch.equal(o+p['output_bias'].to(torch.int64),scores)
hex_file('pixels.hex',pixels.flatten().tolist(),8)
hex_file('hidden.hex',h.flatten().tolist(),8)
hex_file('scores.hex',scores.flatten().tolist(),32)
vectors=[]
for image in range(16):
    for layer,totals,expected,groups in [(0,a[image],h[image],8),(1,o[image],scores[image],2)]:
        for group in range(groups):
            t=totals[group*8:group*8+8].tolist(); e=expected[group*8:group*8+8].tolist()
            vectors.append((layer,group,t+[0]*(8-len(t)),e+[0]*(8-len(e))))
# Hidden sum values around output transitions, saturation, zero, and signed limits.
for target in [0,1,2,127,254,255,256]:
    threshold=(target*(1<<shift)-(1<<(shift-1))+mult-1)//mult
    for offset in [-1,0,1]:
        for group in range(8):
            bias=p['hidden_bias'][group*8:group*8+8].to(torch.int64)
            t=(torch.full((8,),threshold+offset,dtype=torch.int64)-bias)
            e=(((t+bias).clamp_min(0)*mult+(1<<(shift-1)))>>shift).clamp(0,255)
            assert ((t>=-2**31)&(t<2**31)).all()
            vectors.append((0,group,t.tolist(),e.tolist()))
for group in range(8):
    t=torch.tensor([-2**31,2**31-1,0,-1,1,-1000000,1000000,0],dtype=torch.int64)
    b=t+p['hidden_bias'][group*8:group*8+8].to(torch.int64)
    e=((b.clamp_min(0)*mult+(1<<(shift-1)))>>shift).clamp(0,255)
    vectors.append((0,group,t.tolist(),e.tolist()))
hex_file('vectors.hex',[layer | (group<<1) | sum((int(t[c])&0xffffffff)<<(8+32*c) for c in range(8)) | sum((int(e[c])&0xffffffff)<<(264+32*c) for c in range(8)) for layer,group,t,e in vectors],520)
manifest=dict(checkpoint_sha256=checkpoint_hash,multiplier=mult,shift=shift,output_scale=float(p['output_scale']),vectors=len(vectors),real_images=16,bias_address='hidden group 0..7; output group 8..9',files={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in out.iterdir() if f.name!='manifest.json'})
(out/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
print(f'PASS: exported biases, constants and {len(vectors)} finishing reference groups from 16 real MNIST images and boundary cases')
