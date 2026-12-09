"""Measure single-image CPU inference and compare with the simulated FPGA core."""

import argparse
import gc
import hashlib
import json
import platform
from datetime import datetime, timezone
from pathlib import Path
from statistics import median
from time import perf_counter_ns

import torch

from software.inference import DEFAULT_CHECKPOINT, FloatPredictor
from software.integer import DEFAULT_INTEGER_CHECKPOINT, integer_scores

ROOT = Path(__file__).resolve().parents[1]


def prepared_integer(pixels, hidden_weight, hidden_bias, output_weight, output_bias,
                     multiplier, shift):
    hidden_sum = pixels @ hidden_weight + hidden_bias
    positive = hidden_sum.clamp_min(0).to(torch.int64)
    hidden = ((positive * multiplier + (1 << (shift - 1))) >> shift).clamp(0, 255)
    scores = hidden.to(torch.int32) @ output_weight + output_bias
    return scores, scores.argmax(dim=1).item()


def percentile(samples, fraction):
    ordered = sorted(samples)
    index = (len(ordered) - 1) * fraction
    low = int(index)
    high = min(low + 1, len(ordered) - 1)
    return ordered[low] + (ordered[high] - ordered[low]) * (index - low)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--samples', type=int, default=1000, help='Predictions per round')
    parser.add_argument('--rounds', type=int, default=7)
    parser.add_argument('--warmup', type=int, default=200)
    parser.add_argument('--threads', type=int, default=1)
    parser.add_argument('--fpga-cycles', type=int, default=1201)
    parser.add_argument('--fpga-mhz', type=float, default=50.0)
    parser.add_argument('--integer-checkpoint', type=Path, default=DEFAULT_INTEGER_CHECKPOINT)
    parser.add_argument('--float-checkpoint', type=Path, default=DEFAULT_CHECKPOINT)
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/benchmark-inference.json')
    args = parser.parse_args()
    if min(args.samples, args.rounds, args.threads, args.fpga_cycles) < 1 or args.warmup < 0:
        parser.error('Counts and threads must be positive; warmup must be nonnegative.')
    if not 0 < args.fpga_mhz < float('inf'):
        parser.error('FPGA frequency must be finite and positive.')
    torch.set_num_threads(args.threads)
    torch.set_num_interop_threads(1)
    parameters = torch.load(args.integer_checkpoint, map_location='cpu', weights_only=True)
    if parameters.get('format_version') != 1:
        raise ValueError('Unsupported integer checkpoint.')

    fixture = ROOT/'hardware/mem/finish_8/pixels.hex'
    raw = [int(word, 16) for word in fixture.read_text().split()]
    if len(raw) != 16*784:
        raise ValueError('Expected the 16 real-image hardware fixtures.')
    pixels_u8 = torch.tensor(raw, dtype=torch.uint8).reshape(16, 784)
    generator = torch.Generator().manual_seed(42)
    checks = torch.cat([pixels_u8, torch.zeros(1,784,dtype=torch.uint8),
                        torch.full((1,784),255,dtype=torch.uint8),
                        torch.randint(0,256,(16,784),dtype=torch.uint8,generator=generator)])

    # Prepare immutable parameters and input representations before any timing.
    hw = parameters['hidden_weight'].to(torch.int32).T.contiguous()
    hb = parameters['hidden_bias'].to(torch.int32)
    ow = parameters['output_weight'].to(torch.int32).T.contiguous()
    ob = parameters['output_bias'].to(torch.int32)
    multiplier, shift = int(parameters['hidden_multiplier']), int(parameters['hidden_shift'])
    if not 0 < multiplier < 2**31 or not 1 <= shift <= 63:
        raise ValueError('Unsupported rescaling multiplier or shift.')
    for weights, bias in [(hw,hb), (ow,ob)]:
        bound = weights.to(torch.int64).abs().sum(dim=0)*255 + bias.to(torch.int64).abs()
        if int(bound.max()) > 2**31-1:
            raise ValueError('Int32 accumulation bound exceeded.')
    max_hidden = int((hw.to(torch.int64).abs().sum(dim=0)*255 + hb.to(torch.int64).abs()).max())
    if max_hidden*multiplier+(1 << (shift-1)) > 2**63-1:
        raise ValueError('Int64 rescaling bound exceeded.')

    def integer_kernel(image):
        return prepared_integer(image, hw, hb, ow, ob, multiplier, shift)

    def integer_app(image):
        scores = integer_scores(image, parameters)
        return scores, scores.argmax(dim=1).item()

    cpu_i32 = [image.unsqueeze(0).to(torch.int32) for image in pixels_u8]
    cpu_u8 = [image.unsqueeze(0) for image in pixels_u8]
    methods = [('integer_prepared', integer_kernel, cpu_i32),
               ('integer_app', integer_app, cpu_u8)]
    float_checkpoint_hash = None
    if args.float_checkpoint.exists():
        predictor = FloatPredictor(args.float_checkpoint)
        def float_kernel(image):
            scores = predictor.model(image)
            return scores, scores.argmax(dim=1).item()
        methods.append(('float_prepared', float_kernel,
                        [image.to(torch.float32)/255 for image in cpu_u8]))
        float_checkpoint_hash = hashlib.sha256(args.float_checkpoint.read_bytes()).hexdigest()

    fpga_us = args.fpga_cycles/args.fpga_mhz
    samples = {name: [] for name, _, _ in methods}
    round_medians = {name: [] for name, _, _ in methods}
    with torch.inference_mode():
        reference = integer_scores(checks, parameters)
        for i, image in enumerate(checks):
            actual, digit = integer_kernel(image.unsqueeze(0).to(torch.int32))
            if not torch.equal(actual[0], reference[i]) or digit != reference[i].argmax().item():
                raise AssertionError('Prepared integer kernel differs from the integer reference.')
        for _, function, images in methods:
            for i in range(args.warmup):
                function(images[i % len(images)])

        # Alternate method order between rounds; time individual batch-one calls.
        gc_enabled = gc.isenabled()
        gc.disable()
        try:
            for round_index in range(args.rounds):
                order = methods if round_index % 2 == 0 else list(reversed(methods))
                for name, function, images in order:
                    timings = []
                    for i in range(args.samples):
                        image = images[i % len(images)]
                        before = perf_counter_ns()
                        result = function(image)
                        elapsed = perf_counter_ns() - before
                        timings.append(elapsed / 1000)
                    samples[name].extend(timings)
                    round_medians[name].append(median(timings))
        finally:
            if gc_enabled:
                gc.enable()

    results = {}
    print(f'PASS: prepared integer scores/digits match reference on {len(checks)} images.')
    print(f'Batch size 1; CPU threads {args.threads}; {args.rounds} x {args.samples} samples per method.')
    print(f'FPGA estimate: {args.fpga_cycles} cycles / {args.fpga_mhz:g} MHz = {fpga_us:.2f} us.')
    print(f'{"Method":<20} {"Median us":>11} {"P95 us":>11} {"CPU/FPGA":>11}')
    for name, values in samples.items():
        result = dict(median_us=median(values), p95_us=percentile(values,.95),
                      p05_us=percentile(values,.05), round_medians_us=round_medians[name],
                      samples=len(values), cpu_to_fpga_latency_ratio=median(values)/fpga_us)
        results[name] = result
        print(f'{name:<20} {result["median_us"]:>11.2f} {result["p95_us"]:>11.2f} '
              f'{result["cpu_to_fpga_latency_ratio"]:>10.2f}x')
    if float_checkpoint_hash is None:
        print('Floating-point baseline skipped: checkpoint not found.')
    print('CPU/FPGA > 1 means the FPGA estimate is faster than that software baseline.')
    print('Excludes model/image loading, drawing preprocessing, UART, and GUI work.')
    report = dict(timestamp_utc=datetime.now(timezone.utc).isoformat(),
                  cpu=platform.processor(), platform=platform.platform(),
                  python=platform.python_version(), torch=torch.__version__,
                  batch_size=1, threads=args.threads, interop_threads=1,
                  python_cyclic_gc_during_timing=False,
                  warmup=args.warmup, rounds=args.rounds, samples_per_round=args.samples,
                  integer_checkpoint_sha256=hashlib.sha256(args.integer_checkpoint.read_bytes()).hexdigest(),
                  float_checkpoint_sha256=float_checkpoint_hash,
                  image_fixture_sha256=hashlib.sha256(fixture.read_bytes()).hexdigest(),
                  correctness_images=len(checks), methods=results,
                  fpga=dict(cycles=args.fpga_cycles, clock_mhz=args.fpga_mhz,
                            latency_us=fpga_us, status='simulated cycles and target clock; not measured on board'),
                  timing_boundary='single image to ten scores and a Python digit scalar; no batching',
                  notes=['Prepared methods cache parameters and input conversions outside timing.',
                         'Integer app includes parameter/input dtype conversions in integer_scores.',
                         'Prepared integer uses int32 dot products and int64 rescaling, not optimized int8 CPU kernels.',
                         'Python/PyTorch dispatch, tensor allocation, and argmax are included.',
                         'Floating point is a common CPU baseline, not bit-identical integer arithmetic.',
                         'Communication, image loading/preprocessing and model initialization are excluded.'])
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2)+'\n')
    print(f'Report: {args.output}')


if __name__ == '__main__':
    main()
