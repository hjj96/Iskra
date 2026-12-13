FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /app
COPY gallery.py policy.py blocked-names.txt ./
RUN mkdir -p /data && touch /data/.keep && chown -R 10001:10001 /data
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["python3", "/app/gallery.py"]
CMD ["--db", "/data/gallery.sqlite", "serve", "--host", "0.0.0.0"]
