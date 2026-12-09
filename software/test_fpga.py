"""Compare physical-board UART inference with the included golden MNIST fixtures."""
import argparse
import json
from pathlib import Path
from time import perf_counter

import torch

from software.fpga import FpgaPredictor

ROOT=Path(__file__).resolve().parents[1]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port',required=True)
    parser.add_argument('--images',type=int,default=16)
    args=parser.parse_args()
    if not 1<=args.images<=16:
        parser.error('Choose 1..16 included images.')
    folder=ROOT/'hardware/mem/finish_8'
    weight_manifest=json.loads((ROOT/'hardware/mem/weights_8x8/manifest.json').read_text())
    finish_manifest=json.loads((folder/'manifest.json').read_text())
    if weight_manifest['checkpoint_sha256']!=finish_manifest['checkpoint_sha256']:
        raise ValueError('Weight and fixture checkpoints differ.')
    pixels=torch.tensor([int(v,16) for v in (folder/'pixels.hex').read_text().split()],dtype=torch.uint8).reshape(16,784)
    raw_scores=[int(v,16) for v in (folder/'scores.hex').read_text().split()]
    expected=torch.tensor([v-2**32 if v>=2**31 else v for v in raw_scores],dtype=torch.int32).reshape(16,10)
    timings=[]
    with FpgaPredictor(args.port) as predictor:
        for i in range(args.images):
            before=perf_counter()
            actual=predictor.predict(pixels[i])
            elapsed=(perf_counter()-before)*1000
            if not torch.equal(actual,expected[i]):
                raise AssertionError(f'Image {i} score mismatch: got {actual.tolist()}, expected {expected[i].tolist()}')
            timings.append(elapsed)
            print(f'PASS image {i:2}: digit {predictor.last_digit}; all ten scores exact; round trip {elapsed:.1f} ms')
    print(f'PASS: {args.images} physical FPGA predictions / {args.images*10} exact scores.')
    print(f'Mean PC/UART round trip: {sum(timings)/len(timings):.1f} ms (includes communication, not compute-only timing).')


if __name__=='__main__':
    main()
