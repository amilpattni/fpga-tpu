"""Load MNIST images as flattened floating-point inputs for DigitModel."""

from pathlib import Path

from PIL import Image
from torch import Tensor
from torch.utils.data import DataLoader
from torchvision.datasets import MNIST
from torchvision.transforms.functional import to_tensor


DATA_DIR = Path(__file__).resolve().parent.parent / "data"


def prepare_image(image: Image.Image) -> Tensor:
    """Scale a grayscale image to 0–1 and flatten it in row order."""
    return to_tensor(image).flatten()


def load_mnist() -> tuple[MNIST, MNIST]:
    """Download missing MNIST files and return the training and test sets."""
    training = MNIST(DATA_DIR, train=True, download=True, transform=prepare_image)
    testing = MNIST(DATA_DIR, train=False, download=True, transform=prepare_image)
    return training, testing


def main() -> None:
    training, testing = load_mnist()
    pixels, labels = next(iter(DataLoader(training, batch_size=64, shuffle=False)))
    print(f"Training images: {len(training)}; test images: {len(testing)}")
    print(f"Batch input shape: {tuple(pixels.shape)}")
    print(f"Batch label shape: {tuple(labels.shape)}")
    print(f"Pixel range: {pixels.min().item():.1f} to {pixels.max().item():.1f}")
    print(f"First image label: {labels[0].item()}")

    # Keep the original pixel grid visible in a larger preview.
    preview_path = DATA_DIR / "mnist-example.png"
    Image.fromarray(training.data[0].numpy()).resize(
        (280, 280), resample=Image.Resampling.NEAREST
    ).save(preview_path)
    print(f"First image preview: {preview_path}")


if __name__ == "__main__":
    main()
