# ---------- Stage 1: build the React frontend ----------
FROM node:20-alpine AS frontend-build
WORKDIR /frontend
COPY frontend/package.json ./
RUN npm install
COPY frontend/ ./
RUN npm run build

# ---------- Stage 2: Python backend + built frontend ----------
FROM python:3.11-slim AS runtime
WORKDIR /app

# Keep the image lean and avoid writing .pyc files / buffering logs
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DATA_DIR=/data \
    STATIC_DIR=/app/static

RUN pip install --no-cache-dir --upgrade pip

COPY backend/requirements.txt ./requirements.txt
RUN pip install --no-cache-dir -r requirements.txt

COPY backend/app ./app
COPY --from=frontend-build /frontend/dist ./static

RUN mkdir -p /data
VOLUME ["/data"]

EXPOSE 8000

# The git commit this image was built from. scripts/update.sh sets it, and
# Settings > App updates uses it to tell whether a newer version exists.
ARG APP_VERSION=""
ENV APP_VERSION=$APP_VERSION

# A single worker is plenty for a household homework tracker and keeps the
# memory footprint small (~80-120MB total). Bump --workers if you have more
# than a handful of concurrent users.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "1"]
