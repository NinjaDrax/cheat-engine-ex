import os
import time
import uuid
from pathlib import Path

from mcp.server.fastmcp import FastMCP

BASE = Path(os.environ.get("USERPROFILE") or Path.home()) / "CheatEngineEX"
BASE.mkdir(exist_ok=True)
REQUEST = BASE / "request.txt"
MAX_ITEMS = 8

for old in BASE.glob("response_*"):
    old.unlink(missing_ok=True)

mcp = FastMCP("cheat-engine-ex")


def fmt(v: float) -> str:
    return str(int(v)) if float(v).is_integer() else f"{v:.4f}"


def call(cmd: str, items: dict[str, float] | None = None) -> str:
    items = items or {}
    if len(items) > MAX_ITEMS:
        return f"Max {MAX_ITEMS} at once. Next: split the request."
    lines = []
    for name, value in items.items():
        if not 0 <= value <= 1e15:
            return f"{name[:24]}: amount must be 0 or more."
        clean = "".join(c for c in name if c.isprintable() and c not in "=:")
        lines.append(f"{clean}={fmt(value)}")

    rid = uuid.uuid4().hex
    response = BASE / f"response_{rid}.txt"
    tmp = BASE / "request.tmp"
    body = "\n".join([rid, str(int(time.time())), cmd, *lines])
    tmp.write_text(body, encoding="utf-8", newline="\n")
    for _ in range(20):
        try:
            os.replace(tmp, REQUEST)
            break
        except PermissionError:
            time.sleep(0.05)
    else:
        return "Bridge file locked. Try again."

    start = time.monotonic()
    while time.monotonic() - start < 55:
        if response.exists():
            try:
                text = response.read_text(encoding="utf-8", errors="replace")
                response.unlink()
                return text
            except PermissionError:
                pass
        if time.monotonic() - start > 10 and REQUEST.exists():
            try:
                REQUEST.unlink()
                return "Cheat Engine is closed or busy. Next: open it, then retry."
            except (FileNotFoundError, PermissionError):
                pass
        time.sleep(0.1)
    return "Still working or awaiting approval in Cheat Engine. Next: list."


@mcp.tool()
def find(amounts: dict[str, float]) -> str:
    """Find or narrow game resources by current on-screen amount, e.g. {"wood":150}."""
    return call("find", amounts)


@mcp.tool(name="list")
def list_resources() -> str:
    """List saved resources and amounts."""
    return call("list")


@mcp.tool(name="set")
def set_resources(changes: dict[str, float]) -> str:
    """Set resources marked OK. The user approves in Cheat Engine."""
    return call("set", changes)


if __name__ == "__main__":
    mcp.run()
