"""
FinGuard FastAPI Application Factory
Main entry point providing:
- Zero-PII logging configuration
- SQLite database initialization
- CORS middleware configuration for local React frontend
- Consolidated API routing under /api and /api/v1
"""

from contextlib import asynccontextmanager
import logging
from pathlib import Path
from fastapi import FastAPI, HTTPException, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles

from backend.app.api.router import api_router
from backend.app.core.config import settings
from backend.app.core.logging_filter import setup_logging
from backend.app.db.database import init_db

# Configure Zero-PII Logging
setup_logging()
logger = logging.getLogger("finguard")


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Application lifecycle hooks: initialize database and verify storage dirs."""
    logger.info("Initializing FinGuard application on localhost...")
    init_db()
    yield
    logger.info("FinGuard application shutdown.")


app = FastAPI(
    title="PrivShield API",
    description="Universal Privacy-Preserving Data Anonymization Engine",
    version=settings.VERSION,
    lifespan=lifespan,
    docs_url="/docs",
    redoc_url="/redoc",
    openapi_url="/openapi.json",
)

# CORS Configuration
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.CORS_ORIGINS,
    allow_origin_regex=r"https://.*\.trycloudflare\.com",
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Mount API Routers
app.include_router(api_router, prefix="/api")
app.include_router(api_router, prefix="/api/v1")

FRONTEND_DIST = settings.BASE_DIR.parent / "frontend" / "dist"
FRONTEND_ASSETS = FRONTEND_DIST / "assets"
if FRONTEND_ASSETS.is_dir():
    app.mount("/assets", StaticFiles(directory=str(FRONTEND_ASSETS)), name="frontend-assets")


@app.get("/health", tags=["Health"])
def root_health():
    """Root health and status endpoint."""
    return {
        "status": "ok",
        "service": settings.PROJECT_NAME,
        "version": settings.VERSION,
        "mode": "localhost",
        "telemetry": "zero_external_transmission",
    }


@app.get("/", include_in_schema=False)
def serve_root():
    """Serve built React SPA when frontend/dist exists, otherwise health JSON."""
    index_file = FRONTEND_DIST / "index.html"
    if index_file.is_file():
        return FileResponse(str(index_file))
    return root_health()


@app.get("/{full_path:path}", include_in_schema=False)
def serve_frontend_file(full_path: str):
    """Serve existing static files from frontend/dist (e.g., favicon); 404 otherwise."""
    if (
        not full_path
        or ".." in full_path
        or full_path == "api"
        or full_path.startswith("api/")
        or full_path in ("docs", "redoc", "openapi.json")
    ):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Not Found")

    dist_root = FRONTEND_DIST.resolve()
    candidate = (dist_root / full_path).resolve()
    if candidate.is_relative_to(dist_root) and candidate.is_file():
        return FileResponse(str(candidate))
    raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Not Found")


if __name__ == "__main__":
    import uvicorn
    import sys
    from pathlib import Path

    project_root = Path(__file__).resolve().parent.parent.parent
    if str(project_root) not in sys.path:
        sys.path.insert(0, str(project_root))

    uvicorn.run("backend.app.main:app", host="127.0.0.1", port=8000, reload=True)
