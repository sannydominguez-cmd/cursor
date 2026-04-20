FROM python:3.12-slim AS base

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    APP_MODULE=src.api:app \
    APP_HOST=0.0.0.0 \
    APP_PORT=8000 \
    APP_HEALTHCHECK_PATH=/healthz

WORKDIR /app

# Dependencias del sistema necesarias para psycopg2 y healthchecks.
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    curl \
    libpq-dev \
    && rm -rf /var/lib/apt/lists/*

# Copia del código del servicio.
COPY agent/ /app/

# Instala dependencias según el gestor disponible.
RUN python -m pip install --upgrade pip setuptools wheel && \
    if [ -f /app/pyproject.toml ]; then \
      python -m pip install . ; \
    elif [ -f /app/requirements.txt ]; then \
      python -m pip install -r /app/requirements.txt ; \
    else \
      echo "No se encontró pyproject.toml ni requirements.txt. Se omite instalación de dependencias." ; \
    fi

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD curl -fsS "http://localhost:${APP_PORT}${APP_HEALTHCHECK_PATH}" || exit 1

CMD ["sh", "-c", "python -m uvicorn ${APP_MODULE} --host ${APP_HOST} --port ${APP_PORT}"]
