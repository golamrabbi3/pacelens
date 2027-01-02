"""Tk desktop view for independent human raw-pixel annotation."""
from __future__ import annotations

import base64
import tkinter as tk
from pathlib import Path
from tkinter import messagebox, ttk
from typing import Callable

from preview_label_review import ReviewSession, pixel_at

ERRORS = (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError)


class ReviewWindow:
    def __init__(self, root: tk.Tk, session: ReviewSession, output: Path):
        self.root, self.session, self.output = root, session, output
        self.image = None
        self.ready = False
        self.saved = False
        self.root.title("PaceLens — Independent target review")
        self.root.geometry("1000x760")
        self.root.minsize(640, 480)
        self.build()
        self.show_frame()
        self.root.protocol("WM_DELETE_WINDOW", self.close)

    def build(self) -> None:
        header = ttk.Frame(self.root, padding=12)
        header.pack(fill="x")
        ttk.Label(header, text=f"{self.session.profile} · Target: {self.session.target_id}").pack(anchor="w")
        ttk.Label(header, text="Click the same target in the unrotated image at native pixel scale. Scroll to inspect.").pack(anchor="w")
        self.frame_text = tk.StringVar()
        ttk.Label(header, textvariable=self.frame_text).pack(anchor="w", pady=(6, 0))
        self.build_canvas()
        self.build_controls()

    def build_canvas(self) -> None:
        pane = ttk.Frame(self.root, padding=(12, 0))
        pane.pack(fill="both", expand=True)
        pane.columnconfigure(0, weight=1)
        pane.rowconfigure(0, weight=1)
        self.canvas = tk.Canvas(pane, bg="#17212b", highlightthickness=0, borderwidth=0)
        self.canvas.grid(row=0, column=0, sticky="nsew")
        horizontal = ttk.Scrollbar(pane, orient="horizontal", command=self.canvas.xview)
        vertical = ttk.Scrollbar(pane, orient="vertical", command=self.canvas.yview)
        horizontal.grid(row=1, column=0, sticky="ew")
        vertical.grid(row=0, column=1, sticky="ns")
        self.canvas.configure(xscrollcommand=horizontal.set, yscrollcommand=vertical.set)
        self.canvas.bind("<Button-1>", self.clicked)

    def build_controls(self) -> None:
        panel = ttk.Frame(self.root, padding=12)
        panel.pack(fill="x")
        self.status = tk.StringVar()
        ttk.Label(panel, textvariable=self.status).pack(anchor="w", pady=(0, 8))
        row = ttk.Frame(panel)
        row.pack(fill="x")
        self.previous = self.button(row, "Previous", lambda: self.navigate(-1))
        self.next = self.button(row, "Next", lambda: self.navigate(1))
        self.build_review_actions(panel)

    def build_review_actions(self, panel: ttk.Frame) -> None:
        actions = ttk.Frame(panel)
        actions.pack(fill="x", pady=(6, 0))
        self.hidden = self.button(actions, "Not visible", lambda: self.mark("notVisible"))
        self.ambiguous = self.button(actions, "Ambiguous", lambda: self.mark("ambiguous"))
        self.clear = self.button(actions, "Clear label", self.clear_label)
        self.save_button = self.button(actions, "Save annotations", self.save)

    def button(self, parent: ttk.Frame, title: str, command: Callable[[], None]) -> ttk.Button:
        button = ttk.Button(parent, text=title, command=command)
        button.pack(side="left", padx=(0, 8))
        return button

    def show_frame(self) -> None:
        self.ready = False
        self.canvas.delete("all")
        self.image = None
        try:
            self.load_image()
        except ERRORS + (tk.TclError,) as error:
            messagebox.showerror("Frame unavailable", str(error), parent=self.root)
        self.refresh()

    def load_image(self) -> None:
        data = base64.b64encode(self.session.image()).decode("ascii")
        image = tk.PhotoImage(data=data, format="png", master=self.root)
        if (image.width(), image.height()) != self.session.reference.size:
            raise ValueError("Displayed raster dimensions disagree")
        self.image = image
        self.canvas.configure(scrollregion=(0, 0, image.width(), image.height()))
        self.canvas.create_image(0, 0, image=image, anchor="nw")
        self.canvas.xview_moveto(0)
        self.canvas.yview_moveto(0)
        self.ready = True

    def refresh(self) -> None:
        session = self.session
        metadata = session.current.metadata
        self.frame_text.set(f"Frame {session.index} · PTS {metadata['nativePts'][0]}/{metadata['nativePts'][1]} s"
                            f" · {session.position + 1}/{len(session.indices)} exported frames")
        label = session.labels.get(session.index)
        status = "Unreviewed" if label is None else f"{label['visibility']} {label['codedPoint'] or ''}"
        self.status.set(f"{status} · {len(session.labels)} labelled" if self.ready else "Frame unavailable")
        self.previous.configure(state="normal" if session.position > 0 else "disabled")
        self.next.configure(state="normal" if session.position + 1 < len(session.indices) else "disabled")
        self.update_review_controls(label)
        self.draw_marker(label)

    def update_review_controls(self, label: dict | None) -> None:
        for control in (self.hidden, self.ambiguous):
            control.configure(state="normal" if self.ready else "disabled")
        self.clear.configure(state="normal" if label is not None else "disabled")
        self.save_button.configure(state="normal" if self.session.labels else "disabled")

    def draw_marker(self, label: dict | None) -> None:
        self.canvas.delete("marker")
        if not self.ready or label is None or label["codedPoint"] is None:
            return
        x, y = (coordinate + 0.5 for coordinate in label["codedPoint"])
        self.canvas.create_oval(x - 6, y - 6, x + 6, y + 6,
                                outline="#11202a", width=3, tags="marker")
        self.canvas.create_oval(x - 6, y - 6, x + 6, y + 6,
                                outline="#90ef9a", width=1, tags="marker")
        self.canvas.create_line(x - 3, y, x + 3, y, fill="#90ef9a", tags="marker")
        self.canvas.create_line(x, y - 3, x, y + 3, fill="#90ef9a", tags="marker")

    def clicked(self, event: tk.Event) -> None:
        if not self.ready:
            return
        point = pixel_at(self.canvas.canvasx(event.x), self.canvas.canvasy(event.y),
                         self.session.reference.size)
        if point is not None:
            self.mark("visible", point)

    def mark(self, visibility: str, point: tuple[int, int] | None = None) -> None:
        if not self.ready:
            return
        try:
            self.session.mark(visibility, point)
        except ValueError as error:
            messagebox.showerror("Invalid observation", str(error), parent=self.root)
        self.refresh()

    def clear_label(self) -> None:
        self.session.clear()
        self.refresh()

    def navigate(self, delta: int) -> None:
        if self.session.move(delta):
            self.show_frame()

    def save(self) -> None:
        try:
            self.session.save(self.output)
        except ERRORS as error:
            messagebox.showerror("Cannot save annotations", str(error), parent=self.root)
            return
        messagebox.showinfo("Annotations saved", f"Saved {len(self.session.labels)} explicit observations.",
                               parent=self.root)
        self.saved = True
        self.root.destroy()

    def close(self) -> None:
        if not self.session.labels or messagebox.askyesno(
                "Discard annotations?", "Close without saving the current observations?", parent=self.root):
            self.root.destroy()
