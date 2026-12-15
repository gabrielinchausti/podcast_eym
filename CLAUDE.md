# Podcast Economía y Mercado — Contexto del proyecto

## Qué es esto
Pipeline que genera automáticamente un podcast personal de ~5 minutos resumiendo
las columnas del suplemento **Economía y Mercado** del diario El País (Uruguay).
Originalmente se pensó como semanal (publicaban solo los lunes), pero en la
práctica las columnas salen repartidas en varios días de la semana — por eso
desde el 29/09/2026 corre **dos veces por semana** (lunes y jueves). El episodio
se escucha en Apple Podcasts durante el viaje al trabajo del dueño del proyecto
(Gabriel).

Este proyecto fue diseñado en conversaciones con Claude en claude.ai. Existe un
proyecto hermano con arquitectura de distribución similar (GitHub Releases + RSS
en GitHub Pages): un podcast que graba el informativo matinal de Radio Montecarlo
(CX20), repo `montecarlo-podcast`.

## Estado: en producción
El pipeline corre automático desde el 13/07/2026 (solo lunes hasta el 28/09,
lunes y jueves desde el 29/09/2026). Repo público:
https://github.com/gabrielinchausti/podcast_eym — feed en
https://gabrielinchausti.github.io/podcast_eym/feed.xml

## Arquitectura (4 etapas)
1. **Scraping** (`podcast_eym.py`): entra a https://www.elpais.com.uy/economia-y-mercado,
   junta links de notas con regex sobre el HTML crudo (patrón `/economia-y-mercado/<slug>`),
   baja cada nota y extrae título/autor/fecha/cuerpo desde el bloque
   `<script type="application/ld+json">` de tipo `schema.org/NewsArticle` que trae la
   página (`headline`/`author`/`datePublished`/`articleBody`). Usa `curl_cffi` con
   `impersonate="chrome"` en vez de `requests` — El País bloquea por fingerprint TLS.
   **Nota histórica (27/11/2026)**: hasta esta fecha `leer_articulo()` sacaba el cuerpo
   juntando texto de tags `<p>` del HTML + metadatos sueltos (`og:title`,
   `article:author`, `article:published_time`). El País rediseñó las páginas de nota y
   el cuerpo real dejó de estar en `<p>` visibles — quedó solo en ese bloque JSON-LD.
   Eso rompió la extracción en silencio (bodies de ~4 caracteres) y el modelo de guion
   de entonces (`gpt-4o-mini`) tapó el hueco inventando contenido plausible a partir
   del título, sin avisar — confirmado comparando guiones viejos reales contra el
   scraping de esas mismas notas. Quedan menos de 30 días de Releases para auditar
   (ver retención en `generar_rss.py`), así que no se puede saber con certeza desde
   cuándo exactamente. Si en el futuro el guion vuelve a sonar "genérico" o con
   afirmaciones que no se pueden rastrear a una cifra/nombre concreto, sospechar
   primero de la extracción (¿`leer_articulo()` está devolviendo cuerpos vacíos o muy
   cortos?) antes que del modelo o el prompt — hay un fallback al método viejo
   (`<p>` + metadatos) por si el bloque JSON-LD vuelve a cambiar de forma, pero si
   El País cambia de estructura otra vez va a hacer falta repetir este diagnóstico.
   La ventana (`--dias`) varía según qué corrida es, para que las dos no se pisen:
   lunes usa `--dias 4` (cubre jueves 10:00 → lunes 10:00), jueves usa `--dias 3`
   (cubre lunes 10:00 → jueves 10:00) — calculado en `publicar_episodio.sh` con
   `date +%u` (1=lunes...4=jueves). Si algún día hay que recuperar una corrida
   perdida mucho tiempo después, puede hacer falta pasar un `--dias` más amplio
   a mano para no perder notas viejas (la ventana es siempre relativa al momento
   de ejecución, no a un lunes/jueves fijo).
2. **Guion**: API de OpenAI (`gpt-6.2-sol`, desde el 27/11/2026 — antes `gpt-4o-mini`)
   escribe el guion en español rioplatense, con reglas de dicción radial (números en
   palabras) y una regla explícita de ir a contenido concreto (cifras, nombres,
   conclusiones puntuales) en vez de quedarse en meta-descripción genérica ("la nota
   destaca que..."). Nota: `gpt-6.2-sol` no acepta `temperature` custom (solo el
   default), por eso no se pasa ese parámetro. Duración variable: piso de ~70-80
   palabras por nota (mínimo ~30s hablados), techo total de 1800 palabras;
   instrucción explícita de no omitir ninguna nota recibida. Cada nota se le pasa
   al modelo hasta `MAX_CHARS_NOTA` (30.000) caracteres. Hasta el 15/12/2026 el tope
   era 8000 y cortaba las columnas largas (muchas tienen 9.000-14.000): el guion
   decía "la columna queda cortada" aunque El País entregaba el texto completo.
   Si vuelve a aparecer ese aviso, revisar primero este tope y el largo real del
   `articleBody`.
3. **Audio**: TTS de OpenAI (`gpt-4o-mini-tts`, voz "ash"). El guion se parte en
   trozos de ≤3000 caracteres cortando en fin de oración; los MP3 se concatenan.
4. **Distribución — 100% LOCAL, no GitHub Actions** (`publicar_episodio.sh` +
   `generar_rss.py`): GitHub Actions se probó y se abandonó — El País bloquea el
   rango de IPs de datacenter de los runners (403, incluso con curl_cffi). El
   pipeline completo corre en la Mac de Gabriel vía **launchd**
   (`~/Library/LaunchAgents/com.gabrielinchausti.podcast-eym.plist`), **lunes y
   jueves 10:00** hora Montevideo (`StartCalendarInterval` es un array con las dos
   entradas; Weekday 1 = lunes, Weekday 4 = jueves). El horario coincide con una
   reunión recurrente de Gabriel los lunes, así que la Mac suele estar despierta a
   esa hora — no usamos `pmset` para despertarla del sueño, así que si algún jueves
   la Mac está dormida a las 10, esa corrida no dispara y hay que recuperarla a mano.
   El script sube el MP3+guion a un Release de GitHub (`gh release create`, con
   fallback a `gh release upload --clobber` si el tag ya existe), actualiza y pushea
   `docs/feed.xml`, fuerza un rebuild de Pages (el automático no siempre dispara
   solo), borra Releases de más de 30 días, y limpia los archivos locales.
   El paso de scraping reintenta solo hasta 2 veces más (a los 10 y 30 min) si
   falla — El País tiene bloqueos 403 transitorios frecuentes (fallaron 3 de los
   primeros 5 lunes en producción) que se destraban solos pasado un rato, sin ser
   vencimiento de cookies. Si los 3 intentos fallan, recién ahí manda la
   notificación de fallo. Excepción: si no hay notas nuevas en la ventana,
   `podcast_eym.py` sale con código 3 (`SIN_NOTAS_NUEVAS`) y el script no reintenta
   ni publica; manda una notificación tranquila y termina OK. Pasa de verdad: la
   semana del 07/12/2026 El País publicó las 9 columnas juntas el lunes de
   madrugada y el jueves 10/12 no había nada nuevo (antes de este cambio eso se
   reintentaba 40 min y terminaba avisando una falla falsa).

## Archivos
- `podcast_eym.py` — scraping + guion + audio. `--solo-guion` genera solo el guion
  (sin audio, más barato para probar). El modo viejo `--rtf` (links desde un mail
  guardado) se borró el 13/12/2026; no hacía falta desde que se scrapea la sección.
- `generar_rss.py` — mantiene `episodios.json` y regenera `docs/feed.xml`. Retención
  por fecha (30 días, `PODCAST["dias_retencion"]`), no por cantidad fija — imprime
  `VENCIDO:<tag>` por cada episodio que sale de la ventana, para que el script
  externo borre el Release real de GitHub (si no, el feed listaría links rotos).
- `publicar_episodio.sh` — orquesta todo el pipeline de producción (ver arquitectura
  arriba). Loguea a `logs/publicar.log` (gitignored). Manda notificación de macOS
  (`osascript`) si algo falla.
- `~/Library/LaunchAgents/com.gabrielinchausti.podcast-eym.plist` — dispara
  `publicar_episodio.sh` lunes y jueves 10:00. Para probar a mano sin esperar:
  `launchctl kickstart gui/$(id -u)/com.gabrielinchausti.podcast-eym`. Si se edita
  el plist, hay que recargarlo (`kickstart` no alcanza para cambios de config):
  `launchctl bootout gui/$(id -u)/com.gabrielinchausti.podcast-eym` seguido de
  `launchctl bootstrap gui/$(id -u) <ruta-al-plist>`.
- `docs/cover.png` — logo del podcast (1400x1400) para `<itunes:image>`.
- `requirements.txt`, `README.md`.
- **NO existe `.github/workflows/`** — se borró a propósito, no dejar uno nuevo ahí
  salvo que el bloqueo de IP de GitHub Actions se resuelva de alguna forma.

## Credenciales — reglas estrictas
- `OPENAI_API_KEY` va como variable de entorno local (en `~/.zshrc`, porque
  `launchd` no hereda el shell interactivo — `publicar_episodio.sh` la sourcea
  explícito). NUNCA en el código, en commits, ni pegada en el chat.
- `cookies.txt` (sesión de El País, exportado con "Get cookies.txt LOCALLY") es
  local, NUNCA se commitea (`.gitignore`). Si la extensión exporta "todos los
  dominios" en vez de solo elpais.com.uy, filtrar con:
  `awk -F'\t' '/^#/ || /^$/ || $1 ~ /elpais\.com\.uy/' archivo_original > cookies.txt`
- El 403 al scrapear tiene DOS causas distintas, hay que diagnosticar cuál es antes
  de actuar — probar `extraer_links_seccion()` con y sin cookies:
  - **Sin cookies falla, con cookies anda**: las cookies están bien, el problema es
    otra cosa (raro).
  - **Con cookies falla, sin cookies anda**: las cookies vencieron (duran entre
    ~2 semanas y ~1 mes, variable, no fijo — probado el 10/08 y de nuevo el
    25/08/2026). Arreglo: reexportar, reemplazar `cookies.txt`, correr
    `launchctl kickstart gui/$(id -u)/com.gabrielinchausti.podcast-eym`.
  - **Fallan las dos**: bloqueo transitorio del sitio (pasó varias veces desde
    24/08/2026), no es cookies. El script ya reintenta solo (ver arquitectura) —
    si igual falló del todo, probar de nuevo más tarde suele alcanzar, sin tocar
    `cookies.txt`.
  Gabriel prefiere arreglar el vencimiento de cookies reactivo cuando pase, no
  quiso automatizar un aviso proactivo para eso (decisión tomada, no volver a
  proponerlo salvo que él lo pida). El reintento automático para el bloqueo
  transitorio sí lo pidió (16/09/2026).
- No usar usuario/contraseña de El País en ningún script.

## Cómo trabajar con Gabriel
- Hablarle en español (rioplatense). Explicar cada paso ANTES de ejecutarlo: le gusta
  entender el código a nivel de componente y aprender haciendo; no entregar cajas negras.
- Ir por etapas chicas verificando entendimiento compartido antes de avanzar.
- Conoce Git de proyectos anteriores (commits, branches, rebase vs merge) pero
  agradece que se le expliquen comandos nuevos. Es su primera vez con Claude Code
  específicamente (no solo con Claude) — puede necesitar más contexto sobre el
  funcionamiento de la herramienta en sí (sesiones, memoria, tools) al principio.
- Prefiere salidas concisas y bien organizadas.
- Usa `gh` CLI (instalado y autenticado como `gabrielinchausti`) para todo lo de GitHub.
