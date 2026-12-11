FROM python:3.14.11-slim-trixie@sha256:03d49e06b761277805c529646a538515c22d7b1e2240fc62b704b0e027a2ae2e

ARG VERSION=unknown
ENV APP_VERSION=$VERSION PYTHONDONTWRITEBYTECODE=1

WORKDIR /app
COPY app.py .

# Numeric so Kubernetes can verify it is not root. Matches runAsUser in the chart.
USER 10001:10001
EXPOSE 8080
CMD ["python", "app.py"]
