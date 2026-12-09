"""Local digit drawing application. Run with python -m software.draw."""

import argparse
from pathlib import Path
import tkinter as tk
from tkinter import messagebox, ttk

from PIL import Image, ImageDraw, ImageTk
import torch

from software.data import prepare_image
from software.inference import DEFAULT_CHECKPOINT, FloatPredictor
from software.integer import DEFAULT_INTEGER_CHECKPOINT, IntegerPredictor
from software.preprocessing import preprocess_drawing


CANVAS_SIZE = 320
BRUSH_WIDTH = 22


class DrawingApp:
    def __init__(
        self, root: tk.Tk, predictor: FloatPredictor,
        integer_checkpoint: Path = DEFAULT_INTEGER_CHECKPOINT,
    ) -> None:
        self.root = root
        self.predictor = predictor
        self.integer_checkpoint = integer_checkpoint
        self.integer_predictor = None
        self.previous_point = None
        self.drawing = Image.new("L", (CANVAS_SIZE, CANVAS_SIZE))
        self.ink = ImageDraw.Draw(self.drawing)
        self.processed_image = None
        root.title("FPGA TPU — Digit drawing")
        root.configure(bg="#f4f5f7")
        root.resizable(False, False)
        style = ttk.Style(root)
        style.theme_use("clam")
        style.configure("TButton", font=("Segoe UI", 11), padding=(16, 9))
        style.configure("Score.Horizontal.TProgressbar", background="#087f79", troughcolor="#e7ebef")

        page = tk.Frame(root, bg="#f4f5f7", padx=28, pady=24)
        page.pack()
        self.label(page, "Draw a digit", 25, bold=True).pack(anchor="w")
        self.label(page, "Draw 0–9 with the mouse, then click Predict.", 11).pack(anchor="w", pady=(4, 24))
        mode_row = tk.Frame(page, bg="#f4f5f7")
        mode_row.pack(anchor="w", pady=(0, 16))
        self.label(mode_row, "Inference", 11).pack(side="left", padx=(0, 12))
        self.mode = tk.StringVar(root, value="Floating point")
        self.mode_selector = ttk.Combobox(
            mode_row, textvariable=self.mode, state="readonly",
            values=("Floating point", "Integer"), width=18,
        )
        self.mode_selector.pack(side="left")
        self.mode_selector.bind("<<ComboboxSelected>>", self.change_mode)
        content = tk.Frame(page, bg="#f4f5f7")
        content.pack()

        drawing_panel = tk.Frame(content, bg="#f4f5f7")
        drawing_panel.grid(row=0, column=0, sticky="n", padx=(0, 24))
        self.label(drawing_panel, "Your drawing", 12, bold=True).pack(anchor="w", pady=(0, 10))
        self.canvas = tk.Canvas(drawing_panel, width=CANVAS_SIZE, height=CANVAS_SIZE, bg="black", highlightthickness=0, cursor="crosshair")
        self.canvas.pack()
        self.canvas.bind("<ButtonPress-1>", self.start_stroke)
        self.canvas.bind("<B1-Motion>", self.continue_stroke)
        self.canvas.bind("<ButtonRelease-1>", self.end_stroke)
        buttons = tk.Frame(drawing_panel, bg="#f4f5f7")
        buttons.pack(fill="x", pady=(12, 0))
        self.predict_button = ttk.Button(buttons, text="Predict", command=self.predict, state="disabled")
        self.predict_button.pack(side="left")
        ttk.Button(buttons, text="Clear", command=self.clear).pack(side="right")

        input_panel = tk.Frame(content, bg="#f4f5f7")
        input_panel.grid(row=0, column=1, sticky="n", padx=(0, 28))
        self.label(input_panel, "Model input", 12, bold=True).pack(anchor="w", pady=(0, 10))
        self.preview = tk.Label(input_panel, bg="black", borderwidth=0, padx=0, pady=0)
        self.preview.pack()
        self.label(input_panel, "28 × 28 pixels", 11).pack(anchor="w", pady=(10, 2))
        self.input_description = self.label(input_panel, "784 values, scaled to 0–1", 10)
        self.input_description.pack(anchor="w")

        result_panel = tk.Frame(content, bg="#f4f5f7")
        result_panel.grid(row=0, column=2, sticky="n")
        self.label(result_panel, "Prediction", 12, bold=True).pack(anchor="w")
        self.prediction = self.label(result_panel, "—", 54, bold=True)
        self.prediction.pack(anchor="w")
        self.label(result_panel, "Digit scores (softmax)", 10).pack(anchor="w", pady=(0, 4))
        score_help = self.label(result_panel, "Higher means a stronger preference.", 9)
        score_help.configure(wraplength=190, justify="left")
        score_help.pack(anchor="w", pady=(0, 8))
        self.score_bars = []
        self.score_labels = []
        for digit in range(10):
            row = tk.Frame(result_panel, bg="#f4f5f7")
            row.pack(fill="x", pady=2)
            self.label(row, str(digit), 10).pack(side="left", padx=(0, 8))
            bar = ttk.Progressbar(row, maximum=100, length=100, style="Score.Horizontal.TProgressbar")
            bar.pack(side="left")
            value = self.label(row, "—", 10)
            value.configure(width=6, anchor="e")
            value.pack(side="left", padx=(8, 0))
            self.score_bars.append(bar)
            self.score_labels.append(value)

        self.status = self.label(page, "Draw a digit to begin.", 11)
        self.status.pack(anchor="w", pady=(22, 6))
        self.backend_description = self.label(page, "CPU floating-point model · 784 → 64 → 10", 10)
        self.backend_description.pack(anchor="w")
        self.set_preview(Image.new("L", (28, 28)))

    def change_mode(self, event=None) -> None:
        if self.mode.get() == "Integer" and self.integer_predictor is None:
            try:
                self.integer_predictor = IntegerPredictor(self.integer_checkpoint)
            except (OSError, RuntimeError, ValueError, KeyError) as error:
                self.mode.set("Floating point")
                messagebox.showerror(
                    "Could not load integer model",
                    f"{error}\n\nCreate it with: python -m software.quantize",
                    parent=self.root,
                )
                return
        self.reset_result()
        integer_mode = self.mode.get() == "Integer"
        self.input_description.configure(
            text="784 integer pixels, 0–255" if integer_mode else "784 values, scaled to 0–1"
        )
        backend = "integer" if integer_mode else "floating-point"
        self.backend_description.configure(text=f"CPU {backend} model · 784 → 64 → 10")
        self.status.configure(text="Draw a digit or click Predict on the current drawing.")

    @staticmethod
    def label(parent, text: str, size: int, bold: bool = False) -> tk.Label:
        return tk.Label(parent, text=text, font=("Segoe UI", size, "bold" if bold else "normal"), bg="#f4f5f7", fg="#192b3a")

    def set_preview(self, image: Image.Image) -> None:
        self.preview_photo = ImageTk.PhotoImage(image.resize((168, 168), Image.Resampling.NEAREST))
        self.preview.configure(image=self.preview_photo)

    def start_stroke(self, event) -> None:
        self.previous_point = None
        self.reset_result()
        self.status.configure(text="Finish your drawing, then click Predict.")
        self.continue_stroke(event)

    def continue_stroke(self, event) -> None:
        x = max(0, min(CANVAS_SIZE - 1, event.x))
        y = max(0, min(CANVAS_SIZE - 1, event.y))
        radius = BRUSH_WIDTH / 2
        if self.previous_point is not None:
            previous_x, previous_y = self.previous_point
            self.ink.line((previous_x, previous_y, x, y), fill=255, width=BRUSH_WIDTH)
            self.canvas.create_line(previous_x, previous_y, x, y, fill="white", width=BRUSH_WIDTH, capstyle=tk.ROUND)
        self.ink.ellipse((x - radius, y - radius, x + radius, y + radius), fill=255)
        self.canvas.create_oval(x - radius, y - radius, x + radius, y + radius, fill="white", outline="white")
        self.previous_point = (x, y)
        self.predict_button.configure(state="normal")

    def end_stroke(self, event) -> None:
        self.previous_point = None

    def predict(self) -> None:
        self.processed_image = preprocess_drawing(self.drawing)
        if self.processed_image is None:
            self.clear()
            return
        self.set_preview(self.processed_image)
        if self.mode.get() == "Integer":
            pixels = torch.tensor(list(self.processed_image.tobytes()), dtype=torch.uint8)
            scores = self.integer_predictor.predict(pixels)
            display_scores = scores.float() * self.integer_predictor.parameters["output_scale"]
        else:
            scores = self.predictor.predict(prepare_image(self.processed_image))
            display_scores = scores
        percentages = torch.softmax(display_scores, dim=0).tolist()
        digit = scores.argmax().item()
        self.prediction.configure(text=str(digit))
        for bar, label, probability in zip(self.score_bars, self.score_labels, percentages):
            bar["value"] = probability * 100
            label.configure(text=f"{probability:.1%}")
        self.status.configure(text="Prediction ready. Edit the drawing or clear to start again.")

    def reset_result(self) -> None:
        self.processed_image = None
        self.set_preview(Image.new("L", (28, 28)))
        self.prediction.configure(text="—")
        for bar, label in zip(self.score_bars, self.score_labels):
            bar["value"] = 0
            label.configure(text="—")

    def clear(self) -> None:
        self.drawing.paste(0, (0, 0, CANVAS_SIZE, CANVAS_SIZE))
        self.canvas.delete("all")
        self.previous_point = None
        self.reset_result()
        self.predict_button.configure(state="disabled")
        self.status.configure(text="Draw a digit to begin.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--checkpoint", type=Path, default=DEFAULT_CHECKPOINT)
    parser.add_argument("--integer-checkpoint", type=Path, default=DEFAULT_INTEGER_CHECKPOINT)
    args = parser.parse_args()
    torch.set_num_threads(1)
    root = tk.Tk()
    root.withdraw()
    try:
        predictor = FloatPredictor(args.checkpoint)
    except (OSError, RuntimeError, ValueError, KeyError) as error:
        messagebox.showerror(
            "Could not load model",
            f"Could not load {args.checkpoint}\n\n{error}\n\n"
            "Train the model with: python -m software.train",
            parent=root,
        )
        root.destroy()
        raise SystemExit(1)
    DrawingApp(root, predictor, integer_checkpoint=args.integer_checkpoint)
    root.deiconify()
    root.mainloop()


if __name__ == "__main__":
    main()
