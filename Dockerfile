# Shop API image: small, no pip packages, runs as a non-root user.
FROM python:3.13-alpine

# a normal user instead of root (the security scan and the AI review both check this)
RUN adduser -D -u 10001 shop
WORKDIR /app
COPY app/app.py .

# CI passes the git commit here, so /version shows exactly what is running
ARG APP_VERSION=dev
ENV APP_VERSION=${APP_VERSION} PORT=8080 PYTHONUNBUFFERED=1

USER shop
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://127.0.0.1:8080/healthz || exit 1
CMD ["python", "app.py"]
