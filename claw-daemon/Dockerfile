FROM python:3.12-slim
RUN useradd -m -u 1000 daemon
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY main.py .
COPY tasks/ ./tasks/
RUN mkdir -p /app/data && chown -R daemon:daemon /app
USER daemon
EXPOSE 8888
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8888"]
