import secrets
import string
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]
CAMPOS_SENHA = ("SQLSERVER_SENHA", "POSTGRES_SENHA", "AIRFLOW_SENHA")


def senha(tamanho: int = 20) -> str:
    alfabeto = string.ascii_letters + string.digits
    while True:
        s = "".join(secrets.choice(alfabeto) for _ in range(tamanho))
        if any(c.islower() for c in s) and any(c.isupper() for c in s) and sum(c.isdigit() for c in s) >= 2:
            return s


def main(argumentos: list[str]) -> int:
    destino = RAIZ / ".env"
    if destino.exists() and "--substituir" not in argumentos:
        print(".env ja existe; nada foi alterado (use --substituir para gerar de novo).")
        return 0
    linhas = []
    for linha in (RAIZ / ".env.modelo").read_text(encoding="utf-8").splitlines():
        chave = linha.split("=", 1)[0]
        linhas.append(f"{chave}={senha()}" if chave in CAMPOS_SENHA else linha)
    destino.write_text("\n".join(linhas) + "\n", encoding="utf-8")
    print(f".env criado em {destino}. Login do Airflow: usuario 'admin', senha em AIRFLOW_SENHA.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
