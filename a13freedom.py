"""Root launcher for A13 Freedom CLI."""

from pathlib import Path

from Interface.cli import main

if __name__ == "__main__":
    raise SystemExit(main(workspace_root=Path(__file__).resolve().parent))
