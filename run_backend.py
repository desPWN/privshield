import os
import sys
from pathlib import Path

# Ensure project root is at the head of Python's import search path
project_root = Path(__file__).resolve().parent
if str(project_root) not in sys.path:
    sys.path.insert(0, str(project_root))

if __name__ == "__main__":
    import uvicorn
    reload_enabled = os.environ.get("PRIVSHIELD_NO_RELOAD", "").lower() not in ("1", "true", "yes")
    uvicorn.run("backend.app.main:app", host="127.0.0.1", port=8000, reload=reload_enabled)

