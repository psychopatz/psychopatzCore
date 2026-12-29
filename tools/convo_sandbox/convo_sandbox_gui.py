#!/usr/bin/env python3
"""convo_sandbox_gui — Lean Tkinter GUI for Save-as-Fixture NPC Conversation Sandbox.

Reuses save_loader.py and SandboxClient directly. Strictly read-only against
all Project Zomboid save files and ModStorage shards; edits live only in RAM.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import queue
import shlex
import sys
import threading
import tkinter as tk
from tkinter import filedialog, messagebox, ttk
from typing import Any, Optional

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from convo_sandbox import SandboxClient  # noqa: E402
from save_loader import SaveInfo, list_saves, load_save_snapshot  # noqa: E402

# Palette (high-contrast dark slate — WCAG AA+ readable across all clam widgets)
BG = "#12161d"
PANEL = "#1a1f29"
PANEL_ALT = "#242b38"
INPUT_BG = "#202734"
HOVER = "#313b4d"
BORDER = "#364154"
TEXT = "#eef2f8"
MUTED = "#a3b1c6"
ACCENT = "#58a6ff"
ACCENT_HOVER = "#79b8ff"
GREEN = "#4ade80"
AMBER = "#fbbf24"
RED = "#f87171"
PURPLE = "#c084fc"
TEAL = "#2dd4bf"
PLAYER_BG = "#1f3452"
NPC_BG = "#222938"

ROLES = ("settler", "trader", "looter", "bandit", "guard", "companion", "colonist", "refugee", "survivor")
MOODS = ("calm", "cheerful", "annoyed", "fed_up", "panicked", "tired", "stressed", "in_pain")
STANCES = ("neutral", "positive", "negative")
STYLES = ("neutral", "friendly", "withdrawn")
BONDS = ("none", "mother", "father", "spouse", "lover", "sibling", "friend", "estranged", "member")
WEATHERS = ("clear", "rain", "storm", "fog")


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
        self.last_event: dict[str, dict[str, Any]] = {}
        self.catalog: dict[str, Any] = {}
        self.show_trace_var = tk.BooleanVar(value=True)
        self.show_explain_var = tk.BooleanVar(value=False)
        self.save_var = tk.StringVar()
        self.search_var = tk.StringVar()
        self.status_var = tk.StringVar(value="Discovering saves...")
        self.header_var = tk.StringVar(value="No NPC selected")
        self.subheader_var = tk.StringVar(value="Select a save to begin")
        self.affect_strip_var = tk.StringVar(value="PAD: V=+0.0 A=18.0 D=+0.0 | calm (mild) | gist: none | voc: -")
        self.route_badge_var = tk.StringVar(value="READY")
        self.live_choices: list[dict[str, Any]] = []
        self.opened_npcs: set[str] = set()
        self.player_summary_var = tk.StringVar(value="Player: -")
        self.ram_note_var = tk.StringVar(value="RAM only — save file untouched")

        # Editable state vars
        self.npc_role_var = tk.StringVar(value="settler")
        self.mood_var = tk.StringVar(value="calm")
        self.feeling_var = tk.StringVar(value="calm (mild)")
        self.stance_var = tk.StringVar(value="neutral")
        self.style_var = tk.StringVar(value="neutral")
        self.injured_var = tk.BooleanVar(value=False)
        self.approval_var = tk.IntVar(value=0)
        self.respect_var = tk.IntVar(value=0)
        self.familiarity_var = tk.IntVar(value=0)
        self.traits_var = tk.StringVar(value="")
        self.activity_var = tk.StringVar(value="")
        self.combat_style_var = tk.StringVar(value="")
        self.weapon_var = tk.StringVar(value="")
        self.wound_var = tk.StringVar(value="")
        self.bond_kind_var = tk.StringVar(value="none")
        self._last_choices_wrap_w = 0
        self.power_var = tk.BooleanVar(value=True)
        self.water_var = tk.BooleanVar(value=True)
        self.night_var = tk.BooleanVar(value=False)
        self.rain_var = tk.BooleanVar(value=False)
        self.fog_var = tk.BooleanVar(value=False)
        self.snow_var = tk.BooleanVar(value=False)
        self.wind_var = tk.BooleanVar(value=False)
        self.hot_var = tk.BooleanVar(value=False)
        self.cold_var = tk.BooleanVar(value=False)
        self.in_settlement_var = tk.BooleanVar(value=False)
        self.bonded_kin_var = tk.BooleanVar(value=False)
        self.weather_var = tk.StringVar(value="clear")
        self.horde_var = tk.StringVar(value="none")
        self.tod_var = tk.DoubleVar(value=12.0)
        self.day_var = tk.IntVar(value=2)
        self.zombies_var = tk.IntVar(value=0)
        self.group_size_var = tk.IntVar(value=1)
        self.p_hunger_var = tk.DoubleVar(value=0.0)
        self.p_thirst_var = tk.DoubleVar(value=0.0)
        self.p_fatigue_var = tk.DoubleVar(value=0.0)
        self.emote_var = tk.StringVar(value="clap")
        self.broadcast_preset_var = tk.StringVar(value="Triple-N: Louisville perimeter collapsed")
        self.broadcast_channel_var = tk.StringVar(value="Triple-N")
        self.broadcast_line_var = tk.StringVar(value="Reports indicate the military perimeter near Louisville has collapsed.")
        self.pool_filter_var = tk.StringVar(value="")
        self.pool_var = tk.StringVar(value="")
        self.role_var = tk.StringVar(value="")
        self.strict_pool_var = tk.BooleanVar(value=False)
        self.field_search_var = tk.StringVar(value="")
        self.field_active_pool_var = tk.BooleanVar(value=False)
        self.field_modified_var = tk.BooleanVar(value=False)
        self.tok_search_var = tk.StringVar(value="")
        self.tok_active_pool_var = tk.BooleanVar(value=False)
        self.ctx_overrides: dict[str, Any] = {}
        self.tok_overrides: dict[str, str] = {}
        self.effective_ctx: dict[str, Any] = {}
        self.effective_tok: dict[str, str] = {}
        self.active_pool_id: Optional[str] = None
        self._fields_dirty = True
        self._tokens_dirty = True
        self._ac_items: list[dict[str, Any]] = []
        self._ac_after_id: Optional[str] = None
        self.ac_status_var = tk.StringVar(value="")
        self.auto_reload_var = tk.BooleanVar(value=False)
        self._watch_mtimes: dict[str, float] = {}
        self.story_var = tk.StringVar(value="")
        self.stories_list: list[dict[str, Any]] = []
        self.story_state_var = tk.StringVar(value="Pick a story and click Open.")
        self.p_thirst_var = tk.DoubleVar(value=0.0)

        self._setup_styles()
        self._build_layout()
        self.root.protocol("WM_DELETE_WINDOW", self._on_close)
        self._load_queue: queue.Queue[tuple[str, Any]] = queue.Queue()

        self._refresh_saves(initial_save)

    def _setup_styles(self) -> None:
        style = ttk.Style()
        try:
            style.theme_use("clam")
        except tk.TclError:
            pass
        # Fix Combobox popdown listbox dark theme (Tk option database).
        self.root.option_add("*TCombobox*Listbox.background", PANEL_ALT)
        self.root.option_add("*TCombobox*Listbox.foreground", TEXT)
        self.root.option_add("*TCombobox*Listbox.selectBackground", ACCENT)
        self.root.option_add("*TCombobox*Listbox.selectForeground", "#0b1220")
        self.root.option_add("*TCombobox*Listbox.font", ("Sans", 9))

        style.configure(
            ".",
            background=PANEL,
            foreground=TEXT,
            fieldbackground=INPUT_BG,
            bordercolor=BORDER,
            darkcolor=BG,
            lightcolor=BORDER,
            troughcolor=BG,
        )
        style.configure("TFrame", background=PANEL)
        style.configure("Root.TFrame", background=BG)
        style.configure("TLabel", background=PANEL, foreground=TEXT, font=("Sans", 9))
        style.configure("Muted.TLabel", background=PANEL, foreground=MUTED, font=("Sans", 9))
        style.configure("Header.TLabel", background=PANEL, foreground=TEXT, font=("Sans", 11, "bold"))
        style.configure("Badge.TLabel", background="#163524", foreground=GREEN, font=("Sans", 8, "bold"), padding=(6, 2))
        style.configure("Route.TLabel", background="#1e3148", foreground=ACCENT, font=("Sans", 8, "bold"), padding=(6, 2))
        style.configure("RouteTrader.TLabel", background="#143634", foreground=TEAL, font=("Sans", 8, "bold"), padding=(6, 2))
        style.configure("RouteHostile.TLabel", background="#3d1c22", foreground=RED, font=("Sans", 8, "bold"), padding=(6, 2))
        style.configure("RouteClosed.TLabel", background="#332b18", foreground=AMBER, font=("Sans", 8, "bold"), padding=(6, 2))

        style.configure("TButton", background=PANEL_ALT, foreground=TEXT, bordercolor=BORDER, borderwidth=1, padding=(8, 4), font=("Sans", 9))
        style.map("TButton", background=[("active", HOVER), ("pressed", BORDER)], foreground=[("disabled", MUTED)])
        style.configure("Accent.TButton", background=ACCENT, foreground="#0b1220", borderwidth=0, padding=(10, 5), font=("Sans", 9, "bold"))
        style.map("Accent.TButton", background=[("active", ACCENT_HOVER), ("pressed", ACCENT)])

        style.configure("Chip.TButton", background=PANEL_ALT, foreground=TEXT, bordercolor=BORDER, borderwidth=1, padding=(7, 3), font=("Sans", 8))
        style.map("Chip.TButton", foreground=[("active", "#ffffff")], background=[("active", HOVER)])
        style.configure("Story.TButton", background="#2a2140", foreground="#e9d5ff", bordercolor="#5b3e96", borderwidth=1, padding=(7, 3), font=("Sans", 8))
        style.map("Story.TButton", background=[("active", "#3b2c5c")], foreground=[("active", "#ffffff")])
        style.configure("Trader.TButton", background="#163332", foreground="#99f6e4", bordercolor="#25635e", borderwidth=1, padding=(7, 3), font=("Sans", 8))
        style.map("Trader.TButton", background=[("active", "#1e4745")], foreground=[("active", "#ffffff")])
        style.configure("Warn.TButton", background="#3a2c14", foreground="#fde68a", bordercolor="#7c5b1e", borderwidth=1, padding=(7, 3), font=("Sans", 8, "bold"))
        style.map("Warn.TButton", background=[("active", "#4f3b1a")], foreground=[("active", "#ffffff")])
        style.configure("Danger.TButton", background="#3a1c22", foreground="#fecaca", bordercolor="#7f2d38", borderwidth=1, padding=(7, 3), font=("Sans", 8))
        style.map("Danger.TButton", background=[("active", "#52242d")], foreground=[("active", "#ffffff")])

        style.configure("TCheckbutton", background=PANEL, foreground=TEXT, indicatorcolor=INPUT_BG, indicatorrelief="flat", font=("Sans", 9))
        style.map(
            "TCheckbutton",
            background=[("active", PANEL)],
            foreground=[("active", "#ffffff")],
            indicatorcolor=[("selected", ACCENT), ("active", HOVER), ("!selected", INPUT_BG)],
        )
        style.configure(
            "TCombobox",
            fieldbackground=INPUT_BG,
            background=PANEL_ALT,
            foreground=TEXT,
            arrowcolor=TEXT,
            bordercolor=BORDER,
            selectbackground=INPUT_BG,
            selectforeground=TEXT,
            insertcolor=TEXT,
            padding=(4, 3),
        )
        style.map(
            "TCombobox",
            fieldbackground=[("readonly", INPUT_BG), ("disabled", BG), ("active", PANEL_ALT)],
            background=[("readonly", PANEL_ALT), ("active", HOVER), ("disabled", BG)],
            foreground=[("readonly", TEXT), ("disabled", MUTED), ("active", "#ffffff")],
            selectbackground=[("readonly", INPUT_BG), ("focus", INPUT_BG)],
            selectforeground=[("readonly", TEXT), ("focus", TEXT)],
            arrowcolor=[("readonly", TEXT), ("active", ACCENT), ("disabled", MUTED)],
        )
        style.configure("TEntry", fieldbackground=INPUT_BG, foreground=TEXT, insertcolor=TEXT, bordercolor=BORDER, padding=(4, 3))
        style.map("TEntry", fieldbackground=[("disabled", BG)], foreground=[("disabled", MUTED)])
        style.configure("TLabelframe", background=PANEL, foreground=MUTED, bordercolor=BORDER)
        style.configure("TLabelframe.Label", background=PANEL, foreground=ACCENT, font=("Sans", 8, "bold"))
        style.configure("Horizontal.TScale", background=PANEL, troughcolor=BG, bordercolor=BORDER)
        style.configure("Vertical.TScrollbar", background=PANEL_ALT, troughcolor=BG, bordercolor=BG, arrowcolor=MUTED)
        style.map("Vertical.TScrollbar", background=[("active", HOVER)])

    def _build_layout(self) -> None:
        # Top Toolbar (2 clean rows so controls never clip on narrower viewports)
        bar_wrap = tk.Frame(self.root, bg=PANEL, highlightbackground=BORDER, highlightthickness=1)
        bar_wrap.pack(fill="x", side="top", padx=8, pady=(8, 4))

        bar = tk.Frame(bar_wrap, bg=PANEL)
        bar.pack(fill="x", side="top", padx=4, pady=(4, 2))

        tk.Label(bar, text="SAVE:", bg=PANEL, fg=MUTED, font=("Sans", 8, "bold")).pack(side="left", padx=(6, 4), pady=2)
        self.save_combo = ttk.Combobox(bar, textvariable=self.save_var, state="readonly", width=30)
        self.save_combo.pack(side="left", padx=(0, 6), pady=2)
        self.save_combo.bind("<<ComboboxSelected>>", lambda _e: self._load_selected_save())

        ttk.Button(bar, text="Load", command=self._load_selected_save).pack(side="left", padx=2, pady=2)
        ttk.Button(bar, text="Refresh", command=lambda: self._refresh_saves()).pack(side="left", padx=2, pady=2)
        ttk.Label(bar, text="READ-ONLY", style="Badge.TLabel").pack(side="left", padx=(10, 6))
        ttk.Label(bar, textvariable=self.status_var, style="Muted.TLabel").pack(side="left", padx=4)

        bar2 = tk.Frame(bar_wrap, bg=PANEL_ALT)
        bar2.pack(fill="x", side="top", padx=0, pady=(2, 0))
        ttk.Checkbutton(
            bar2, text="Trace", variable=self.show_trace_var, command=self._render_transcript
        ).pack(side="left", padx=(10, 6), pady=4)
        ttk.Checkbutton(
            bar2, text="Explain", variable=self.show_explain_var, command=self._render_transcript
        ).pack(side="left", padx=6, pady=4)
        ttk.Checkbutton(
            bar2, text="Auto-Reload", variable=self.auto_reload_var, command=self._on_auto_reload_toggle
        ).pack(side="left", padx=6, pady=4)

        ttk.Button(bar2, text="Reset Sandbox", command=self._reset_sandbox).pack(side="right", padx=(4, 10), pady=3)
        ttk.Button(bar2, text="Reload Lua", command=self._reload_lua).pack(side="right", padx=2, pady=3)
        ttk.Button(bar2, text="Save Scenario", command=self._save_scenario).pack(side="right", padx=2, pady=3)
        ttk.Button(bar2, text="Copy Repro", command=self._copy_repro).pack(side="right", padx=2, pady=3)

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
        body.add(left, minsize=280, width=325)

        # Center Pane: Chat
        center = tk.Frame(body, bg=PANEL, highlightbackground=BORDER, highlightthickness=1)
        hdr = tk.Frame(center, bg=PANEL_ALT, highlightbackground=BORDER, highlightthickness=1)
        hdr.pack(fill="x", side="top")
        hdr_top = tk.Frame(hdr, bg=PANEL_ALT)
        hdr_top.pack(fill="x", padx=10, pady=(7, 0))
        tk.Label(hdr_top, textvariable=self.header_var, bg=PANEL_ALT, fg=TEXT, font=("Sans", 11, "bold")).pack(side="left")
        self.route_badge_lbl = ttk.Label(hdr_top, textvariable=self.route_badge_var, style="Route.TLabel")
        self.route_badge_lbl.pack(side="left", padx=(8, 4))
        ttk.Button(hdr_top, text="End (Farewell)", style="Danger.TButton", command=self._end_session).pack(side="right", padx=(4, 0))
        ttk.Button(hdr_top, text="Re-Open", style="Chip.TButton", command=self._reopen_session).pack(side="right", padx=2)
        hdr_actions = tk.Frame(hdr, bg=PANEL_ALT)
        hdr_actions.pack(fill="x", padx=10, pady=(4, 0))
        ttk.Button(hdr_actions, text="Clear Chat (Keep Gist)", style="Chip.TButton", command=self._clear_chat_keep_gist).pack(side="left", padx=(0, 4))
        ttk.Button(hdr_actions, text="+2h", style="Chip.TButton", command=lambda: self._advance_time(2)).pack(side="left", padx=2)
        ttk.Button(hdr_actions, text="+24h", style="Chip.TButton", command=lambda: self._advance_time(24)).pack(side="left", padx=2)
        tk.Label(hdr, textvariable=self.subheader_var, bg=PANEL_ALT, fg=MUTED, font=("Sans", 8)).pack(anchor="w", padx=10, pady=(4, 2))
        tk.Label(hdr, textvariable=self.affect_strip_var, bg=PANEL_ALT, fg=ACCENT, font=("Monospace", 8)).pack(anchor="w", padx=10, pady=(0, 6))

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

        # Live Landing / Conversation Choices (1:1 from ConvoEngine + TopicRegistry + DialogueStories)
        choices_hdr = tk.Frame(center, bg=PANEL)
        choices_hdr.pack(fill="x", padx=8, pady=(0, 2))
        tk.Label(choices_hdr, text="LIVE LANDING & CHOICES", bg=PANEL, fg=MUTED, font=("Sans", 7, "bold")).pack(side="left")
        self.choices_src_var = tk.StringVar(value="")
        tk.Label(choices_hdr, textvariable=self.choices_src_var, bg=PANEL, fg=MUTED, font=("Monospace", 7), anchor="e").pack(side="right", padx=(8, 0))
        self.live_choices_frame = tk.Frame(center, bg=PANEL)
        self.live_choices_frame.pack(fill="x", padx=8, pady=(0, 4))
        self.live_choices_frame.bind("<Configure>", self._on_live_choices_configure)

        # Live NLU Autocomplete / Autofill strip (1:1 PsychopatzSemanticAutocomplete)
        self.ac_bar = tk.Frame(center, bg=PANEL)
        self.ac_bar.pack(fill="x", padx=8, pady=(0, 2))
        self.ac_chips_frame = tk.Frame(self.ac_bar, bg=PANEL)
        self.ac_chips_frame.pack(side="left", fill="x", expand=True)
        tk.Label(self.ac_bar, textvariable=self.ac_status_var, bg=PANEL, fg=MUTED, font=("Monospace", 7)).pack(side="right", padx=(4, 0))

        # Input row
        inp = tk.Frame(center, bg=PANEL)
        inp.pack(fill="x", padx=8, pady=(2, 8))
        self.msg_entry = ttk.Entry(inp, font=("Sans", 10))
        self.msg_entry.pack(side="left", fill="x", expand=True, padx=(0, 6), ipady=4)
        self.msg_entry.bind("<Return>", lambda _e: self._send_from_entry())
        self.msg_entry.bind("<KeyRelease>", self._on_msg_key_release)
        self.msg_entry.bind("<Tab>", self._on_msg_tab)
        ttk.Button(inp, text="Send", style="Accent.TButton", command=self._send_from_entry).pack(side="right")
        body.add(center, minsize=420, width=620)

        # Right Pane: 4-Tab Inspector / Trigger Harness (RAM only)
        right = tk.Frame(body, bg=PANEL, highlightbackground=BORDER, highlightthickness=1)
        style_nb = ttk.Style()
        style_nb.configure("TNotebook", background=PANEL, borderwidth=0)
        style_nb.configure("TNotebook.Tab", background=PANEL_ALT, foreground=MUTED, padding=(10, 5), font=("Sans", 8, "bold"))
        style_nb.map("TNotebook.Tab", background=[("selected", BORDER)], foreground=[("selected", TEXT)])

        nb = ttk.Notebook(right)
        nb.pack(fill="both", expand=True, padx=4, pady=(4, 2))
        self.nb = nb

        def make_scrollable_tab(title: str) -> tk.Frame:
            wrap = tk.Frame(nb, bg=PANEL)
            cv = tk.Canvas(wrap, bg=PANEL, highlightthickness=0, bd=0)
            sb = ttk.Scrollbar(wrap, orient="vertical", command=cv.yview)
            inner = tk.Frame(cv, bg=PANEL)
            inner.bind("<Configure>", lambda _e, c=cv: c.configure(scrollregion=c.bbox("all")))
            cv.create_window((0, 0), window=inner, anchor="nw", width=298)
            cv.configure(yscrollcommand=sb.set)
            cv.pack(side="left", fill="both", expand=True)
            sb.pack(side="right", fill="y")
            nb.add(wrap, text=title)
            return inner

        tab_quick = make_scrollable_tab("Quick")
        tab_fields_wrap = tk.Frame(nb, bg=PANEL)
        nb.add(tab_fields_wrap, text="Fields")
        self._fields_tab = tab_fields_wrap
        tab_tokens_wrap = tk.Frame(nb, bg=PANEL)
        nb.add(tab_tokens_wrap, text="Tokens")
        self._tokens_tab = tab_tokens_wrap
        tab_events = make_scrollable_tab("Events")
        tab_stories = make_scrollable_tab("Stories")
        tab_lexicons_wrap = tk.Frame(nb, bg=PANEL)
        nb.add(tab_lexicons_wrap, text="Lex")
        self._lexicons_tab = tab_lexicons_wrap
        self._build_lexicons_tab(tab_lexicons_wrap)
        nb.bind("<<NotebookTabChanged>>", lambda _e: self._on_tab_changed())

        # --- Tab 1: Quick (curated everyday controls) ---
        nf = ttk.LabelFrame(tab_quick, text="Active NPC", padding=8)
        nf.pack(fill="x", padx=6, pady=4)
        self._combo_row(nf, "Role / Type", self.npc_role_var, ROLES, "npc.role")
        self._combo_row(nf, "Mood", self.mood_var, MOODS, "npc.mood")
        frow = tk.Frame(nf, bg=PANEL)
        frow.pack(fill="x", pady=2)
        tk.Label(frow, text="Feeling", bg=PANEL, fg=MUTED, font=("Sans", 8), width=11, anchor="w").pack(side="left")
        tk.Label(frow, textvariable=self.feeling_var, bg=PANEL, fg=ACCENT, font=("Monospace", 8), anchor="w").pack(side="left", fill="x", expand=True)
        self._combo_row(nf, "Stance", self.stance_var, STANCES, "npc.stance")
        self._combo_row(nf, "Style", self.style_var, STYLES, "npc.socialStyle")
        self._combo_row(nf, "Bond", self.bond_kind_var, BONDS, "npc.bond")
        ttk.Checkbutton(
            nf, text="Injured", variable=self.injured_var,
            command=lambda: self._apply_set("npc.injured", self.injured_var.get())
        ).pack(anchor="w", pady=(4, 2))
        self._scale_row(nf, "Approval", self.approval_var, -100, 100, "bond.approval")
        self._scale_row(nf, "Respect", self.respect_var, -100, 100, "bond.respect")
        self._scale_row(nf, "Familiarity", self.familiarity_var, 0, 100, "bond.familiarity")

        trow = tk.Frame(nf, bg=PANEL)
        trow.pack(fill="x", pady=(6, 0))
        tk.Label(trow, text="Traits", bg=PANEL, fg=MUTED, font=("Sans", 8), width=7, anchor="w").pack(side="left")
        ttk.Entry(trow, textvariable=self.traits_var).pack(side="left", fill="x", expand=True, padx=(0, 4))
        ttk.Button(trow, text="Set", command=self._apply_traits).pack(side="right")

        zf = ttk.LabelFrame(tab_quick, text="Day/Night, Zombies & Group", padding=8)
        zf.pack(fill="x", padx=6, pady=4)
        self._tod_scale_row(zf)
        self._scale_row(zf, "World Day", self.day_var, 0, 365, "world.day")
        self._scale_row(zf, "Nearby Zombies", self.zombies_var, 0, 50, "world.nearbyZombies")
        self._combo_row(zf, "Horde Phase", self.horde_var, ("none", "started", "escalated", "deescalated"), "world.hordePhase")
        self._scale_row(zf, "Group Size", self.group_size_var, 1, 8, "world.groupSize")
        qgrid = tk.Frame(zf, bg=PANEL)
        qgrid.pack(fill="x", pady=(4, 0))
        for idx, (lbl, var, path) in enumerate([
            ("Night", self.night_var, "world.isNight"),
            ("Kin in Group", self.bonded_kin_var, "world.hasBondedGroupKin"),
            ("Power", self.power_var, "world.power"),
            ("Water", self.water_var, "world.water"),
            ("Rain", self.rain_var, "world.raining"),
            ("Settlement", self.in_settlement_var, "world.placeInSettlement"),
        ]):
            ttk.Checkbutton(
                qgrid, text=lbl, variable=var,
                command=lambda p=path, v=var: self._apply_set(p, v.get()),
            ).grid(row=idx // 2, column=idx % 2, sticky="w", padx=2, pady=1)

        pf = ttk.LabelFrame(tab_quick, text="Player (from players.db)", padding=8)
        pf.pack(fill="x", padx=6, pady=4)
        tk.Label(pf, textvariable=self.player_summary_var, bg=PANEL, fg=TEXT, font=("Sans", 8), justify="left", wraplength=255).pack(anchor="w", pady=(0, 4))
        self._float_scale_row(pf, "Hunger", self.p_hunger_var, "player.needs.hunger")
        self._float_scale_row(pf, "Thirst", self.p_thirst_var, "player.needs.thirst")

        # --- Tab 2: All Fields (100% schema-driven, tri-state booleans) ---
        ff_top = tk.Frame(tab_fields_wrap, bg=PANEL)
        ff_top.pack(fill="x", padx=6, pady=(6, 2))
        ttk.Entry(ff_top, textvariable=self.field_search_var).pack(fill="x", pady=(0, 3))
        ff_chk = tk.Frame(ff_top, bg=PANEL)
        ff_chk.pack(fill="x")
        ttk.Checkbutton(ff_chk, text="Active pool only", variable=self.field_active_pool_var, command=self._render_dynamic_fields).pack(side="left")
        ttk.Checkbutton(ff_chk, text="Modified", variable=self.field_modified_var, command=self._render_dynamic_fields).pack(side="left", padx=6)
        self.field_count_lbl = tk.Label(ff_chk, text="0", bg=PANEL, fg=MUTED, font=("Monospace", 8))
        self.field_count_lbl.pack(side="right")
        self.field_search_var.trace_add("write", lambda *_: self._render_dynamic_fields())

        fcv = tk.Canvas(tab_fields_wrap, bg=PANEL, highlightthickness=0, bd=0)
        fsb = ttk.Scrollbar(tab_fields_wrap, orient="vertical", command=fcv.yview)
        self.fields_inner = tk.Frame(fcv, bg=PANEL)
        self.fields_inner.bind("<Configure>", lambda _e: fcv.configure(scrollregion=fcv.bbox("all")))
        fcv.create_window((0, 0), window=self.fields_inner, anchor="nw", width=298)
        fcv.configure(yscrollcommand=fsb.set)
        fcv.pack(side="left", fill="both", expand=True)
        fsb.pack(side="right", fill="y")

        # --- Tab 3: Tokens (100% auto-discovered) ---
        tk_top = tk.Frame(tab_tokens_wrap, bg=PANEL)
        tk_top.pack(fill="x", padx=6, pady=(6, 2))
        ttk.Entry(tk_top, textvariable=self.tok_search_var).pack(fill="x", pady=(0, 3))
        tk_chk = tk.Frame(tk_top, bg=PANEL)
        tk_chk.pack(fill="x")
        ttk.Checkbutton(tk_chk, text="Active pool only", variable=self.tok_active_pool_var, command=self._render_dynamic_tokens).pack(side="left")
        self.tok_count_lbl = tk.Label(tk_chk, text="0", bg=PANEL, fg=MUTED, font=("Monospace", 8))
        self.tok_count_lbl.pack(side="right")
        self.tok_search_var.trace_add("write", lambda *_: self._render_dynamic_tokens())

        tcv = tk.Canvas(tab_tokens_wrap, bg=PANEL, highlightthickness=0, bd=0)
        tsb = ttk.Scrollbar(tab_tokens_wrap, orient="vertical", command=tcv.yview)
        self.tokens_inner = tk.Frame(tcv, bg=PANEL)
        self.tokens_inner.bind("<Configure>", lambda _e: tcv.configure(scrollregion=tcv.bbox("all")))
        tcv.create_window((0, 0), window=self.tokens_inner, anchor="nw", width=298)
        tcv.configure(yscrollcommand=tsb.set)
        tcv.pack(side="left", fill="both", expand=True)
        tsb.pack(side="right", fill="y")

        # --- Tab 4: Triggers, Emotes & All Auto-Discovered Pools ---
        ef = ttk.LabelFrame(tab_events, text="Player Emote Trigger", padding=8)
        ef.pack(fill="x", padx=6, pady=4)
        erow = tk.Frame(ef, bg=PANEL)
        erow.pack(fill="x")
        self.cb_emote = ttk.Combobox(erow, textvariable=self.emote_var, values=("clap", "wavehi", "salute"), state="readonly")
        self.cb_emote.pack(side="left", fill="x", expand=True, padx=(0, 4))
        ttk.Button(erow, text="Do Emote", style="Accent.TButton", command=self._fire_emote).pack(side="right")

        evf = ttk.LabelFrame(tab_events, text="Semantic Event Triggers", padding=6)
        evf.pack(fill="x", padx=6, pady=4)
        self.event_buttons_frame = tk.Frame(evf, bg=PANEL)
        self.event_buttons_frame.pack(fill="x")

        bcf = ttk.LabelFrame(tab_events, text="Live TV / Radio Broadcast (E7A)", padding=8)
        bcf.pack(fill="x", padx=6, pady=4)
        self._broadcast_presets = {
            "Triple-N: Louisville perimeter collapsed": ("Triple-N", "Reports indicate the military perimeter near Louisville has collapsed."),
            "AEBS: Air Activity Detected": ("Automated Emergency Broadcast System", "Air Activity Detected. Heavy storm approaching Knox Country."),
            "M1A1: Numbers Station (Hidden Arc)": ("M1A1", "7 14 23 8 19 4 repeat 7 14 23 8."),
            "Civilian Radio: Cannibals (Hidden Arc)": ("Civilian Radio", "They're hunting people off the highway - stay away from the barn, they're eating folks."),
            "NNR: Doomsday Pastor (Hidden Arc)": ("NNR", "Repent now, brothers and sisters, the judgment and end times are upon Knox Country."),
            "Life & Living: Woodcraft": ("Life and Living TV", "Today on Woodcraft we are building a sturdy barricade frame."),
        }
        cb_bc = ttk.Combobox(
            bcf,
            textvariable=self.broadcast_preset_var,
            values=tuple(self._broadcast_presets.keys()),
            state="readonly",
        )
        cb_bc.pack(fill="x", pady=(0, 4))
        cb_bc.bind("<<ComboboxSelected>>", self._on_broadcast_preset_selected)
        brow_ch = tk.Frame(bcf, bg=PANEL)
        brow_ch.pack(fill="x", pady=(0, 3))
        tk.Label(brow_ch, text="Channel", bg=PANEL, fg=MUTED, font=("Sans", 8), width=8, anchor="w").pack(side="left")
        ttk.Entry(brow_ch, textvariable=self.broadcast_channel_var).pack(side="left", fill="x", expand=True)
        ttk.Entry(bcf, textvariable=self.broadcast_line_var).pack(fill="x", pady=(0, 4))
        ttk.Button(bcf, text="Inject Broadcast", style="Accent.TButton", command=self._fire_broadcast).pack(fill="x")

        pf_direct = ttk.LabelFrame(tab_events, text="Direct Pool & Role Runner", padding=8)
        pf_direct.pack(fill="x", padx=6, pady=4)
        tk.Label(pf_direct, text="Filter pools:", bg=PANEL, fg=MUTED, font=("Sans", 8)).pack(anchor="w")
        ttk.Entry(pf_direct, textvariable=self.pool_filter_var).pack(fill="x", pady=(0, 4))
        self.pool_filter_var.trace_add("write", lambda *_: self._refresh_pool_combo())
        self.cb_pool = ttk.Combobox(pf_direct, textvariable=self.pool_var, state="readonly")
        self.cb_pool.pack(fill="x", pady=(0, 4))
        self.cb_pool.bind("<<ComboboxSelected>>", lambda _e: self._on_pool_changed())
        tk.Label(pf_direct, text="combatReactionRole (optional):", bg=PANEL, fg=MUTED, font=("Sans", 8)).pack(anchor="w")
        self.cb_role = ttk.Combobox(pf_direct, textvariable=self.role_var)
        self.cb_role.pack(fill="x", pady=(0, 4))
        drow = tk.Frame(pf_direct, bg=PANEL)
        drow.pack(fill="x")
        ttk.Checkbutton(drow, text="Strict pool", variable=self.strict_pool_var).pack(side="left")
        ttk.Button(drow, text="Fire Pool", style="Accent.TButton", command=self._fire_direct_pool).pack(side="right")

        # --- Tab 5: Branching DialogueStories Stepper ---
        stf = ttk.LabelFrame(tab_stories, text="DialogueStories Stepper", padding=8)
        stf.pack(fill="x", padx=6, pady=4)
        self.cb_story = ttk.Combobox(stf, textvariable=self.story_var, state="readonly")
        self.cb_story.pack(fill="x", pady=(0, 4))
        ttk.Button(stf, text="Open Story", style="Accent.TButton", command=self._open_story).pack(fill="x", pady=(0, 6))
        tk.Label(stf, textvariable=self.story_state_var, bg=PANEL, fg=TEXT, font=("Sans", 8), wraplength=260, justify="left").pack(anchor="w", pady=(0, 4))
        self.story_choices_frame = tk.Frame(stf, bg=PANEL)
        self.story_choices_frame.pack(fill="x")

        tk.Label(right, textvariable=self.ram_note_var, bg=PANEL, fg=GREEN, font=("Sans", 8), wraplength=290, justify="left").pack(anchor="w", padx=8, pady=(2, 6))
        body.add(right, minsize=310, width=340)

    def _combo_row(self, parent: tk.Widget, label: str, var: tk.StringVar, values: tuple[str, ...], path: str) -> ttk.Combobox:
        row = tk.Frame(parent, bg=PANEL)
        row.pack(fill="x", pady=2)
        tk.Label(row, text=label, bg=PANEL, fg=MUTED, font=("Sans", 8), width=11, anchor="w").pack(side="left")
        cb = ttk.Combobox(row, textvariable=var, values=values, state="readonly", width=15)
        cb.pack(side="right", fill="x", expand=True)
        cb.bind("<<ComboboxSelected>>", lambda _e: self._apply_set(path, var.get()))
        return cb

    def _tod_scale_row(self, parent: tk.Widget) -> None:
        hdr = tk.Frame(parent, bg=PANEL)
        hdr.pack(fill="x", pady=(2, 0))
        tk.Label(hdr, text="Time of Day", bg=PANEL, fg=MUTED, font=("Sans", 8)).pack(side="left")
        val_lbl = tk.Label(hdr, text=f"{self.tod_var.get():04.1f}h (Day)", bg=PANEL, fg=TEXT, font=("Monospace", 8))
        val_lbl.pack(side="right")

        def fmt(hr: float) -> str:
            phase = "Night" if (hr >= 20 or hr < 6) else ("Dusk" if hr >= 18 else ("Dawn" if hr < 8 else "Day"))
            return f"{hr:04.1f}h ({phase})"

        def on_move(v: str) -> None:
            hr = round(float(v), 1)
            self.tod_var.set(hr)
            val_lbl.configure(text=fmt(hr))

        def on_release(_e: Any) -> None:
            hr = round(self.tod_var.get(), 1)
            is_night = (hr >= 20 or hr < 6)
            self.night_var.set(is_night)
            self._apply_set("world.timeOfDay", hr)
            self._apply_set("world.isNight", is_night)

        sc = ttk.Scale(parent, from_=0.0, to=24.0, orient="horizontal", variable=self.tod_var, command=on_move)
        sc.pack(fill="x")
        sc.bind("<ButtonRelease-1>", on_release)
        self.tod_var.trace_add("write", lambda *_: val_lbl.configure(text=fmt(float(self.tod_var.get() or 0.0))))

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
        labels = [f"{s.save_name} ({s.npc_count} NPCs, {s.shard_count} shards)" for s in self.saves]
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
        else:
            for i, s in enumerate(self.saves):
                if s.npc_count > 0:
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
                self._load_queue.put(("ok", (snap, client)))
            except Exception as exc:
                self._load_queue.put(("err", exc))

        threading.Thread(target=worker, daemon=True).start()
        self.root.after(40, self._poll_load_queue)

    def _poll_load_queue(self) -> None:
        try:
            kind, payload = self._load_queue.get_nowait()
        except queue.Empty:
            self.root.after(40, self._poll_load_queue)
            return
        if kind == "ok":
            snap, client = payload
            self._on_save_loaded(snap, client)
        else:
            self._on_load_error(payload)

    def _on_load_error(self, exc: Exception) -> None:
        self.status_var.set(f"Load failed: {exc}")
        messagebox.showerror("Convo Sandbox", f"Failed to load save:\n{exc}")

    def _on_save_loaded(self, snap: dict[str, Any], client: SandboxClient) -> None:
        if self.client:
            self.client.close()
        self.snapshot = snap
        self.client = client
        self.transcripts = {}
        self.opened_npcs = set()
        self.live_choices = []
        self.edit_log = {}
        self.last_utterance = {}
        self.last_event = {}
        self.active_npc_id = None
        ld = client.loaded
        nlu = ld.get("nlu") or {}
        self.status_var.set(
            f"{snap['meta']['npcCount']} NPCs | {ld.get('packs', 0)} packs | "
            f"{ld.get('pools', 0)} pools | {ld.get('stories', 0)} stories | "
            f"NLU {nlu.get('concepts', 0)}c/{nlu.get('patterns', 0)}p | "
            f"{len(ld.get('loadErrors') or [])} errs"
        )
        p = snap.get("player") or {}
        self.player_summary_var.set(
            f"Name: {p.get('displayName', 'Survivor')}\n"
            f"Source: {p.get('source', 'default')} | Items: {p.get('inventoryCount', 0)}"
        )
        self._apply_npc_filter()
        self._load_catalog()
        if self.filtered_npcs:
            self.npc_list.selection_set(0)
            self._select_npc(self.filtered_npcs[0]["id"])
        self.ram_note_var.set(f"Loaded {snap['meta']['saveName']} (read-only)")

    def _load_catalog(self) -> None:
        if not self.client:
            return
        try:
            self.catalog = self.client.send({"cmd": "CATALOG"}).get("catalog") or {}
        except RuntimeError:
            self.catalog = {}
            return
        enums = self.catalog.get("enums") or {}
        if enums.get("action"):
            self.cb_emote["values"] = tuple(enums["action"])
            if self.emote_var.get() not in enums["action"]:
                self.emote_var.set(enums["action"][0])
        self._refresh_pool_combo()
        for child in self.event_buttons_frame.winfo_children():
            child.destroy()
        for idx, ep in enumerate(self.catalog.get("eventPresets") or []):
            ttk.Button(
                self.event_buttons_frame,
                text=str(ep.get("label") or ep.get("id")),
                style="Chip.TButton",
                command=lambda p=ep: self._fire_event_preset(p),
            ).grid(row=idx // 2, column=idx % 2, sticky="ew", padx=2, pady=2)
        self.event_buttons_frame.columnconfigure(0, weight=1)
        self.event_buttons_frame.columnconfigure(1, weight=1)
        self._refresh_dynamic_tabs()
        self._refresh_stories()

    def _refresh_stories(self) -> None:
        if not self.client or not hasattr(self, "cb_story"):
            return
        try:
            self.stories_list = self.client.send({"cmd": "LIST_STORIES"}).get("stories") or []
        except RuntimeError:
            self.stories_list = []
            return
        ids = [str(s.get("id")) for s in self.stories_list if s.get("id")]
        self.cb_story["values"] = tuple(ids)
        if ids and self.story_var.get() not in ids:
            self.story_var.set(ids[0])

    def _render_story_choices(self, choices: list[dict[str, Any]]) -> None:
        for child in self.story_choices_frame.winfo_children():
            child.destroy()
        for ch in choices:
            cid = str(ch.get("id") or ch.get("index"))
            label = f"{ch.get('index', '')}. {ch.get('label') or cid}"
            ttk.Button(
                self.story_choices_frame,
                text=label,
                style="Chip.TButton",
                command=lambda choice_id=cid: self._choose_story(choice_id),
            ).pack(fill="x", pady=2)

    def _open_story(self) -> None:
        if not self.client or not self.active_npc_id:
            return
        sid = self.story_var.get().strip()
        if not sid:
            return
        try:
            res = self.client.send({"cmd": "STORY_OPEN", "npcId": self.active_npc_id, "storyID": sid})
        except RuntimeError as exc:
            self.story_state_var.set(f"Error: {exc}")
            return
        st = res.get("story") or {}
        self.story_state_var.set(f"[{st.get('storyID')}] {st.get('opening') or ''}")
        self._render_story_choices(st.get("choices") or [])
        npc_name = (self.snapshot or {}).get("npcs", {}).get(self.active_npc_id, {}).get("name") or self.active_npc_id
        self._append_transcript("sys", f"Opened story: {st.get('storyID')}", None)
        self._append_transcript("npc", st.get("opening") or "", f"story={st.get('storyID')}  var={st.get('variantID')}", npc_name=npc_name)

    def _choose_story(self, choice_id: str) -> None:
        if not self.client or not self.active_npc_id:
            return
        try:
            res = self.client.send({"cmd": "STORY_CHOOSE", "npcId": self.active_npc_id, "choiceID": choice_id})
        except RuntimeError as exc:
            self.story_state_var.set(f"Error: {exc}")
            return
        step = res.get("story") or {}
        npc_name = (self.snapshot or {}).get("npcs", {}).get(self.active_npc_id, {}).get("name") or self.active_npc_id
        trace = f"story={step.get('storyID')}  choice={step.get('choiceID')}  var={step.get('variantID')}"
        if step.get("endingID"):
            trace += f"  ending={step.get('endingID')}"
        if step.get("action"):
            trace += f"  action={step.get('action')}"
        self._append_transcript("player", step.get("playerSay") or choice_id, None)
        self._append_transcript("npc", step.get("reply") or "", trace, npc_name=npc_name)
        if step.get("done"):
            self.story_state_var.set(f"Done (ending={step.get('endingID') or 'end'})")
            self._render_story_choices([])
        else:
            self.story_state_var.set(step.get("reply") or "")
            self._render_story_choices(step.get("choices") or [])

    def _watch_roots(self) -> list[Path]:
        workshop = HERE.parent.parent.parent
        specs = (
            ("psychopatzCore/Contents/mods/PsychopatzCore", "media/lua/shared/PsychopatzCore/Dialogue"),
            ("psychopatzCore/Contents/mods/PsychopatzCore", "media/lua/shared/PsychopatzCore/ConvoEngine/NLU"),
            ("ProjectHoomans/Contents/mods/ProjectHoomans", "media/lua/shared/PNC/Dialogue"),
            ("ProjectHoomans/Contents/mods/ProjectHoomans", "media/lua/shared/PNC/ConvoEngine/SemanticCatalog"),
            ("ProjectHoomans/Contents/mods/ProjectHoomans", "media/lua/shared/PNC/ConvoEngine/Topics"),
            ("DynamicTrading/Contents/mods/DTCommon", "media/lua/shared/DTCommon/Dialogue"),
            ("DynamicTrading/Contents/mods/DTCommon", "media/lua/shared/DTCommon/Conversation/Topics"),
        )
        out: list[Path] = []
        for mod_rel, sub_rel in specs:
            mod_dir = workshop / mod_rel
            if not mod_dir.is_dir():
                continue
            rt_dirs = sorted(
                (p for p in mod_dir.iterdir() if p.is_dir() and p.name.startswith("42.")),
                key=lambda p: p.name,
            )
            if rt_dirs:
                cand = rt_dirs[-1] / sub_rel
                if cand.is_dir():
                    out.append(cand)
            common_cand = mod_dir / "common" / sub_rel
            if common_cand.is_dir():
                out.append(common_cand)
        return out

    def _scan_watch_mtimes(self) -> dict[str, float]:
        snap: dict[str, float] = {}
        for root in self._watch_roots():
            for fp in root.rglob("*.lua"):
                try:
                    snap[str(fp)] = fp.stat().st_mtime
                except OSError:
                    pass
        return snap

    def _on_auto_reload_toggle(self) -> None:
        if self.auto_reload_var.get():
            self._watch_mtimes = self._scan_watch_mtimes()
            self.ram_note_var.set(f"Auto-Reload ON (watching {len(self._watch_mtimes)} Lua files)")
            self.root.after(800, self._poll_watch)
        else:
            self.ram_note_var.set("Auto-Reload OFF")

    def _poll_watch(self) -> None:
        if not self.auto_reload_var.get():
            return
        cur = self._scan_watch_mtimes()
        changed = [p for p, mt in cur.items() if self._watch_mtimes.get(p) != mt]
        removed = [p for p in self._watch_mtimes if p not in cur]
        if changed or removed:
            self._watch_mtimes = cur
            sample = Path(changed[0]).name if changed else Path(removed[0]).name
            self._reload_lua()
            self._append_transcript("sys", f"Auto-reloaded on change: {sample}", None)
            self._replay_last()
        self.root.after(800, self._poll_watch)

    def _replay_last(self) -> None:
        if not self.client or not self.active_npc_id:
            return
        last_ev = self.last_event.get(self.active_npc_id)
        last_say = self.last_utterance.get(self.active_npc_id)
        if last_ev and last_ev.get("pool"):
            ov: dict[str, Any] = {}
            if last_ev.get("role"):
                ov["combatReactionRole"] = last_ev["role"]
            if last_ev.get("emote"):
                ov["action"] = last_ev["emote"]
            self._dispatch_event(f"replay:{last_ev.get('event')}", last_ev["pool"], str(last_ev.get("event") or "replay"), ov, False)
        elif last_say:
            self._send_message(last_say)

    def _build_lexicons_tab(self, parent: tk.Frame) -> None:
        self._lex_entries: list[dict[str, Any]] = []
        self._lex_search_var = tk.StringVar(value="")
        self._lex_kind_var = tk.StringVar(value="all")
        self._lex_sev_var = tk.StringVar(value="all")
        self._lex_domain_var = tk.StringVar(value="profanity")
        self._lex_mirror_var = tk.StringVar(value="all")
        self._lex_probe_var = tk.StringVar(value="")
        self._lex_probe_out_var = tk.StringVar(value="Type a word/phrase and press Test.")

        hdr = tk.Frame(parent, bg=PANEL)
        hdr.pack(fill="x", padx=6, pady=(6, 2))
        ttk.Label(hdr, text="Domain:", background=PANEL).pack(side="left")
        self._lex_domain_cb = ttk.Combobox(
            hdr,
            textvariable=self._lex_domain_var,
            values=("profanity", "survival_slang", "roles_and_relations", "emotions_and_states", "compliment_features", "knox_world"),
            width=20,
            state="readonly",
        )
        self._lex_domain_cb.pack(side="left", padx=(3, 6))
        self._lex_domain_cb.bind("<<ComboboxSelected>>", lambda _e: self._refresh_lexicons())
        ttk.Label(hdr, text="Search:", background=PANEL).pack(side="left")
        ttk.Entry(hdr, textvariable=self._lex_search_var, width=10).pack(side="left", fill="x", expand=True, padx=4)
        ttk.Button(hdr, text="Load", command=self._refresh_lexicons).pack(side="right")

        flt = tk.Frame(parent, bg=PANEL)
        flt.pack(fill="x", padx=6, pady=2)
        for lbl, var, vals in (
            ("Kind", self._lex_kind_var, ("all", "intelligence", "competence", "character", "trade", "sanity", "vulgar", "hate_speech")),
            ("Sev", self._lex_sev_var, ("all", "mild", "moderate", "severe")),
            ("Mir", self._lex_mirror_var, ("all", "true", "false")),
        ):
            tk.Label(flt, text=lbl, bg=PANEL, fg=MUTED, font=("Sans", 7)).pack(side="left")
            cb = ttk.Combobox(flt, textvariable=var, values=vals, width=9, state="readonly")
            cb.pack(side="left", padx=(2, 4))
            cb.bind("<<ComboboxSelected>>", lambda _e: self._render_lexicon_rows())

        self._lex_search_var.trace_add("write", lambda *_: self._render_lexicon_rows())

        self._lex_listbox = tk.Listbox(parent, bg=INPUT_BG, fg=TEXT, selectbackground=ACCENT, font=("Monospace", 8), height=14)
        self._lex_listbox.pack(fill="both", expand=True, padx=6, pady=4)

        probe = ttk.LabelFrame(parent, text="Live Lexicon Test", padding=6)
        probe.pack(fill="x", padx=6, pady=(0, 6))
        prow = tk.Frame(probe, bg=PANEL)
        prow.pack(fill="x")
        ent = ttk.Entry(prow, textvariable=self._lex_probe_var)
        ent.pack(side="left", fill="x", expand=True, padx=(0, 4))
        ent.bind("<Return>", lambda _e: self._probe_lexicon())
        ttk.Button(prow, text="Test", command=self._probe_lexicon).pack(side="right")
        tk.Label(probe, textvariable=self._lex_probe_out_var, bg=PANEL, fg=MUTED, font=("Monospace", 7), wraplength=275, justify="left", anchor="w").pack(fill="x", pady=(4, 0))

    def _refresh_lexicons(self) -> None:
        if not self.client:
            return
        try:
            aud = self.client.send({"cmd": "AUDIT_LEXICON", "domain": "all"}).get("audit") or {}
            domains = list(aud.get("domains") or [])
            if domains and hasattr(self, "_lex_domain_cb"):
                self._lex_domain_cb.configure(values=tuple(domains))
                if self._lex_domain_var.get() not in domains:
                    self._lex_domain_var.set(domains[0])
            dom = self._lex_domain_var.get() or "profanity"
            res = self.client.send({"cmd": "INSPECT_LEXICON", "domain": dom, "lang": "EN", "listEntries": True})
            self._lex_entries = res.get("entries") or []
            self._render_lexicon_rows()
        except Exception as exc:
            self._lex_probe_out_var.set(f"Error: {exc}")

    def _render_lexicon_rows(self) -> None:
        if not hasattr(self, "_lex_listbox"):
            return
        q = self._lex_search_var.get().strip().lower()
        k_flt = self._lex_kind_var.get()
        s_flt = self._lex_sev_var.get()
        m_flt = self._lex_mirror_var.get()
        self._lex_listbox.delete(0, "end")
        shown = 0
        for e in self._lex_entries:
            if k_flt != "all" and e.get("kind") != k_flt:
                continue
            if s_flt != "all" and e.get("severity") != s_flt:
                continue
            mir = "true" if e.get("mirrorable") else "false"
            if m_flt != "all" and mir != m_flt:
                continue
            c = str(e.get("canonical") or "")
            if q and q not in c and not any(q in str(a).lower() for a in (e.get("aliases") or [])):
                continue
            self._lex_listbox.insert("end", f"{c:<18} {e.get('form'):<9} {e.get('kind'):<12} {e.get('severity'):<8} m={mir}")
            shown += 1
        dom = self._lex_domain_var.get() or "profanity"
        self._lex_probe_out_var.set(f"Showing {shown} / {len(self._lex_entries)} entries ({dom} EN).")

    def _probe_lexicon(self) -> None:
        txt = self._lex_probe_var.get().strip()
        if not txt or not self.client:
            return
        try:
            dom = self._lex_domain_var.get() or "profanity"
            res = self.client.send({"cmd": "INSPECT_LEXICON", "domain": dom, "lang": "EN", "text": txt})
            if res.get("matched"):
                e = res.get("entry") or {}
                self._lex_probe_out_var.set(
                    f"MATCH '{res.get('matchedText')}' -> {e.get('canonical')} "
                    f"[{e.get('form')}|{e.get('kind')}|{e.get('severity')}|mirror={e.get('mirrorable')}]"
                )
            else:
                self._lex_probe_out_var.set(f"NO MATCH for '{txt}'")
        except Exception as exc:
            self._lex_probe_out_var.set(f"Error: {exc}")

    def _on_tab_changed(self) -> None:
        if not hasattr(self, "nb"):
            return
        cur = self.nb.select()
        if cur == str(self._fields_tab) and self._fields_dirty:
            self._render_dynamic_fields()
        elif cur == str(self._tokens_tab) and self._tokens_dirty:
            self._render_dynamic_tokens()
        elif hasattr(self, "_lexicons_tab") and cur == str(self._lexicons_tab) and not self._lex_entries:
            self._refresh_lexicons()

    def _refresh_dynamic_tabs(self) -> None:
        self._fields_dirty = True
        self._tokens_dirty = True
        if not hasattr(self, "nb"):
            self._render_dynamic_fields()
            self._render_dynamic_tokens()
            return
        cur = self.nb.select()
        if cur == str(self._fields_tab):
            self._render_dynamic_fields()
        elif cur == str(self._tokens_tab):
            self._render_dynamic_tokens()

    def _on_pool_changed(self) -> None:
        self.active_pool_id = self.pool_var.get().strip() or None
        self._refresh_role_combo()
        if self.field_active_pool_var.get():
            self._fields_dirty = True
            if hasattr(self, "nb") and self.nb.select() == str(self._fields_tab):
                self._render_dynamic_fields()
        if self.tok_active_pool_var.get():
            self._tokens_dirty = True
            if hasattr(self, "nb") and self.nb.select() == str(self._tokens_tab):
                self._render_dynamic_tokens()

    def _apply_unset(self, path: str) -> None:
        if not self.client or not self.active_npc_id:
            return
        try:
            self.client.send({"cmd": "UNSET", "npcId": self.active_npc_id, "path": path})
            (self.edit_log.get(self.active_npc_id) or {}).pop(path, None)
            self.ram_note_var.set(f"Unset {path} (reverted to save default)")
            self._sync_inspector()
        except RuntimeError as exc:
            self.ram_note_var.set(f"error: {exc}")

    def _render_dynamic_fields(self) -> None:
        if not hasattr(self, "fields_inner"):
            return
        self._fields_dirty = False
        for child in self.fields_inner.winfo_children():
            child.destroy()
        schema = self.catalog.get("schema") or []
        needle = self.field_search_var.get().strip().lower()
        only_pool = self.field_active_pool_var.get()
        only_mod = self.field_modified_var.get()
        allowed = None
        if only_pool and self.active_pool_id:
            allowed = set((self.catalog.get("fieldsByPool") or {}).get(self.active_pool_id) or [])
        grouped: dict[str, list[dict[str, Any]]] = {}
        shown = 0
        for f in schema:
            key = f["key"]
            if allowed is not None and key not in allowed:
                continue
            if only_mod and key not in self.ctx_overrides:
                continue
            if needle and needle not in key.lower() and needle not in f.get("group", "").lower():
                if not any(needle in str(o).lower() for o in (f.get("options") or [])):
                    continue
            grouped.setdefault(f.get("group") or "Discovered", []).append(f)
            shown += 1
        self.field_count_lbl.configure(text=f"{shown}/{len(schema)}")
        if not grouped:
            tk.Label(self.fields_inner, text="No matching fields.", bg=PANEL, fg=MUTED, font=("Sans", 8, "italic")).pack(anchor="w", padx=8, pady=8)
            return
        for grp in sorted(grouped.keys()):
            lf = ttk.LabelFrame(self.fields_inner, text=grp, padding=4)
            lf.pack(fill="x", padx=4, pady=3)
            for f in grouped[grp]:
                self._build_dynamic_field_row(lf, f)

    def _build_dynamic_field_row(self, parent: tk.Widget, f: dict[str, Any]) -> None:
        key = f["key"]
        kind = f["kind"]
        is_mod = key in self.ctx_overrides
        cur_val = self.ctx_overrides[key] if is_mod else self.effective_ctx.get(key)
        row = tk.Frame(parent, bg=PANEL)
        row.pack(fill="x", pady=1)
        lbl_fg = AMBER if is_mod else TEXT
        tk.Label(row, text=key, bg=PANEL, fg=lbl_fg, font=("Monospace", 7), width=20, anchor="w").pack(side="left")
        ttk.Button(row, text="×", width=2, style="Chip.TButton", command=lambda k=key: self._apply_unset(f"ctx.{k}")).pack(side="right", padx=(2, 0))
        if kind == "bool":
            var = tk.StringVar(value=("unset" if key not in self.ctx_overrides else ("true" if cur_val else "false")))
            cb = ttk.Combobox(row, textvariable=var, values=("unset", "true", "false"), state="readonly", width=7)
            cb.pack(side="right")
            def on_bool(_e: Any, k: str = key, v: tk.StringVar = var) -> None:
                s = v.get()
                if s == "unset":
                    self._apply_unset(f"ctx.{k}")
                else:
                    self._apply_set(f"ctx.{k}", s == "true")
            cb.bind("<<ComboboxSelected>>", on_bool)
        elif kind == "enum":
            disp = "" if cur_val is None else str(cur_val)
            var = tk.StringVar(value=disp)
            cb = ttk.Combobox(row, textvariable=var, values=("",) + tuple(f.get("options") or []), width=12)
            cb.pack(side="right", fill="x", expand=True)
            def on_enum(_e: Any, k: str = key, v: tk.StringVar = var) -> None:
                s = v.get().strip()
                if not s:
                    self._apply_unset(f"ctx.{k}")
                else:
                    self._apply_set(f"ctx.{k}", s)
            cb.bind("<<ComboboxSelected>>", on_enum)
            cb.bind("<Return>", on_enum)
        else:
            disp = ", ".join(str(x) for x in cur_val) if isinstance(cur_val, list) else ("" if cur_val is None else str(cur_val))
            var = tk.StringVar(value=disp)
            ent = ttk.Entry(row, textvariable=var, width=12)
            ent.pack(side="right", fill="x", expand=True)
            def on_ent(_e: Any, k: str = key, v: tk.StringVar = var, orig: str = disp) -> None:
                s = v.get().strip()
                if s == orig:
                    return
                if not s:
                    self._apply_unset(f"ctx.{k}")
                else:
                    self._apply_set(f"ctx.{k}", s)
            ent.bind("<Return>", on_ent)
            ent.bind("<FocusOut>", on_ent)

    def _render_dynamic_tokens(self) -> None:
        if not hasattr(self, "tokens_inner"):
            return
        self._tokens_dirty = False
        for child in self.tokens_inner.winfo_children():
            child.destroy()
        all_tokens = self.catalog.get("allTokens") or []
        needle = self.tok_search_var.get().strip().lower()
        only_pool = self.tok_active_pool_var.get()
        allowed = None
        if only_pool and self.active_pool_id:
            allowed = set((self.catalog.get("tokensByPool") or {}).get(self.active_pool_id) or [])
        shown = 0
        for tok in all_tokens:
            if allowed is not None and tok not in allowed:
                continue
            if needle and needle not in tok.lower():
                continue
            shown += 1
            is_mod = tok in self.tok_overrides
            cur = self.tok_overrides[tok] if is_mod else self.effective_tok.get(tok, "")
            row = tk.Frame(self.tokens_inner, bg=PANEL)
            row.pack(fill="x", padx=6, pady=1)
            tk.Label(row, text=tok, bg=PANEL, fg=(AMBER if is_mod else MUTED), font=("Monospace", 7), width=20, anchor="w").pack(side="left")
            ttk.Button(row, text="×", width=2, style="Chip.TButton", command=lambda t=tok: self._apply_unset(f"tok.{t}")).pack(side="right", padx=(2, 0))
            cur_str = str(cur or "")
            var = tk.StringVar(value=cur_str)
            ent = ttk.Entry(row, textvariable=var, width=12)
            ent.pack(side="right", fill="x", expand=True)
            def on_tok(_e: Any, t: str = tok, v: tk.StringVar = var, orig: str = cur_str) -> None:
                s = v.get()
                if s == orig:
                    return
                if not s:
                    self._apply_unset(f"tok.{t}")
                else:
                    self._apply_set(f"tok.{t}", s)
            ent.bind("<Return>", on_tok)
            ent.bind("<FocusOut>", on_tok)
        self.tok_count_lbl.configure(text=f"{shown}/{len(all_tokens)}")

    def _refresh_pool_combo(self) -> None:
        pools = self.catalog.get("pools") or []
        needle = self.pool_filter_var.get().strip().lower()
        filtered = [p for p in pools if not needle or needle in p.lower()]
        self.cb_pool["values"] = tuple(filtered[:200])
        if filtered and self.pool_var.get() not in filtered:
            self.pool_var.set(filtered[0])
            self._refresh_role_combo()

    def _refresh_role_combo(self) -> None:
        pid = self.pool_var.get()
        roles = (self.catalog.get("rolesByPool") or {}).get(pid) or []
        self.cb_role["values"] = ("",) + tuple(roles)
        if self.role_var.get() not in roles:
            self.role_var.set("")

    def _fire_emote(self) -> None:
        act = self.emote_var.get().strip()
        if not act:
            return
        self._apply_set("player.lastEmote", act)
        self._dispatch_event(
            label=f"emote:{act}",
            pool_id="semantic.emote.reply",
            event_type="emote",
            overrides={"action": act},
            strict=False,
        )

    def _fire_event_preset(self, ep: dict[str, Any]) -> None:
        overrides: dict[str, Any] = {}
        for k in ("role", "hordePhase", "action", "assaultKind", "interjectionKind"):
            if k in ep:
                overrides["combatReactionRole" if k == "role" else k] = ep[k]
        self._dispatch_event(
            label=str(ep.get("id") or ep.get("label")),
            pool_id=ep.get("pool"),
            event_type=str(ep.get("eventType") or ep.get("id") or "event"),
            overrides=overrides,
            strict=False,
        )

    def _fire_direct_pool(self) -> None:
        pid = self.pool_var.get().strip()
        if not pid:
            return
        overrides: dict[str, Any] = {}
        role = self.role_var.get().strip()
        if role:
            overrides["combatReactionRole"] = role
        self._dispatch_event(
            label=f"pool:{pid}" + (f" [{role}]" if role else ""),
            pool_id=pid,
            event_type="direct_pool",
            overrides=overrides,
            strict=self.strict_pool_var.get(),
        )

    def _dispatch_event(
        self,
        label: str,
        pool_id: Optional[str],
        event_type: str,
        overrides: dict[str, Any],
        strict: bool,
    ) -> None:
        if not self.client or not self.active_npc_id:
            return
        self.last_event[self.active_npc_id] = {
            "event": event_type,
            "pool": pool_id,
            "role": overrides.get("combatReactionRole"),
            "emote": overrides.get("action") if event_type == "emote" else None,
        }
        try:
            res = self.client.send({
                "cmd": "EVENT",
                "npcId": self.active_npc_id,
                "poolID": pool_id,
                "eventType": event_type,
                "label": label,
                "overrides": overrides,
                "strictPool": strict,
                "explain": True,
            })
        except RuntimeError as exc:
            self._append_transcript("sys", f"error: {exc}", None)
            return
        self._record_reply(f"[{label}]", res["result"])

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
        ARCH_LABELS = {
            "guard.sidearm": "sidearm",
            "guard.shotgun": "shotgun",
            "guard.rifle": "rifle",
            "arms_dealer": "arms",
            "quartermaster": "qmaster",
            "provisioner": "supply",
            "scavenger": "scav",
            "general": "",
            "survivor": "",
        }
        for n in self.filtered_npcs:
            name = str(n.get("name") or n["id"])[:18]
            role = str(n.get("role") or "survivor").strip().lower()
            raw_arch = str(n.get("archetypeID") or "").strip().lower()
            arch_short = ARCH_LABELS.get(raw_arch, raw_arch.split(".")[-1][:10])
            if role in ("survivor", "general", "") and arch_short:
                tag = arch_short
            elif arch_short and arch_short != role and not role.startswith(arch_short):
                tag = f"{role}/{arch_short}"
            else:
                tag = role or "survivor"
            self.npc_list.insert("end", f"{name:18s} {tag}")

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
        if npc_id not in self.opened_npcs:
            self._open_session_for(npc_id, clear_log=False)
        else:
            self._refresh_live_choices()
            self._render_transcript()

    def _update_route_badge(self, route: Optional[str], is_open: bool = True) -> None:
        if not hasattr(self, "route_badge_lbl"):
            return
        if not is_open:
            self.route_badge_var.set("CLOSED")
            self.route_badge_lbl.configure(style="RouteClosed.TLabel")
            return
        r = str(route or "full_conversation")
        if r == "trader_conversation":
            self.route_badge_var.set("TRADER CONVO")
            self.route_badge_lbl.configure(style="RouteTrader.TLabel")
        elif r == "hostile_inline":
            self.route_badge_var.set("HOSTILE INLINE")
            self.route_badge_lbl.configure(style="RouteHostile.TLabel")
        else:
            self.route_badge_var.set("FULL CONVO")
            self.route_badge_lbl.configure(style="Route.TLabel")

    def _on_live_choices_configure(self, event: Any) -> None:
        width = int(getattr(event, "width", 0) or 0)
        if width < 120 or abs(width - self._last_choices_wrap_w) < 24:
            return
        self._last_choices_wrap_w = width
        if self.live_choices:
            self.root.after_idle(lambda: self._render_live_choices(self.live_choices))

    def _render_live_choices(self, choices: list[dict[str, Any]]) -> None:
        self.live_choices = list(choices or [])
        if not hasattr(self, "live_choices_frame"):
            return
        for child in self.live_choices_frame.winfo_children():
            child.destroy()
        def _short_src(s: str) -> str:
            return (
                s.replace("PNC.DialogueSuggestions", "Suggestions")
                .replace("TopicRegistry:DynamicTrading", "DT")
                .replace("TopicRegistry:ProjectHoomans", "PH")
                .replace("DialogueStories:", "Story:")
            )
        sources = sorted({_short_src(str(c.get("source") or "")) for c in self.live_choices if c.get("source")})
        self.choices_src_var.set(" · ".join(sources[:4]))
        if not self.live_choices:
            tk.Label(self.live_choices_frame, text="(no active choices)", bg=PANEL, fg=MUTED, font=("Sans", 8, "italic")).pack(anchor="w")
            return
        avail_w = self.live_choices_frame.winfo_width()
        if avail_w < 160:
            avail_w = max(420, self.root.winfo_width() - 620)
        self._last_choices_wrap_w = avail_w
        max_row_px = max(260, avail_w - 8)
        row_frame = None
        row_px = 0
        for ch in self.live_choices:
            lbl = str(ch.get("label") or ch.get("utterance") or ch.get("id") or "?")
            variant = str(ch.get("variant") or "default")
            st = {
                "story": "Story.TButton",
                "trader": "Trader.TButton",
                "warn": "Warn.TButton",
                "warning": "Warn.TButton",
                "danger": "Danger.TButton",
                "accent": "Accent.TButton",
            }.get(variant, "Chip.TButton")
            # Measure actual button width accurately so 2-3 wrapped pill rows never clip.
            est_px = max(64, len(lbl) * 7 + 26)
            if row_frame is None or (row_px > 0 and row_px + est_px > max_row_px):
                row_frame = tk.Frame(self.live_choices_frame, bg=PANEL)
                row_frame.pack(fill="x", anchor="w", pady=1)
                row_px = 0
            btn = ttk.Button(
                row_frame,
                text=lbl,
                style=st,
                command=lambda c=ch: self._click_live_choice(c),
            )
            btn.pack(side="left", padx=2, pady=1)
            actual_px = btn.winfo_reqwidth() + 6
            if row_px > 0 and row_px + actual_px > max_row_px:
                btn.pack_forget()
                row_frame = tk.Frame(self.live_choices_frame, bg=PANEL)
                row_frame.pack(fill="x", anchor="w", pady=1)
                btn = ttk.Button(
                    row_frame,
                    text=lbl,
                    style=st,
                    command=lambda c=ch: self._click_live_choice(c),
                )
                btn.pack(side="left", padx=2, pady=1)
                row_px = actual_px
            else:
                row_px += actual_px
        self.live_choices_frame.update_idletasks()

    def _refresh_live_choices(self) -> None:
        if not self.client or not self.active_npc_id:
            return
        try:
            res = self.client.send({"cmd": "GET_CHOICES", "npcId": self.active_npc_id})
        except RuntimeError:
            return
        npc = res.get("npc") or {}
        self._update_route_badge(npc.get("route"), bool(npc.get("sessionOpen", True)))
        self._render_live_choices(res.get("choices") or [])

    def _open_session_for(self, npc_id: str, clear_log: bool = False) -> None:
        if not self.client or not npc_id:
            return
        if clear_log:
            self.transcripts[npc_id] = []
        try:
            res = self.client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})
        except RuntimeError as exc:
            self._append_transcript("sys", f"open error: {exc}", None)
            return
        self.opened_npcs.add(npc_id)
        r = res.get("result") or {}
        tr = r.get("trace") or {}
        route = r.get("route") or tr.get("route") or "full_conversation"
        self._update_route_badge(route, True)
        role_lbl = (r.get("roleProfile") or {}).get("role") or "?"
        self._append_transcript(
            "sys",
            f"Conversation opened ({route}) — role={role_lbl} stance={tr.get('stance')} approval={tr.get('approval')}",
            None,
        )
        trace_line = (
            f"branch={tr.get('branch')}  pool={tr.get('chosenPool')}  var={tr.get('variant')}  "
            f"stance={tr.get('stance')}  mood={tr.get('mood')}  approval={tr.get('approval')}  src={tr.get('source')}"
        )
        self._append_transcript("npc", r.get("reply") or "", trace_line, npc_name=r.get("npcName") or npc_id)
        self._render_live_choices(r.get("choices") or [])
        self._sync_inspector()

    def _reopen_session(self) -> None:
        if self.active_npc_id:
            self._open_session_for(self.active_npc_id, clear_log=True)

    def _end_session(self) -> None:
        if not self.client or not self.active_npc_id:
            return
        try:
            res = self.client.send({"cmd": "END_SESSION", "npcId": self.active_npc_id})
        except RuntimeError as exc:
            self._append_transcript("sys", f"end error: {exc}", None)
            return
        r = res.get("result") or {}
        self._record_reply(r.get("playerSay") or "Goodbye.", r)

    def _click_live_choice(self, choice: dict[str, Any]) -> None:
        if not self.client or not self.active_npc_id:
            return
        if choice.get("kind") == "reopen":
            self._open_session_for(self.active_npc_id, clear_log=False)
            return
        try:
            res = self.client.send({
                "cmd": "CLICK_CHOICE",
                "npcId": self.active_npc_id,
                "choice": choice,
                "explain": True,
            })
        except RuntimeError as exc:
            self._append_transcript("sys", f"choice error: {exc}", None)
            return
        r = res.get("result") or {}
        if r.get("systemNote"):
            self._append_transcript("sys", str(r["systemNote"]), None)
            self._render_live_choices(r.get("choices") or [])
            return
        self._record_reply(str(r.get("playerSay") or choice.get("utterance") or choice.get("label") or ""), r)

    def _format_affect_strip(self, npc: dict[str, Any], trace: Optional[dict[str, Any]] = None) -> str:
        tr = trace if isinstance(trace, dict) else {}
        pad = tr.get("pad") or npc.get("pad") or {}
        v = float(pad.get("v") or 0.0)
        a = float(pad.get("a") or 18.0)
        d = float(pad.get("d") or 0.0)
        feel = str(tr.get("feeling") or npc.get("feeling") or "calm")
        inten = str(tr.get("feelingIntensity") or npc.get("feelingIntensity") or "mild")
        gist = tr.get("gist") if isinstance(tr.get("gist"), dict) else (npc.get("gist") if isinstance(npc.get("gist"), dict) else None)
        if gist and gist.get("unresolvedOffense"):
            gtxt = f"{gist.get('unresolvedOffense')} x{int(gist.get('offenseCount') or 1)} (t={int(gist.get('tension') or 0)})"
        elif gist and gist.get("lastGoodTurnTag"):
            gtxt = f"+{gist.get('lastGoodTurnTag')}"
        else:
            gtxt = "none"
        voc = tr.get("vocative") or npc.get("vocative") or "-"
        esc = tr.get("escalationAction")
        esc_bit = f" | esc={esc}" if esc else ""
        return f"PAD: V={v:+.1f} A={a:.1f} D={d:+.1f} | {feel} ({inten}) | gist: {gtxt} | voc: {voc!r}{esc_bit}"

    def _apply_live_npc_telemetry(self, npc: dict[str, Any], trace: Optional[dict[str, Any]] = None) -> None:
        if not isinstance(npc, dict):
            return
        tr = trace if isinstance(trace, dict) else {}
        bond = npc.get("bond") if isinstance(npc.get("bond"), dict) else {}
        app_val = tr.get("approval") if tr.get("approval") is not None else bond.get("approval", 0)
        resp_val = tr.get("respect") if tr.get("respect") is not None else bond.get("respect", 0)
        fam_val = tr.get("familiarity") if tr.get("familiarity") is not None else bond.get("familiarity", 0)
        self.approval_var.set(int(round(float(app_val or 0))))
        self.respect_var.set(int(round(float(resp_val or 0))))
        self.familiarity_var.set(int(round(float(fam_val or 0))))
        mood_val = str(tr.get("mood") or npc.get("mood") or npc.get("legacyMood") or "calm")
        self.mood_var.set(mood_val)
        feel = str(tr.get("feeling") or npc.get("feeling") or "calm")
        inten = str(tr.get("feelingIntensity") or npc.get("feelingIntensity") or "mild")
        self.feeling_var.set(f"{feel} ({inten})")
        if tr.get("stance") or npc.get("stance"):
            self.stance_var.set(str(tr.get("stance") or npc.get("stance")))
        self.affect_strip_var.set(self._format_affect_strip(npc, tr))

    def _clear_chat_keep_gist(self) -> None:
        if not self.client or not self.active_npc_id:
            return
        try:
            res = self.client.send({"cmd": "CLEAR_CHAT", "npcId": self.active_npc_id})
        except RuntimeError as exc:
            self._append_transcript("sys", f"clear chat error: {exc}", None)
            return
        self.transcripts[self.active_npc_id] = []
        gist = res.get("gist") if isinstance(res.get("gist"), dict) else None
        ginfo = (
            f"retained gist={gist.get('unresolvedOffense')} x{gist.get('offenseCount')}"
            if (gist and gist.get("unresolvedOffense"))
            else (f"retained goodDeed={gist.get('lastGoodTurnTag')}" if (gist and gist.get("lastGoodTurnTag")) else "no active gist")
        )
        self._append_transcript("sys", f"— Chat cleared (Keep Gist: {ginfo}) —", None)
        if isinstance(res.get("npc"), dict):
            self._apply_live_npc_telemetry(res["npc"], {"gist": gist})
        self._sync_inspector()
        self._refresh_live_choices()

    def _advance_time(self, hours: int) -> None:
        if not self.client or not self.active_npc_id:
            return
        try:
            res = self.client.send({"cmd": "ADVANCE_TIME", "npcId": self.active_npc_id, "hours": hours})
        except RuntimeError as exc:
            self._append_transcript("sys", f"advance time error: {exc}", None)
            return
        npc = res.get("npc") if isinstance(res.get("npc"), dict) else {}
        pad = npc.get("pad") if isinstance(npc.get("pad"), dict) else {}
        self._append_transcript(
            "sys",
            f"— Advanced +{hours}h (Day {res.get('day')}, {float(res.get('timeOfDay') or 0):.1f}h) · "
            f"PAD V={float(pad.get('v') or 0):+.1f} A={float(pad.get('a') or 18):.1f} D={float(pad.get('d') or 0):+.1f} · "
            f"feeling={npc.get('feeling', 'calm')}({npc.get('feelingIntensity', 'mild')}) —",
            None,
        )
        self._apply_live_npc_telemetry(npc)
        self._sync_inspector()
        self._refresh_live_choices()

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
        voice_reg = str(npc.get("voiceRegister") or "")
        verbosity = str(npc.get("verbosity") or "")
        top_pers = str(npc.get("topPersonality") or "")
        voice_bit = f" · voice: {voice_reg}/{verbosity}" if voice_reg else ""
        if top_pers:
            voice_bit += f" ({top_pers})"
        self.subheader_var.set(
            f"{npc.get('archetypeID', 'general')} · {npc.get('role', 'survivor')} · "
            f"hometown: {npc.get('hometown', '?')} · faction: {npc.get('factionID') or 'none'} · "
            f"stance: {npc.get('stance', 'neutral')}{voice_bit}"
        )
        self.npc_role_var.set(str(npc.get("role") or "settler"))
        self.mood_var.set(str(npc.get("mood") or "calm"))
        self._update_route_badge(npc.get("route"), bool(npc.get("sessionOpen", True)))
        self.stance_var.set(str(npc.get("stance") or "neutral"))
        self.style_var.set(str(npc.get("socialStyle") or "neutral"))
        self.bond_kind_var.set(str(npc.get("sandboxBond") or "none"))
        self.injured_var.set(bool(npc.get("injured")))
        self.approval_var.set(int(round(float(bond.get("approval") or 0))))
        self.respect_var.set(int(round(float(bond.get("respect") or 0))))
        self.familiarity_var.set(int(round(float(bond.get("familiarity") or 0))))
        self._apply_live_npc_telemetry(npc)
        traits = npc.get("traits") or []
        self.traits_var.set(", ".join(str(t) for t in traits) if isinstance(traits, list) else "")
        self.power_var.set(bool(world.get("power", True)))
        self.water_var.set(bool(world.get("water", True)))
        self.night_var.set(bool(world.get("isNight", False)))
        self.weather_var.set(str(world.get("weather") or "clear"))
        self.horde_var.set(str(world.get("hordePhase") or "none"))
        self.tod_var.set(float(world.get("timeOfDay") if world.get("timeOfDay") is not None else 12.0))
        self.day_var.set(int(world.get("day") if world.get("day") is not None else 2))
        self.zombies_var.set(int(world.get("nearbyZombies") or 0))
        self.group_size_var.set(int(world.get("groupSize") or 1))
        self.rain_var.set(bool(world.get("raining")))
        self.fog_var.set(bool(world.get("foggy")))
        self.snow_var.set(bool(world.get("snowing")))
        self.wind_var.set(bool(world.get("wind")))
        self.hot_var.set(bool(world.get("hot")))
        self.cold_var.set(bool(world.get("cold")))
        self.ctx_overrides = st.get("ctxOverrides") if isinstance(st.get("ctxOverrides"), dict) else {}
        self.tok_overrides = st.get("tokOverrides") if isinstance(st.get("tokOverrides"), dict) else {}
        self.effective_ctx = st.get("effectiveContext") if isinstance(st.get("effectiveContext"), dict) else {}
        self.effective_tok = st.get("effectiveTokens") if isinstance(st.get("effectiveTokens"), dict) else {}
        self.in_settlement_var.set(bool(world.get("placeInSettlement")))
        self.bonded_kin_var.set(bool(world.get("hasBondedGroupKin")))
        self._refresh_dynamic_tabs()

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
            if path in ("npc.role", "npc.stance", "npc.mood", "bond.approval", "ctx.role", "ctx.hostile", "ctx.isTrader"):
                self._refresh_live_choices()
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
        self.opened_npcs = set()
        self.edit_log = {}
        self.last_utterance = {}
        self.last_event = {}
        self._sync_inspector()
        if self.active_npc_id:
            self._open_session_for(self.active_npc_id, clear_log=True)
        else:
            self._render_transcript()
        self.ram_note_var.set("Sandbox reverted to original save snapshot.")

    def _reload_lua(self) -> None:
        if not self.client:
            return
        try:
            res = self.client.send({"cmd": "RELOAD"})
            ld = res.get("loaded") or {}
            self.client.loaded = ld
            if hasattr(self, "_lex_entries"):
                self._lex_entries = []
                if hasattr(self, "nb") and hasattr(self, "_lexicons_tab") and self.nb.select() == str(self._lexicons_tab):
                    self._refresh_lexicons()
            err_count = len(ld.get("loadErrors") or [])
            nlu = ld.get("nlu") or {}
            if self.snapshot:
                self.status_var.set(
                    f"{self.snapshot['meta']['npcCount']} NPCs | {ld.get('packs', 0)} packs | "
                    f"{ld.get('pools', 0)} pools | {ld.get('stories', 0)} stories | "
                    f"NLU {nlu.get('concepts', 0)}c/{nlu.get('patterns', 0)}p | {err_count} errs"
                )
            self._append_transcript(
                "sys",
                f"Hot-reloaded {ld.get('packs', 0)} packs / {ld.get('pools', 0)} pools / {ld.get('stories', 0)} stories / NLU {nlu.get('concepts', 0)}c/{nlu.get('patterns', 0)}p ({err_count} errs).",
                None,
            )
            self._load_catalog()
            self._refresh_live_choices()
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
        last_ev = self.last_event.get(self.active_npc_id)
        last_say = self.last_utterance.get(self.active_npc_id)
        if last_ev and last_ev.get("emote"):
            parts.extend(["--emote", str(last_ev["emote"])])
        elif last_ev and last_ev.get("pool"):
            parts.extend(["--pool", str(last_ev["pool"])])
            if last_ev.get("role"):
                parts.extend(["--role", str(last_ev["role"])])
        elif last_say:
            parts.extend(["--say", last_say])
        parts.extend(["--explain", "--json"])
        return " ".join(shlex.quote(p) for p in parts)

    def build_scenario_dict(self) -> dict[str, Any]:
        if not self.snapshot or not self.active_npc_id:
            return {}
        sc: dict[str, Any] = {
            "save": str(self.snapshot["meta"].get("saveName") or ""),
            "npc": self.active_npc_id,
            "sets": dict(sorted((self.edit_log.get(self.active_npc_id) or {}).items())),
        }
        last_ev = self.last_event.get(self.active_npc_id)
        last_say = self.last_utterance.get(self.active_npc_id)
        if last_ev and last_ev.get("emote"):
            sc["emote"] = str(last_ev["emote"])
        elif last_ev and last_ev.get("pool"):
            sc["pool"] = str(last_ev["pool"])
            if last_ev.get("role"):
                sc["role"] = str(last_ev["role"])
        elif last_say:
            sc["say"] = last_say
        return sc

    def _save_scenario(self) -> None:
        sc = self.build_scenario_dict()
        if not sc:
            self.ram_note_var.set("Select a save & NPC before saving a scenario.")
            return
        scen_dir = HERE / "scenarios"
        scen_dir.mkdir(parents=True, exist_ok=True)
        path = filedialog.asksaveasfilename(
            title="Save Convo Sandbox Scenario",
            initialdir=str(scen_dir),
            defaultextension=".json",
            filetypes=[("JSON scenario", "*.json")],
        )
        if not path:
            return
        sc["name"] = Path(path).stem
        Path(path).write_text(json.dumps(sc, indent=2) + "\n", encoding="utf-8")
        self.ram_note_var.set(f"Saved scenario: {Path(path).name}")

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

    @staticmethod
    def _format_ac_chip(item: dict[str, Any], raw_input: str) -> str:
        # Prefer authoritative chipTitle emitted by Lua Autocomplete.FormatChipTitle.
        if item.get("chipTitle"):
            return str(item["chipTitle"])
        label = str(item.get("label") or "")
        kind = item.get("kind")
        if kind == "inventory":
            return f"[{label}]"
        if kind == "autocorrect":
            return f"~{label}"
        if kind == "participant":
            return f"@{label}"
        if kind == "node":
            return f"» {label}"
        typed = raw_input.strip().lower()
        if len(typed) >= 3 and label.lower().startswith(typed):
            rest = label[len(typed):].lstrip()
            if rest:
                return f"+ {rest}"
        return label

    def _on_msg_key_release(self, event: Any) -> None:
        if getattr(event, "keysym", "") in ("Return", "Tab", "Shift_L", "Shift_R", "Control_L", "Control_R", "Alt_L", "Alt_R"):
            return
        if self._ac_after_id:
            try:
                self.root.after_cancel(self._ac_after_id)
            except tk.TclError:
                pass
        self._ac_after_id = self.root.after(60, self._refresh_autocomplete)

    def _on_msg_tab(self, _event: Any) -> str:
        if self._ac_items:
            self._apply_autocomplete(self._ac_items[0])
            return "break"
        return ""

    def _clear_autocomplete(self) -> None:
        self._ac_items = []
        if hasattr(self, "ac_chips_frame"):
            for child in self.ac_chips_frame.winfo_children():
                child.destroy()
        self.ac_status_var.set("")

    def _refresh_autocomplete(self) -> None:
        self._ac_after_id = None
        if not self.client or not self.active_npc_id:
            self._clear_autocomplete()
            return
        raw = self.msg_entry.get()
        if not raw.strip():
            self._clear_autocomplete()
            return
        try:
            res = self.client.send({"cmd": "AUTOCOMPLETE", "npcId": self.active_npc_id, "text": raw, "limit": 4})
        except RuntimeError as exc:
            self.ac_status_var.set(f"ac err: {exc}")
            return
        ac = res.get("autocomplete") or {}
        items = ac.get("items") or []
        self._ac_items = items
        for child in self.ac_chips_frame.winfo_children():
            child.destroy()
        for it in items:
            title = self._format_ac_chip(it, raw)
            pct = int(round(float(it.get("confidence") or 0) * 100))
            tag = it.get("action") or it.get("intent") or it.get("kind") or ""
            label_txt = f"{title} ({pct}%)" if pct > 0 else title
            btn = ttk.Button(
                self.ac_chips_frame,
                text=label_txt,
                style="Chip.TButton",
                command=lambda item=it: self._apply_autocomplete(item),
            )
            btn.pack(side="left", padx=2)
            btn.bind("<Enter>", lambda _e, item=it, p=pct, tg=tag: self.ac_status_var.set(
                f"{item.get('replacement', '')} [{p}% {tg}]" if p > 0 else f"{item.get('replacement', '')} [{item.get('kind', '')}]"
            ))
        pinfo = ac.get("parse")
        if isinstance(pinfo, dict):
            pct = int(round(float(pinfo.get("confidence") or 0) * 100))
            self.ac_status_var.set(f"parse: {pinfo.get('action') or pinfo.get('intent') or '?'} {pct}%")
        elif items:
            self.ac_status_var.set("Tab: accept")
        else:
            self.ac_status_var.set("")

    def _apply_autocomplete(self, item: dict[str, Any]) -> None:
        rep = str(item.get("replacement") or "")
        if not rep:
            return
        self.msg_entry.delete(0, "end")
        self.msg_entry.insert(0, rep)
        self.msg_entry.icursor("end")
        self.msg_entry.focus_set()
        self._refresh_autocomplete()

    def _on_broadcast_preset_selected(self, _event: Any = None) -> None:
        preset = self._broadcast_presets.get(self.broadcast_preset_var.get())
        if preset:
            self.broadcast_channel_var.set(preset[0])
            self.broadcast_line_var.set(preset[1])

    def _fire_broadcast(self) -> None:
        if not self.client or not self.active_npc_id:
            return
        ch = self.broadcast_channel_var.get().strip() or "Triple-N"
        line = self.broadcast_line_var.get().strip()
        if not line:
            return
        try:
            res = self.client.send({
                "cmd": "INJECT_BROADCAST",
                "npcId": self.active_npc_id,
                "channel": ch,
                "line": line,
                "immediate": True,
                "force": True,
            })
        except RuntimeError as exc:
            self._append_transcript("sys", f"broadcast error: {exc}", None)
            return
        dig = res.get("digest") or {}
        reacts = res.get("reactions") or {}
        r0 = reacts.get(self.active_npc_id) if isinstance(reacts, dict) else None
        pad = (r0.get("pad") if isinstance(r0, dict) else None) or {}
        feel = (r0.get("feeling") or r0.get("hintFeeling") or "calm") if isinstance(r0, dict) else "calm"
        self._append_transcript(
            "sys",
            f"— [BROADCAST {dig.get('channel') or ch}] theme={dig.get('theme')} place={dig.get('place') or '-'} "
            f"| {dig.get('excerpt') or line} | feel={feel} "
            f"PAD({float(pad.get('v') or 0):+.1f},{float(pad.get('a') or 0):.0f},{float(pad.get('d') or 0):+.1f}) —",
            None,
        )
        if isinstance(res.get("npc"), dict):
            self._apply_live_npc_telemetry(res["npc"])
        self._sync_inspector()

    def _send_from_entry(self) -> None:
        text = self.msg_entry.get().strip()
        if not text:
            return
        self.msg_entry.delete(0, "end")
        self._clear_autocomplete()
        self._send_message(text)

    def _send_message(self, text: str) -> None:
        if not self.client or not self.active_npc_id:
            return
        self.last_utterance[self.active_npc_id] = text
        self.last_event.pop(self.active_npc_id, None)
        try:
            res = self.client.send({"cmd": "SAY", "npcId": self.active_npc_id, "text": text, "explain": True})
        except RuntimeError as exc:
            self._append_transcript("sys", f"error: {exc}", None)
            return
        self._record_reply(text, res["result"])

    def _record_reply(self, prompt_label: str, r: dict[str, Any]) -> None:
        tr = r.get("trace") or {}
        pinfo = tr.get("parse")
        ptag = ""
        if isinstance(pinfo, dict):
            pct = int(round(float(pinfo.get("confidence") or 0) * 100))
            ptag = f"  parse={pinfo.get('action') or pinfo.get('intent') or '?'}({pct}%)"
        dtag = ""
        deltas = tr.get("deltas") or r.get("deltas")
        if isinstance(deltas, dict):
            dparts = [f"{k[:3]}={int(deltas[k]):+d}" for k in ("approval", "respect", "familiarity") if deltas.get(k)]
            if dparts:
                dtag = "  Δ(" + ",".join(dparts) + ")"
        pad_info = tr.get("pad") if isinstance(tr.get("pad"), dict) else None
        pad_tag = (
            f"  PAD({float(pad_info.get('v') or 0):+.1f},{float(pad_info.get('a') or 0):.0f},{float(pad_info.get('d') or 0):+.1f})"
            if pad_info else ""
        )
        feel_tag = f"  feel={tr.get('feeling')}({tr.get('feelingIntensity') or 'mild'})" if tr.get("feeling") else ""
        esc_tag = f"  esc={tr.get('escalationAction')}" if tr.get("escalationAction") else ""
        trace_line = (
            f"branch={tr.get('branch') or '-'}  pool={tr.get('chosenPool')}  var={tr.get('variant')}  "
            f"stance={tr.get('stance')}  mood={tr.get('mood')}  approval={tr.get('approval')}{feel_tag}{pad_tag}{esc_tag}  "
            f"src={tr.get('source')}{ptag}{dtag}"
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
        self.active_pool_id = tr.get("chosenPool") or self.active_pool_id
        if prompt_label:
            self._append_transcript("player", prompt_label, None)
        self._append_transcript("npc", r["reply"], trace_line, npc_name=r["npcName"], explain=explain_text)
        if r.get("closed"):
            reason = r.get("closedReason") or "closed"
            self._append_transcript("sys", f"— Conversation ended ({reason}) —", None)
        if isinstance(r.get("choices"), list):
            self._render_live_choices(r["choices"])
        npc_state = r.get("npc")
        if isinstance(npc_state, dict):
            self._apply_live_npc_telemetry(npc_state, tr)
            self._update_route_badge(npc_state.get("route"), bool(npc_state.get("sessionOpen", not r.get("closed"))))
            self._sync_inspector()
            self._apply_live_npc_telemetry(npc_state, tr)
        if self.field_active_pool_var.get():
            self._fields_dirty = True
            if hasattr(self, "nb") and self.nb.select() == str(self._fields_tab):
                self._render_dynamic_fields()
        if self.tok_active_pool_var.get():
            self._tokens_dirty = True
            if hasattr(self, "nb") and self.nb.select() == str(self._tokens_tab):
                self._render_dynamic_tokens()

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
