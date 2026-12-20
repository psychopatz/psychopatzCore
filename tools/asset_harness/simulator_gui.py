#!/usr/bin/env python3
"""Interactive human/LLM client for the offline radio simulator."""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path
from typing import Any

if __package__ in {None, ""}:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import tkinter as tk
from tkinter import ttk

from PIL import Image, ImageDraw

from asset_harness.simulator import RadioSimulator
from asset_harness.simulator.catalog import normalize_variant
from asset_harness.simulator.lua_bridge import LuaRadioBridge, lua_executable
from asset_harness.simulator.registry import list_project_refs, project_path_for_device
from asset_harness.simulator.render import render_device


class RadioSimulatorApp(tk.Tk):
    """Thin view/controller around :class:`RadioSimulator`."""

    def __init__(
        self,
        *,
        device_id: str = "walkie_5",
        variant: str = "pristine",
        project_path: Path | None = None,
        mode: str = "auto",
    ) -> None:
        super().__init__()
        self.title("Psychopatz Radio OS Simulator")
        self.geometry("1280x860")
        self.minsize(980, 680)

        self.render_mode = self._resolve_mode(mode, project_path, device_id)
        self.project_path = self._resolve_project(project_path, device_id)
        if self.project_path is None:
            raise FileNotFoundError(
                f"no canonical radio pilot project exists for device {device_id!r}; "
                "the GUI only loads authored pilot projects"
            )
        self.simulator = self._new_simulator(variant=variant)
        self.lua_bridge: LuaRadioBridge | None = LuaRadioBridge() if lua_executable() else None
        self._lua_frame: dict[str, Any] | None = None
        self._anim_after_id: str | None = None
        self.photo: tk.PhotoImage | None = None
        self.image_origin = (0, 0)
        self.image_scale = 1.0
        self.hitboxes: list[dict[str, Any]] = []
        self.lcd_rect: list[int] = [0, 0, 0, 0]
        self.source_offset = (0, 0)
        self.captured_control: str | None = None
        self.drag_last_source: tuple[float, float] | None = None
        self.drag_remainder = 0.0
        self._redraw_after_id: str | None = None
        self._last_render_key: tuple[Any, ...] | None = None
        self._source_size_cache: dict[tuple[str, str, str, str], tuple[int, int]] = {}

        self.device_var = tk.StringVar(value=self.simulator.device.label)
        self.zoom_var = tk.DoubleVar(value=1.0)
        self.zoom_label_var = tk.StringVar(value="100%")
        self.debug_var = tk.BooleanVar(value=False)
        self.touchscreen_var = tk.BooleanVar(value=False)
        self.condition_var = tk.IntVar(value=10)
        self.condition_label_var = tk.StringVar(value="10/10")
        self.seed_var = tk.StringVar(value="48291")
        self.latch_var = tk.BooleanVar(value=False)
        self._latched_control: str | None = None
        self.dock_view_var = tk.BooleanVar(value=False)
        self._dock_viewport_size: tuple[int, int] | None = None
        self._dragging_dock = False
        self._dock_drag_start: tuple[int, int] | None = None
        self.pan_x = 0.0
        self.pan_y = 0.0
        self._space_down = False
        self._space_release_after_id: str | None = None
        self._panning = False
        self._pan_start: tuple[int, int] | None = None
        self._bg_cache: dict[tuple[str, int, int], Image.Image] = {}
        self.command_var = tk.StringVar(value='{"event":"press","control":"power"}')
        self.status_var = tk.StringVar(value="Ready · Space+Drag pan · Wheel/Ctrl+Wheel zoom · Click controls")

        self._build_ui()
        self._install_hitbox_editor_button()
        self._bind_keys()
        self.protocol("WM_DELETE_WINDOW", self._on_close)
        self._sync_lua_device(powered=False)
        self.after(0, self._redraw)

    def _on_close(self) -> None:
        if self._anim_after_id is not None:
            try:
                self.after_cancel(self._anim_after_id)
            except tk.TclError:
                pass
            self._anim_after_id = None
        if self.lua_bridge is not None:
            self.lua_bridge.close()
        self.destroy()

    def _sync_lua_device(self, *, powered: bool = False) -> None:
        if self.lua_bridge is None:
            return
        try:
            scale = min(1.0, max(0.2, float(self.image_scale or 0.55)))
            _, frame = self.lua_bridge.open(
                self.simulator.device.id,
                scale=scale,
                variant="pristine",
                powered=powered,
                debug=bool(self.debug_var.get()),
            )
            cond = int(round(float(self.condition_var.get())))
            if cond != 10:
                _, frame = self.lua_bridge.set_field("condition", cond, scale=scale, debug=bool(self.debug_var.get()))
            try:
                seed = max(1, int(self.seed_var.get().strip()))
                _, frame = self.lua_bridge.set_field("seed", seed, scale=scale, debug=bool(self.debug_var.get()))
            except ValueError:
                pass
            if self.touchscreen_var.get():
                _, frame = self.lua_bridge.set_field("touchscreen", True, scale=scale, debug=bool(self.debug_var.get()))
            if self.dock_view_var.get():
                self.canvas.update_idletasks()
                cw = max(320, self.canvas.winfo_width())
                ch = max(240, self.canvas.winfo_height())
                self._dock_viewport_size = (cw, ch)
                frame = self.lua_bridge.send({
                    "op": "set_viewport",
                    "width": cw,
                    "height": ch,
                    "immersive": True,
                    "animate": True,
                    "reset_scale": True,
                    "debug": bool(self.debug_var.get()),
                })
            self._lua_frame = frame
            self._schedule_animation_tick(frame)
        except Exception as error:
            self._record_status(f"Lua bridge error: {error}")

    def _schedule_animation_tick(self, frame: dict[str, Any] | None) -> None:
        if self.lua_bridge is None or not frame or not frame.get("animating"):
            return
        if self._anim_after_id is None:
            self._anim_after_id = self.after(20, self._tick_animation)

    def _tick_animation(self) -> None:
        self._anim_after_id = None
        if self.lua_bridge is None:
            return
        try:
            _, frame = self.lua_bridge.tick(20, scale=self._lua_scale(), debug=bool(self.debug_var.get()))
            self._lua_frame = frame
            self._last_render_key = None
            self._redraw()
        except Exception as error:
            self._record_status(f"Lua animation error: {error}")

    @staticmethod
    def _resolve_mode(mode: str, project_path: Path | None, device_id: str) -> str:
        normalized = str(mode or "auto").strip().lower()
        if normalized not in {"auto", "modular"}:
            raise ValueError("mode must be auto or modular; only canonical pilots are supported")
        return "modular"

    @staticmethod
    def _discover_project(device_id: str) -> Path | None:
        canonical = project_path_for_device(device_id)
        return canonical.resolve() if canonical is not None and canonical.is_file() else None

    @classmethod
    def _resolve_project(cls, project_path: Path | None, device_id: str) -> Path | None:
        target = project_path.expanduser() if project_path is not None else cls._discover_project(device_id)
        return target.resolve() if target is not None else None

    def _lua_scale(self) -> float:
        return min(1.0, max(0.2, float(self.image_scale or 0.55)))

    def _new_simulator(self, *, variant: str | None = None) -> RadioSimulator:
        selected_variant = variant or "pristine"
        if self.project_path is None:
            raise RuntimeError("a canonical pilot project is required to create the simulator")
        return RadioSimulator(project_path=self.project_path, variant=selected_variant)

    def _mode_label(self) -> str:
        if self.project_path is None:
            return "Canonical pilot"
        project_id = self.project_path.stem.removesuffix("_pilot")
        return f"Canonical pilot · {project_id}"

    def _device_labels(self) -> list[str]:
        return [project.label for project in list_project_refs()]

    def _sync_mode_controls(self) -> None:
        self.device_combo.configure(values=self._device_labels(), state="readonly")

    def _build_ui(self) -> None:
        self.columnconfigure(0, weight=1)
        self.rowconfigure(2, weight=1)

        # Compact top bar (always visible — even in In-game dock full-viewport mode)
        self.toolbar = ttk.Frame(self, padding=(10, 6))
        self.toolbar.grid(row=0, column=0, sticky="ew")
        self.toolbar.columnconfigure(4, weight=1)

        ttk.Label(self.toolbar, text="Device").grid(row=0, column=0, padx=(0, 5))
        self.device_combo = ttk.Combobox(
            self.toolbar,
            textvariable=self.device_var,
            values=self._device_labels(),
            state="readonly",
            width=26,
        )
        self.device_combo.grid(row=0, column=1, sticky="w", padx=(0, 8))
        self.device_combo.bind("<<ComboboxSelected>>", self._device_changed)

        # Keep the authoring entry point in the main toolbar.
        ttk.Button(self.toolbar, text="Edit hitboxes", command=self._open_hitbox_editor).grid(row=0, column=2, padx=(0, 6))
        ttk.Button(self.toolbar, text="Reset", command=self._reset).grid(row=0, column=3, padx=(0, 8))

        # Flexible spacer at column 4 keeps left actions and right view controls neatly grouped
        ttk.Frame(self.toolbar).grid(row=0, column=4, sticky="ew")

        ttk.Label(self.toolbar, text="Zoom").grid(row=0, column=5, padx=(0, 4))
        ttk.Scale(
            self.toolbar,
            from_=0.4,
            to=4.0,
            variable=self.zoom_var,
            command=self._zoom_slider_changed,
            length=120,
        ).grid(row=0, column=6, padx=(0, 4))
        ttk.Label(self.toolbar, textvariable=self.zoom_label_var, width=5, anchor="e").grid(row=0, column=7, padx=(0, 10))
        ttk.Checkbutton(self.toolbar, text="Show hitboxes", variable=self.debug_var, command=self._request_redraw).grid(row=0, column=8, padx=(0, 8))
        ttk.Checkbutton(self.toolbar, text="Touchscreen", variable=self.touchscreen_var, command=self._touchscreen_changed).grid(row=0, column=9, padx=(0, 8))
        ttk.Checkbutton(self.toolbar, text="In-game dock", variable=self.dock_view_var, command=self._dock_view_toggled).grid(row=0, column=10, padx=(0, 8))
        ttk.Button(self.toolbar, text="Save PNG", command=self._save_screenshot).grid(row=0, column=11)

        # Secondary bar (wear, seed & inspection latch — hidden in In-game dock mode)
        self.wear_bar = ttk.Frame(self, padding=(10, 0, 10, 6))
        self.wear_bar.grid(row=1, column=0, sticky="ew")
        ttk.Label(self.wear_bar, text="Condition").grid(row=0, column=0, padx=(0, 5))
        ttk.Scale(self.wear_bar, from_=0, to=10, variable=self.condition_var, command=self._condition_changed, length=150).grid(row=0, column=1, padx=(0, 4))
        ttk.Label(self.wear_bar, textvariable=self.condition_label_var, width=5, anchor="w").grid(row=0, column=2, padx=(0, 12))
        ttk.Label(self.wear_bar, text="Item ID Seed").grid(row=0, column=3, padx=(0, 5))
        seed_entry = ttk.Entry(self.wear_bar, textvariable=self.seed_var, width=10)
        seed_entry.grid(row=0, column=4, padx=(0, 6))
        seed_entry.bind("<Return>", lambda _e: self._seed_changed())
        ttk.Button(self.wear_bar, text="Apply Seed", command=self._seed_changed).grid(row=0, column=5, padx=(0, 6))
        ttk.Button(self.wear_bar, text="Randomize Seed", command=self._randomize_seed).grid(row=0, column=6, padx=(0, 14))
        ttk.Checkbutton(self.wear_bar, text="Latch press", variable=self.latch_var, command=self._latch_toggled).grid(row=0, column=7)

        self.body = ttk.Panedwindow(self, orient=tk.HORIZONTAL)
        self.body.grid(row=2, column=0, sticky="nsew", padx=10, pady=(0, 10))

        self.preview_frame = ttk.Frame(self.body, padding=6)
        self.preview_frame.columnconfigure(0, weight=1)
        self.preview_frame.rowconfigure(0, weight=1)
        self.canvas = tk.Canvas(self.preview_frame, background="#20252b", highlightthickness=1, highlightbackground="#47515c")
        self.canvas.grid(row=0, column=0, sticky="nsew")
        self.canvas.bind("<Button-1>", self._canvas_button_down)
        self.canvas.bind("<ButtonRelease-1>", self._canvas_button_up)
        self.canvas.bind("<B1-Motion>", self._canvas_motion)
        self.canvas.bind("<Double-Button-1>", self._canvas_double_click)
        self.canvas.bind("<Button-2>", self._canvas_middle_down)
        self.canvas.bind("<B2-Motion>", self._canvas_middle_motion)
        self.canvas.bind("<ButtonRelease-2>", self._canvas_middle_up)
        self.canvas.bind("<MouseWheel>", self._canvas_wheel)
        self.canvas.bind("<Button-4>", lambda event: self._canvas_wheel(event, direction=1))
        self.canvas.bind("<Button-5>", lambda event: self._canvas_wheel(event, direction=-1))
        self.canvas.bind("<Configure>", lambda _event: self._request_redraw())
        self.canvas.bind("<FocusOut>", self._cancel_pointer)
        self.body.add(self.preview_frame, weight=3)

        self.side = ttk.Frame(self.body, padding=(8, 6, 0, 6))
        self.body.add(self.side, weight=2)
        self.side.columnconfigure(0, weight=1)
        self.side.rowconfigure(1, weight=1)
        self.side.rowconfigure(6, weight=2)
        ttk.Label(self.side, text="Simulation state", font=("TkDefaultFont", 11, "bold")).grid(row=0, column=0, sticky="w", pady=(0, 4))
        self.state_text = tk.Text(self.side, height=11, width=48, wrap="none", background="#171a1f", foreground="#e6edf3", insertbackground="#e6edf3", relief="flat")
        self.state_text.grid(row=1, column=0, sticky="nsew", pady=(0, 8))
        self.state_text.configure(state="disabled")

        self.action_frame = ttk.Frame(self.side)
        self.action_frame.grid(row=2, column=0, sticky="ew", pady=(0, 8))
        self._refresh_action_buttons()

        ttk.Label(self.side, text="LLM event (same command path as buttons)").grid(row=3, column=0, sticky="nw", pady=(0, 4))
        command_frame = ttk.Frame(self.side)
        command_frame.grid(row=4, column=0, sticky="ew", pady=(0, 8))
        command_frame.columnconfigure(0, weight=1)
        ttk.Entry(command_frame, textvariable=self.command_var).grid(row=0, column=0, sticky="ew", padx=(0, 5))
        ttk.Button(command_frame, text="Send", command=self._send_command).grid(row=0, column=1)

        ttk.Label(self.side, text="Event log", font=("TkDefaultFont", 11, "bold")).grid(row=5, column=0, sticky="nw", pady=(0, 4))
        self.log_text = tk.Text(self.side, width=48, wrap="word", background="#171a1f", foreground="#9fb3c8", insertbackground="#e6edf3", relief="flat")
        self.log_text.grid(row=6, column=0, sticky="nsew")
        self.log_text.configure(state="disabled")

        self.status_bar = ttk.Label(self, textvariable=self.status_var, relief="sunken", anchor="w", padding=(8, 4))
        self.status_bar.grid(row=3, column=0, sticky="ew")
        self._sync_mode_controls()

    def _refresh_action_buttons(self) -> None:
        """Expose the active project's real physical controls (retiring legacy home)."""

        for child in self.action_frame.winfo_children():
            child.destroy()
        self._action_buttons: dict[str, tuple[ttk.Button, str]] = {}
        controls = [c for c in self.simulator.geometry.controls if c.id != "home"]
        preferred = {name: index for index, name in enumerate(("power", "up", "down", "left", "ok", "right", "back", "ptt", "tune", "volume"))}
        controls.sort(key=lambda control: (preferred.get(control.id, len(preferred)), control.id))
        for column in range(4):
            self.action_frame.columnconfigure(column, weight=1)
        for index, control in enumerate(controls):
            row, column = divmod(index, 4)
            self.action_frame.rowconfigure(row, weight=1)
            label = control.label if control.label != control.id else control.id.replace("_", " ").title()
            btn = ttk.Button(
                self.action_frame,
                text=label,
                command=lambda control_id=control.id: self._on_action_button(control_id),
            )
            btn.grid(row=row, column=column, sticky="ew", padx=2, pady=(0 if row == 0 else 4, 0))
            self._action_buttons[control.id] = (btn, label)
        self._sync_latch_button_labels()

    def _sync_latch_button_labels(self) -> None:
        for ctrl_id, (btn, base_label) in getattr(self, "_action_buttons", {}).items():
            if self._latched_control == ctrl_id:
                btn.configure(text=f"● {base_label}")
            else:
                btn.configure(text=base_label)

    def _is_text_input_focused(self, event: tk.Event | None = None) -> bool:
        widget = event.widget if event is not None else self.focus_get()
        return isinstance(widget, (tk.Entry, ttk.Entry, tk.Text))

    def _bind_keys(self) -> None:
        self.bind("<F5>", lambda _event: self._reset())
        self.bind("<Left>", lambda e: None if self._is_text_input_focused(e) else self._on_action_button("left"))
        self.bind("<Right>", lambda e: None if self._is_text_input_focused(e) else self._on_action_button("right"))
        self.bind("<Return>", lambda e: None if self._is_text_input_focused(e) else self._on_action_button("ok"))
        self.bind("<Escape>", lambda e: None if self._is_text_input_focused(e) else self._on_action_button("back"))
        self.bind("<KeyPress-space>", self._on_space_down)
        self.bind("<KeyRelease-space>", self._on_space_up)

    def _on_space_down(self, event: tk.Event) -> None:
        if self._is_text_input_focused(event):
            return
        if self._space_release_after_id is not None:
            try:
                self.after_cancel(self._space_release_after_id)
            except tk.TclError:
                pass
            self._space_release_after_id = None
        if not self._space_down:
            self._space_down = True
            self.canvas.configure(cursor="fleur")

    def _on_space_up(self, event: tk.Event) -> None:
        if self._is_text_input_focused(event):
            return
        if self._space_release_after_id is not None:
            try:
                self.after_cancel(self._space_release_after_id)
            except tk.TclError:
                pass
        # Debounce X11 key auto-repeat so holding Space stays smoothly engaged.
        self._space_release_after_id = self.after(45, self._finish_space_release)

    def _finish_space_release(self) -> None:
        self._space_release_after_id = None
        self._space_down = False
        if not self._panning:
            self.canvas.configure(cursor="")

    def _device_changed(self, _event: tk.Event) -> None:
        selected = self.device_var.get()
        project = next((item for item in list_project_refs() if item.label == selected), None)
        if project is None:
            self._record_status(f"No canonical pilot project was found for {selected}")
            return
        self.project_path = project.path
        self.captured_control = None
        self._latched_control = None
        self.pan_x = 0.0
        self.pan_y = 0.0
        self._dock_viewport_size = None
        self.simulator = self._new_simulator()
        self._refresh_action_buttons()
        self._sync_lua_device(powered=False)
        self._record_status(f"Selected {project.label}")
        self._request_redraw()

    def _zoom_slider_changed(self, _value: str) -> None:
        self.zoom_label_var.set(f"{int(round(float(self.zoom_var.get()) * 100))}%")
        self._request_redraw()

    def _condition_changed(self, _value: str) -> None:
        cond = int(round(float(self.condition_var.get())))
        self.condition_label_var.set(f"{cond}/10")
        if self.lua_bridge is not None:
            try:
                _, self._lua_frame = self.lua_bridge.set_field("condition", cond, scale=self._lua_scale(), debug=bool(self.debug_var.get()))
                self._last_render_key = None
            except Exception as error:
                self._record_status(f"Lua bridge error: {error}")
        self._record_status(f"Condition set to {cond}/10")
        self._request_redraw()

    def _seed_changed(self) -> None:
        try:
            seed = max(1, int(self.seed_var.get().strip()))
        except ValueError:
            self._record_status("Seed must be an integer")
            return
        if self.lua_bridge is not None:
            try:
                _, self._lua_frame = self.lua_bridge.set_field("seed", seed, scale=self._lua_scale(), debug=bool(self.debug_var.get()))
                self._last_render_key = None
            except Exception as error:
                self._record_status(f"Lua bridge error: {error}")
        self._record_status(f"Item ID seed set to {seed}")
        self._request_redraw()

    def _randomize_seed(self) -> None:
        import random
        self.seed_var.set(str(random.randint(1000, 999999)))
        self._seed_changed()

    def _dock_view_toggled(self) -> None:
        self._dragging_dock = False
        self._dock_drag_start = None
        self._dock_viewport_size = None
        if self.dock_view_var.get():
            # Save overview zoom and reset to 100% authentic in-game PZ scale
            self._saved_overview_zoom = float(self.zoom_var.get())
            self.zoom_var.set(1.0)
            self.zoom_label_var.set("100%")
            # Full-viewport in-game mode: hide all clutter, keep only the compact top bar + PZ viewport
            self.wear_bar.grid_remove()
            self.status_bar.grid_remove()
            if str(self.side) in self.body.panes():
                self.body.forget(self.side)
            self.body.grid_configure(padx=0, pady=0)
            self.preview_frame.configure(padding=0)
            self.canvas.configure(highlightthickness=0)
            self.update_idletasks()
            cw = max(320, self.canvas.winfo_width())
            ch = max(240, self.canvas.winfo_height())
            self._dock_viewport_size = (cw, ch)
            if self.lua_bridge is not None:
                try:
                    self._lua_frame = self.lua_bridge.send({
                        "op": "set_viewport",
                        "width": cw,
                        "height": ch,
                        "immersive": True,
                        "animate": True,
                        "reset_scale": True,
                        "debug": bool(self.debug_var.get()),
                    })
                    self._schedule_animation_tick(self._lua_frame)
                except Exception as error:
                    self._record_status(f"In-game dock error: {error}")
            self._record_status("In-game dock view ON — drag up for bobble, drag down to put away")
        else:
            restored = float(getattr(self, "_saved_overview_zoom", 1.0))
            self.zoom_var.set(restored)
            self.zoom_label_var.set(f"{int(round(restored * 100))}%")
            # Restore overview studio workspace
            self.wear_bar.grid()
            self.status_bar.grid()
            if str(self.side) not in self.body.panes():
                self.body.add(self.side, weight=2)
            self.body.grid_configure(padx=10, pady=(0, 10))
            self.preview_frame.configure(padding=6)
            self.canvas.configure(highlightthickness=1)
            if self.lua_bridge is not None:
                try:
                    self._lua_frame = self.lua_bridge.send({
                        "op": "set_viewport",
                        "width": 1920,
                        "height": 1080,
                        "immersive": False,
                        "debug": bool(self.debug_var.get()),
                    })
                except Exception as error:
                    self._record_status(f"Overview restore error: {error}")
            self._record_status("Overview mode · Space+Drag pan · Wheel/Ctrl+Wheel zoom")
        self._last_render_key = None
        self._request_redraw()

    def _latch_toggled(self) -> None:
        if not self.latch_var.get() and self._latched_control is not None:
            released = self._latched_control
            self._latched_control = None
            self._sync_latch_button_labels()
            if self.lua_bridge is not None:
                try:
                    self._lua_frame = self.lua_bridge.send({"op": "pointer_cancel", "scale": self._lua_scale(), "debug": bool(self.debug_var.get())})
                    self._last_render_key = None
                    self._append_log({"event": "latch_release", "control": released})
                    self._request_redraw()
                except Exception as error:
                    self._record_status(f"Release latch error: {error}")
            self._record_status("Latch press off (released held control)")
        elif self.latch_var.get():
            self._record_status("Latch press ON — click any button to freeze it pressed")

    def _on_action_button(self, control_id: str) -> None:
        if self.latch_var.get() and control_id in {"back", "left", "ok", "right", "ptt"}:
            if self.lua_bridge is None:
                return
            try:
                scale = self._lua_scale()
                self.lua_bridge.send({"op": "pointer_cancel", "scale": scale, "debug": bool(self.debug_var.get())})
                if self._latched_control == control_id:
                    self._latched_control = None
                    frame = self.lua_bridge.send({"op": "render", "scale": scale, "debug": bool(self.debug_var.get())})
                    self._append_log({"event": "latch_release", "control": control_id})
                    self._record_status(f"Unlatched '{control_id}'")
                else:
                    self._latched_control = control_id
                    frame = self.lua_bridge.send({
                        "op": "pointer_down",
                        "control": control_id,
                        "step": 1,
                        "scale": scale,
                        "debug": bool(self.debug_var.get()),
                    })
                    self._append_log({"event": "latch_press", "control": control_id, "latched": True})
                    self._record_status(f"Latched '{control_id}' pressed (click again or uncheck Latch press to release)")
                self._sync_latch_button_labels()
                self._lua_frame = frame
                self._last_render_key = None
                self._request_redraw()
            except Exception as error:
                self._record_status(f"Latch error: {error}")
            return
        self._dispatch({"event": "press", "control": control_id})

    def _save_screenshot(self) -> None:
        from datetime import datetime
        if self.lua_bridge is None:
            return
        try:
            image, meta = self.lua_bridge.render_image(self._lua_frame)
            out_dir = Path(__file__).resolve().parent / "output" / "screenshots"
            out_dir.mkdir(parents=True, exist_ok=True)
            dev_id = str((meta.get("state") or {}).get("device_id") or self.device_var.get() or "radio")
            hold = self._latched_control or "idle"
            stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
            out_path = out_dir / f"{dev_id}_{hold}_{stamp}.png"
            image.save(out_path, format="PNG")
            self._record_status(f"Saved screenshot: {out_path}")
        except Exception as error:
            self._record_status(f"Screenshot error: {error}")

    def _touchscreen_changed(self) -> None:
        enabled = bool(self.touchscreen_var.get())
        if self.lua_bridge is not None:
            try:
                _, self._lua_frame = self.lua_bridge.set_field(
                    "touchscreen",
                    enabled,
                    scale=self._lua_scale(),
                    debug=bool(self.debug_var.get()),
                )
                self._last_render_key = None
            except Exception as error:
                self._record_status(f"Lua bridge error: {error}")
        self._record_status(f"Touchscreen {'enabled (PDA test mode)' if enabled else 'disabled (1993 physical controls only)'}")
        self._request_redraw()

    def _reset(self) -> None:
        self.simulator.reset()
        self.captured_control = None
        self._latched_control = None
        self._sync_latch_button_labels()
        self.pan_x = 0.0
        self.pan_y = 0.0
        self._dock_viewport_size = None
        self.zoom_var.set(1.0)
        self.zoom_label_var.set("100%")
        self._sync_lua_device(powered=False)
        self._last_render_key = None
        self._record_status("Reset simulator state and view")
        self._request_redraw()

    def _send_command(self) -> None:
        try:
            event = json.loads(self.command_var.get())
        except json.JSONDecodeError as error:
            self._record_status(f"Invalid JSON: {error.msg}")
            return
        self._dispatch(event)

    def _dispatch(self, event: dict[str, Any]) -> None:
        if self.lua_bridge is not None:
            kind = str(event.get("event") or event.get("type") or "").strip().lower()
            scale = self._lua_scale()
            try:
                if kind == "press":
                    ctrl = str(event.get("control") or event.get("action") or "")
                    alias = {"previous": "left", "next": "right", "center": "ok", "select": "ok"}
                    _, frame = self.lua_bridge.press(alias.get(ctrl, ctrl), scale=scale, debug=bool(self.debug_var.get()))
                elif kind == "pointer_down":
                    frame = self.lua_bridge.send({
                        "op": "pointer_down",
                        "control": str(event.get("control") or ""),
                        "step": int(event.get("step", 1)),
                        "scale": scale,
                        "debug": bool(self.debug_var.get()),
                    })
                elif kind == "pointer_up":
                    frame = self.lua_bridge.send({
                        "op": "pointer_up",
                        "control": str(event.get("control") or ""),
                        "dragged": bool(event.get("dragged", False)),
                        "step": int(event.get("step", 1)),
                        "scale": scale,
                        "debug": bool(self.debug_var.get()),
                    })
                elif kind == "pointer_cancel":
                    frame = self.lua_bridge.send({"op": "pointer_cancel", "scale": scale, "debug": bool(self.debug_var.get())})
                elif kind == "pointer_move":
                    frame = self.lua_bridge.send({"op": "pointer_move", "control": str(event.get("control") or ""), "delta": int(event.get("delta", 0)), "scale": scale, "debug": bool(self.debug_var.get())})
                elif kind == "wheel":
                    frame = self.lua_bridge.send({"op": "wheel", "control": str(event.get("control") or ""), "delta": int(event.get("delta", 0)), "scale": scale, "debug": bool(self.debug_var.get())})
                elif kind == "screen_click":
                    # Forward directly to Lua onMouseDown/Up so 1993 non-touchscreen rules apply 1-to-1.
                    sx = float(event.get("x", 0)) * scale
                    sy = float(event.get("y", 0)) * scale
                    frame = self.lua_bridge.send({"op": "click", "x": sx, "y": sy, "scale": scale, "debug": bool(self.debug_var.get())})
                elif kind == "set":
                    _, frame = self.lua_bridge.set_field(str(event.get("field") or ""), event.get("value"), scale=scale, debug=bool(self.debug_var.get()))
                elif kind == "tick":
                    _, frame = self.lua_bridge.tick(int(event.get("ms", 20)), scale=scale, debug=bool(self.debug_var.get()))
                else:
                    frame = self.lua_bridge.send({"op": "render", "scale": scale, "debug": bool(self.debug_var.get())})
                self._lua_frame = frame
                self._last_render_key = None
                self._append_log(event)
                self._record_status(f"Applied {kind or 'command'} (Lua runtime)")
                self._request_redraw()
                self._schedule_animation_tick(frame)
                return
            except Exception as error:
                self._record_status(f"Lua event error: {error}")
                self._append_log({"rejected": event, "error": str(error)})
                return
        try:
            self.simulator.dispatch(event)
        except (TypeError, ValueError, OSError) as error:
            self._record_status(f"Rejected event: {error}")
            self._append_log({"rejected": event, "error": str(error)})
            return
        self._record_status(f"Applied {event.get('event', event.get('type', 'command'))}")
        self._request_redraw()

    def _image_point(self, event: tk.Event) -> tuple[float, float]:
        return (event.x - self.image_origin[0], event.y - self.image_origin[1])

    def _source_point(self, event: tk.Event) -> tuple[float, float]:
        local_x, local_y = self._image_point(event)
        scale = max(self.image_scale, 0.01)
        return (local_x / scale + self.source_offset[0], local_y / scale + self.source_offset[1])

    def _hit_control(self, local_x: float, local_y: float) -> dict[str, Any] | None:
        for control in self.hitboxes:
            left, top, width, height = control["rect"]
            if left <= local_x < left + width and top <= local_y < top + height:
                return control
        return None

    def _in_lcd(self, local_x: float, local_y: float) -> bool:
        left, top, width, height = self.lcd_rect
        return left <= local_x < left + width and top <= local_y < top + height

    def _canvas_button_down(self, event: tk.Event) -> str:
        self.canvas.focus_set()
        if self.dock_view_var.get() and self.lua_bridge is not None:
            if self._lua_frame is not None and not self._lua_frame.get("visible", True):
                try:
                    self._lua_frame = self.lua_bridge.send({"op": "dock_reopen", "debug": bool(self.debug_var.get())})
                    self._last_render_key = None
                    self._request_redraw()
                    self._schedule_animation_tick(self._lua_frame)
                except Exception as error:
                    self._record_status(f"Reopen error: {error}")
                return "break"
        if self._space_down and not self.dock_view_var.get():
            self._panning = True
            self._pan_start = (int(event.x), int(event.y))
            self.canvas.configure(cursor="fleur")
            self.canvas.grab_set()
            return "break"
        local_x, local_y = self._image_point(event)
        control = self._hit_control(local_x, local_y)
        if control is not None:
            ctrl_id = str(control["id"])
            if self.latch_var.get() and ctrl_id in {"back", "left", "ok", "right", "ptt"}:
                self._on_action_button(ctrl_id)
                return "break"
            self.captured_control = ctrl_id
            self.drag_last_source = self._source_point(event)
            self.drag_start_local = (local_x, local_y)
            self.drag_remainder = 0.0
            self.drag_moved = False
            step = 1
            if control.get("kind") in {"rotary", "knob"}:
                left, _top, width, _height = control["rect"]
                if local_x < (left + width * 0.5):
                    step = -1
            self.canvas.grab_set()
            self._dispatch({"event": "pointer_down", "control": self.captured_control, "step": step})
            return "break"
        if self._in_lcd(local_x, local_y):
            source_x, source_y = self._source_point(event)
            self._dispatch({"event": "screen_click", "x": source_x, "y": source_y})
            return "break"
        if self.dock_view_var.get() and self.lua_bridge is not None:
            # Start real Lua immersive presentation drag (rubber-band bobble up / put-away down)
            self._dragging_dock = True
            self._dock_drag_start = (int(event.x), int(event.y))
            self.canvas.configure(cursor="fleur")
            self.canvas.grab_set()
            try:
                self._lua_frame = self.lua_bridge.send({
                    "op": "dock_drag_start",
                    "x": int(event.x),
                    "y": int(event.y),
                    "debug": bool(self.debug_var.get()),
                })
                self._last_render_key = None
            except Exception as error:
                self._record_status(f"Dock drag start error: {error}")
        return "break"

    def _canvas_button_up(self, _event: tk.Event) -> str:
        if self._panning:
            self._panning = False
            self._pan_start = None
            self.canvas.configure(cursor="fleur" if self._space_down else "")
            try:
                self.canvas.grab_release()
            except tk.TclError:
                pass
            return "break"
        if self._dragging_dock:
            self._dragging_dock = False
            self._dock_drag_start = None
            self.canvas.configure(cursor="")
            try:
                self.canvas.grab_release()
            except tk.TclError:
                pass
            if self.lua_bridge is not None:
                try:
                    self._lua_frame = self.lua_bridge.send({
                        "op": "dock_drag_end",
                        "debug": bool(self.debug_var.get()),
                    })
                    self._last_render_key = None
                    self._request_redraw()
                    self._schedule_animation_tick(self._lua_frame)
                except Exception as error:
                    self._record_status(f"Dock drag end error: {error}")
            return "break"
        if self.captured_control is not None:
            control = self.captured_control
            was_dragged = bool(getattr(self, "drag_moved", False))
            start_local = getattr(self, "drag_start_local", None)
            step = 1
            if not was_dragged and start_local is not None:
                hit = next((item for item in self.hitboxes if item["id"] == control), None)
                if hit is not None and hit.get("kind") in {"rotary", "knob"}:
                    left, _top, width, _height = hit["rect"]
                    if start_local[0] < (left + width * 0.5):
                        step = -1
            self.captured_control = None
            self.drag_last_source = None
            self.drag_start_local = None
            self.drag_remainder = 0.0
            self.drag_moved = False
            try:
                if self.latch_var.get() and control in {"back", "left", "ok", "right", "ptt"}:
                    self._latched_control = control
                    self._record_status(f"Latched '{control}' pressed (uncheck Latch press to release)")
                else:
                    self._dispatch({"event": "pointer_up", "control": control, "dragged": was_dragged, "step": step})
            finally:
                try:
                    self.canvas.grab_release()
                except tk.TclError:
                    pass
        return "break"

    def _canvas_middle_down(self, event: tk.Event) -> str:
        if self.dock_view_var.get():
            return "break"
        self._panning = True
        self._pan_start = (int(event.x), int(event.y))
        self.canvas.configure(cursor="fleur")
        self.canvas.focus_set()
        self.canvas.grab_set()
        return "break"

    def _canvas_middle_motion(self, event: tk.Event) -> str:
        if self._panning and self._pan_start is not None:
            dx = int(event.x) - self._pan_start[0]
            dy = int(event.y) - self._pan_start[1]
            self._pan_start = (int(event.x), int(event.y))
            self.pan_x += dx
            self.pan_y += dy
            self._request_redraw()
        return "break"

    def _canvas_middle_up(self, _event: tk.Event) -> str:
        if self._panning:
            self._panning = False
            self._pan_start = None
            self.canvas.configure(cursor="fleur" if self._space_down else "")
            try:
                self.canvas.grab_release()
            except tk.TclError:
                pass
        return "break"

    def _canvas_double_click(self, event: tk.Event) -> str:
        local_x, local_y = self._image_point(event)
        if self._hit_control(local_x, local_y) is not None or self._in_lcd(local_x, local_y):
            return "break"
        if self.dock_view_var.get():
            if self.lua_bridge is not None:
                try:
                    self._lua_frame = self.lua_bridge.send({"op": "dock_reopen", "debug": bool(self.debug_var.get())})
                    self._last_render_key = None
                    self._schedule_animation_tick(self._lua_frame)
                except Exception:
                    pass
        else:
            self.pan_x = 0.0
            self.pan_y = 0.0
            self.zoom_var.set(1.0)
            self.zoom_label_var.set("100%")
        self._request_redraw()
        return "break"

    def _cancel_pointer(self, _event: tk.Event | None = None) -> str:
        if self._panning or self._dragging_dock:
            self._panning = False
            self._pan_start = None
            self._dragging_dock = False
            self._dock_drag_start = None
            self.canvas.configure(cursor="")
            try:
                self.canvas.grab_release()
            except tk.TclError:
                pass
        if self.captured_control is not None:
            self._dispatch({"event": "pointer_cancel", "reason": "focus_loss"})
            self.captured_control = None
            self.drag_last_source = None
            self.drag_start_local = None
            self.drag_remainder = 0.0
            self.drag_moved = False
            try:
                self.canvas.grab_release()
            except tk.TclError:
                pass
        return "break"

    def _canvas_motion(self, event: tk.Event) -> str:
        if self._panning and self._pan_start is not None:
            dx = int(event.x) - self._pan_start[0]
            dy = int(event.y) - self._pan_start[1]
            self._pan_start = (int(event.x), int(event.y))
            self.pan_x += dx
            self.pan_y += dy
            self._request_redraw()
            return "break"
        if self._dragging_dock and self._dock_drag_start is not None:
            dx = int(event.x) - self._dock_drag_start[0]
            dy = int(event.y) - self._dock_drag_start[1]
            self._dock_drag_start = (int(event.x), int(event.y))
            if self.lua_bridge is not None:
                try:
                    self._lua_frame = self.lua_bridge.send({
                        "op": "dock_drag_move",
                        "x": int(event.x),
                        "y": int(event.y),
                        "dx": dx,
                        "dy": dy,
                        "debug": bool(self.debug_var.get()),
                    })
                    self._last_render_key = None
                    self._request_redraw()
                except Exception as error:
                    self._record_status(f"Dock drag move error: {error}")
            return "break"
        if self.captured_control is None or self.drag_last_source is None:
            return "break"
        control = next((item for item in self.hitboxes if item["id"] == self.captured_control), None)
        current = self._source_point(event)
        previous = self.drag_last_source
        self.drag_last_source = current
        if control is None or control.get("kind") not in {"rotary", "knob"}:
            return "break"
        # True bidirectional knob drag: RIGHT or UP = +1, LEFT or DOWN = -1
        dx = current[0] - previous[0]
        dy = previous[1] - current[1]
        delta_pixels = dx if abs(dx) >= abs(dy) else dy
        self.drag_remainder += delta_pixels
        steps = int(self.drag_remainder / 8)
        if steps:
            self.drag_remainder -= steps * 8
            self.drag_moved = True
            self._dispatch({"event": "pointer_move", "control": self.captured_control, "delta": max(-16, min(16, steps))})
        return "break"

    def _zoom_at_point(self, canvas_x: float, canvas_y: float, direction: int) -> None:
        if direction == 0:
            return
        old_zoom = float(self.zoom_var.get())
        factor = 1.15 if direction > 0 else (1.0 / 1.15)
        new_zoom = max(0.4, min(4.0, old_zoom * factor))
        if abs(new_zoom - old_zoom) < 0.001:
            return
        canvas_width = max(240, self.canvas.winfo_width())
        canvas_height = max(300, self.canvas.winfo_height())
        source_key = (
            self.render_mode,
            str(self.project_path) if self.project_path else "",
            self.simulator.state.device_id,
            normalize_variant(self.simulator.state.variant),
        )
        base_size = self._source_size_cache.get(source_key)
        if base_size is not None and not self.dock_view_var.get():
            base_width, base_height = base_size
            fit = min((canvas_width - 32) / base_width, (canvas_height - 32) / base_height)
            old_actual = max(0.2, float(self.image_scale or (fit * old_zoom)))
            new_actual = max(0.2, fit * new_zoom)
            old_ox, old_oy = self.image_origin
            src_x = (canvas_x - old_ox) / old_actual
            src_y = (canvas_y - old_oy) / old_actual
            disp_w = base_width * new_actual
            disp_h = base_height * new_actual
            target_ox = canvas_x - src_x * new_actual
            target_oy = canvas_y - src_y * new_actual
            self.pan_x = target_ox - (canvas_width - disp_w) / 2.0
            self.pan_y = target_oy - (canvas_height - disp_h) / 2.0
        self.zoom_var.set(new_zoom)
        self.zoom_label_var.set(f"{int(round(new_zoom * 100))}%")
        self._request_redraw()

    def _canvas_wheel(self, event: tk.Event, direction: int | None = None) -> str:
        if direction is None:
            raw_delta = getattr(event, "delta", 0)
            direction = 1 if raw_delta > 0 else -1 if raw_delta < 0 else 0
        if not direction:
            return "break"
        ctrl_held = bool(getattr(event, "state", 0) & 0x0004)
        alt_held = bool(getattr(event, "state", 0) & 0x0008)
        local_x, local_y = self._image_point(event)
        control = self._hit_control(local_x, local_y)
        control_id = control["id"] if control is not None else self.captured_control
        # Photoshop-style zoom: Ctrl/Alt+Wheel always zooms, and Wheel outside a rotary knob zooms in overview mode.
        if not self.dock_view_var.get() and (ctrl_held or alt_held or control is None or control.get("kind") not in {"rotary", "knob"}):
            self._zoom_at_point(float(event.x), float(event.y), direction)
            return "break"
        if control_id is None:
            return "break"
        self._dispatch({"event": "wheel", "control": control_id, "delta": direction})
        return "break"

    def _request_redraw(self) -> None:
        """Coalesce pointer and slider events into one bounded refresh."""

        if self._redraw_after_id is None:
            self._redraw_after_id = self.after(16, self._scheduled_redraw)

    def _scheduled_redraw(self) -> None:
        self._redraw_after_id = None
        self._redraw()

    def _open_hitbox_editor(self) -> None:
        """Open the editor backed by this simulator's canonical pilot JSON."""

        try:
            from .hitbox_editor import open_hitbox_editor
        except ImportError:  # pragma: no cover - direct script fallback.
            from asset_harness.hitbox_editor import open_hitbox_editor

        existing = getattr(self, "_hitbox_editor_window", None)
        if existing is not None and existing.winfo_exists():
            existing.deiconify()
            existing.lift()
            return

        def on_saved(_path: Path) -> None:
            self.simulator = self._new_simulator(variant="pristine")
            self._redraw()
            self.status_var.set("Reloaded saved hitboxes from the canonical pilot JSON")

        window, _editor = open_hitbox_editor(
            self,
            device_id=self.simulator.device.id,
            variant="pristine",
            project_path=self.project_path,
            on_saved=on_saved,
        )
        self._hitbox_editor_window = window

    def _install_hitbox_editor_button(self) -> None:
        """Retain a stable widget reference for smoke tests and integrations."""

        toolbar = self.device_combo.master
        self._hitbox_editor_button = next(
            (
                child
                for child in toolbar.winfo_children()
                if isinstance(child, ttk.Button)
                and str(child.cget("text")) == "Edit hitboxes"
            ),
            None,
        )

    def _viewport_background(self, mode: str, width: int, height: int) -> Image.Image:
        key = (mode, width, height)
        cached = self._bg_cache.get(key)
        if cached is not None:
            return cached.copy()
        if len(self._bg_cache) > 8:
            self._bg_cache.clear()
        if mode == "dock":
            backdrop_path = Path(__file__).resolve().parent / "assets" / "pz_ingame_backdrop.jpg"
            if backdrop_path.is_file():
                with Image.open(backdrop_path) as src:
                    rgba = src.convert("RGBA")
                # Scale-to-cover preserving aspect ratio so the real PZ viewport fills cleanly
                sw, sh = rgba.size
                scale = max(width / max(1, sw), height / max(1, sh))
                nw = max(width, int(round(sw * scale)))
                nh = max(height, int(round(sh * scale)))
                resized = rgba.resize((nw, nh), Image.Resampling.BILINEAR)
                left = max(0, (nw - width) // 2)
                top = max(0, (nh - height) // 2)
                bg = resized.crop((left, top, left + width, top + height))
            else:
                bg = Image.new("RGBA", (width, height), (39, 52, 31, 255))
        else:
            bg = Image.new("RGBA", (width, height), (34, 40, 47, 255))
            draw = ImageDraw.Draw(bg)
            square = 18
            for y in range(0, height, square):
                for x in range(0, width, square):
                    if ((x // square) + (y // square)) % 2:
                        draw.rectangle((x, y, x + square - 1, y + square - 1), fill=(46, 54, 63, 255))
        self._bg_cache[key] = bg
        return bg.copy()

    @staticmethod
    def _compose_viewport(
        bg: Image.Image,
        image: Image.Image,
        ox: int,
        oy: int,
        display_ratio: float,
    ) -> Image.Image:
        """Fast cropped viewport paste that supports arbitrary zoom/pan and edge clipping."""

        canvas_width, canvas_height = bg.size
        disp_w = max(1, int(round(image.width * display_ratio)))
        disp_h = max(1, int(round(image.height * display_ratio)))
        vis_x0 = max(0, ox)
        vis_y0 = max(0, oy)
        vis_x1 = min(canvas_width, ox + disp_w)
        vis_y1 = min(canvas_height, oy + disp_h)
        if vis_x1 <= vis_x0 or vis_y1 <= vis_y0:
            return bg
        if abs(display_ratio - 1.0) < 0.001:
            crop = image.crop((vis_x0 - ox, vis_y0 - oy, vis_x1 - ox, vis_y1 - oy))
            bg.paste(crop, (vis_x0, vis_y0), crop)
            return bg
        sx0 = max(0, min(image.width - 1, int(math.floor((vis_x0 - ox) / display_ratio))))
        sy0 = max(0, min(image.height - 1, int(math.floor((vis_y0 - oy) / display_ratio))))
        sx1 = max(sx0 + 1, min(image.width, int(math.ceil((vis_x1 - ox) / display_ratio))))
        sy1 = max(sy0 + 1, min(image.height, int(math.ceil((vis_y1 - oy) / display_ratio))))
        crop = image.crop((sx0, sy0, sx1, sy1))
        tw = max(1, int(round((sx1 - sx0) * display_ratio)))
        th = max(1, int(round((sy1 - sy0) * display_ratio)))
        resample = Image.Resampling.NEAREST if display_ratio >= 1.5 else Image.Resampling.BILINEAR
        scaled_crop = crop.resize((tw, th), resample)
        dx = int(round(ox + sx0 * display_ratio))
        dy = int(round(oy + sy0 * display_ratio))
        bg.paste(scaled_crop, (dx, dy), scaled_crop)
        return bg

    @staticmethod
    def _scale_controls_and_lcd(
        metadata: dict[str, Any],
        ratio: float,
    ) -> tuple[list[dict[str, Any]], list[int]]:
        if abs(ratio - 1.0) < 0.001:
            return metadata["controls"], metadata["lcd_rect"]
        scaled_controls: list[dict[str, Any]] = []
        for ctrl in metadata["controls"]:
            x, y, w, h = ctrl["rect"]
            updated = dict(ctrl)
            updated["rect"] = [
                int(round(x * ratio)),
                int(round(y * ratio)),
                max(1, int(round(w * ratio))),
                max(1, int(round(h * ratio))),
            ]
            scaled_controls.append(updated)
        lx, ly, lw, lh = metadata["lcd_rect"]
        scaled_lcd = [
            int(round(lx * ratio)),
            int(round(ly * ratio)),
            max(1, int(round(lw * ratio))),
            max(1, int(round(lh * ratio))),
        ]
        return scaled_controls, scaled_lcd

    def _redraw(self) -> None:
        self.canvas.update_idletasks()
        canvas_width = max(240, self.canvas.winfo_width())
        canvas_height = max(300, self.canvas.winfo_height())
        try:
            source_key = (
                self.render_mode,
                str(self.project_path) if self.project_path else "",
                self.simulator.state.device_id,
                normalize_variant(self.simulator.state.variant),
            )
            if source_key not in self._source_size_cache:
                _, base_metadata = render_device(self.simulator, zoom=1.0, debug=False)
                self._source_size_cache[source_key] = tuple(base_metadata["source_size"])
            if self.dock_view_var.get() and self.lua_bridge is not None:
                # True 1-to-1 Lua immersive presentation: exact in-game scale, visibleBodyBottom,
                # dock position, rubber-band bobble on upward drag, and put-away on downward drag.
                if self._dock_viewport_size != (canvas_width, canvas_height):
                    self._dock_viewport_size = (canvas_width, canvas_height)
                    self._lua_frame = self.lua_bridge.send({
                        "op": "set_viewport",
                        "width": canvas_width,
                        "height": canvas_height,
                        "immersive": True,
                        "animate": False,
                        "reset_scale": True,
                        "debug": bool(self.debug_var.get()),
                    })
                    self._lua_frame["_debug"] = bool(self.debug_var.get())
                elif self._lua_frame is None or bool(self.debug_var.get()) != bool(self._lua_frame.get("_debug", False)):
                    self._lua_frame = self.lua_bridge.send({
                        "op": "render",
                        "debug": bool(self.debug_var.get()),
                    })
                    self._lua_frame["_debug"] = bool(self.debug_var.get())
                bg = self._viewport_background("dock", canvas_width, canvas_height)
                actual = max(0.05, float(self._lua_frame.get("scale", 0.55)))
                display_ratio = 1.0
                visible = bool(self._lua_frame.get("visible", True))
                if visible:
                    image, lua_meta = self.lua_bridge.render_image(self._lua_frame)
                    ox = int(round(float(self._lua_frame.get("x", 0))))
                    oy = int(round(float(self._lua_frame.get("y", 0))))
                    frame = self._compose_viewport(bg, image, ox, oy, 1.0)
                    self.image_origin = (ox, oy)
                    metadata = {
                        "controls": lua_meta.get("controls", []),
                        "lcd_rect": lua_meta.get("lcd_rect", [0, 0, 0, 0]),
                        "source_offset": [0, 0],
                    }
                else:
                    frame = bg
                    self.image_origin = (0, 0)
                    metadata = {"controls": [], "lcd_rect": [0, 0, 0, 0], "source_offset": [0, 0]}
                self._schedule_animation_tick(self._lua_frame)
            else:
                requested = max(0.4, min(4.0, float(self.zoom_var.get())))
                base_width, base_height = self._source_size_cache[source_key]
                fit = min((canvas_width - 32) / base_width, (canvas_height - 32) / base_height)
                actual = max(0.2, fit * requested)
                lua_scale = min(1.0, actual)
                if self.lua_bridge is not None:
                    if self._lua_frame is None or abs(float(self._lua_frame.get("scale", 0)) - lua_scale) > 0.0005 or bool(self.debug_var.get()) != bool(self._lua_frame.get("_debug", False)):
                        self._lua_frame = self.lua_bridge.send({"op": "render", "scale": lua_scale, "debug": bool(self.debug_var.get())})
                        self._lua_frame["_debug"] = bool(self.debug_var.get())
                    image, lua_meta = self.lua_bridge.render_image(self._lua_frame)
                    actual_lua_scale = max(0.05, float(self._lua_frame.get("scale", lua_scale)))
                    display_ratio = actual / actual_lua_scale
                    metadata = {
                        "controls": lua_meta.get("controls", []),
                        "lcd_rect": lua_meta.get("lcd_rect", [0, 0, 0, 0]),
                        "source_offset": [0, 0],
                    }
                    self._schedule_animation_tick(self._lua_frame)
                else:
                    render_key = (
                        source_key,
                        repr(self.simulator.state),
                        round(actual, 6),
                        bool(self.debug_var.get()),
                        round(self.pan_x, 1),
                        round(self.pan_y, 1),
                        canvas_width,
                        canvas_height,
                    )
                    if render_key == self._last_render_key and self.photo is not None:
                        self._update_state_panel()
                        return
                    image, metadata = render_device(self.simulator, zoom=lua_scale, debug=self.debug_var.get())
                    display_ratio = actual / lua_scale
                    self._last_render_key = render_key
                disp_w = max(1, int(round(image.width * display_ratio)))
                disp_h = max(1, int(round(image.height * display_ratio)))
                bg = self._viewport_background("studio", canvas_width, canvas_height)
                ox = (canvas_width - disp_w) // 2 + int(round(self.pan_x))
                oy = (canvas_height - disp_h) // 2 + int(round(self.pan_y))
                frame = self._compose_viewport(bg, image, ox, oy, display_ratio)
                self.image_origin = (ox, oy)
        except (FileNotFoundError, OSError, ValueError) as error:
            self._render_missing_asset(canvas_width, canvas_height, error)
            self._update_state_panel()
            return

        self.image_scale = actual
        self.hitboxes, self.lcd_rect = self._scale_controls_and_lcd(metadata, display_ratio)
        self.source_offset = tuple(metadata["source_offset"])
        # Fast uncompressed binary PPM upload (~2ms vs ~120ms PNG+base64).
        rgb = frame.convert("RGB")
        ppm_data = f"P6\n{rgb.width} {rgb.height}\n255\n".encode("ascii") + rgb.tobytes()
        self.photo = tk.PhotoImage(data=ppm_data, format="PPM")
        self.canvas.delete("all")
        self.canvas.create_image(0, 0, image=self.photo, anchor="nw")
        if self.dock_view_var.get():
            if self._lua_frame is not None and not self._lua_frame.get("visible", True):
                cx = canvas_width // 2
                cy = canvas_height - 44
                self.canvas.create_rectangle(cx - 190, cy - 16, cx + 190, cy + 16, fill="#161b22", outline="#47515c")
                self.canvas.create_text(
                    cx,
                    cy,
                    text="Radio put away — click anywhere to bring it back up",
                    fill="#e6edf3",
                    anchor="center",
                )
        else:
            runtime_tag = "LIVE LUA RUNTIME" if self.lua_bridge is not None else "Python fallback"
            touch_tag = "touchscreen ON" if self.touchscreen_var.get() else "physical controls only"
            cond_val = int(round(float(self.condition_var.get())))
            zoom_pct = int(round(float(self.zoom_var.get()) * 100))
            latch_tag = f" · LATCHED: {self._latched_control.upper()}" if self._latched_control else ""
            self.canvas.create_text(
                14,
                14,
                text=f"{self.simulator.device.full_type} · {runtime_tag} · {cond_val}/10 · {zoom_pct}% · {touch_tag}{latch_tag}",
                fill="#d8dee9",
                anchor="nw",
            )
            self._update_state_panel()

    def _render_missing_asset(self, width: int, height: int, error: Exception) -> None:
        self.canvas.delete("all")
        self.canvas.create_rectangle(0, 0, width, height, fill="#20252b", outline="")
        self.canvas.create_text(width // 2, height // 2, text=f"Device artwork unavailable\n{error}", fill="#f0b48a", justify="center")
        self.image_origin = (0, 0)
        self.hitboxes = []
        self.lcd_rect = [0, 0, 0, 0]
        self.source_offset = (0, 0)
        self.captured_control = None
        self.drag_last_source = None

    def _update_state_panel(self) -> None:
        if self.lua_bridge is not None and self._lua_frame is not None:
            rendered = json.dumps(
                {
                    "runtime": "lua5.1 (live mod code)",
                    "project": str(self.project_path) if self.project_path else None,
                    "animating": bool(self._lua_frame.get("animating")),
                    "clock_ms": self._lua_frame.get("clock_ms"),
                    "state": self._lua_frame.get("state", {}),
                },
                indent=2,
                sort_keys=True,
            )
            self._replace_text(self.state_text, rendered)
            return
        snapshot = self.simulator.snapshot()
        state = snapshot["state"].copy()
        state["event_log"] = state["event_log"][-8:]
        rendered = json.dumps(
            {
                "render_mode": self._mode_label(),
                "project": str(self.project_path) if self.project_path else None,
                "device": snapshot["state"]["device"],
                "state": state,
                "screen": snapshot["state"]["screen"],
            },
            indent=2,
            sort_keys=True,
        )
        self._replace_text(self.state_text, rendered)
        log = "\n".join(json.dumps(item, sort_keys=True) for item in self.simulator.state.event_log[-12:])
        self._replace_text(self.log_text, log or "No events yet. Click a physical control or send JSON.")

    @staticmethod
    def _replace_text(widget: tk.Text, value: str) -> None:
        widget.configure(state="normal")
        widget.delete("1.0", tk.END)
        widget.insert("1.0", value)
        widget.configure(state="disabled")

    def _append_log(self, value: dict[str, Any]) -> None:
        current = self.log_text.get("1.0", tk.END).strip()
        self._replace_text(self.log_text, f"{current}\n{json.dumps(value, sort_keys=True)}")

    def _record_status(self, message: str) -> None:
        self.status_var.set(message)


def main(argv: list[str] | None = None) -> int:
    import argparse

    parser = argparse.ArgumentParser(description="Open the Psychopatz Radio OS simulator")
    parser.add_argument("--device", default="walkie_5")
    parser.add_argument("--variant", choices=("clean", "worn", "pristine", "damaged"), default="pristine")
    parser.add_argument("--project", type=Path, default=None, help="load a modular project JSON")
    parser.add_argument("--mode", choices=("auto", "modular"), default="auto", help="load the canonical authored pilot project")
    args = parser.parse_args(argv)
    app = RadioSimulatorApp(device_id=args.device, variant=args.variant, project_path=args.project, mode=args.mode)
    app.mainloop()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
