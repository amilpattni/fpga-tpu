"""Floating-point network for 28 by 28 handwritten digit images."""

from torch import Tensor, nn


class DigitModel(nn.Module):
    """Map a batch of flattened images (batch, 784) to scores (batch, 10)."""

    def __init__(self) -> None:
        super().__init__()
        self.hidden = nn.Linear(784, 64)
        self.relu = nn.ReLU()
        self.output = nn.Linear(64, 10)

    def forward(self, pixels: Tensor) -> Tensor:
        hidden_values = self.relu(self.hidden(pixels))
        return self.output(hidden_values)
