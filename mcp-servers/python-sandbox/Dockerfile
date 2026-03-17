FROM python:3.12-slim
RUN useradd -m -u 1000 sandbox
RUN pip install --no-cache-dir \
        fastapi==0.115.0 \
        uvicorn==0.30.0 \
        numpy==1.26.4 \
        pandas==2.2.2 \
        matplotlib==3.9.0 \
        scipy==1.13.1 && \
    # pip removal is cosmetic hardening — real controls are network isolation + resource caps
    pip uninstall -y pip
WORKDIR /app
COPY server.py /app/server.py
RUN chown sandbox:sandbox /app
USER sandbox
EXPOSE 9000
CMD ["python", "-m", "uvicorn", "server:app", "--host", "0.0.0.0", "--port", "9000"]
