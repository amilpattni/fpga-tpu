"""Exact integer arithmetic shared by software checks and future FPGA tests."""

from pathlib import Path

import torch
from torch import Tensor


DEFAULT_INTEGER_CHECKPOINT = Path(__file__).resolve().parent.parent / "artifacts" / "mnist-integer.pt"


def integer_scores(pixels: Tensor, parameters: dict) -> Tensor:
    """Map uint8 (batch, 784) inputs to signed 32-bit (batch, 10) scores.

    Software uses int64 temporaries. Export checks prove that accumulators fit
    int32 and the rescaling product fits int64 for every possible uint8 input.
    """
    if pixels.dtype != torch.uint8 or pixels.ndim != 2 or pixels.shape[1] != 784:
        raise ValueError("Expected uint8 pixels shaped (batch, 784).")
    pixels = pixels.to(device="cpu", dtype=torch.int64)
    first_sum = pixels @ parameters["hidden_weight"].to(torch.int64).T
    first_sum += parameters["hidden_bias"].to(torch.int64)
    positive = first_sum.clamp_min(0)
    shift = parameters["hidden_shift"]
    hidden = ((positive * parameters["hidden_multiplier"] + (1 << (shift - 1))) >> shift)
    hidden = hidden.clamp(0, 255)
    scores = hidden @ parameters["output_weight"].to(torch.int64).T
    scores += parameters["output_bias"].to(torch.int64)
    return scores.to(torch.int32)


class IntegerPredictor:
    """Return raw integer scores for one flattened uint8 image."""

    def __init__(self, checkpoint_path: Path = DEFAULT_INTEGER_CHECKPOINT) -> None:
        self.parameters = torch.load(checkpoint_path, map_location="cpu", weights_only=True)
        if self.parameters.get("format_version") != 1:
            raise ValueError("Unsupported integer checkpoint format.")

    def predict(self, pixels: Tensor) -> Tensor:
        if pixels.shape != (784,):
            raise ValueError("Expected 784 pixel values.")
        return integer_scores(pixels.unsqueeze(0), self.parameters)[0]
