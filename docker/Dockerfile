FROM apache/airflow:3.3.2-python3.12

ARG RESTRICOES=https://raw.githubusercontent.com/apache/airflow/constraints-3.3.2/constraints-3.12.txt
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir "apache-airflow==3.3.2" -r /tmp/requirements.txt --constraint "${RESTRICOES}"

ENV PYTHONPATH=/app \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1
COPY --chown=airflow:root pipeline     /app/pipeline
COPY --chown=airflow:root banco        /app/banco
COPY --chown=airflow:root orquestracao /app/orquestracao
COPY --chown=airflow:root docker/entrypoint.sh /app/entrypoint.sh

ENTRYPOINT ["/usr/bin/dumb-init", "--", "bash", "/app/entrypoint.sh"]
