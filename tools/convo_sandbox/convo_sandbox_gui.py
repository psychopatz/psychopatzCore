#!/usr/bin/env python3
"""convo_sandbox_gui — Lean Tkinter GUI for Save-as-Fixture NPC Conversation Sandbox.

Reuses save_loader.py and SandboxClient directly. Strictly read-only against
all Project Zomboid save files and ModStorage shards; edits live only in RAM.
"""
from __future__ import annotations

import os
from pathlib import Path
import shlex
import sys
import threading
import tkinter as tk
from tkinter import messagebox, ttk
from typing import Any, Optional

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from convo_sandbox import SandboxClient  # noqa: E402
from save_loader import SaveInfo, list_saves, load_save_snapshot  # noqa: E402

# Palette (modern muted dark slate)
BG = "#15181e"
PANEL = "#1d222b"
PANEL_ALT = "#242a35"
BORDER = "#303846"
TEXT = "#e6ebf2"
MUTED = "#94a0b2"
ACCENT = "#4f9cf9"
ACCENT_HOVER = "#68adff"
GREEN = "#4ade80"
AMBER = "#fbbf24"
RED = "#f87171"
PLAYER_BG = "#22344d"
NPC_BG = "#232a36"

MOODS = ("calm", "cheerful", "annoyed", "fed_up", "panicked", "tired", "stressed", "in_pain")
STANCES = ("neutral", "positive", "negative")
STYLES = ("neutral", "friendly", "withdrawn")
WEATHERS = ("clear", "rain", "storm", "fog")
QUICK_PROMPTS = (
    ("Hey", "hey there"),
    ("Name?", "who are you?"),
    ("Hometown?", "where are you from?"),
    ("Gossip?", "heard any rumors?"),
    ("Zombies!", "watch out, zombies!"),
    ("Trade", "want to trade supplies?"),
    ("Thanks", "thanks for the help"),
    ("Bye", "gotta go, bye"),
)


class ConvoSandboxGUI:
    def __init__(self, root: tk.Tk, initial_save: Optional[str] = None) -> None:
        self.root = root
        self.root.title("Convo Sandbox — Save-as-Fixture NPC Chat (READ-ONLY)")
        self.root.geometry("1260x780")
        self.root.minsize(980, 620)
        self.root.configure(bg=BG)

        self.saves: list[SaveInfo] = []
        self.snapshot: Optional[dict[str, Any]] = None
        self.client: Optional[SandboxClient] = None
        self.filtered_npcs: list[dict[str, Any]] = []
        self.active_npc_id: Optional[str] = None
        self.transcripts: dict[str, list[tuple[str, str, Optional[str], Optional[str]]]] = {}
        self.edit_log: dict[str, dict[str, str]] = {}
        self.last_utterance: dict[str, str] = {}
        self.show_trace_var = tk.BooleanVar(value=True)
        self.show_explain_var = tk.BooleanVar(value=False)
        self.save_var = tk.StringVar()
        self.search_var = tk.StringVar()
        self.status_var = tk.StringVar(value="Discovering saves...")
        self.header_var = tk.StringVar(value="No NPC selected")
        self.subheader_var = tk.StringVar(value="Select a save to begin")
        self.player_summary_var = tk.StringVar(value="Player: -")
        self.ram_note_var = tk.StringVar(value="RAM only — save file untouched")

        # Editable state vars
        self.mood_var = tk.StringVar(value="calm")
        self.stance_var = tk.StringVar(value="neutral")
        self.style_var = tk.StringVar(value="neutral")
        self.injured_var = tk.BooleanVar(value=False)
        self.approval_var = tk.IntVar(value=0)
        self.respect_var = tk.IntVar(value=0)
        self.familiarity_var = tk.IntVar(value=0)
        self.traits_var = tk.StringVar(value="")
        self.power_var = tk.BooleanVar(value=True)
        self.water_var = tk.BooleanVar(value=True)
        self.night_var = tk.BooleanVar(value=False)
        self.weather_var = tk.StringVar(value="clear")
        self.p_hunger_var = tk.DoubleVar(value=0.0)
        self.p_thirst_var = tk.DoubleVar(value=0.0)

        self._setup_styles()
        self._build_layout()
        self.root.protocol("WM_DELETE_WINDOW", self._on_close)

        self._refresh_saves(initial_save)

    def _setup_styles(self) -> None:
        style = ttk.Style()
        try:
            style.theme_use("clam")
        except tk.TclError:
            pass
        style.configure(".", background=PANEL, foreground=TEXT, fieldbackground=PANEL_ALT, bordercolor=BORDER)
        style.configure("TFrame", background=PANEL)
        style.configure("Root.TFrame", background=BG)
        style.configure("TLabel", background=PANEL, foreground=TEXT, font=("Sans", 9))
        style.configure("Muted.TLabel", background=PANEL, foreground=MUTED, font=("Sans", 9))
        style.configure("Header.TLabel", background=PANEL, foreground=TEXT, font=("Sans", 11, "bold"))
        style.configure("Badge.TLabel", background="#163524", foreground=GREEN, font=("Sans", 8, "bold"), padding=(6, 2))
        style.configure("TButton", background=PANEL_ALT, foreground=TEXT, borderwidth=1, padding=(8, 4), font=("Sans", 9))
        style.map("TButton", background=[("active", BORDER)])
        style.configure("Accent.TButton", background=ACCENT, foreground="#0b1220", borderwidth=0, padding=(10, 5), font=("Sans", 9, "bold"))
        style.map("Accent.TButton", background=[("active", ACCENT_HOVER)])
        style.configure("Chip.TButton", background=PANEL_ALT, foreground=MUTED, borderwidth=1, padding=(6, 2), font=("Sans", 8))
        style.map("Chip.TButton", foreground=[("active", TEXT)], background=[("active", BORDER)])
        style.configure("TCheckbutton", background=PANEL, foreground=TEXT, font=("Sans", 9))
        style.map("TCheckbutton", background=[("active", PANEL)])
        style.configure("TCombobox", fieldbackground=PANEL_ALT, background=PANEL_ALT, foreground=TEXT, arrowcolor=TEXT)
        style.configure("TEntry", fieldbackground=PANEL_ALT, foreground=TEXT, insertcolor=TEXT)
        style.configure("TLabelframe", background=PANEL, foreground=MUTED, bordercolor=BORDER)
        style.configure("TLabelframe.Label", background=PANEL, foreground=MUTED, font=("Sans", 8, "bold"))
        style.configure("Horizontal.TScale", background=PANEL, troughcolor=PANEL_ALT)
        style.configure("Vertical.TScrollbar", background=PANEL_ALT, troughcolor=BG, bordercolor=BG)

    def _build_layout(self) -> None:
        # Top Toolbar
        bar = tk.Frame(self.root, bg=PANEL, highlightbackground=BORDER, highlightthickness=1)
        bar.pack(fill="x", side="top", padx=8, pady=(8, 4))

        tk.Label(bar, text="SAVE:", bg=PANEL, fg=MUTED, font=("Sans", 8, "bold")).pack(side="left", padx=(10, 4), pady=8)
        self.save_combo = ttk.Combobox(bar, textvariable=self.save_var, state="readonly", width=28)
        self.save_combo.pack(side="left", padx=(0, 6), pady=6)
        self.save_combo.bind("<<ComboboxSelected>>", lambda _e: self._load_selected_save())

        ttk.Button(bar, text="Load", command=self._load_selected_save).pack(side="left", padx=2, pady=6)
        ttk.Button(bar, text="Refresh", command=lambda: self._refresh_saves()).pack(side="left", padx=2, pady=6)

        ttk.Label(bar, text="READ-ONLY", style="Badge.TLabel").pack(side="left", padx=(10, 6))
        ttk.Label(bar, textvariable=self.status_var, style="Muted.TLabel").pack(side="left", padx=4)

        ttk.Button(bar, text="Reset Sandbox", command=self._reset_sandbox).pack(side="right", padx=(4, 10), pady=6)
        ttk.Button(bar, text="Reload Lua", command=self._reload_lua).pack(side="right", padx=2, pady=6)
        ttk.Button(bar, text="Copy Repro", command=self._copy_repro).pack(side="right", padx=2, pady=6)
        ttk.Checkbutton(
            bar, text="Explain", variable=self.show_explain_var, command=self._render_transcript
        ).pack(side="right", padx=4)
        ttk.Checkbutton(
            bar, text="Trace", variable=self.show_trace_var, command=self._render_transcript
        ).pack(side="right", padx=4)

        # Main 3-Pane Body
        body = tk.PanedWindow(
            self.root, orient="horizontal", bg=BG, sashwidth=6, sashrelief="flat", bd=0
        )
        body.pack(fill="both", expand=True, padx=8, pady=(2, 8))

        # Left Pane: NPC Roster
        left = tk.Frame(body, bg=PANEL, highlightbackground=BORDER, highlightthickness=1)
        tk.Label(left, text="NPC ROSTER", bg=PANEL, fg=MUTED, font=("Sans", 8, "bold")).pack(anchor="w", padx=10, pady=(8, 4))
        search_entry = ttk.Entry(left, textvariable=self.search_var)
        search_entry.pack(fill="x", padx=8, pady=(0, 6))
        self.search_var.trace_add("write", lambda *_: self._apply_npc_filter())

        list_wrap = tk.Frame(left, bg=PANEL)
        list_wrap.pack(fill="both", expand=True, padx=8, pady=(0, 8))
        self.npc_list = tk.Listbox(
            list_wrap,
            bg=PANEL_ALT,
            fg=TEXT,
            selectbackground=ACCENT,
            selectforeground="#0b1220",
            activestyle="none",
            borderwidth=0,
            highlightthickness=0,
            font=("Monospace", 9),
        )
        lsb = ttk.Scrollbar(list_wrap, orient="vertical", command=self.npc_list.yview)
        self.npc_list.configure(yscrollcommand=lsb.set)
        self.npc_list.pack(side="left", fill="both", expand=True)
        lsb.pack(side="right", fill="y")
        self.npc_list.bind("<<ListboxSelect>>", self._on_npc_select)
        body.add(left, minsize=250, width=290)

        # Center Pane: Chat
        center = tk.Frame(body, bg=PANEL, highlightbackground=BORDER, highlightthickness=1)
        hdr = tk.Frame(center, bg=PANEL_ALT, highlightbackground=BORDER, highlightthickness=1)
        hdr.pack(fill="x", side="top")
        tk.Label(hdr, textvariable=self.header_var, bg=PANEL_ALT, fg=TEXT, font=("Sans", 11, "bold")).pack(anchor="w", padx=12, pady=(8, 0))
        tk.Label(hdr, textvariable=self.subheader_var, bg=PANEL_ALT, fg=MUTED, font=("Sans", 8)).pack(anchor="w", padx=12, pady=(0, 8))

        chat_wrap = tk.Frame(center, bg=BG)
        chat_wrap.pack(fill="both", expand=True, padx=8, pady=8)
        self.chat_text = tk.Text(
            chat_wrap,
            bg=BG,
            fg=TEXT,
            wrap="word",
            borderwidth=0,
            highlightthickness=0,
            padx=10,
            pady=8,
            font=("Sans", 10),
            state="disabled",
        )
        csb = ttk.Scrollbar(chat_wrap, orient="vertical", command=self.chat_text.yview)
        self.chat_text.configure(yscrollcommand=csb.set)
        self.chat_text.pack(side="left", fill="both", expand=True)
        csb.pack(side="right", fill="y")

        self.chat_text.tag_configure("player_lbl", foreground=ACCENT, font=("Sans", 9, "bold"), spacing1=8)
        self.chat_text.tag_configure("player_msg", foreground=TEXT, background=PLAYER_BG, lmargin1=8, lmargin2=8, rmargin=40, spacing3=4)
        self.chat_text.tag_configure("npc_lbl", foreground=GREEN, font=("Sans", 9, "bold"), spacing1=8)
        self.chat_text.tag_configure("npc_msg", foreground=TEXT, background=NPC_BG, lmargin1=8, lmargin2=8, rmargin=40, spacing3=2)
        self.chat_text.tag_configure("trace", foreground=MUTED, font=("Monospace", 8), lmargin1=12, lmargin2=12, spacing3=2)
        self.chat_text.tag_configure("explain", foreground="#7dd3fc", font=("Monospace", 8), lmargin1=16, lmargin2=16, spacing3=4)
        self.chat_text.tag_configure("sys", foreground=AMBER, font=("Sans", 9, "italic"), spacing1=6, spacing3=4)

        # Quick-prompt chips
        chips = tk.Frame(center, bg=PANEL)
        chips.pack(fill="x", padx=8, pady=(0, 4))
        for label, prompt in QUICK_PROMPTS:
            ttk.Button(
                chips, text=label, style="Chip.TButton",
                command=lambda p=prompt: self._send_message(p)
            ).pack(side="left", padx=2)

        # Input row
        inp = tk.Frame(center, bg=PANEL)
        inp.pack(fill="x", padx=8, pady=(2, 8))
        self.msg_entry = ttk.Entry(inp, font=("Sans", 10))
        self.msg_entry.pack(side="left", fill="x", expand=True, padx=(0, 6), ipady=4)
        self.msg_entry.bind("<Return>", lambda _e: self._send_from_entry())
        ttk.Button(inp, text="Send", style="Accent.TButton", command=self._send_from_entry).pack(side="right")
        body.add(center, minsize=420, width=620)

        # Right Pane: State Inspector / Editor (RAM only)
        right = tk.Frame(body, bg=PANEL, highlightbackground=BORDER, highlightthickness=1)
        rcanvas = tk.Canvas(right, bg=PANEL, highlightthickness=0, bd=0)
        rsb = ttk.Scrollbar(right, orient="vertical", command=rcanvas.yview)
        rinner = tk.Frame(rcanvas, bg=PANEL)
        rinner.bind("<Configure>", lambda _e: rcanvas.configure(scrollregion=rcanvas.bbox("all")))
        rcanvas.create_window((0, 0), window=rinner, anchor="nw", width=295)
        rcanvas.configure(yscrollcommand=rsb.set)
        rcanvas.pack(side="left", fill="both", expand=True, padx=4, pady=4)
        rsb.pack(side="right", fill="y")

        tk.Label(rinner, text="SANDBOX STATE (RAM ONLY)", bg=PANEL, fg=MUTED, font=("Sans", 8, "bold")).pack(anchor="w", padx=6, pady=(6, 4))

        # NPC frame
        nf = ttk.LabelFrame(rinner, text="Active NPC", padding=8)
        nf.pack(fill="x", padx=6, pady=4)
        self._combo_row(nf, "Mood", self.mood_var, MOODS, "npc.mood")
        self._combo_row(nf, "Stance", self.stance_var, STANCES, "npc.stance")
        self._combo_row(nf, "Style", self.style_var, STYLES, "npc.socialStyle")
        ttk.Checkbutton(
            nf, text="Injured", variable=self.injured_var,
            command=lambda: self._apply_set("npc.injured", self.injured_var.get())
        ).pack(anchor="w", pady=(4, 2))
        self._scale_row(nf, "Approval", self.approval_var, -100, 100, "bond.approval")
        self._scale_row(nf, "Respect", self.respect_var, -100, 100, "bond.respect")
        self._scale_row(nf, "Familiarity", self.familiarity_var, 0, 100, "bond.familiarity")

        tk.Label(nf, text="Traits (comma-separated):", bg=PANEL, fg=MUTED, font=("Sans", 8)).pack(anchor="w", pady=(6, 2))
        trow = tk.Frame(nf, bg=PANEL)
        trow.pack(fill="x")
        ttk.Entry(trow, textvariable=self.traits_var).pack(side="left", fill="x", expand=True, padx=(0, 4))
        ttk.Button(trow, text="Set", command=self._apply_traits).pack(side="right")

        # World frame
        wf = ttk.LabelFrame(rinner, text="World", padding=8)
        wf.pack(fill="x", padx=6, pady=4)
        ttk.Checkbutton(wf, text="Hydro Power On", variable=self.power_var, command=lambda: self._apply_set("world.power", self.power_var.get())).pack(anchor="w")
        ttk.Checkbutton(wf, text="Water On", variable=self.water_var, command=lambda: self._apply_set("world.water", self.water_var.get())).pack(anchor="w")
        ttk.Checkbutton(wf, text="Night / Dusk", variable=self.night_var, command=lambda: self._apply_set("world.isNight", self.night_var.get())).pack(anchor="w")
        self._combo_row(wf, "Weather", self.weather_var, WEATHERS, "world.weather")

        # Player frame
        pf = ttk.LabelFrame(rinner, text="Player (from players.db)", padding=8)
        pf.pack(fill="x", padx=6, pady=4)
        tk.Label(pf, textvariable=self.player_summary_var, bg=PANEL, fg=TEXT, font=("Sans", 8), justify="left", wraplength=255).pack(anchor="w", pady=(0, 4))
        self._float_scale_row(pf, "Hunger", self.p_hunger_var, "player.needs.hunger")
        self._float_scale_row(pf, "Thirst", self.p_thirst_var, "player.needs.thirst")

        tk.Label(rinner, textvariable=self.ram_note_var, bg=PANEL, fg=GREEN, font=("Sans", 8), wraplength=265, justify="left").pack(anchor="w", padx=8, pady=(8, 4))
        body.add(right, minsize=290, width=320)

    def _combo_row(self, parent: tk.Widget, label: str, var: tk.StringVar, values: tuple[str, ...], path: str) -> None:
        row = tk.Frame(parent, bg=PANEL)
        row.pack(fill="x", pady=2)
        tk.Label(row, text=label, bg=PANEL, fg=MUTED, font=("Sans", 8), width=10, anchor="w").pack(side="left")
        cb = ttk.Combobox(row, textvariable=var, values=values, state="readonly", width=15)
        cb.pack(side="right", fill="x", expand=True)
        cb.bind("<<ComboboxSelected>>", lambda _e: self._apply_set(path, var.get()))

    def _scale_row(self, parent: tk.Widget, label: str, var: tk.IntVar, lo: int, hi: int, path: str) -> None:
        hdr = tk.Frame(parent, bg=PANEL)
        hdr.pack(fill="x", pady=(4, 0))
        tk.Label(hdr, text=label, bg=PANEL, fg=MUTED, font=("Sans", 8)).pack(side="left")
        val_lbl = tk.Label(hdr, text=str(var.get()), bg=PANEL, fg=TEXT, font=("Monospace", 8))
        val_lbl.pack(side="right")

        def on_move(v: str) -> None:
            iv = int(round(float(v)))
            var.set(iv)
            val_lbl.configure(text=str(iv))

        sc = ttk.Scale(parent, from_=lo, to=hi, orient="horizontal", variable=var, command=on_move)
        sc.pack(fill="x")
        sc.bind("<ButtonRelease-1>", lambda _e: self._apply_set(path, var.get()))
        var.trace_add("write", lambda *_: val_lbl.configure(text=str(var.get())))

    def _float_scale_row(self, parent: tk.Widget, label: str, var: tk.DoubleVar, path: str) -> None:
        hdr = tk.Frame(parent, bg=PANEL)
        hdr.pack(fill="x", pady=(4, 0))
        tk.Label(hdr, text=label, bg=PANEL, fg=MUTED, font=("Sans", 8)).pack(side="left")
        val_lbl = tk.Label(hdr, text=f"{var.get():.2f}", bg=PANEL, fg=TEXT, font=("Monospace", 8))
        val_lbl.pack(side="right")

        def on_move(v: str) -> None:
            fv = round(float(v), 2)
            var.set(fv)
            val_lbl.configure(text=f"{fv:.2f}")

        sc = ttk.Scale(parent, from_=0.0, to=1.0, orient="horizontal", variable=var, command=on_move)
        sc.pack(fill="x")
        sc.bind("<ButtonRelease-1>", lambda _e: self._apply_set(path, round(var.get(), 2)))

    def _refresh_saves(self, preferred: Optional[str] = None) -> None:
        try:
            self.saves = list_saves()
        except Exception as exc:
            self.status_var.set(f"Error listing saves: {exc}")
            return
        labels = [f"{s.save_name} ({s.shard_count} shards)" for s in self.saves]
        self.save_combo["values"] = labels
        if not self.saves:
            self.status_var.set("No ModStorage saves found")
            return
        pick = 0
        if preferred:
            for i, s in enumerate(self.saves):
                if preferred in (s.save_name, s.world_uuid, s.save_dir or ""):
                    pick = i
                    break
        self.save_combo.current(pick)
        self._load_selected_save()

    def _load_selected_save(self) -> None:
        idx = self.save_combo.current()
        if idx < 0 or idx >= len(self.saves):
            return
        save = self.saves[idx]
        self.status_var.set(f"Loading {save.save_name}...")
        self.root.update_idletasks()

        def worker() -> None:
            try:
                snap = load_save_snapshot(save.world_uuid)
                client = SandboxClient(snap)
                self.root.after(0, lambda: self._on_save_loaded(snap, client))
            except Exception as exc:
                self.root.after(0, lambda e=exc: self._on_load_error(e))

        threading.Thread(target=worker, daemon=True).start()

    def _on_load_error(self, exc: Exception) -> None:
        self.status_var.set(f"Load failed: {exc}")
        messagebox.showerror("Convo Sandbox", f"Failed to load save:\n{exc}")

    def _on_save_loaded(self, snap: dict[str, Any], client: SandboxClient) -> None:
        if self.client:
            self.client.close()
        self.snapshot = snap
        self.client = client
        self.transcripts = {}
        self.edit_log = {}
        self.last_utterance = {}
        self.active_npc_id = None
        ld = client.loaded
        self.status_var.set(
            f"{snap['meta']['npcCount']} NPCs | {ld.get('packs', 0)} packs | "
            f"{ld.get('pools', 0)} pools | {ld.get('stories', 0)} stories | "
            f"{len(ld.get('loadErrors') or [])} errs"
        )
        p = snap.get("player") or {}
        self.player_summary_var.set(
            f"Name: {p.get('displayName', 'Survivor')}\n"
            f"Source: {p.get('source', 'default')} | Items: {p.get('inventoryCount', 0)}"
        )
        self._apply_npc_filter()
        if self.filtered_npcs:
            self.npc_list.selection_set(0)
            self._select_npc(self.filtered_npcs[0]["id"])
        self.ram_note_var.set(f"Loaded {snap['meta']['saveName']} (read-only)")

    def _apply_npc_filter(self) -> None:
        self.npc_list.delete(0, "end")
        if not self.snapshot:
            self.filtered_npcs = []
            return
        needle = self.search_var.get().strip().lower()
        npcs = sorted(
            (self.snapshot.get("npcs") or {}).values(),
            key=lambda r: (str(r.get("name") or ""), str(r.get("id") or "")),
        )
        self.filtered_npcs = [
            n for n in npcs
            if not needle
            or needle in str(n.get("name") or "").lower()
            or needle in str(n.get("id") or "").lower()
            or needle in str(n.get("archetypeID") or "").lower()
            or needle in str(n.get("role") or "").lower()
        ]
        for n in self.filtered_npcs:
            name = str(n.get("name") or n["id"])[:20]
            arch = str(n.get("archetypeID") or "gen")[:9]
            self.npc_list.insert("end", f"{name:20s} {arch}")

    def _on_npc_select(self, _event: Any) -> None:
        sel = self.npc_list.curselection()
        if not sel:
            return
        idx = sel[0]
        if 0 <= idx < len(self.filtered_npcs):
            self._select_npc(self.filtered_npcs[idx]["id"])

    def _select_npc(self, npc_id: str) -> None:
        self.active_npc_id = npc_id
        self._sync_inspector()
        self._render_transcript()

    def _sync_inspector(self) -> None:
        if not self.client or not self.active_npc_id:
            return
        try:
            st = self.client.send({"cmd": "STATE", "npcId": self.active_npc_id})
        except RuntimeError as exc:
            self.ram_note_var.set(f"error: {exc}")
            return
        npc = st.get("npc") or {}
        world = st.get("world") or {}
        bond = npc.get("bond") or {}
        self.header_var.set(f"{npc.get('name', self.active_npc_id)}  ({npc.get('id', '')})")
        self.subheader_var.set(
            f"{npc.get('archetypeID', 'general')} · {npc.get('role', 'survivor')} · "
            f"hometown: {npc.get('hometown', '?')} · faction: {npc.get('factionID') or 'none'} · "
            f"stance: {npc.get('stance', 'neutral')}"
        )
        self.mood_var.set(str(npc.get("mood") or "calm"))
        self.stance_var.set(str(npc.get("stance") or "neutral"))
        self.style_var.set(str(npc.get("socialStyle") or "neutral"))
        self.injured_var.set(bool(npc.get("injured")))
        self.approval_var.set(int(round(float(bond.get("approval") or 0))))
        self.respect_var.set(int(round(float(bond.get("respect") or 0))))
        self.familiarity_var.set(int(round(float(bond.get("familiarity") or 0))))
        traits = npc.get("traits") or []
        self.traits_var.set(", ".join(str(t) for t in traits) if isinstance(traits, list) else "")
        self.power_var.set(bool(world.get("power", True)))
        self.water_var.set(bool(world.get("water", True)))
        self.night_var.set(bool(world.get("isNight", False)))
        self.weather_var.set(str(world.get("weather") or "clear"))

    def _apply_set(self, path: str, value: Any) -> None:
        if not self.client or not self.active_npc_id:
            return
        val_str = "true" if value is True else "false" if value is False else str(value)
        try:
            self.client.send({"cmd": "SET", "npcId": self.active_npc_id, "path": path, "value": val_str})
            if path not in ("npc.traits+", "npc.traits-"):
                self.edit_log.setdefault(self.active_npc_id, {})[path] = val_str
            self.ram_note_var.set(f"RAM edit: {path} = {val_str} (save untouched)")
            self._sync_inspector()
        except RuntimeError as exc:
            self.ram_note_var.set(f"error: {exc}")

    def _apply_traits(self) -> None:
        if not self.client or not self.active_npc_id:
            return
        try:
            st = self.client.send({"cmd": "STATE", "npcId": self.active_npc_id})
            old_traits = list((st.get("npc") or {}).get("traits") or [])
            new_traits = [t.strip() for t in self.traits_var.get().split(",") if t.strip()]
            for t in old_traits:
                if t not in new_traits:
                    self.client.send({"cmd": "SET", "npcId": self.active_npc_id, "path": "npc.traits-", "value": t})
            for t in new_traits:
                if t not in old_traits:
                    self.client.send({"cmd": "SET", "npcId": self.active_npc_id, "path": "npc.traits+", "value": t})
            self.ram_note_var.set(f"RAM traits: {', '.join(new_traits) or '(none)'}")
        except RuntimeError as exc:
            self.ram_note_var.set(f"error: {exc}")

    def _reset_sandbox(self) -> None:
        if not self.client:
            return
        self.client.send({"cmd": "RESET"})
        self.transcripts = {}
        self.edit_log = {}
        self.last_utterance = {}
        self._sync_inspector()
        self._render_transcript()
        self.ram_note_var.set("Sandbox reverted to original save snapshot.")

    def _reload_lua(self) -> None:
        if not self.client:
            return
        try:
            res = self.client.send({"cmd": "RELOAD"})
            ld = res.get("loaded") or {}
            self.client.loaded = ld
            err_count = len(ld.get("loadErrors") or [])
            if self.snapshot:
                self.status_var.set(
                    f"{self.snapshot['meta']['npcCount']} NPCs | {ld.get('packs', 0)} packs | "
                    f"{ld.get('pools', 0)} pools | {ld.get('stories', 0)} stories | {err_count} errs"
                )
            self._append_transcript(
                "sys",
                f"Hot-reloaded {ld.get('packs', 0)} packs / {ld.get('pools', 0)} pools / {ld.get('stories', 0)} stories ({err_count} errs).",
                None,
            )
            self.ram_note_var.set("Lua packs reloaded (save & RAM edits preserved)")
        except RuntimeError as exc:
            self.ram_note_var.set(f"reload error: {exc}")

    def build_repro_command(self) -> str:
        if not self.snapshot or not self.active_npc_id:
            return ""
        parts = [
            "./tools/convo_sandbox/run.sh",
            "--save", str(self.snapshot["meta"].get("saveName") or ""),
            "--npc", self.active_npc_id,
        ]
        for path, val in sorted((self.edit_log.get(self.active_npc_id) or {}).items()):
            parts.extend(["--set", f"{path}={val}"])
        last_say = self.last_utterance.get(self.active_npc_id)
        if last_say:
            parts.extend(["--say", last_say])
        parts.extend(["--explain", "--json"])
        return " ".join(shlex.quote(p) for p in parts)

    def _copy_repro(self) -> None:
        cmd = self.build_repro_command()
        if not cmd:
            self.ram_note_var.set("Nothing to copy yet — select a save & NPC first.")
            return
        try:
            self.root.clipboard_clear()
            self.root.clipboard_append(cmd)
            self.ram_note_var.set("Copied repro command to clipboard.")
        except tk.TclError:
            self.ram_note_var.set(cmd)

    def _send_from_entry(self) -> None:
        text = self.msg_entry.get().strip()
        if not text:
            return
        self.msg_entry.delete(0, "end")
        self._send_message(text)

    def _send_message(self, text: str) -> None:
        if not self.client or not self.active_npc_id:
            return
        self.last_utterance[self.active_npc_id] = text
        try:
            res = self.client.send({"cmd": "SAY", "npcId": self.active_npc_id, "text": text, "explain": True})
        except RuntimeError as exc:
            self._append_transcript("sys", f"error: {exc}", None)
            return
        r = res["result"]
        tr = r.get("trace") or {}
        trace_line = (
            f"pool={tr.get('chosenPool')}  var={tr.get('variant')}  "
            f"intent={tr.get('intent')}  stance={tr.get('stance')}  "
            f"mood={tr.get('mood')}  approval={tr.get('approval')}  src={tr.get('source')}"
        )
        explain_lines = []
        ex = r.get("explain")
        if isinstance(ex, dict):
            for sp in ex.get("skippedPools") or []:
                explain_lines.append(f"skip pool={sp.get('pool')} ({sp.get('reason')})")
            matched = [f"{m.get('id')}(s={m.get('autoScore')})" for m in (ex.get("matched") or [])]
            if matched:
                explain_lines.append(f"match: {', '.join(matched)}")
            for rej in ex.get("rejected") or []:
                explain_lines.append(f"rej {rej.get('id')} ({rej.get('reason')})")
        explain_text = "\n".join(explain_lines) if explain_lines else None
        self._append_transcript("player", text, None)
        self._append_transcript("npc", r["reply"], trace_line, npc_name=r["npcName"], explain=explain_text)

    def _append_transcript(
        self,
        kind: str,
        text: str,
        trace: Optional[str],
        npc_name: str = "NPC",
        explain: Optional[str] = None,
    ) -> None:
        if not self.active_npc_id:
            return
        hist = self.transcripts.setdefault(self.active_npc_id, [])
        hist.append((kind if kind != "npc" else f"npc:{npc_name}", text, trace, explain))
        self._render_transcript()

    def _render_transcript(self) -> None:
        self.chat_text.configure(state="normal")
        self.chat_text.delete("1.0", "end")
        hist = self.transcripts.get(self.active_npc_id or "", [])
        if not hist:
            self.chat_text.insert("end", "Send a message or click a quick-prompt chip below.\n", "sys")
        show_trace = self.show_trace_var.get()
        show_explain = self.show_explain_var.get()
        for kind, text, trace, explain in hist:
            if kind == "player":
                self.chat_text.insert("end", "You\n", "player_lbl")
                self.chat_text.insert("end", f"{text}\n", "player_msg")
            elif kind.startswith("npc:"):
                name = kind[4:]
                self.chat_text.insert("end", f"{name}\n", "npc_lbl")
                self.chat_text.insert("end", f"{text}\n", "npc_msg")
                if show_trace and trace:
                    self.chat_text.insert("end", f"↳ {trace}\n", "trace")
                if show_explain and explain:
                    for eline in explain.splitlines():
                        self.chat_text.insert("end", f"  · {eline}\n", "explain")
            else:
                self.chat_text.insert("end", f"{text}\n", "sys")
        self.chat_text.see("end")
        self.chat_text.configure(state="disabled")

    def _on_close(self) -> None:
        if self.client:
            self.client.close()
        self.root.destroy()


def main(initial_save: Optional[str] = None) -> int:
    root = tk.Tk()
    ConvoSandboxGUI(root, initial_save=initial_save)
    root.mainloop()
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1] if len(sys.argv) > 1 else None))
