import shutil
import sys
from pathlib import Path
from urllib.request import urlopen

ORIGEM = ("https://github.com/microsoft/sql-server-samples/releases/download/"
          "adventureworks/AdventureWorks2022.bak")
DESTINO = Path(__file__).resolve().parents[1] / "backup" / "AdventureWorks2022.bak"


def main() -> int:
    if DESTINO.exists() and DESTINO.stat().st_size > 0:
        print(f"Backup ja presente: {DESTINO} ({DESTINO.stat().st_size / 2**20:.0f} MB)")
        return 0
    temporario = DESTINO.with_suffix(".baixando")
    DESTINO.parent.mkdir(exist_ok=True)
    print(f"Baixando {ORIGEM}")
    try:
        with urlopen(ORIGEM, timeout=120) as resposta, temporario.open("wb") as saida:
            shutil.copyfileobj(resposta, saida, length=4 * 2**20)
        if temporario.stat().st_size < 10 * 2**20:
            raise OSError("arquivo baixado pequeno demais para ser o backup")
        temporario.replace(DESTINO)
    except (OSError, KeyboardInterrupt) as erro:
        temporario.unlink(missing_ok=True)
        print(f"Falha no download: {erro}. Baixe manualmente e salve em {DESTINO}")
        return 1
    print(f"Pronto: {DESTINO} ({DESTINO.stat().st_size / 2**20:.0f} MB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
