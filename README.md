# Podcast Economía y Mercado (automatizado)

Podcast personal que resume las columnas del suplemento Economía y Mercado de
El País (Uruguay). Lunes y jueves a las 10:00 (hora Montevideo), `launchd` corre
`publicar_episodio.sh` en una Mac local, que:

1. Scrapea las notas nuevas de la sección (lunes: desde el jueves; jueves: desde el lunes).
2. Genera un guion con la API de OpenAI y lo convierte a MP3 con su TTS.
3. Sube el MP3 y el guion a un Release del repo.
4. Actualiza `docs/feed.xml`, el RSS al que está suscripto Apple Podcasts.
5. Borra los Releases de más de 30 días.

Si no hay notas nuevas, no publica episodio. Corre local y no en GitHub Actions
porque El País bloquea las IPs de datacenter.

## Uso a mano

    pip install -r requirements.txt
    export OPENAI_API_KEY="sk-..."
    python3 podcast_eym.py --dias 4 --cookies cookies.txt --solo-guion   # barato, sin audio
    ./publicar_episodio.sh                                                # corrida completa + publicación

`cookies.txt` es la sesión de suscriptor de El País exportada del navegador.
Nunca se commitea.

Detalle de operación y diagnóstico de fallas: ver `CLAUDE.md`.
