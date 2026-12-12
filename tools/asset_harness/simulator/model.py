"""Deterministic radio state and command reducer."""

from __future__ import annotations

from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any, Mapping

from ..core.modular import render_modular
from ..core.project import load_project, project_workspace
from ..core.runtime_manifest import DEFAULT_CONDITION_TIERS, default_interaction_policy, semantic_action
from .catalog import ControlSpec, DeviceGeometry, DeviceSpec, normalize_variant, with_semantic_controls
from .registry import PROJECT_ROOT, project_path_for_device


SCHEMA_VERSION = 1
MAX_EVENT_LOG = 100
HOME_ITEMS = ("Contacts", "Settings")
DEFAULT_APPS = (
    {"id": "psychopatzcore:contacts", "label": "CONTACTS", "icon": "icon_contacts", "page": "contacts", "order": 20},
    {"id": "psychopatzcore:settings", "label": "SETTINGS", "icon": "icon_settings", "page": "settings", "order": 90},
)
SETTINGS_ACTIONS = (
    {"id": "layout", "icon": "icon_settings", "label": "CHANGE LAYOUT"},
    {"id": "zoom_in", "icon": "icon_plus", "label": "ZOOM +"},
    {"id": "zoom_out", "icon": "icon_minus", "label": "ZOOM -"},
    {"id": "reset", "icon": "icon_home", "label": "RESET ZOOM"},
    {"id": "fit", "icon": "icon_settings", "label": "FIT SCREEN"},
    {"id": "show_more", "icon": "icon_plus", "label": "SHOW MORE BODY"},
    {"id": "show_less", "icon": "icon_minus", "label": "HIDE MORE BODY"},
)
CONTACTS = ("Emergency Broadcast", "Valley Station", "Riverside Relay")


@dataclass
class RadioState:
    device_id: str
    variant: str = "clean"
    condition: int = 10
    condition_max: int = 10
    powered: bool = False
    volume: int = 5
    channel: int = 1
    frequency_khz: int = 88200
    mic_muted: bool = False
    signal: str = "none"
    page: str = "home"
    page_stack: list[str] = field(default_factory=lambda: ["home"])
    menu_index: int = 0
    battery: int = 82
    transmitting: bool = False
    ptt_held: bool = False
    pressed_controls: list[str] = field(default_factory=list)
    knobs: dict[str, int] = field(default_factory=lambda: {"volume": 5, "channel": 1})
    leds: dict[str, str] = field(default_factory=lambda: {"pwr": "off", "rx": "off", "tx": "off"})
    closed: bool = False
    clock_ms: int = 0
    last_event: str = "reset"
    event_log: list[dict[str, Any]] = field(default_factory=list)


class RadioSimulator:
    """Owns all mutable simulator state and exposes command/query methods."""

    def __init__(self, device_id: str = "walkie_1", *, variant: str = "clean", project_path: Path | None = None) -> None:
        if project_path is None:
            project_path = project_path_for_device(device_id)
            if project_path is None:
                raise FileNotFoundError(
                    f"no canonical radio pilot project exists for device {device_id!r}"
                )
        self.project_path = Path(project_path).expanduser().resolve() if project_path is not None else None
        if self.project_path is not None and self.project_path.parent == PROJECT_ROOT and not self.project_path.name.endswith("_pilot.json"):
            raise ValueError(
                f"legacy radio project is retired: {self.project_path.name}; "
                "use the canonical *_pilot.json project"
            )
        self.project = load_project(self.project_path) if self.project_path is not None else None
        if self.project is None:
            raise ValueError("RadioSimulator requires a canonical pilot project")
        if self.project is not None:
            device_id = str(self.project.get("project_id") or device_id)
        self.apps: list[dict[str, Any]] = [dict(app) for app in DEFAULT_APPS]
        self.state = RadioState(device_id=device_id, variant=normalize_variant(variant))
        self._validate_state()

    def register_app(self, app_id: str, label: str, *, icon: str = "icon_radio_call", page: str = "custom", order: int = 50) -> None:
        """Register an extension app (e.g. DynamicTrading 'TRADERS') for preview."""

        self.apps = [app for app in self.apps if app["id"] != app_id]
        self.apps.append({
            "id": str(app_id),
            "label": str(label),
            "icon": str(icon),
            "page": str(page),
            "order": int(order),
        })
        self.apps.sort(key=lambda item: (int(item.get("order", 50)), str(item.get("label", ""))))

    def resolve_condition_variant(self, condition: int | None = None, condition_max: int | None = None) -> str:
        """Resolve item condition ratio through the same condition_tiers contract as Lua."""

        cond = self.state.condition if condition is None else int(condition)
        max_cond = self.state.condition_max if condition_max is None else int(condition_max)
        ratio = max(0.0, min(1.0, cond / max(1, max_cond)))
        tiers = (self.project.get("condition_tiers") if self.project else None) or list(DEFAULT_CONDITION_TIERS)
        sorted_tiers = sorted(tiers, key=lambda item: (-float(item.get("min_ratio", 0.0)), str(item.get("id", ""))))
        for tier in sorted_tiers:
            if ratio >= float(tier.get("min_ratio", 0.0)):
                return normalize_variant(str(tier.get("variant") or tier.get("id") or "pristine"))
        return "worn" if ratio < 0.65 else "clean"

    def screen_view(self, *, scale: float = 0.55) -> dict[str, Any]:
        """Return the Lua-parity screen descriptor (title, subtitle, rows, icons)."""

        if not self.state.powered:
            return {
                "powered": False,
                "page": self.state.page,
                "title": "POWER OFF",
                "subtitle": "Press Power",
                "rows": [],
                "preferred_rows": 0,
                "selected_index": 0,
                "active": False,
            }
        page = self.state.page
        status_line = "RADIO READY" if self.state.powered else "RADIO OFF"
        if page == "home":
            rows = [
                {
                    "label": str(app.get("label") or app.get("id") or "").upper(),
                    "icon": app.get("icon"),
                    "selected": index == self.state.menu_index,
                }
                for index, app in enumerate(self.apps)
            ]
            return {
                "powered": True,
                "page": "home",
                "title": "HOME",
                "subtitle": status_line,
                "rows": rows,
                "preferred_rows": 3,
                "selected_index": self.state.menu_index,
                "active": self.state.powered,
            }
        if page == "contacts":
            rows = [
                {
                    "label": name,
                    "icon": "icon_radio_call",
                    "selected": index == self.state.menu_index,
                }
                for index, name in enumerate(CONTACTS)
            ]
            return {
                "powered": True,
                "page": "contacts",
                "title": "CONTACTS",
                "subtitle": status_line,
                "rows": rows,
                "preferred_rows": 2,
                "selected_index": self.state.menu_index,
                "active": self.state.powered,
            }
        if page == "tuner":
            vol_pct = int(round(self.state.volume * 10))
            freq_mhz = f"{self.state.frequency_khz / 1000.0:.1f} MHz"
            rows = [
                {"label": f"FREQ: {freq_mhz}", "icon": "icon_scan", "selected": self.state.menu_index == 0},
                {"label": "TUNE -0.2 MHz", "icon": "icon_minus", "selected": self.state.menu_index == 1},
                {"label": f"VOL: {vol_pct}%", "icon": "icon_speaker" if vol_pct > 0 else "icon_mute", "selected": self.state.menu_index == 2},
                {"label": "MIC: MUTED" if self.state.mic_muted else "MIC: LIVE", "icon": "icon_mic", "selected": self.state.menu_index == 3},
            ]
            return {
                "powered": True,
                "page": "tuner",
                "title": "TUNER",
                "subtitle": f"BAT {self.state.battery}%  {freq_mhz}",
                "rows": rows,
                "preferred_rows": 3,
                "selected_index": self.state.menu_index,
                "active": self.state.powered,
            }
        if page == "settings":
            rows = [
                {
                    "label": action["label"],
                    "icon": action["icon"],
                    "selected": index == self.state.menu_index,
                }
                for index, action in enumerate(SETTINGS_ACTIONS)
            ]
            return {
                "powered": True,
                "page": "settings",
                "title": "SETTINGS",
                "subtitle": f"SCALE {scale:.1f}",
                "rows": rows,
                "preferred_rows": 3,
                "selected_index": self.state.menu_index,
                "active": self.state.powered,
            }
        return {
            "powered": True,
            "page": page,
            "title": CONTACTS[0] if page == "contact_detail" else page.upper(),
            "subtitle": "online" if page == "contact_detail" else status_line,
            "rows": [
                {"label": "STATUS: online", "icon": None, "selected": False},
                {"label": "CENTER: BACK", "icon": None, "selected": True},
            ],
            "preferred_rows": 2,
            "selected_index": 0,
            "active": self.state.powered,
        }

    @staticmethod
    def _rect_value(value: Any) -> tuple[int, int, int, int] | None:
        """Read a project rectangle without making callers know its encoding."""

        if isinstance(value, Mapping):
            value = [value.get(key) for key in ("x", "y", "w", "h")]
        if not isinstance(value, (list, tuple)) or len(value) != 4:
            return None
        try:
            rect = tuple(int(item) for item in value)
        except (TypeError, ValueError):
            return None
        if rect[2] <= 0 or rect[3] <= 0:
            return None
        return rect  # type: ignore[return-value]

    def _mask_rect(self, *mask_ids: str) -> tuple[int, int, int, int] | None:
        if self.project is None:
            return None
        masks = self.project.get("masks") or {}
        for mask_id in mask_ids:
            record = masks.get(mask_id)
            if not isinstance(record, Mapping):
                continue
            rect = self._rect_value(record.get("nonzero_bounds") or record.get("declared_bounds"))
            if rect is not None:
                return rect
        return None

    def _project_lcd_geometry(self) -> tuple[tuple[int, int, int, int], tuple[int, int, int, int]]:
        """Return physical aperture/content rectangles from the modular project.

        W5's authored project predates the top-level ``lcd`` fields and stores
        the precise source-canvas geometry in its LCD masks. Prefer explicit
        project geometry, then the modular LCD component, then those masks so
        the GUI and headless reducer consume the same source of truth.
        """

        if self.project is None:
            raise ValueError("project LCD geometry requested without a project")
        canvas = self.project.get("canvas") or {}
        canvas_rect = (0, 0, int(canvas.get("width", 1)), int(canvas.get("height", 1)))
        lcd = self.project.get("lcd") or {}
        aperture = self._rect_value(lcd.get("aperture"))
        content = self._rect_value(lcd.get("content"))

        modular = self.project.get("modular") or {}
        components = modular.get("components") or {}
        lcd_component = components.get("lcd")
        if isinstance(lcd_component, Mapping):
            aperture = aperture or self._rect_value(lcd_component.get("hitbox") or lcd_component.get("rect"))
            content = content or self._rect_value(lcd_component.get("content") or lcd_component.get("content_rect"))

        aperture = aperture or self._mask_rect("lcd_socket_v2", "lcd_socket", "lcd_aperture")
        content = content or self._mask_rect("lcd_face_v2", "lcd_face", "lcd_content")
        aperture = aperture or content or canvas_rect
        content = content or aperture
        return aperture, content

    def _project_simulator_policy(self) -> Mapping[str, Any]:
        """Return optional simulator-only visibility and control policy."""

        if self.project is None:
            return {}
        policy = self.project.get("simulator") or {}
        if isinstance(policy, Mapping) and policy:
            return policy

        device = self.project.get("device") or {}
        full_type = str(device.get("fullType") or device.get("model") or "")
        return default_interaction_policy(full_type)

    @property
    def device(self) -> DeviceSpec:
        if self.project is not None:
            device = self.project.get("device") or {}
            canvas = self.project.get("canvas") or {}
            chassis = (self.project.get("modular") or {}).get("chassis") or {}
            source = chassis.get("pristine") or {}
            image_value = source.get("image") if isinstance(source, Mapping) else None
            asset_path = Path(image_value) if image_value else None
            if asset_path is not None and not asset_path.is_absolute() and self.project_path is not None:
                asset_path = project_workspace(self.project_path, self.project) / asset_path
            if asset_path is None:
                asset_path = project_workspace(self.project_path, self.project) / "__missing_modular_chassis__.png"
            aperture, content = self._project_lcd_geometry()
            return DeviceSpec(
                id=str(self.project.get("project_id") or self.state.device_id),
                label=str(self.project.get("project_id") or self.state.device_id),
                family=str(device.get("family") or "walkie"),
                full_type=str(device.get("fullType") or ""),
                asset_path=asset_path or Path("."),
                lcd_rect=aperture,
                screen_content_rect=content,
                screen_sprite="screen_panel_green_compact",
                controls=self.geometry.controls if hasattr(self, "state") else (),
                source_width=int(canvas.get("width", 1)),
                source_height=int(canvas.get("height", 1)),
                source_layout="single_canvas",
            )
        raise RuntimeError("RadioSimulator has no canonical pilot project")

    @property
    def geometry(self) -> DeviceGeometry:
        """Return hitboxes and screen bounds for the active artwork half."""

        if self.project is not None:
            aperture, content = self._project_lcd_geometry()
            policy = self._project_simulator_policy()
            interactive = {str(item) for item in (policy.get("interactive_controls") or ())}
            controls: list[ControlSpec] = []
            for component_id, component in sorted(((self.project.get("modular") or {}).get("components") or {}).items()):
                if not isinstance(component, Mapping):
                    continue
                component_id = str(component_id)
                kind = str(component.get("kind") or "")
                if interactive and component_id not in interactive:
                    continue
                if kind == "led":
                    continue
                rect = component.get("hitbox") or component.get("rect")
                if rect is None:
                    continue
                controls.append(ControlSpec(
                    id=component_id,
                    label=str(component.get("label") or component_id),
                    action=self._semantic_action(
                        component.get("action") or component_id,
                        component_id,
                    ),
                    rect=tuple(int(value) for value in rect),
                    kind=kind or "momentary",
                    detents=int(component.get("detents") or 0),
                ))
            geometry = with_semantic_controls(DeviceGeometry(
                tuple(int(value) for value in aperture),
                tuple(int(value) for value in content),
                "screen_panel_green_compact",
                tuple(controls),
            ))
            self._validate_control_geometry(geometry.controls)
            return geometry
        raise RuntimeError("RadioSimulator has no canonical pilot project")

    @staticmethod
    def _semantic_action(value: Any, component_id: str | None = None) -> str:
        normalized = semantic_action(value, component_id)
        return {
            "power": "power_toggle",
            "ptt": "transmit_toggle",
            "up": "previous",
            "down": "next",
            "left": "previous",
            "right": "next",
        }.get(normalized, normalized)

    @staticmethod
    def _validate_control_geometry(controls: tuple[ControlSpec, ...]) -> None:
        """Reject ambiguous positive-area hitbox overlaps before dispatch."""

        for index, first in enumerate(controls):
            first_left, first_top, first_width, first_height = first.rect
            for second in controls[index + 1:]:
                second_left, second_top, second_width, second_height = second.rect
                overlap_width = min(first_left + first_width, second_left + second_width) - max(first_left, second_left)
                overlap_height = min(first_top + first_height, second_top + second_height) - max(first_top, second_top)
                if overlap_width > 0 and overlap_height > 0:
                    raise ValueError(
                        f"overlapping interactive hitboxes: {first.id!r} and {second.id!r}"
                    )

    def modular_state_selection(self) -> dict[str, str]:
        if self.project is None:
            return {}
        hidden = self.modular_hidden_components()
        selected: dict[str, str] = {}
        for component_id, component in sorted(((self.project.get("modular") or {}).get("components") or {}).items()):
            if not isinstance(component, Mapping):
                continue
            component_id = str(component_id)
            if component_id in hidden:
                continue
            states = component.get("states") or {}
            kind = str(component.get("kind") or "")
            if kind in {"power", "switch"}:
                # A real rocker still has a transient depressed state while the
                # pointer is down.  Keep the stable on/off state authoritative
                # after release, but use an authored pressed overlay when the
                # project provides one.
                if component_id in self.state.pressed_controls and "pressed" in states:
                    candidate = "pressed"
                else:
                    candidate = "on" if self.state.powered else "off"
            elif kind in {"hold", "ptt"}:
                candidate = "held" if self.state.ptt_held else "idle"
            elif kind in {"rotary", "knob"} or int(component.get("detents") or 0) > 0:
                candidate = self._rotary_state_name(str(component_id), component, states)
            elif component_id in self.state.pressed_controls:
                candidate = "pressed" if "pressed" in states else "idle"
            elif kind in {"led"}:
                led_id = str(component_id).strip().lower()
                led_alias = {
                    "pwr": "pwr",
                    "power": "pwr",
                    "pwr_led": "pwr",
                    "rx": "rx",
                    "rx_led": "rx",
                    "tx": "tx",
                    "tx_led": "tx",
                }.get(led_id, led_id)
                candidate = self.state.leds.get(led_alias, "off")
            else:
                candidate = "idle"
            if candidate not in states:
                candidate = next(iter(states), candidate)
            selected[str(component_id)] = candidate
        return selected

    def modular_hidden_components(self) -> frozenset[str]:
        """Return components the active simulator policy excludes from art."""

        if self.project is None:
            return frozenset()
        return frozenset(
            str(item)
            for item in (self._project_simulator_policy().get("hidden_components") or ())
        )

    def _rotary_state_name(self, component_id: str, component: Mapping[str, Any], states: Mapping[str, Any]) -> str:
        """Select a keyed rotary frame so wheel/drag events are visible."""

        frame_names = sorted(str(name) for name in states if str(name).startswith("frame_"))
        if not frame_names:
            return "idle" if "idle" in states else next(iter(states), "idle")
        knob_name = "channel" if component_id == "channel" or str(component.get("action", "")).lower() == "channel" else "volume"
        baseline = 1 if knob_name == "channel" else 5
        value = int(self.state.knobs.get(knob_name, baseline))
        return frame_names[(value - baseline) % len(frame_names)]

    def reset(self, *, device_id: str | None = None, variant: str | None = None) -> dict[str, Any]:
        next_device = device_id or self.state.device_id
        next_variant = normalize_variant(variant or self.state.variant)
        if device_id and device_id != self.state.device_id:
            raise ValueError("a project-backed simulator cannot switch device IDs")
        self.state = RadioState(device_id=next_device, variant=next_variant)
        return self.snapshot()

    def snapshot(self) -> dict[str, Any]:
        state = asdict(self.state)
        state["event_log"] = list(self.state.event_log)
        state["device"] = {
            "id": self.device.id,
            "label": self.device.label,
            "family": self.device.family,
            "full_type": self.device.full_type,
            "asset": str(self.device.asset_path),
            "asset_exists": self.device.asset_exists,
        }
        state["available_controls"] = [
            {
                "id": control.id,
                "label": control.label,
                "action": control.action,
                "kind": control.kind,
                "detents": control.detents or None,
                "pressed": control.id in self.state.pressed_controls,
            }
            for control in self.geometry.controls
        ]
        state["hardware"] = {
            "pressed_controls": list(self.state.pressed_controls),
            "ptt_held": self.state.ptt_held,
            "knobs": dict(self.state.knobs),
            "leds": dict(self.state.leds),
            "closed": self.state.closed,
        }
        state["screen"] = self.screen_lines()
        return {"schema_version": SCHEMA_VERSION, "state": state}

    def screen_lines(self) -> list[str]:
        if self.state.closed:
            return ["CLOSED", "", "Press Power to reopen"]
        if not self.state.powered:
            return ["POWER OFF", "", "Press Power"]
        header = f"CH {self.state.channel:02d}  VOL {self.state.volume:02d}"
        if self.state.signal == "found":
            signal = "SIGNAL ███"
        elif self.state.signal == "search":
            signal = "SEARCH ▒▒▒"
        else:
            signal = "NO SIGNAL"
        if self.state.page == "home":
            return [header, signal, *self._menu_lines(HOME_ITEMS)]
        if self.state.page == "contacts":
            return [header, "CONTACTS", *self._menu_lines(CONTACTS)]
        if self.state.page == "contact_detail":
            contact = CONTACTS[self.state.menu_index % len(CONTACTS)]
            return [header, "CONTACT", contact, "Back"]
        if self.state.page == "settings":
            settings = ("Volume", "Channel", "Signal", "Back")
            return [header, "SETTINGS", *self._menu_lines(settings)]
        return [header, self.state.page.upper(), "Back"]

    def dispatch(self, event: Mapping[str, Any]) -> dict[str, Any]:
        """Apply one bounded command and return the resulting snapshot.

        Commands are validated before mutation.  A failed command leaves the
        previous state intact and is reported as a structured error to callers.
        """

        if not isinstance(event, Mapping):
            raise ValueError("event must be a JSON object")
        event_type = str(event.get("event", event.get("type", ""))).strip().lower()
        if not event_type:
            raise ValueError("event requires an 'event' field")
        before = self.snapshot()
        try:
            if event_type in {"press", "button"}:
                self._press(str(event.get("control", event.get("action", ""))))
            elif event_type in {"pointer_down", "down"}:
                self._pointer_down(event)
            elif event_type in {"pointer_up", "up"}:
                self._pointer_up(event)
            elif event_type in {"pointer_move", "move"}:
                self._pointer_move(event)
            elif event_type in {"pointer_cancel", "cancel"}:
                self._pointer_cancel(event)
            elif event_type == "wheel":
                self._wheel(event)
            elif event_type in {"click", "hit_test"}:
                self._click(event)
            elif event_type in {"screen_click", "lcd_click"}:
                self._screen_click(event)
            elif event_type in {"set", "set_state"}:
                self._set_state(event)
            elif event_type == "tick":
                self._tick(event)
            elif event_type == "reset":
                self.reset(device_id=event.get("device_id"), variant=event.get("variant"))
            else:
                raise ValueError(f"unknown event type: {event_type}")
            self._validate_state()
        except Exception:
            self.state = self._state_from_snapshot(before)
            raise

        self.state.last_event = event_type
        self.state.event_log.append({"event": dict(event), "state": self._compact_state()})
        if len(self.state.event_log) > MAX_EVENT_LOG:
            del self.state.event_log[:-MAX_EVENT_LOG]
        return self.snapshot()

    def _press(self, control_or_action: str) -> None:
        value = control_or_action.strip()
        if not value:
            raise ValueError("press requires a control or action")
        control = self._control(value)
        action = control.action if control else {
            "power": "power_toggle",
            "ok": "select",
            "center": "select",
            "ptt": "transmit_toggle",
        }.get(value, value)
        if control is None and action not in {item.action for item in self.geometry.controls} and action not in {
            "back", "home", "menu", "select", "previous", "next", "power_toggle",
            "signal_cycle", "transmit_toggle", "volume_up", "volume_down", "channel_up", "channel_down",
        }:
            raise ValueError(f"unknown control or action: {value}")
        # ``press`` is the legacy discrete convenience.  It still traverses
        # the same down/up visual lifecycle for a hold control, but ends in a
        # released state before the command returns.
        if control is not None and self._is_hold_control(control):
            self._pointer_down({"control": control.id})
            self._pointer_up({"control": control.id})
        else:
            self._apply_action(action)

    def _control(self, value: str):
        return next((item for item in self.geometry.controls if item.id == value), None)

    @staticmethod
    def _is_hold_control(control: Any) -> bool:
        return control.kind in {"hold", "ptt"} or control.action in {"transmit_toggle", "ptt"}

    @staticmethod
    def _is_rotary_control(control: Any) -> bool:
        # Switches may expose two detents in project metadata, but they still
        # complete a normal down/up lifecycle. Only explicitly rotary hardware
        # captures drag/wheel input and suppresses the release action.
        return control.kind in {"rotary", "knob"}

    def _pointer_down(self, event: Mapping[str, Any]) -> None:
        control_id = str(event.get("control", "")).strip()
        control = self._control(control_id)
        if control is None:
            raise ValueError(f"unknown control: {control_id}")
        if control_id not in self.state.pressed_controls:
            self.state.pressed_controls.append(control_id)
        if self._is_hold_control(control):
            if not self.state.powered:
                return
            self.state.ptt_held = True
            self.state.transmitting = True
            self.state.leds["tx"] = "on"

    def _pointer_up(self, event: Mapping[str, Any]) -> None:
        control_id = str(event.get("control", "")).strip()
        control = self._control(control_id)
        if control is None:
            raise ValueError(f"unknown control: {control_id}")
        was_pressed = control_id in self.state.pressed_controls
        self.state.pressed_controls = [item for item in self.state.pressed_controls if item != control_id]
        if self._is_hold_control(control):
            self.state.ptt_held = False
            self.state.transmitting = False
            self.state.leds["tx"] = "off"
        elif was_pressed and not self._is_rotary_control(control):
            self._apply_action(control.action)

    def _pointer_move(self, event: Mapping[str, Any]) -> None:
        control_id = str(event.get("control", "")).strip()
        control = self._control(control_id)
        if control is None:
            raise ValueError(f"unknown control: {control_id}")
        if control_id not in self.state.pressed_controls:
            raise ValueError(f"pointer move requires captured control: {control_id}")
        if not self._is_rotary_control(control):
            return
        delta_value = event.get("delta", event.get("steps", event.get("dx", event.get("dy", 0))))
        self._wheel({"control": control_id, "delta": delta_value})

    def _pointer_cancel(self, event: Mapping[str, Any]) -> None:
        self.state.pressed_controls = []
        self.state.ptt_held = False
        self.state.transmitting = False
        self.state.leds["tx"] = "off"

    def _wheel(self, event: Mapping[str, Any]) -> None:
        control_id = str(event.get("control", "")).strip()
        control = self._control(control_id)
        if control is None:
            raise ValueError(f"unknown rotary control: {control_id}")
        try:
            delta = int(event.get("delta", event.get("steps", 0)))
        except (TypeError, ValueError) as error:
            raise ValueError("wheel delta must be an integer") from error
        if delta < -16 or delta > 16:
            raise ValueError("wheel delta must be between -16 and 16")
        if not self.state.powered or delta == 0:
            return
        action = control.action
        if action in {"volume", "volume_up", "volume_down"}:
            direction = 1 if delta > 0 else -1
            for _ in range(abs(delta)):
                self._apply_action("volume_up" if direction > 0 else "volume_down")
            self.state.knobs["volume"] = self.state.volume
            return
        if action in {"channel", "channel_up", "channel_down"}:
            direction = 1 if delta > 0 else -1
            for _ in range(abs(delta)):
                self._apply_action("channel_up" if direction > 0 else "channel_down")
            self.state.knobs["channel"] = self.state.channel
            return
        raise ValueError(f"control is not rotary: {control_id}")

    def _click(self, event: Mapping[str, Any]) -> None:
        try:
            x = float(event["x"])
            y = float(event["y"])
        except (KeyError, TypeError, ValueError) as error:
            raise ValueError("click requires numeric x and y in source-crop coordinates") from error
        for control in self.geometry.controls:
            left, top, width, height = control.rect
            if left <= x < left + width and top <= y < top + height:
                if self._is_hold_control(control):
                    self._pointer_down({"control": control.id})
                    self._pointer_up({"control": control.id})
                else:
                    self._apply_action(control.action)
                return
        raise ValueError(f"no control at source coordinate ({x:g}, {y:g})")

    def _screen_click(self, event: Mapping[str, Any]) -> None:
        try:
            x = float(event["x"])
            y = float(event["y"])
        except (KeyError, TypeError, ValueError) as error:
            raise ValueError("screen_click requires numeric x and y in source-crop coordinates") from error
        left, top, width, height = self.geometry.lcd_rect
        if not left <= x <= left + width or not top <= y <= top + height:
            raise ValueError(f"screen coordinate is outside the LCD ({x:g}, {y:g})")
        relative = (y - top) / max(1, height)
        if relative < 0.38:
            self._apply_action("previous")
        elif relative > 0.76:
            self._apply_action("next")
        else:
            self._apply_action("select")

    def _set_state(self, event: Mapping[str, Any]) -> None:
        field_name = str(event.get("field", "")).strip()
        if field_name == "variant":
            self.state.variant = normalize_variant(str(event.get("value", "")))
            return
        if field_name in {"condition", "condition_max"}:
            try:
                value = int(event.get("value"))
            except (TypeError, ValueError) as error:
                raise ValueError(f"{field_name} requires an integer value") from error
            if field_name == "condition_max":
                if value <= 0 or value > 1000:
                    raise ValueError("condition_max must be between 1 and 1000")
                self.state.condition_max = value
                self.state.condition = min(self.state.condition, value)
            else:
                if value < 0 or value > self.state.condition_max:
                    raise ValueError(f"condition must be between 0 and {self.state.condition_max}")
                self.state.condition = value
            self.state.variant = self.resolve_condition_variant()
            return
        if field_name in {"powered", "transmitting"}:
            value = event.get("value")
            if not isinstance(value, bool):
                raise ValueError(f"{field_name} requires a boolean value")
            setattr(self.state, field_name, value)
            if field_name == "powered" and not value:
                self.state.transmitting = False
                self.state.ptt_held = False
                self.state.leds["pwr"] = "off"
                self.state.leds["tx"] = "off"
                self.state.leds["rx"] = "off"
            elif field_name == "powered":
                self.state.leds["pwr"] = "on"
            return
        if field_name in {"volume", "channel", "battery"}:
            try:
                value = int(event.get("value"))
            except (TypeError, ValueError) as error:
                raise ValueError(f"{field_name} requires an integer value") from error
            limits = {"volume": (0, 10), "channel": (1, 99), "battery": (0, 100)}
            minimum, maximum = limits[field_name]
            if not minimum <= value <= maximum:
                raise ValueError(f"{field_name} must be between {minimum} and {maximum}")
            setattr(self.state, field_name, value)
            if field_name in {"volume", "channel"}:
                self.state.knobs[field_name] = value
            return
        if field_name == "signal":
            value = str(event.get("value", "")).strip().lower()
            if value not in {"none", "search", "found"}:
                raise ValueError("signal must be none, search, or found")
            self.state.signal = value
            self.state.leds["rx"] = "off" if value == "none" else "on"
            return
        if field_name == "page":
            value = str(event.get("value", "")).strip().lower()
            if value not in {"home", "contacts", "contact_detail", "settings", "tuner"}:
                raise ValueError("page must be home, contacts, tuner, or settings")
            self.state.page = value
            self.state.page_stack = ["home"] if value == "home" else ["home", value]
            self.state.menu_index = 0
            return
        if field_name == "leds":
            value = event.get("value")
            if not isinstance(value, Mapping):
                raise ValueError("leds requires an object of indicator states")
            allowed = {"off", "on", "blink", "pulse"}
            for key, indicator in value.items():
                indicator_value = str(indicator).lower()
                if indicator_value not in allowed:
                    raise ValueError(f"invalid LED state: {indicator_value}")
                self.state.leds[str(key)] = indicator_value
            return
        raise ValueError(f"unknown state field: {field_name}")

    def _tick(self, event: Mapping[str, Any]) -> None:
        try:
            milliseconds = int(event.get("ms", event.get("milliseconds", 0)))
        except (TypeError, ValueError) as error:
            raise ValueError("tick requires an integer ms value") from error
        if milliseconds < 0 or milliseconds > 60_000:
            raise ValueError("tick ms must be between 0 and 60000")
        self.state.clock_ms += milliseconds
        if self.state.powered and self.state.signal == "search" and milliseconds >= 200:
            self.state.signal = "found"
            self.state.leds["rx"] = "on"

    def _apply_action(self, action: str) -> None:
        if action == "power_toggle":
            if self.state.closed:
                self.state.closed = False
                self.state.powered = True
                self.state.leds["pwr"] = "on"
                return
            self.state.powered = not self.state.powered
            self.state.leds["pwr"] = "on" if self.state.powered else "off"
            if not self.state.powered:
                self.state.transmitting = False
                self.state.ptt_held = False
                self.state.leds["tx"] = "off"
                self.state.leds["rx"] = "off"
            return
        if not self.state.powered:
            return
        if action == "volume_up":
            self.state.volume = min(10, self.state.volume + 1)
            self.state.knobs["volume"] = self.state.volume
            return
        if action == "volume_down":
            self.state.volume = max(0, self.state.volume - 1)
            self.state.knobs["volume"] = self.state.volume
            return
        if action == "channel_up":
            self.state.channel = 1 if self.state.channel >= 99 else self.state.channel + 1
            self.state.knobs["channel"] = self.state.channel
            return
        if action == "channel_down":
            self.state.channel = 99 if self.state.channel <= 1 else self.state.channel - 1
            self.state.knobs["channel"] = self.state.channel
            return
        if action == "signal_cycle":
            sequence = ("none", "search", "found")
            self.state.signal = sequence[(sequence.index(self.state.signal) + 1) % len(sequence)]
            self.state.leds["rx"] = "off" if self.state.signal == "none" else "on"
            return
        if action == "transmit_toggle":
            self.state.transmitting = not self.state.transmitting if self.state.powered else False
            self.state.ptt_held = self.state.transmitting
            self.state.leds["tx"] = "on" if self.state.transmitting else "off"
            return
        if action in {"pwr_led", "rx_led", "tx_led"}:
            led_id = {"pwr_led": "pwr", "rx_led": "rx", "tx_led": "tx"}[action]
            self.state.leds[led_id] = "off" if self.state.leds.get(led_id, "off") != "off" else "on"
            return
        if action == "menu":
            self.state.page = "home"
            self.state.page_stack = ["home"]
            self.state.menu_index = 0
            return
        if action == "back":
            if len(self.state.page_stack) > 1:
                self.state.page_stack.pop()
                self.state.page = self.state.page_stack[-1]
            else:
                self.state.closed = True
            self.state.menu_index = 0
            return
        if action == "home":
            self.state.page = "home"
            self.state.page_stack = ["home"]
            self.state.menu_index = 0
            return
        if action in {"previous", "next"}:
            items = self._current_items()
            delta = -1 if action == "previous" else 1
            self.state.menu_index = (self.state.menu_index + delta) % max(1, len(items))
            return
        if action == "select":
            self._select_current()
            return
        raise ValueError(f"unsupported radio action: {action}")

    def _current_items(self) -> tuple[str, ...]:
        if self.state.page == "home":
            return tuple(str(app.get("label") or app.get("id")) for app in self.apps)
        if self.state.page == "contacts":
            return CONTACTS
        if self.state.page == "contact_detail":
            return ("Back",)
        if self.state.page == "tuner":
            return ("FREQ +0.2 MHz", "TUNE -0.2 MHz", "VOL", "MIC")
        if self.state.page == "settings":
            return tuple(action["label"] for action in SETTINGS_ACTIONS)
        return ("Back",)

    def _select_current(self) -> None:
        items = self._current_items()
        selected = items[self.state.menu_index % len(items)]
        if self.state.page == "home":
            app = self.apps[self.state.menu_index % len(self.apps)]
            target = str(app.get("page") or "home")
            if target not in {"home", "contacts", "contact_detail", "settings", "tuner"}:
                target = "contacts"
            self.state.page = target
            self.state.page_stack = ["home", self.state.page]
            self.state.menu_index = 0
            return
        if self.state.page == "tuner":
            idx = self.state.menu_index % 4
            if idx == 0:
                self.state.frequency_khz = 88000 if self.state.frequency_khz + 200 > 108000 else self.state.frequency_khz + 200
            elif idx == 1:
                self.state.frequency_khz = 108000 if self.state.frequency_khz - 200 < 88000 else self.state.frequency_khz - 200
            elif idx == 2:
                self.state.volume = (self.state.volume + 1) % 11
                self.state.knobs["volume"] = self.state.volume
            else:
                self.state.mic_muted = not self.state.mic_muted
            return
        if self.state.page == "contacts":
            self.state.page = "contact_detail"
            self.state.page_stack.append("contact_detail")
            self.state.menu_index = 0
            return
        if self.state.page == "contact_detail":
            self._apply_action("back")
            return
        if self.state.page == "settings":
            if selected == "Volume":
                self.state.volume = 0 if self.state.volume else 5
                self.state.knobs["volume"] = self.state.volume
            elif selected == "Channel":
                self.state.channel = 1 if self.state.channel >= 99 else self.state.channel + 1
                self.state.knobs["channel"] = self.state.channel
            elif selected == "Signal":
                self._apply_action("signal_cycle")
            else:
                self._apply_action("back")

    def _menu_lines(self, items: tuple[str, ...]) -> list[str]:
        return [f"> {item}" if index == self.state.menu_index else f"  {item}" for index, item in enumerate(items)]

    def _compact_state(self) -> dict[str, Any]:
        return {
            "powered": self.state.powered,
            "volume": self.state.volume,
            "channel": self.state.channel,
            "signal": self.state.signal,
            "page": self.state.page,
            "page_stack": list(self.state.page_stack),
            "menu_index": self.state.menu_index,
            "transmitting": self.state.transmitting,
            "ptt_held": self.state.ptt_held,
            "pressed_controls": list(self.state.pressed_controls),
            "knobs": dict(self.state.knobs),
            "leds": dict(self.state.leds),
            "closed": self.state.closed,
        }

    def _validate_state(self) -> None:
        if self.state.variant not in {"clean", "worn"}:
            raise ValueError("invalid simulator variant")
        if not 0 <= self.state.volume <= 10:
            raise ValueError("volume is outside simulator bounds")
        if not 1 <= self.state.channel <= 99:
            raise ValueError("channel is outside simulator bounds")
        if not 0 <= self.state.battery <= 100:
            raise ValueError("battery is outside simulator bounds")
        if self.state.page not in {"home", "contacts", "contact_detail", "settings", "tuner"}:
            raise ValueError("invalid simulator page")
        if not self.state.page_stack or self.state.page_stack[-1] != self.state.page:
            raise ValueError("page stack does not end at the current page")
        if self.state.ptt_held and not self.state.transmitting:
            raise ValueError("PTT hold requires transmitting state")

    @staticmethod
    def _state_from_snapshot(snapshot: Mapping[str, Any]) -> RadioState:
        value = snapshot["state"]
        return RadioState(
            device_id=value["device_id"],
            variant=value["variant"],
            powered=value["powered"],
            volume=value["volume"],
            channel=value["channel"],
            signal=value["signal"],
            page=value["page"],
            page_stack=list(value.get("page_stack") or [value["page"]]),
            menu_index=value["menu_index"],
            battery=value["battery"],
            transmitting=value["transmitting"],
            ptt_held=bool(value.get("ptt_held", False)),
            pressed_controls=list(value.get("pressed_controls") or []),
            knobs=dict(value.get("knobs") or {"volume": value["volume"], "channel": value["channel"]}),
            leds=dict(value.get("leds") or {"pwr": "on" if value["powered"] else "off", "rx": "off", "tx": "off"}),
            closed=bool(value.get("closed", False)),
            clock_ms=value["clock_ms"],
            last_event=value["last_event"],
            event_log=list(value.get("event_log", [])),
        )
