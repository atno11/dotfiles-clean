#!/usr/bin/python3

"""Compact GTK3 media flyout for Spotify's MPRIS player."""

from __future__ import annotations

import fcntl
import os
import signal
import subprocess
import tempfile
import threading
from pathlib import Path
from typing import Callable

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk, Pango


PLAYER = "spotify"
WIDTH = 380
HEIGHT = 250
ART_SIZE = 104
SCRIPT_DIR = Path(__file__).resolve().parent
CSS_PATH = SCRIPT_DIR.parent / "share" / "spotify-popup.css"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "spotify-popup"
ART_PATH = CACHE_DIR / "cover.png"
ART_URL_PATH = CACHE_DIR / "cover.url"
RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR", tempfile.gettempdir()))
LOCK_PATH = RUNTIME_DIR / f"spotify-quick-access-{os.getuid()}.lock"
METADATA_FORMAT = "{{title}}\t{{artist}}\t{{album}}\t{{mpris:artUrl}}"


def playerctl(*args: str, timeout: float = 2.5) -> str:
    result = subprocess.run(
        ["playerctl", "--player", PLAYER, *args],
        check=False,
        capture_output=True,
        text=True,
        timeout=timeout,
    )
    return result.stdout.strip() if result.returncode == 0 else ""


def cache_artwork(url: str) -> bool:
    """Download, validate, resize, and atomically cache artwork."""
    if not url:
        return False

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    cached_url = ART_URL_PATH.read_text(errors="replace") if ART_URL_PATH.exists() else ""
    if cached_url == url and ART_PATH.is_file() and ART_PATH.stat().st_size:
        valid = subprocess.run(
            ["magick", "identify", "-quiet", str(ART_PATH)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        if valid.returncode == 0:
            return True

    raw_fd, raw_name = tempfile.mkstemp(prefix="art-", dir=CACHE_DIR)
    os.close(raw_fd)
    raw_path = Path(raw_name)
    out_path = raw_path.with_suffix(".png")
    url_path = raw_path.with_suffix(".url")
    try:
        downloaded = subprocess.run(
            ["curl", "-fsSL", "--max-time", "12", url, "-o", str(raw_path)],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if downloaded.returncode != 0 or not raw_path.stat().st_size:
            return False

        converted = subprocess.run(
            [
                "magick",
                str(raw_path),
                "-thumbnail",
                f"{ART_SIZE}x{ART_SIZE}^",
                "-gravity",
                "center",
                "-extent",
                f"{ART_SIZE}x{ART_SIZE}",
                str(out_path),
            ],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if converted.returncode != 0 or not out_path.is_file() or not out_path.stat().st_size:
            return False

        verified = subprocess.run(
            ["magick", "identify", "-quiet", str(out_path)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        if verified.returncode != 0:
            return False

        url_path.write_text(url)
        os.replace(out_path, ART_PATH)
        os.replace(url_path, ART_URL_PATH)
        return True
    except (OSError, subprocess.TimeoutExpired):
        return False
    finally:
        raw_path.unlink(missing_ok=True)
        out_path.unlink(missing_ok=True)
        url_path.unlink(missing_ok=True)


class SpotifyFlyout:
    def __init__(self) -> None:
        Gdk.set_program_class("SpotifyQuickAccess")
        self.window = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
        self.window.set_title("Spotify Quick Access")
        self.window.set_name("spotify-quick-access")
        self.window.set_decorated(False)
        self.window.set_resizable(False)
        self.window.set_default_size(WIDTH, HEIGHT)
        self.window.set_size_request(WIDTH, HEIGHT)
        self.window.set_keep_above(True)
        self.window.set_skip_taskbar_hint(True)
        self.window.set_skip_pager_hint(True)
        self.window.set_type_hint(Gdk.WindowTypeHint.UTILITY)
        self.window.stick()
        self.window.add_events(
            Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.KEY_PRESS_MASK
        )
        self.window.connect("button-press-event", self.on_button_press)
        self.window.connect("key-press-event", self.on_key_press)
        self.window.connect("destroy", lambda *_: Gtk.main_quit())

        self.syncing_volume = False
        self.volume_pending = False
        self.art_url = ""
        self.art_generation = 0
        self.art_lock = threading.Lock()
        self.closed = False
        self.streams: list[
            tuple[subprocess.Popen[str], list[str], Callable[[str], None]]
        ] = []
        self.pointer_seat: Gdk.Seat | None = None
        self.pointer_grabbed = False

        self.install_css()
        self.build_layout()
        self.place_on_primary_monitor()
        if self.load_initial_state():
            self.start_playerctl_streams()

    def install_css(self) -> None:
        provider = Gtk.CssProvider()
        provider.load_from_path(str(CSS_PATH))
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

    @staticmethod
    def label(text: str, css_class: str = "") -> Gtk.Label:
        widget = Gtk.Label(label=text or " ")
        widget.set_xalign(0.0)
        widget.set_ellipsize(Pango.EllipsizeMode.END)
        widget.set_single_line_mode(True)
        if css_class:
            widget.get_style_context().add_class(css_class)
        return widget

    @staticmethod
    def icon_button(icon: str, tooltip: str, css_class: str = "") -> Gtk.Button:
        button = Gtk.Button()
        button.set_relief(Gtk.ReliefStyle.NONE)
        button.set_tooltip_text(tooltip)
        image = Gtk.Image.new_from_icon_name(icon, Gtk.IconSize.BUTTON)
        button.add(image)
        if css_class:
            button.get_style_context().add_class(css_class)
        return button

    def build_layout(self) -> None:
        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=11)
        root.set_border_width(13)
        root.get_style_context().add_class("flyout")
        self.window.add(root)

        content = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        root.pack_start(content, True, True, 0)

        art_frame = Gtk.Frame()
        art_frame.set_shadow_type(Gtk.ShadowType.NONE)
        art_frame.get_style_context().add_class("art-frame")
        self.art_image = Gtk.Image.new_from_icon_name("audio-x-generic", Gtk.IconSize.DIALOG)
        self.art_image.set_pixel_size(ART_SIZE)
        self.art_image.set_size_request(ART_SIZE, ART_SIZE)
        art_frame.add(self.art_image)
        content.pack_start(art_frame, False, False, 0)

        text_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=5)
        text_box.set_valign(Gtk.Align.CENTER)
        content.pack_start(text_box, True, True, 0)

        self.title_label = self.label("Spotify", "track-title")
        self.artist_label = self.label("Artista desconhecido", "track-artist")
        self.album_label = self.label("Álbum desconhecido", "track-album")
        self.status_label = self.label("Parado", "playback-status")
        text_box.pack_start(self.title_label, False, False, 0)
        text_box.pack_start(self.artist_label, False, False, 0)
        text_box.pack_start(self.album_label, False, False, 0)
        text_box.pack_start(self.status_label, False, False, 4)

        controls = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        controls.set_halign(Gtk.Align.CENTER)
        root.pack_start(controls, False, False, 0)

        self.shuffle_button = self.icon_button(
            "media-playlist-shuffle", "Shuffle", "transport-button"
        )
        self.previous_button = self.icon_button(
            "media-skip-backward", "Faixa anterior", "transport-button"
        )
        self.play_button = self.icon_button(
            "media-playback-start", "Reproduzir ou pausar", "play-button"
        )
        self.next_button = self.icon_button(
            "media-skip-forward", "Próxima faixa", "transport-button"
        )
        self.repeat_button = self.icon_button(
            "media-playlist-repeat", "Repetição", "transport-button"
        )
        controls.pack_start(self.shuffle_button, False, False, 0)
        controls.pack_start(self.previous_button, False, False, 0)
        controls.pack_start(self.play_button, False, False, 0)
        controls.pack_start(self.next_button, False, False, 0)
        controls.pack_start(self.repeat_button, False, False, 0)

        self.shuffle_button.connect("clicked", lambda *_: self.action("shuffle"))
        self.previous_button.connect("clicked", lambda *_: self.action("previous"))
        self.play_button.connect("clicked", lambda *_: self.action("play-pause"))
        self.next_button.connect("clicked", lambda *_: self.action("next"))
        self.repeat_button.connect("clicked", lambda *_: self.action("repeat"))

        volume_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        root.pack_start(volume_row, False, False, 0)
        volume_icon = Gtk.Image.new_from_icon_name("audio-volume-high-symbolic", Gtk.IconSize.BUTTON)
        volume_row.pack_start(volume_icon, False, False, 0)

        self.volume_scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 1)
        self.volume_scale.set_draw_value(False)
        self.volume_scale.set_hexpand(True)
        self.volume_scale.set_has_origin(False)
        self.volume_scale.set_tooltip_text("Volume do Spotify")
        self.volume_scale.connect("value-changed", self.on_volume_changed)
        volume_row.pack_start(self.volume_scale, True, True, 0)

        self.volume_label = self.label("100%", "volume-value")
        self.volume_label.set_xalign(1.0)
        self.volume_label.set_width_chars(4)
        volume_row.pack_start(self.volume_label, False, False, 0)

        self.apply_volume_button = self.icon_button(
            "emblem-ok-symbolic", "Aplicar volume ao Spotify", "apply-volume-button"
        )
        self.apply_volume_button.connect("clicked", self.apply_volume)
        volume_row.pack_start(self.apply_volume_button, False, False, 0)

    def place_on_primary_monitor(self) -> None:
        display = Gdk.Display.get_default()
        monitor = display.get_primary_monitor() if display else None
        if monitor is None and display and display.get_n_monitors() > 0:
            monitor = display.get_monitor(0)
        if monitor:
            rect = monitor.get_geometry()
            x = rect.x + max(12, rect.width // 10)
            y = rect.y + round(rect.height * 0.005) + 32
            self.window.move(x, y)

    def grab_pointer(self) -> None:
        gdk_window = self.window.get_window()
        display = self.window.get_display()
        if gdk_window is None or display is None:
            return

        self.pointer_seat = display.get_default_seat()
        status = self.pointer_seat.grab(
            gdk_window,
            Gdk.SeatCapabilities.POINTER,
            True,
            None,
        )
        self.pointer_grabbed = status == Gdk.GrabStatus.SUCCESS
        if not self.pointer_grabbed:
            print(
                f"Spotify Quick Access: grab do ponteiro falhou ({status.value_nick})",
                file=os.sys.stderr,
            )

    def on_button_press(self, _window: Gtk.Window, event: Gdk.EventButton) -> bool:
        gdk_window = self.window.get_window()
        if gdk_window is None:
            return False
        _success, origin_x, origin_y = gdk_window.get_origin()
        inside = (
            origin_x <= event.x_root < origin_x + gdk_window.get_width()
            and origin_y <= event.y_root < origin_y + gdk_window.get_height()
        )
        if not inside:
            self.close()
            return True
        return False

    def on_key_press(self, _window: Gtk.Window, event: Gdk.EventKey) -> bool:
        if event.keyval == Gdk.KEY_Escape:
            self.close()
            return True
        return False

    def load_initial_state(self) -> bool:
        metadata = playerctl("metadata", "--format", METADATA_FORMAT)
        self.update_metadata_line(metadata)
        status = playerctl("status")
        if not status:
            self.status_label.set_text("Spotify indisponível")
            for widget in (
                self.shuffle_button,
                self.previous_button,
                self.play_button,
                self.next_button,
                self.repeat_button,
                self.volume_scale,
                self.apply_volume_button,
            ):
                widget.set_sensitive(False)
            return False
        self.set_status(status)
        self.set_shuffle(playerctl("shuffle"))
        self.set_repeat(playerctl("loop"))
        self.set_volume(playerctl("volume"))
        return True

    def start_playerctl_streams(self) -> None:
        specs: list[tuple[list[str], Callable[[str], None]]] = [
            (["--follow", "metadata", "--format", METADATA_FORMAT], self.update_metadata_line),
            (["--follow", "status"], self.set_status),
            (["--follow", "shuffle"], self.set_shuffle),
            (["--follow", "loop"], self.set_repeat),
            (["--follow", "volume"], self.set_volume),
        ]
        for args, callback in specs:
            self.spawn_stream(args, callback)
        GLib.timeout_add_seconds(3, self.restart_stopped_streams)

    def spawn_stream(self, args: list[str], callback: Callable[[str], None]) -> None:
        try:
            process = subprocess.Popen(
                ["playerctl", "--player", PLAYER, *args],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                bufsize=1,
            )
        except OSError:
            return
        self.streams.append((process, args, callback))
        threading.Thread(
            target=self.read_stream, args=(process, callback), daemon=True
        ).start()

    @staticmethod
    def read_stream(process: subprocess.Popen[str], callback: Callable[[str], None]) -> None:
        if process.stdout is None:
            return
        try:
            for line in process.stdout:
                GLib.idle_add(callback, line.rstrip("\n"))
        except OSError:
            return

    def restart_stopped_streams(self) -> bool:
        if not self.window.get_visible():
            return GLib.SOURCE_REMOVE
        for index, (process, args, callback) in enumerate(self.streams):
            if process.poll() is not None:
                replacement = self.spawn_stream_replacement(args, callback)
                if replacement is not None:
                    self.streams[index] = (replacement, args, callback)
        return GLib.SOURCE_CONTINUE

    def spawn_stream_replacement(
        self, args: list[str], callback: Callable[[str], None]
    ) -> subprocess.Popen[str] | None:
        try:
            process = subprocess.Popen(
                ["playerctl", "--player", PLAYER, *args],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                bufsize=1,
            )
        except OSError:
            return None
        threading.Thread(
            target=self.read_stream, args=(process, callback), daemon=True
        ).start()
        return process

    def update_metadata_line(self, line: str) -> None:
        parts = line.split("\t", 3)
        parts += [""] * (4 - len(parts))
        title, artist, album, art_url = parts
        self.title_label.set_text(title or "Sem faixa")
        self.artist_label.set_text(artist or "Artista desconhecido")
        self.album_label.set_text(album or "Álbum desconhecido")
        self.set_artwork(art_url)

    def set_status(self, status: str) -> None:
        status = status.strip()
        self.status_label.set_text(
            {"Playing": "Reproduzindo", "Paused": "Pausado", "Stopped": "Parado"}.get(
                status, "Parado"
            )
        )
        icon = "media-playback-pause" if status == "Playing" else "media-playback-start"
        image = Gtk.Image.new_from_icon_name(icon, Gtk.IconSize.BUTTON)
        self.play_button.set_image(image)
        self.play_button.set_tooltip_text("Pausar" if status == "Playing" else "Reproduzir")

    def set_shuffle(self, state: str) -> None:
        active = state.strip().lower() in {"on", "true", "1"}
        context = self.shuffle_button.get_style_context()
        (context.add_class if active else context.remove_class)("active")
        self.shuffle_button.set_tooltip_text("Shuffle ativado" if active else "Shuffle desativado")

    def set_repeat(self, mode: str) -> None:
        mode = mode.strip() or "None"
        context = self.repeat_button.get_style_context()
        (context.add_class if mode != "None" else context.remove_class)("active")
        labels = {"None": "Repetição desativada", "Track": "Repetindo faixa", "Playlist": "Repetindo playlist"}
        self.repeat_button.set_tooltip_text(labels.get(mode, "Repetição"))

    def set_volume(self, value: str) -> None:
        try:
            percent = max(0, min(100, round(float(value) * 100)))
        except ValueError:
            return
        if not self.volume_pending:
            self.volume_label.set_text(f"{percent}%")
            self.syncing_volume = True
            self.volume_scale.set_value(percent)
            self.syncing_volume = False

    def on_volume_changed(self, scale: Gtk.Scale) -> None:
        percent = round(scale.get_value())
        self.volume_label.set_text(f"{percent}%")
        if not self.syncing_volume:
            self.volume_pending = True

    def action(self, name: str) -> None:
        subprocess.run(
            [str(SCRIPT_DIR / "spotify-popup-actions.sh"), name],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=3,
        )

    def apply_volume(self, *_: object) -> None:
        value = str(round(self.volume_scale.get_value()))
        subprocess.run(
            [str(SCRIPT_DIR / "spotify-popup-actions.sh"), "volume", value],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=3,
        )
        self.volume_pending = False
        self.set_volume(playerctl("volume"))

    def set_artwork(self, url: str) -> None:
        if url == self.art_url:
            return
        self.art_url = url
        self.art_generation += 1
        generation = self.art_generation

        if not url:
            self.art_image.set_from_icon_name("audio-x-generic", Gtk.IconSize.DIALOG)
            self.art_image.set_pixel_size(ART_SIZE)
            return

        worker = threading.Thread(
            target=self.download_artwork, args=(url, generation), daemon=True
        )
        worker.start()

    def download_artwork(self, url: str, generation: int) -> None:
        with self.art_lock:
            success = cache_artwork(url)
        if success:
            GLib.idle_add(self.show_artwork_if_current, url, generation)

    def show_artwork_if_current(self, url: str, generation: int) -> bool:
        if self.art_url == url and self.art_generation == generation:
            self.show_artwork(str(ART_PATH))
        return GLib.SOURCE_REMOVE

    def show_artwork(self, path: str) -> None:
        try:
            self.art_image.set_from_file(path)
            self.art_image.set_pixel_size(ART_SIZE)
        except GLib.Error:
            self.art_image.set_from_icon_name("audio-x-generic", Gtk.IconSize.DIALOG)

    def close(self) -> bool:
        if getattr(self, "closed", False):
            return GLib.SOURCE_REMOVE
        self.closed = True
        self.stop_streams()
        if self.pointer_grabbed and self.pointer_seat is not None:
            self.pointer_seat.ungrab()
            self.pointer_grabbed = False
        self.window.destroy()
        return GLib.SOURCE_REMOVE

    def stop_streams(self) -> None:
        for process, _args, _callback in self.streams:
            if process.poll() is None:
                process.terminate()
        for process, _args, _callback in self.streams:
            try:
                process.wait(timeout=0.3)
            except subprocess.TimeoutExpired:
                process.kill()


def acquire_single_instance() -> int:
    RUNTIME_DIR.mkdir(parents=True, exist_ok=True)
    fd = os.open(LOCK_PATH, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        os.lseek(fd, 0, os.SEEK_SET)
        existing_pid = os.read(fd, 32).decode(errors="ignore").strip()
        if existing_pid.isdigit():
            try:
                os.kill(int(existing_pid), signal.SIGUSR1)
            except ProcessLookupError:
                pass
        os.close(fd)
        return -1
    os.ftruncate(fd, 0)
    os.write(fd, str(os.getpid()).encode())
    return fd


def main() -> int:
    lock_fd = acquire_single_instance()
    if lock_fd < 0:
        return 0

    try:
        app = SpotifyFlyout()
        signal.signal(signal.SIGUSR1, lambda *_: GLib.idle_add(app.close))
        app.window.show_all()
        app.window.present()
        app.grab_pointer()
        Gtk.main()
        app.stop_streams()
    except (GLib.Error, OSError, subprocess.TimeoutExpired) as error:
        print(f"Spotify Quick Access: {error}", file=os.sys.stderr)
        return 1
    finally:
        os.close(lock_fd)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
