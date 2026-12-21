FROM python:3.13-slim
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY server/google_play/requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r requirements.txt && useradd --uid 10001 --create-home iassets
COPY server/google_play /app/server/google_play
USER 10001
EXPOSE 8080
CMD ["uvicorn", "server.google_play.app:app", "--host", "0.0.0.0", "--port", "8080", "--no-access-log"]
