#!/bin/zsh
# Pipeline completo: genera el episodio y lo publica en GitHub.
# Lo dispara launchd lunes y jueves 10:00
# (~/Library/LaunchAgents/com.gabrielinchausti.podcast-eym.plist).
set -euo pipefail

PROJECT_DIR="/Users/gabrielinchausti/Dropbox/Github/podcast_eym"
REPO="gabrielinchausti/podcast_eym"
LOG_DIR="$PROJECT_DIR/logs"
LOG_FILE="$LOG_DIR/publicar.log"

mkdir -p "$LOG_DIR"
exec >> "$LOG_FILE" 2>&1

notificar_fallo() {
    osascript -e 'display notification "Revisá logs/publicar.log" with title "Podcast EyM: falló la publicación"'
}
trap notificar_fallo ERR

echo "===== $(date '+%Y-%m-%d %H:%M:%S') Arrancando publicación ====="

export PATH="/opt/homebrew/bin:$PATH"
source ~/.zshrc 2>/dev/null || true

cd "$PROJECT_DIR"
PYTHON="$PROJECT_DIR/venv/bin/python3"

FECHA=$(date +%F)
MP3="episodio-eym-$FECHA.mp3"
GUION="guion-eym-$FECHA.txt"
TAG="eym-$FECHA"

# Dos corridas por semana, sin superposición: lunes cubre jueves 10:00->lunes 10:00 (4 días),
# jueves cubre lunes 10:00->jueves 10:00 (3 días). date +%u: 1=lunes ... 4=jueves.
if [ "$(date +%u)" = "4" ]; then
    DIAS=3
else
    DIAS=4
fi

echo "Paso 1/6: generando episodio (scraping + guion + audio, --dias $DIAS)..."
# Código 3 = no hay notas nuevas en la ventana (ver SIN_NOTAS_NUEVAS en podcast_eym.py):
# no es una falla, así que no se reintenta ni se avisa como error.
# Cualquier otro código distinto de 0 se trata como bloqueo transitorio y se reintenta.
for espera in 600 1800 0; do
    codigo=0
    "$PYTHON" podcast_eym.py --dias "$DIAS" --cookies cookies.txt --salida "$MP3" || codigo=$?
    if [ "$codigo" -eq 0 ]; then
        break
    fi
    if [ "$codigo" -eq 3 ]; then
        echo "  No hubo notas nuevas en los últimos $DIAS días. No se publica episodio."
        osascript -e 'display notification "No hubo notas nuevas, hoy no hay episodio." with title "Podcast EyM"'
        echo "===== $(date '+%Y-%m-%d %H:%M:%S') Sin episodio (sin notas nuevas) ====="
        exit 0
    fi
    if [ "$espera" -eq 0 ]; then
        echo "  Último intento falló (código $codigo). Me rindo."
        notificar_fallo
        exit 1
    fi
    echo "  Intento falló (código $codigo, probable bloqueo transitorio de El País). Espero $((espera / 60)) min y reintento..."
    sleep "$espera"
done

if [ ! -f "$MP3" ] || [ ! -f "$GUION" ]; then
    echo "ERROR: no se generaron los archivos esperados ($MP3 / $GUION)."
    notificar_fallo
    exit 1
fi

echo "Paso 2/6: subiendo Release a GitHub..."
gh release create "$TAG" \
    --repo "$REPO" \
    --title "Economía y Mercado — $FECHA" \
    --notes "Episodio generado automáticamente." \
    "$MP3" "$GUION" \
  || gh release upload "$TAG" "$MP3" "$GUION" --repo "$REPO" --clobber

MP3_URL="https://github.com/$REPO/releases/download/$TAG/$MP3"
BYTES=$(stat -f%z "$MP3")

echo "Paso 3/6: actualizando feed RSS..."
SALIDA_RSS=$("$PYTHON" generar_rss.py \
    --titulo "Economía y Mercado — $FECHA" \
    --url "$MP3_URL" \
    --bytes "$BYTES")
echo "$SALIDA_RSS"

echo "Paso 4/6: borrando releases de más de 30 días (si hay)..."
VENCIDOS=$(echo "$SALIDA_RSS" | grep "^VENCIDO:" | cut -d: -f2 || true)
if [ -n "$VENCIDOS" ]; then
    echo "$VENCIDOS" | while read -r tag_viejo; do
        echo "  Borrando release $tag_viejo..."
        gh release delete "$tag_viejo" --repo "$REPO" --yes --cleanup-tag \
            || echo "  (no se pudo borrar $tag_viejo, sigo igual)"
    done
else
    echo "  Ningún release vencido esta vez."
fi

echo "Paso 5/6: commiteando feed actualizado..."
git add docs/feed.xml episodios.json
git commit -m "Episodio $FECHA" || echo "  Sin cambios para commitear."
git push

echo "  Forzando rebuild de GitHub Pages (el automático a veces no dispara)..."
gh api "repos/$REPO/pages/builds" -X POST >/dev/null || echo "  (no se pudo forzar el rebuild, GitHub debería igual dispararlo solo)"

echo "Paso 6/6: limpiando archivos locales..."
rm -f "$MP3" "$GUION"

osascript -e "display notification \"Episodio del $FECHA publicado.\" with title \"Podcast EyM\""
echo "===== $(date '+%Y-%m-%d %H:%M:%S') Publicación completa ====="
