"""Convert white-on-black drawings into MNIST-sized grayscale images."""

from PIL import Image
import torch

from software.data import prepare_image


def preprocess_drawing(drawing: Image.Image) -> Image.Image | None:
    """Fit the ink into 20x20 pixels, then centre its brightness in a 28x28 image.

    Return None for a blank drawing. Output bytes are shared by the preview and
    model input, and can later be used by the integer inference backend.
    """
    grayscale = drawing.convert("L")
    bounds = grayscale.getbbox()
    if bounds is None:
        return None
    ink = grayscale.crop(bounds)
    scale = 20 / max(ink.size)
    size = (max(1, round(ink.width * scale)), max(1, round(ink.height * scale)))
    ink = ink.resize(size, Image.Resampling.LANCZOS)
    image = Image.new("L", (28, 28))
    image.paste(ink, ((28 - ink.width) // 2, (28 - ink.height) // 2))

    pixels = prepare_image(image).reshape(28, 28)
    mass = pixels.sum()
    if mass.item() == 0:
        return None
    coordinates = torch.arange(28)
    centre_x = (pixels.sum(dim=0) * coordinates).sum() / mass
    centre_y = (pixels.sum(dim=1) * coordinates).sum() / mass
    offset = (round(13.5 - centre_x.item()), round(13.5 - centre_y.item()))
    centred = Image.new("L", (28, 28))
    centred.paste(image, offset)
    return centred
