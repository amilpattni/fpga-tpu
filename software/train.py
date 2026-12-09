"""Train and save the floating-point MNIST baseline on the CPU."""

import argparse
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory

import torch
from torch import nn
from torch.utils.data import DataLoader, random_split

from software.data import load_mnist
from software.model import DigitModel


DEFAULT_OUTPUT = Path(__file__).resolve().parent.parent / "artifacts" / "mnist-float.pt"


def evaluate(model: DigitModel, loader: DataLoader) -> tuple[float, float]:
    """Return mean cross-entropy loss and accuracy without updating weights."""
    model.eval()
    criterion = nn.CrossEntropyLoss(reduction="sum")
    total_loss = 0.0
    correct = 0
    count = 0
    with torch.inference_mode():
        for pixels, labels in loader:
            scores = model(pixels)
            total_loss += criterion(scores, labels).item()
            correct += (scores.argmax(dim=1) == labels).sum().item()
            count += labels.size(0)
    return total_loss / count, correct / count


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--epochs", type=int, default=10)
    parser.add_argument("--batch-size", type=int, default=64)
    parser.add_argument("--learning-rate", type=float, default=0.001)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--threads", type=int, default=4)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    if min(args.epochs, args.batch_size, args.threads) < 1:
        parser.error("epochs, batch size, and threads must be positive")
    if not 0 < args.learning_rate < float("inf"):
        parser.error("learning rate must be finite and positive")

    torch.set_num_threads(args.threads)
    torch.manual_seed(args.seed)
    full_training, testing = load_mnist()
    training, validation = random_split(
        full_training,
        [55000, 5000],
        generator=torch.Generator().manual_seed(args.seed),
    )
    # A separate generator keeps the shuffled image order reproducible.
    generator = torch.Generator().manual_seed(args.seed)
    training_loader = DataLoader(
        training, batch_size=args.batch_size, shuffle=True, generator=generator
    )
    test_loader = DataLoader(testing, batch_size=args.batch_size, shuffle=False)
    validation_loader = DataLoader(validation, batch_size=args.batch_size, shuffle=False)
    model = DigitModel()
    optimizer = torch.optim.Adam(model.parameters(), lr=args.learning_rate)
    criterion = nn.CrossEntropyLoss()
    training_losses = []
    validation_losses = []
    validation_accuracies = []
    best_result = (-1.0, float("-inf"))
    best_weights = None
    best_epoch = 0

    for epoch in range(args.epochs):
        model.train()
        total_loss = 0.0
        for pixels, labels in training_loader:
            optimizer.zero_grad()
            scores = model(pixels)
            loss = criterion(scores, labels)
            loss.backward()
            optimizer.step()
            total_loss += loss.item() * labels.size(0)
        mean_loss = total_loss / len(training)
        training_losses.append(mean_loss)
        validation_loss, validation_accuracy = evaluate(model, validation_loader)
        validation_losses.append(validation_loss)
        validation_accuracies.append(validation_accuracy)
        # Prefer higher accuracy, then lower loss when accuracies tie.
        result = (validation_accuracy, -validation_loss)
        if result > best_result:
            best_result = result
            best_weights = deepcopy(model.state_dict())
            best_epoch = epoch + 1
        print(
            f"Epoch {epoch + 1}/{args.epochs}: training loss {mean_loss:.4f}; "
            f"validation loss {validation_loss:.4f}; accuracy {validation_accuracy:.2%}",
            flush=True,
        )

    model.load_state_dict(best_weights)
    print(f"Selected epoch {best_epoch} by validation accuracy", flush=True)
    test_loss, test_accuracy = evaluate(model, test_loader)
    print(f"Test loss: {test_loss:.4f}; test accuracy: {test_accuracy:.2%}", flush=True)
    checkpoint = {
        "model_state_dict": model.state_dict(),
        "architecture": [784, 64, 10],
        "preprocessing": "28x28 grayscale, divide by 255, flatten row by row",
        "settings": {
            "epochs": args.epochs,
            "batch_size": args.batch_size,
            "learning_rate": args.learning_rate,
            "seed": args.seed,
            "threads": args.threads,
            "optimizer": "Adam",
        },
        "training_losses": training_losses,
        "validation_losses": validation_losses,
        "validation_accuracies": validation_accuracies,
        "best_epoch": best_epoch,
        "best_validation_accuracy": validation_accuracies[best_epoch - 1],
        "best_validation_loss": validation_losses[best_epoch - 1],
        "split_seed": args.seed,
        "selection": "highest validation accuracy, then lowest validation loss",
        "test_loss": test_loss,
        "test_accuracy": test_accuracy,
        "training_images": len(training),
        "validation_images": len(validation),
        "test_images": len(testing),
        "torch_version": str(torch.__version__),
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    # Replace the destination only after the entire checkpoint has been written.
    with TemporaryDirectory(dir=args.output.parent) as temporary_dir:
        temporary_path = Path(temporary_dir) / "checkpoint.pt"
        torch.save(checkpoint, temporary_path)
        temporary_path.replace(args.output)
    print(f"Saved: {args.output}")


if __name__ == "__main__":
    main()
