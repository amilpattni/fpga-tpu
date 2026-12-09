"""Floating-point inference independent of the drawing interface."""

from pathlib import Path

import torch
from torch import Tensor

from software.model import DigitModel


DEFAULT_CHECKPOINT = Path(__file__).resolve().parent.parent / "artifacts" / "mnist-float.pt"


class FloatPredictor:
    """Load a trained model once and return its ten raw digit scores."""

    def __init__(self, checkpoint_path: Path = DEFAULT_CHECKPOINT) -> None:
        checkpoint = torch.load(checkpoint_path, map_location="cpu", weights_only=True)
        if checkpoint.get("architecture") != [784, 64, 10]:
            raise ValueError("The checkpoint must contain a 784 -> 64 -> 10 model.")
        self.model = DigitModel()
        self.model.load_state_dict(checkpoint["model_state_dict"], strict=True)
        self.model.eval()

    def predict(self, pixels: Tensor) -> Tensor:
        """Accept 784 brightness values in 0–1 and return ten CPU logits."""
        if pixels.shape != (784,):
            raise ValueError("Expected a flattened image containing 784 pixel values.")
        with torch.inference_mode():
            return self.model(pixels.to(device="cpu", dtype=torch.float32).unsqueeze(0))[0]
