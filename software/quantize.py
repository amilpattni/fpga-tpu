"""Convert the trained model, evaluate integer inference, and save its parameters."""

import argparse
from pathlib import Path
from tempfile import TemporaryDirectory

import torch
from torch import Tensor
from torch.utils.data import random_split

from software.data import load_mnist
from software.inference import DEFAULT_CHECKPOINT
from software.integer import DEFAULT_INTEGER_CHECKPOINT, integer_scores
from software.model import DigitModel


def round_away(values: Tensor) -> Tensor:
    """Round to nearest, with exact half steps rounded away from zero."""
    return values.sign() * (values.abs() + 0.5).floor()


def convert(model: DigitModel, maximum_hidden: float) -> dict:
    input_scale = 1 / 255
    first_scale = max(model.hidden.weight.abs().max().item() / 127, 1e-12)
    second_scale = max(model.output.weight.abs().max().item() / 127, 1e-12)
    hidden_scale = max(maximum_hidden / 255, 1e-12)
    parameters = {
        "format_version": 1,
        "architecture": [784, 64, 10],
        "input_scale": input_scale,
        "hidden_weight_scale": first_scale,
        "hidden_scale": hidden_scale,
        "output_weight_scale": second_scale,
        "output_scale": hidden_scale * second_scale,
        "rounding": "nearest, ties away from zero",
        "hidden_shift": 30,
    }
    factor = input_scale * first_scale / hidden_scale
    multiplier = int(factor * (1 << parameters["hidden_shift"]) + 0.5)
    if not 0 < multiplier < 2**31:
        raise ValueError("Rescaling multiplier is outside the supported range.")
    parameters["hidden_multiplier"] = multiplier
    for name, layer, scale, activation_scale in (
        ("hidden", model.hidden, first_scale, input_scale),
        ("output", model.output, second_scale, hidden_scale),
    ):
        weights = round_away(layer.weight.detach().double() / scale).clamp(-127, 127)
        biases = round_away(layer.bias.detach().double() / (activation_scale * scale))
        # The absolute-sum bound covers all partial sums, including bias.
        bounds = 255 * weights.abs().sum(dim=1) + biases.abs()
        if not torch.isfinite(bounds).all() or bounds.max().item() > 2**31 - 1:
            raise ValueError(f"{name} accumulation could overflow int32.")
        parameters[name + "_weight"] = weights.to(torch.int8)
        parameters[name + "_bias"] = biases.to(torch.int32)
        parameters[name + "_accumulator_bound"] = int(bounds.max().item())
    rescale_bound = parameters["hidden_accumulator_bound"] * multiplier + (1 << 29)
    if rescale_bound > 2**63 - 1:
        raise ValueError("Hidden rescaling could overflow int64.")
    return parameters


def compare(model: DigitModel, parameters: dict, images: Tensor, labels: Tensor) -> dict:
    float_correct = integer_correct = agreement = 0
    with torch.inference_mode():
        for start in range(0, len(images), 256):
            pixels = images[start:start + 256].flatten(1)
            targets = labels[start:start + 256]
            floating = model(pixels.float() / 255).argmax(dim=1)
            integer = integer_scores(pixels, parameters).argmax(dim=1)
            float_correct += (floating == targets).sum().item()
            integer_correct += (integer == targets).sum().item()
            agreement += (floating == integer).sum().item()
    return {
        "images": len(images),
        "float_accuracy": float_correct / len(images),
        "integer_accuracy": integer_correct / len(images),
        "prediction_agreement": agreement / len(images),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--checkpoint", type=Path, default=DEFAULT_CHECKPOINT)
    parser.add_argument("--output", type=Path, default=DEFAULT_INTEGER_CHECKPOINT)
    args = parser.parse_args()
    if args.output.resolve() == args.checkpoint.resolve():
        parser.error("Choose separate paths for floating-point and integer checkpoints.")
    torch.set_num_threads(4)
    source = torch.load(args.checkpoint, map_location="cpu", weights_only=True)
    model = DigitModel()
    model.load_state_dict(source["model_state_dict"])
    model.eval()
    dataset, testing = load_mnist()
    seed = source["split_seed"]
    training, validation = random_split(
        dataset, [55000, 5000], generator=torch.Generator().manual_seed(seed)
    )
    maximum_hidden = 0.0
    with torch.inference_mode():
        for start in range(0, len(training), 512):
            indices = training.indices[start:start + 512]
            pixels = dataset.data[indices].flatten(1).float() / 255
            maximum_hidden = max(maximum_hidden, model.relu(model.hidden(pixels)).max().item())
        parameters = convert(model, maximum_hidden)
    parameters["calibration_images"] = len(training)
    parameters["calibration_maximum_hidden"] = maximum_hidden
    parameters["split_seed"] = seed
    parameters["source_checkpoint"] = str(args.checkpoint.resolve())
    for name, images, labels in (
        ("validation", dataset.data[validation.indices], dataset.targets[validation.indices]),
        ("test", testing.data, testing.targets),
    ):
        result = compare(model, parameters, images, labels)
        parameters[name + "_metrics"] = result
        print(
            f"{name}: float {result['float_accuracy']:.2%}; "
            f"integer {result['integer_accuracy']:.2%}; "
            f"agreement {result['prediction_agreement']:.2%}", flush=True,
        )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.output.parent) as temporary_dir:
        temporary_path = Path(temporary_dir) / "integer.pt"
        torch.save(parameters, temporary_path)
        temporary_path.replace(args.output)
    print(f"Saved: {args.output}")


if __name__ == "__main__":
    main()
