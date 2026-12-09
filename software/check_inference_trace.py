"""Check captured RTL operands and timing, then pack a small walkthrough dataset."""
import hashlib
import json
from pathlib import Path
import torch

ROOT=Path(__file__).resolve().parents[1]
folder=ROOT/'hardware/build/sim/inference'
trace=[json.loads(line) for line in (folder/'trace.jsonl').read_text().splitlines()]
p=torch.load(ROOT/'artifacts/mnist-integer.pt',map_location='cpu',weights_only=True)
def values(name):
    return [int(s,16) for s in (ROOT/'hardware/mem/finish_8'/name).read_text().splitlines()]
pixels=values('pixels.hex')[:784]
hidden=values('hidden.hex')[:64]
scores=[v-2**32 if v>=2**31 else v for v in values('scores.hex')[:10]]
weights=[p['hidden_weight'].tolist(),p['output_weight'].tolist()]
launch=None;counts=[0]*8;totals=[0]*8;previous=[];written=[];packed=[];operations=0;launches=[]
for t in trace:
    cycle=t['c'];state,layer,group,tick=t['pre'];length=8 if layer else 98
    if t['launch']:
        launch=cycle;counts=[0]*8;totals=[0]*8;launches.append([cycle,layer,group])
    source=hidden if layer else pixels
    def weight(r,c,k):
        n=group*8+c
        return weights[layer][n][k*8+r] if n<len(weights[layer]) else 0
    expected=[]
    if launch is not None:
        for r in range(8):
            for c in range(8):
                k=cycle-launch-2-2*(r+c)
                if 0<=k<length:
                    subtotal=sum(source[k*8+j]*weight(j,c,k) for j in range(r))
                    expected.append([r*8+c,source[k*8+r],weight(r,c,k),subtotal])
    assert t['take']==expected,('PE input mismatch',cycle)
    assert t['give']==[[i,psum+pixel*w] for i,pixel,w,psum in previous],('PE output latency',cycle)
    if t['launch'] or (launch is not None and cycle>=launch):
        for d,a in enumerate(t['weights']):
            base=784+group*8 if layer else group*98
            k=tick-2*d
            # read windows are gated by feeder busy, which remains set through drain.
            want=base+k if state==2 and 0<=k<length else -1
            if t['launch']:want=-1
            assert a==want,('ROM address',cycle,d,a,want)
    for c,valid in enumerate(t['collect']):
        k=cycle-launch-18-2*c if launch is not None else -1
        want=launch is not None and 0<=k<length
        assert bool(valid)==want,('collector timing',cycle,c)
        if valid:
            counts[c]+=1
            totals[c]+=sum(source[k*8+r]*weight(r,c,k) for r in range(8))
    assert counts==t['counts'] and totals==t['totals'],('running sums',cycle)
    if t['write_hidden']:
        assert layer==0 and group==len(written)
        assert t['hidden']==hidden[group*8:group*8+8]
        written.append(group)
    if t['post'][1]==1:assert len(written)==8
    if t['post'][5] and not layer:assert t['hidden']==hidden[group*8:group*8+8]
    previous=t['take'];operations+=len(previous)
    packed.append([t['pre'],t['launch'],t['read'],t['address'],t['ram_valid'],t['ram_data'],t['write_hidden'],t['weights'],t['post'],t['counts'],t['totals'],t['hidden'],t['scores'],hex(sum(1<<v[0] for v in t['take'])),hex(sum(1<<v[0] for v in t['give'])),sum(v<<i for i,v in enumerate(t['collect']))])
assert len(trace)==1202 and trace[-1]['post'][7:]==[1,1]
assert trace[-1]['scores']==scores
assert trace[-1]['digit']==max(range(10),key=lambda c:scores[c])
assert operations==51200 and len(launches)==10
payload=dict(trace=packed,pixels=pixels,hidden=hidden,scores=scores,weights=weights,
             biases=[p['hidden_bias'].tolist(),p['output_bias'].tolist()],launches=launches,
             multiplier=int(p['hidden_multiplier']),shift=int(p['hidden_shift']),digit=trace[-1]['digit'],
             checkpoint=hashlib.sha256((ROOT/'artifacts/mnist-integer.pt').read_bytes()).hexdigest())
(folder/'walkthrough-data.json').write_text(json.dumps(payload,separators=(',',':')))
print(f'PASS: {operations:,} actual PE operand triples and outputs; all ROM requests, running totals, hidden writes, layer handoff and scores checked across {len(trace)} edges')
print('Group launch edges:',launches)
