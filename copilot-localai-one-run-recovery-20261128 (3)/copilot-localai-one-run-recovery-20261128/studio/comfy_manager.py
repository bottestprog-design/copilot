from __future__ import annotations

import hashlib
import json
import os
import subprocess
import uuid
from pathlib import Path
from urllib.parse import urlparse
from urllib.request import Request, urlopen

# Official Comfy Desktop Windows installer channel documented by Comfy Org / ToDesktop.
COMFY_DESKTOP_WINDOWS_URL = "https://dl.todesktop.com/241130tqe9q3y"
MAX_INSTALLER_BYTES = 1024 * 1024 * 1024


def _is_reparse(path: Path) -> bool:
    try:
        checker = getattr(path, "is_junction", None)
        return path.is_symlink() or bool(checker and checker())
    except OSError:
        return True


def _plain_directory(raw: str | Path | None) -> Path | None:
    if raw is None or not str(raw).strip():
        return None
    try:
        path = Path(str(raw)).expanduser()
        if not path.is_absolute() or _is_reparse(path) or not path.is_dir():
            return None
        current = path
        while current.parent != current:
            if _is_reparse(current):
                return None
            current = current.parent
        return path.resolve()
    except (OSError, RuntimeError, ValueError):
        return None


def _plain_file(path: Path) -> bool:
    try:
        return path.is_file() and not _is_reparse(path)
    except OSError:
        return False


def _candidate(raw: str | Path, *, managed: bool = False) -> dict[str, str] | None:
    root = _plain_directory(raw)
    if root is None:
        return None

    for main_dir, launch_root in ((root, root), (root / "ComfyUI", root)):
        if not _plain_file(main_dir / "main.py"):
            continue

        portable = (
            _plain_file(launch_root / "python_embeded" / "python.exe")
            or any(_plain_file(launch_root / name) for name in (
                "run_nvidia_gpu.bat", "run_amd_gpu.bat", "run_intel_gpu.bat", "run_cpu.bat"
            ))
            or "portable" in launch_root.name.casefold()
        )
        is_managed = managed or "comfyui-installs" in str(root).casefold()
        kind = "portable" if portable else ("desktop-managed" if is_managed else "source")
        selected_path = launch_root if portable else main_dir
        return {
            "path": str(selected_path),
            "main_dir": str(main_dir),
            "launch_root": str(launch_root),
            "kind": kind,
            "name": main_dir.name or root.name,
        }
    return None


def _official_installation_paths(env: dict[str, str]) -> list[str]:
    appdata = env.get("APPDATA")
    if not appdata:
        return []
    manifest = Path(appdata) / "Comfy Desktop" / "installations.json"
    if not _plain_file(manifest):
        return []
    try:
        if manifest.stat().st_size > 1024 * 1024:
            return []
        records = json.loads(manifest.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, ValueError, RecursionError):
        return []
    if not isinstance(records, list):
        return []
    return [
        record["installPath"].strip()
        for record in records[:100]
        if isinstance(record, dict)
        and isinstance(record.get("installPath"), str)
        and record["installPath"].strip()
        and len(record["installPath"]) <= 2048
    ]


def _desktop_app_path(env: dict[str, str]) -> str | None:
    candidates: list[Path] = []
    local = env.get("LOCALAPPDATA")
    if local:
        root = Path(local)
        candidates.extend([
            root / "Programs" / "Comfy Desktop" / "Comfy Desktop.exe",
            root / "Comfy Desktop" / "Comfy Desktop.exe",
        ])
    if env.get("ProgramFiles"):
        candidates.append(Path(env["ProgramFiles"]) / "Comfy Desktop" / "Comfy Desktop.exe")
    if env.get("ProgramFiles(x86)"):
        candidates.append(Path(env["ProgramFiles(x86)"]) / "Comfy Desktop" / "Comfy Desktop.exe")
    for candidate in candidates:
        if _plain_file(candidate):
            return str(candidate.resolve())
    return None


def _known_roots(env: dict[str, str]) -> list[str]:
    roots: list[str] = []
    configured = env.get("LOCALAI_COMFYUI_PATH")
    if configured:
        roots.append(configured)

    home = Path(env["USERPROFILE"]) if env.get("USERPROFILE") else None
    local = Path(env["LOCALAPPDATA"]) if env.get("LOCALAPPDATA") else None

    if home:
        roots.extend([
            str(home / "ComfyUI"),
            str(home / "ComfyUI_windows_portable"),
            str(home / "ComfyUI-Installs"),
            str(home / "Downloads" / "ComfyUI_windows_portable"),
            str(home / "Documents" / "ComfyUI"),
        ])
        # Only inspect immediate folders with an explicit ComfyUI name; never crawl whole drives.
        for parent in (home, home / "Downloads", home / "Documents"):
            try:
                if _plain_directory(parent):
                    roots.extend(
                        str(child) for child in parent.iterdir()
                        if child.is_dir() and "comfyui" in child.name.casefold()
                    )
            except OSError:
                pass

    if local:
        roots.extend([
            str(local / "Comfy-Desktop" / "ComfyUI-Installs"),
            str(local / "ComfyUI"),
            str(local / "Programs" / "ComfyUI"),
            str(local / "Programs" / "Comfy Desktop" / "resources" / "ComfyUI"),
        ])

    for drive in ("D:\\", "E:\\"):
        roots.extend([
            drive + "ComfyUI",
            drive + "AI\\ComfyUI",
            drive + "LocalAI\\ComfyUI",
            drive + "ComfyUI_windows_portable",
        ])
    return roots


def discover_comfyui(configured_path: str | None = None,
                     environ: dict[str, str] | None = None) -> dict[str, object]:
    env = dict(os.environ if environ is None else environ)
    roots = _known_roots(env)
    if configured_path:
        roots.insert(0, configured_path)
    roots.extend(_official_installation_paths(env))

    found: dict[str, dict[str, str]] = {}
    seen_roots: set[str] = set()
    for raw in roots:
        root = _plain_directory(raw)
        if root is None:
            continue
        key = os.path.normcase(str(root))
        if key in seen_roots:
            continue
        seen_roots.add(key)

        probes = [root]
        if root.name.casefold() in {"comfyui-installs", "comfyui"}:
            try:
                probes.extend(child for child in root.iterdir() if child.is_dir())
            except OSError:
                pass

        for probe in probes[:120]:
            item = _candidate(probe, managed="comfyui-installs" in str(root).casefold())
            if item:
                found[os.path.normcase(os.path.normpath(item["path"]))] = item

    candidates = sorted(
        found.values(),
        key=lambda item: (item["kind"] != "desktop-managed", item["path"].casefold()),
    )
    desktop = _desktop_app_path(env)
    selected = None
    if configured_path:
        requested = os.path.normcase(os.path.normpath(str(Path(configured_path).expanduser())))
        selected = next(
            (item["path"] for item in candidates
             if os.path.normcase(os.path.normpath(item["path"])) == requested),
            None,
        )

    data_root = env.get("LOCALAPPDATA", str(Path.home()))
    return {
        "platform_supported": os.name == "nt",
        "desktop_app_path": desktop,
        "desktop_app_found": bool(desktop),
        "candidates": [
            {"path": item["path"], "name": item["name"], "kind": item["kind"], "launchable": True}
            for item in candidates
        ],
        "selected_path": selected or (candidates[0]["path"] if len(candidates) == 1 else None),
        "candidate_count": len(candidates),
        "recommended_install_root": str(Path(data_root) / "Comfy-Desktop" / "ComfyUI-Installs"),
        "installer_url": COMFY_DESKTOP_WINDOWS_URL,
        "status": (
            "installation-found" if candidates else
            "desktop-app-found-no-instance" if desktop else
            "not-found"
        ),
    }


def _classify_gpu_vendor(raw_names: str, query_succeeded: bool) -> str:
    if not query_succeeded:
        return "unknown"
    names = raw_names.strip().casefold()
    if names == "cpu_only":
        # CPU mode is selected only when the successful WMI query returned no adapters.
        return "cpu"
    if any(name in names for name in ("nvidia", "geforce", "quadro")):
        return "nvidia"
    if "amd" in names or "radeon" in names:
        return "amd"
    if "intel" in names or "arc" in names:
        return "intel"
    return "unknown"


def _gpu_vendor() -> str:
    if os.name != "nt":
        return "unknown"
    command = (
        "try { "
        "$adapters = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | "
        "Select-Object -ExpandProperty Name); "
        "if ($adapters.Count -eq 0) { Write-Output 'CPU_ONLY' } "
        "else { $adapters | ForEach-Object { Write-Output $_ } } "
        "} catch { exit 23 }"
    )
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command],
            capture_output=True, text=True, timeout=8, check=False,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
        return _classify_gpu_vendor(result.stdout or "", result.returncode == 0)
    except (OSError, subprocess.SubprocessError):
        return "unknown"


def _portable_runner(root: Path, vendor: str) -> Path | None:
    choices = {
        "nvidia": ("run_nvidia_gpu.bat",),
        "amd": ("run_amd_gpu.bat", "run_amd_gpu_lowvram.bat"),
        "intel": ("run_intel_gpu.bat",),
        "cpu": ("run_cpu.bat",),
    }
    for name in choices.get(vendor, ()):
        candidate = root / name
        if _plain_file(candidate):
            return candidate
    # Unknown hardware is not the same as a CPU-only machine.
    # Never guess a CPU launcher when Windows could not identify the GPU.
    return None


def launch_comfyui(selected_path: str | None,
                   discovery: dict[str, object] | None = None) -> dict[str, str]:
    report = discovery or discover_comfyui(selected_path)

    if not selected_path and report.get("desktop_app_path"):
        executable = Path(str(report["desktop_app_path"]))
        subprocess.Popen([str(executable)], cwd=str(executable.parent), close_fds=True)
        return {
            "status": "desktop-opened",
            "path": str(executable),
            "message": "Comfy Desktop opened. Create or launch a local installation inside it, then scan again.",
        }

    selected = next(
        (item for item in report.get("candidates", [])
         if os.path.normcase(os.path.normpath(str(item["path"])))
         == os.path.normcase(os.path.normpath(str(selected_path or "")))),
        None,
    )
    if selected is None:
        raise RuntimeError("No verified ComfyUI installation matches the selected path. Scan again.")

    details = _candidate(
        str(selected["path"]),
        managed=str(selected.get("kind")) == "desktop-managed",
    )
    if details is None:
        raise RuntimeError("The selected ComfyUI folder is no longer a valid installation.")

    if details["kind"] == "desktop-managed":
        if not report.get("desktop_app_path"):
            raise RuntimeError(
                "A Comfy Desktop-managed installation was found, but its application executable "
                "could not be located. Open Comfy Desktop from the Windows Start menu, select this "
                "installation and launch it there. Studio will not guess another Python executable."
            )
        executable = Path(str(report["desktop_app_path"]))
        subprocess.Popen([str(executable)], cwd=str(executable.parent), close_fds=True)
        return {
            "status": "desktop-opened",
            "path": str(executable),
            "comfy_path": details["path"],
            "message": "Comfy Desktop opened. Select this installation and press Launch in Comfy Desktop.",
        }

    root = Path(details["launch_root"])
    if details["kind"] == "portable":
        runner = _portable_runner(root, _gpu_vendor())
        if runner is not None:
            if os.name != "nt":
                raise RuntimeError("Portable .bat launch is supported only on Windows.")
            # The selected script is verified to exist inside the discovered Portable root.
            command = '"' + str(runner) + '"'
            subprocess.Popen(
                ["cmd.exe", "/d", "/s", "/c", command],
                cwd=str(root), close_fds=True,
                creationflags=getattr(subprocess, "CREATE_NEW_CONSOLE", 0),
            )
            return {
                "status": "started",
                "path": details["path"],
                "runner": runner.name,
                "message": "The matching Portable launcher opened. Keep its console window running.",
            }

        embedded = root / "python_embeded" / "python.exe"
        if _plain_file(embedded) and os.name == "nt":
            subprocess.Popen(
                [str(embedded), "-s", "ComfyUI/main.py", "--windows-standalone-build"],
                cwd=str(root), close_fds=True,
                creationflags=getattr(subprocess, "CREATE_NEW_CONSOLE", 0),
            )
            return {
                "status": "started",
                "path": details["path"],
                "runner": "embedded-python",
                "message": "ComfyUI started with its bundled Python runtime.",
            }
        raise RuntimeError(
            "Portable install found, but no matching GPU launcher or embedded Python runtime was found."
        )

    main_dir = Path(details["main_dir"])
    python_paths = (
        main_dir / ".venv" / "Scripts" / "python.exe",
        main_dir / "venv" / "Scripts" / "python.exe",
        main_dir.parent / ".venv" / "Scripts" / "python.exe",
        main_dir.parent / "venv" / "Scripts" / "python.exe",
    )
    python_exe = next((path for path in python_paths if _plain_file(path)), None)
    if python_exe is None:
        raise RuntimeError(
            "ComfyUI source found, but its own venv Python is missing. "
            "Studio will not reuse its private Python runtime."
        )
    subprocess.Popen(
        [str(python_exe), str(main_dir / "main.py")],
        cwd=str(main_dir), close_fds=True,
        creationflags=getattr(subprocess, "CREATE_NEW_CONSOLE", 0) if os.name == "nt" else 0,
    )
    return {
        "status": "started",
        "path": details["path"],
        "runner": str(python_exe),
        "message": "ComfyUI started with its own Python environment.",
    }


def _verify_authenticode(path: Path) -> str:
    if os.name != "nt":
        raise RuntimeError("Authenticode verification is supported only on Windows.")
    literal = str(path).replace("'", "''")
    command = (
        "$sig=Get-AuthenticodeSignature -LiteralPath '" + literal + "'; "
        "if($sig.Status -ne 'Valid'){Write-Error ('Signature status: '+$sig.Status);exit 17}; "
        "Write-Output $sig.SignerCertificate.Subject"
    )
    result = subprocess.run(
        ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command],
        capture_output=True, text=True, timeout=30, check=False,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    if result.returncode != 0:
        detail = (result.stderr or result.stdout or "No signature details.").strip()[-1200:]
        raise RuntimeError(
            "The installer failed Windows Authenticode verification and was not executed: " + detail
        )
    return (result.stdout or "").strip()[:500]


def download_and_launch_comfy_desktop(download_root: str | Path | None = None) -> dict[str, str]:
    if os.name != "nt":
        raise RuntimeError("Automatic Comfy Desktop installer launch is supported only on Windows.")
    if download_root is None:
        local = os.environ.get("LOCALAPPDATA")
        if not local:
            raise RuntimeError("LOCALAPPDATA is unavailable; cannot choose a safe download folder.")
        root = Path(local) / "LocalAI" / "CreativeStudioRuntime" / "Downloads"
    else:
        root = Path(download_root).expanduser()

    if not root.is_absolute():
        raise RuntimeError("The installer download folder must be an absolute directory.")
    current = root
    while current.parent != current:
        if current.exists() and _is_reparse(current):
            raise RuntimeError("A redirected parent exists in the installer download path; refusing to write through it.")
        current = current.parent
    root.mkdir(parents=True, exist_ok=True)
    if _is_reparse(root) or not root.is_dir():
        raise RuntimeError("Could not create a safe installer download folder.")

    temporary = root / (".comfy-desktop-" + uuid.uuid4().hex + ".part")
    digest = hashlib.sha256()
    total = 0
    try:
        request = Request(
            COMFY_DESKTOP_WINDOWS_URL,
            headers={"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 LocalAI-Creative-Studio/1.12.1"},
        )
        with urlopen(request, timeout=60) as response:
            final_url = urlparse(response.geturl())
            final_host = (final_url.hostname or "").casefold()
            if (
                final_url.scheme != "https"
                or not final_host
                or not (final_host == "dl.todesktop.com" or final_host.endswith(".todesktop.com"))
            ):
                raise RuntimeError("The official installer redirected outside the trusted HTTPS ToDesktop download domain.")
            with temporary.open("xb") as output:
                while True:
                    block = response.read(1024 * 1024)
                    if not block:
                        break
                    total += len(block)
                    if total > MAX_INSTALLER_BYTES:
                        raise RuntimeError("The Comfy Desktop installer exceeded the 1GB safety limit.")
                    digest.update(block)
                    output.write(block)
                output.flush()
                os.fsync(output.fileno())

        if total < 1024 * 1024:
            raise RuntimeError("The downloaded installer is unexpectedly small.")
        with temporary.open("rb") as stream:
            if stream.read(2) != b"MZ":
                raise RuntimeError("The downloaded file is not a Windows executable.")

        signer = _verify_authenticode(temporary)
        file_hash = digest.hexdigest()
        destination = root / ("Comfy-Desktop-Setup-" + file_hash[:20] + ".exe")
        if destination.exists():
            if not _plain_file(destination) or hashlib.sha256(destination.read_bytes()).hexdigest() != file_hash:
                raise RuntimeError("A different file occupies the installer cache path; it was not overwritten.")
            temporary.unlink(missing_ok=True)
        else:
            temporary.replace(destination)

        _verify_authenticode(destination)
        subprocess.Popen([str(destination)], cwd=str(root), close_fds=True)
        return {
            "status": "installer-started",
            "installer_path": str(destination),
            "sha256": file_hash,
            "signer": signer,
            "message": (
                "Official signed Comfy Desktop installer opened. Complete its interactive setup, "
                "create/import an installation, then scan again. Model weights are not downloaded."
            ),
        }
    finally:
        try:
            temporary.unlink(missing_ok=True)
        except OSError:
            pass
