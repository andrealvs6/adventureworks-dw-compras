#!/usr/bin/env bash
set -euo pipefail

: "${AIRFLOW_USUARIO:?defina AIRFLOW_USUARIO no .env}"
: "${AIRFLOW_SENHA:?defina AIRFLOW_SENHA no .env}"

python - <<'PY'
import json, os, pathlib
arquivo = pathlib.Path(os.environ["AIRFLOW__CORE__SIMPLE_AUTH_MANAGER_PASSWORDS_FILE"])
arquivo.parent.mkdir(parents=True, exist_ok=True)
arquivo.write_text(json.dumps({os.environ["AIRFLOW_USUARIO"]: os.environ["AIRFLOW_SENHA"]}))
arquivo.chmod(0o600)
PY

: "${POSTGRES_SENHA:?defina POSTGRES_SENHA no .env}"
AIRFLOW__DATABASE__SQL_ALCHEMY_CONN="$(python -c 'import os, urllib.parse as u; print("postgresql+psycopg2://dw_admin:" + u.quote(os.environ["POSTGRES_SENHA"], safe="") + "@armazem:5432/airflow")')"
export AIRFLOW__DATABASE__SQL_ALCHEMY_CONN

echo ">> migrando o banco de metadados do Airflow"
airflow db migrate > /dev/null
echo ">> pool leitura_origem (3 capturas simultaneas no SQL Server)"
airflow pools set leitura_origem 3 "Capturas simultaneas permitidas na origem" > /dev/null

exec airflow standalone
