from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1.router import api_router
from app.core.config import settings
from app.db.session import get_engine


@asynccontextmanager
async def lifespan(_: FastAPI):
    # ADR-006: com banco configurado, a API recusa iniciar se o papel for superusuário/BYPASSRLS.
    if settings.database_url:
        get_engine()
    yield


app = FastAPI(
    lifespan=lifespan,
    title="Industrial Intelligence API",
    description="API inicial da plataforma Industrial Intelligence.",
    version="0.1.0",
)

# Em produção, restringir allow_origins aos domínios oficiais do frontend.
app.add_middleware(
    CORSMiddleware,
    allow_origins=["http://localhost:5173", "http://127.0.0.1:5173"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

@app.get("/", tags=["Root"])
def read_root():
    return {
        "name": "Industrial Intelligence API",
        "version": "0.1.0",
        "status": "development",
    }

@app.get("/health", tags=["Health"])
def health_check():
    return {"status": "ok", "service": "industrial-intelligence-api"}

app.include_router(api_router, prefix="/api/v1")
