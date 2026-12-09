"""Local digit drawing application. Run with python -m software.draw."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import math
from pathlib import Path
import tkinter as tk
from tkinter import messagebox, ttk
from time import perf_counter

from PIL import Image, ImageDraw, ImageTk
import torch

from software.data import prepare_image
from software.inference import DEFAULT_CHECKPOINT, FloatPredictor
from software.integer import DEFAULT_INTEGER_CHECKPOINT, IntegerPredictor
from software.preprocessing import preprocess_drawing


CANVAS_SIZE = 320
BRUSH_WIDTH = 22
BACKGROUND = "#11151c"
FOREGROUND = "#e6edf3"
MUTED = "#8b9bb0"
CONTROL = "#202936"
BORDER = "#344256"
ACCENT = "#2dd4bf"


class DrawingApp:
    def __init__(
        self, root: tk.Tk, predictor: FloatPredictor | None,
        integer_checkpoint: Path = DEFAULT_INTEGER_CHECKPOINT,
        float_checkpoint: Path = DEFAULT_CHECKPOINT,
        port: str = "COM3", fpga_mode: bool = False,
    ) -> None:
        self.root = root
        self.predictor = predictor
        self.integer_checkpoint = integer_checkpoint
        self.integer_predictor = None
        self.float_checkpoint = float_checkpoint
        self.fpga_predictor = None
        self.fpga_output_scale = None
        self.connected_port = None
        self.busy = False
        self.closing = False
        self.future = None
        self.poll_after_id = None
        self.connect_after_id = None
        self.last_scores = None
        self.worker = ThreadPoolExecutor(max_workers=1, thread_name_prefix="fpga-uart")
        root.protocol("WM_DELETE_WINDOW", self.close)
        self.previous_point = None
        self.drawing = Image.new("L", (CANVAS_SIZE, CANVAS_SIZE))
        self.ink = ImageDraw.Draw(self.drawing)
        self.processed_image = None
        root.title("FPGA TPU — Digit drawing")
        root.configure(bg=BACKGROUND)
        root.resizable(False, False)
        style = ttk.Style(root)
        style.theme_use("clam")
        style.configure(
            "TButton", font=("Segoe UI", 11), padding=(16, 9),
            background=CONTROL, foreground=FOREGROUND, bordercolor=BORDER,
            lightcolor=CONTROL, darkcolor=CONTROL, focuscolor=ACCENT,
        )
        style.map(
            "TButton",
            background=[("disabled", BACKGROUND), ("pressed", "#18202c"), ("active", "#2b394c")],
            foreground=[("disabled", MUTED)],
            bordercolor=[("focus", ACCENT)],
        )
        style.configure(
            "TCombobox", background=CONTROL, fieldbackground=CONTROL,
            foreground=FOREGROUND, arrowcolor=FOREGROUND, bordercolor=BORDER,
            lightcolor=CONTROL, darkcolor=CONTROL, insertcolor=FOREGROUND,
            selectbackground=ACCENT, selectforeground=BACKGROUND,
        )
        style.map(
            "TCombobox",
            background=[("disabled", BACKGROUND), ("pressed", "#18202c"), ("active", "#2b394c")],
            fieldbackground=[("disabled", BACKGROUND), ("readonly", CONTROL)],
            foreground=[("disabled", MUTED), ("readonly", FOREGROUND)],
            selectbackground=[("readonly", CONTROL)],
            selectforeground=[("readonly", FOREGROUND)],
            arrowcolor=[("disabled", MUTED)],
            bordercolor=[("focus", ACCENT)],
        )
        root.option_add("*TCombobox*Listbox.background", CONTROL)
        root.option_add("*TCombobox*Listbox.foreground", FOREGROUND)
        root.option_add("*TCombobox*Listbox.selectBackground", ACCENT)
        root.option_add("*TCombobox*Listbox.selectForeground", BACKGROUND)
        style.configure(
            "Score.Horizontal.TProgressbar", background=ACCENT,
            troughcolor=CONTROL, bordercolor=CONTROL, lightcolor=ACCENT, darkcolor=ACCENT,
        )

        page = tk.Frame(root, bg=BACKGROUND, padx=28, pady=24)
        page.pack()
        self.label(page, "Draw a digit", 25, bold=True).pack(anchor="w")
        self.label(page, "Draw 0–9 with the mouse, then click Predict.", 11).pack(anchor="w", pady=(4, 24))
        mode_row = tk.Frame(page, bg=BACKGROUND)
        mode_row.pack(anchor="w", pady=(0, 16))
        self.label(mode_row, "Inference", 11).pack(side="left", padx=(0, 12))
        self.mode = tk.StringVar(root, value="FPGA" if fpga_mode else "Floating point")
        self.mode_selector = ttk.Combobox(
            mode_row, textvariable=self.mode, state="readonly",
            values=("Floating point", "Integer", "FPGA"), width=18,
        )
        self.mode_selector.pack(side="left")
        self.mode_selector.bind("<<ComboboxSelected>>", self.change_mode)
        self.connection_row = tk.Frame(page, bg=BACKGROUND)
        self.label(self.connection_row, "Port", 11).pack(side="left", padx=(0, 8))
        self.port = tk.StringVar(root, value=port)
        self.port_selector = ttk.Combobox(self.connection_row, textvariable=self.port, width=10)
        self.port_selector.pack(side="left", padx=(0, 8))
        self.refresh_button = ttk.Button(self.connection_row, text="Refresh", command=self.refresh_ports)
        self.refresh_button.pack(side="left", padx=(0, 8))
        self.connect_button = ttk.Button(self.connection_row, text="Connect", command=self.toggle_connection)
        self.connect_button.pack(side="left", padx=(0, 12))
        self.connection_status = self.label(self.connection_row, "Disconnected", 10)
        self.connection_status.pack(side="left")
        content = tk.Frame(page, bg=BACKGROUND)
        content.pack()

        drawing_panel = tk.Frame(content, bg=BACKGROUND)
        drawing_panel.grid(row=0, column=0, sticky="n", padx=(0, 24))
        self.label(drawing_panel, "Your drawing", 12, bold=True).pack(anchor="w", pady=(0, 10))
        self.canvas = tk.Canvas(drawing_panel, width=CANVAS_SIZE, height=CANVAS_SIZE, bg="black", highlightthickness=0, cursor="crosshair")
        self.canvas.pack()
        self.canvas.bind("<ButtonPress-1>", self.start_stroke)
        self.canvas.bind("<B1-Motion>", self.continue_stroke)
        self.canvas.bind("<ButtonRelease-1>", self.end_stroke)
        buttons = tk.Frame(drawing_panel, bg=BACKGROUND)
        buttons.pack(fill="x", pady=(12, 0))
        self.predict_button = ttk.Button(buttons, text="Predict", command=self.predict, state="disabled")
        self.predict_button.pack(side="left")
        self.clear_button = ttk.Button(buttons, text="Clear", command=self.clear)
        self.clear_button.pack(side="right")

        input_panel = tk.Frame(content, bg=BACKGROUND)
        input_panel.grid(row=0, column=1, sticky="n", padx=(0, 28))
        self.label(input_panel, "Model input", 12, bold=True).pack(anchor="w", pady=(0, 10))
        self.preview = tk.Label(input_panel, bg="black", borderwidth=0, padx=0, pady=0)
        self.preview.pack()
        self.label(input_panel, "28 × 28 pixels", 11).pack(anchor="w", pady=(10, 2))
        self.input_description = self.label(input_panel, "784 values, scaled to 0–1", 10)
        self.input_description.pack(anchor="w")

        result_panel = tk.Frame(content, bg=BACKGROUND)
        result_panel.grid(row=0, column=2, sticky="n")
        self.label(result_panel, "Prediction", 12, bold=True).pack(anchor="w")
        self.prediction = self.label(result_panel, "—", 54, bold=True)
        self.prediction.pack(anchor="w")
        self.label(result_panel, "Digit scores (softmax)", 10).pack(anchor="w", pady=(0, 4))
        score_help = self.label(result_panel, "Higher means a stronger preference.", 9)
        score_help.configure(wraplength=190, justify="left", fg=MUTED)
        score_help.pack(anchor="w", pady=(0, 8))
        self.score_bars = []
        self.score_labels = []
        for digit in range(10):
            row = tk.Frame(result_panel, bg=BACKGROUND)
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
        self.backend_description.configure(fg=MUTED)
        self.backend_description.pack(anchor="w")
        self.set_preview(Image.new("L", (28, 28)))
        self.content = content
        if fpga_mode:
            self.change_mode()
            self.connect_after_id = root.after(100, self.toggle_connection)

    def change_mode(self, event=None) -> None:
        if self.busy:
            return
        if self.mode.get() == "Floating point" and self.predictor is None:
            try:
                self.predictor = FloatPredictor(self.float_checkpoint)
            except (OSError, RuntimeError, ValueError, KeyError) as error:
                self.mode.set("FPGA")
                messagebox.showerror("Could not load floating-point model", str(error), parent=self.root)
        if self.mode.get() == "Integer" and self.integer_predictor is None:
            try:
                self.integer_predictor = IntegerPredictor(self.integer_checkpoint)
            except (OSError, RuntimeError, ValueError, KeyError) as error:
                self.mode.set("Floating point" if self.predictor is not None else "FPGA")
                messagebox.showerror(
                    "Could not load integer model",
                    f"{error}\n\nCreate it with: python -m software.quantize",
                    parent=self.root,
                )
        self.reset_result()
        fpga_mode = self.mode.get() == "FPGA"
        integer_mode = self.mode.get() in ("Integer", "FPGA")
        self.input_description.configure(
            text="784 integer pixels, 0–255" if integer_mode else "784 values, scaled to 0–1"
        )
        backend = "FPGA integer" if fpga_mode else ("CPU integer" if integer_mode else "CPU floating-point")
        self.backend_description.configure(text=f"{backend} model · 784 → 64 → 10")
        if fpga_mode:
            self.connection_row.pack(before=self.content, anchor="w", pady=(0, 16))
            self.refresh_ports()
        else:
            self.connection_row.pack_forget()
        self.status.configure(text="Draw a digit or click Predict on the current drawing.")
        self.update_controls()
        if not fpga_mode and self.fpga_predictor is not None:
            self.run_async(self.disconnect_fpga, self.connection_changed)

    def refresh_ports(self) -> None:
        try:
            from serial.tools import list_ports
            self.port_selector.configure(values=[p.device for p in list_ports.comports()])
        except ImportError:
            self.connection_status.configure(text="Install pyserial to use FPGA mode")

    def update_controls(self) -> None:
        has_ink = self.drawing.getbbox() is not None
        ready = self.mode.get() != "FPGA" or self.fpga_predictor is not None
        self.predict_button.configure(state="normal" if has_ink and ready and not self.busy else "disabled")
        self.clear_button.configure(state="disabled" if self.busy else "normal")
        self.mode_selector.configure(state="disabled" if self.busy else "readonly")
        connected = self.fpga_predictor is not None
        self.port_selector.configure(state="disabled" if self.busy or connected else "normal")
        self.refresh_button.configure(state="disabled" if self.busy or connected else "normal")
        self.connect_button.configure(state="disabled" if self.busy else "normal", text="Disconnect" if connected else "Connect")

    def disconnect_fpga(self) -> None:
        if self.fpga_predictor is not None:
            self.fpga_predictor.close()
        self.fpga_predictor = None
        self.connected_port = None

    def toggle_connection(self) -> None:
        if self.busy:
            return
        self.reset_result()
        if self.fpga_predictor is not None:
            self.run_async(self.disconnect_fpga, self.connection_changed)
            return
        port = self.port.get().strip()
        if not port:
            messagebox.showerror("Choose a port", "Select the adapter's COM port first.", parent=self.root)
            return

        def connect():
            from software.fpga import FpgaPredictor
            manifest = Path(__file__).resolve().parents[1] / "hardware/mem/finish_8/manifest.json"
            scale = float(json.loads(manifest.read_text())["output_scale"])
            if not math.isfinite(scale) or scale <= 0:
                raise ValueError("Invalid score scale in the model export.")
            self.fpga_predictor = FpgaPredictor(port)
            self.fpga_output_scale = scale
            self.connected_port = port

        self.status.configure(text=f"Opening {port}…")
        self.run_async(connect, self.connection_changed)

    def connection_changed(self, result=None) -> None:
        connected = self.fpga_predictor is not None
        self.connection_status.configure(text=f"{self.connected_port} open · 115200 baud" if connected else "Disconnected")
        self.status.configure(text="Draw a digit, then click Predict to run it on the FPGA." if connected else "Serial port closed.")
        self.update_controls()

    def run_async(self, function, completion) -> None:
        self.busy = True
        self.update_controls()
        self.future = self.worker.submit(function)
        self.poll_after_id = self.root.after(20, lambda: self.poll_job(completion))

    def poll_job(self, completion) -> None:
        if self.closing:
            return
        if not self.future.done():
            self.poll_after_id = self.root.after(20, lambda: self.poll_job(completion))
            return
        self.busy = False
        try:
            result = self.future.result()
        except Exception as error:
            self.disconnect_fpga()
            self.reset_result()
            self.connection_status.configure(text="Disconnected")
            self.status.configure(text="FPGA operation failed. Check the programmed image and connection, then reconnect.")
            messagebox.showerror("FPGA operation failed", str(error), parent=self.root)
        else:
            completion(result)
        self.update_controls()

    def close(self) -> None:
        if self.closing:
            return
        self.closing = True
        for callback in (self.poll_after_id, self.connect_after_id):
            if callback is not None:
                self.root.after_cancel(callback)
        # Queue port cleanup after any in-flight transfer; the worker never calls Tk.
        self.worker.submit(self.disconnect_fpga)
        self.worker.shutdown(wait=False)
        self.root.destroy()

    @staticmethod
    def label(parent, text: str, size: int, bold: bool = False) -> tk.Label:
        return tk.Label(parent, text=text, font=("Segoe UI", size, "bold" if bold else "normal"), bg=BACKGROUND, fg=FOREGROUND)

    def set_preview(self, image: Image.Image) -> None:
        self.preview_photo = ImageTk.PhotoImage(image.resize((168, 168), Image.Resampling.NEAREST))
        self.preview.configure(image=self.preview_photo)

    def start_stroke(self, event) -> None:
        if self.busy:
            return
        self.previous_point = None
        self.reset_result()
        self.status.configure(text="Finish your drawing, then click Predict.")
        self.continue_stroke(event)

    def continue_stroke(self, event) -> None:
        if self.busy:
            return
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
        self.update_controls()

    def end_stroke(self, event) -> None:
        self.previous_point = None

    def predict(self) -> None:
        if self.busy:
            return
        self.reset_result()
        self.processed_image = preprocess_drawing(self.drawing)
        if self.processed_image is None:
            self.clear()
            return
        self.set_preview(self.processed_image)
        if self.mode.get() == "FPGA":
            if self.fpga_predictor is None:
                self.status.configure(text="Connect the FPGA serial port first.")
                return
            pixels = torch.tensor(list(self.processed_image.tobytes()), dtype=torch.uint8)
            self.status.configure(text="Sending image and waiting for the FPGA…")

            def predict_fpga():
                before = perf_counter()
                scores = self.fpga_predictor.predict(pixels)
                return scores, (perf_counter() - before) * 1000

            def finished(result):
                scores, elapsed_ms = result
                self.show_prediction(scores, scores.float() * self.fpga_output_scale)
                self.status.configure(text=f"FPGA prediction ready · {elapsed_ms:.0f} ms round trip including UART.")

            self.run_async(predict_fpga, finished)
            return
        if self.mode.get() == "Integer":
            pixels = torch.tensor(list(self.processed_image.tobytes()), dtype=torch.uint8)
            scores = self.integer_predictor.predict(pixels)
            display_scores = scores.float() * self.integer_predictor.parameters["output_scale"]
        else:
            scores = self.predictor.predict(prepare_image(self.processed_image))
            display_scores = scores
        self.show_prediction(scores, display_scores)
        self.status.configure(text="Prediction ready. Edit the drawing or clear to start again.")

    def show_prediction(self, scores, display_scores) -> None:
        self.last_scores = scores.clone()
        percentages = torch.softmax(display_scores, dim=0).tolist()
        digit = scores.argmax().item()
        self.prediction.configure(text=str(digit))
        for bar, label, probability in zip(self.score_bars, self.score_labels, percentages):
            bar["value"] = probability * 100
            label.configure(text=f"{probability:.1%}")

    def reset_result(self) -> None:
        self.last_scores = None
        self.processed_image = None
        self.set_preview(Image.new("L", (28, 28)))
        self.prediction.configure(text="—")
        for bar, label in zip(self.score_bars, self.score_labels):
            bar["value"] = 0
            label.configure(text="—")

    def clear(self) -> None:
        if self.busy:
            return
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
    parser.add_argument("--fpga", action="store_true", help="Start in FPGA mode and open the serial port")
    parser.add_argument("--port", default="COM3", help="USB UART adapter port")
    args = parser.parse_args()
    torch.set_num_threads(1)
    root = tk.Tk()
    root.withdraw()
    try:
        predictor = None if args.fpga else FloatPredictor(args.checkpoint)
    except (OSError, RuntimeError, ValueError, KeyError) as error:
        messagebox.showerror(
            "Could not load model",
            f"Could not load {args.checkpoint}\n\n{error}\n\n"
            "Train the model with: python -m software.train",
            parent=root,
        )
        root.destroy()
        raise SystemExit(1)
    DrawingApp(root, predictor, integer_checkpoint=args.integer_checkpoint,
               float_checkpoint=args.checkpoint, port=args.port, fpga_mode=args.fpga)
    root.deiconify()
    root.mainloop()


if __name__ == "__main__":
    main()
