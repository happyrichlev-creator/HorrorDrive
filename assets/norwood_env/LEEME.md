# Norwood Environment Pack

Pack de entorno para la carretera boscosa de Norwood: árboles, plantas, rocas y mobiliario de carretera. Se usa junto a `..\NorwoodRoadKit` (ese kit no se ha tocado).

- Geometría y UV hechas en Blender 5.2 (scripts en `scripts\`).
- Texturas PBR generadas con Marso, a 1024 px como máximo.

## Carpetas

| Ruta | Contenido |
|---|---|
| `NorwoodEnvPack.blend` | Archivo fuente con todas las colecciones y LODs |
| `glb\<Categoría>\*.glb` | Un GLB por asset (LOD0), con texturas embebidas y colisión |
| `glb\<Categoría>\LOD\*_LOD1.glb`, `*_LOD2.glb` | LODs sin colisión |
| `textures\<Material>\` | Mapas sueltos (color, roughness, normal, AO; alpha en PNG) |
| `scripts\` | Generadores Python (`envlib.py`, `build_vegetation.py`, `build_props.py`, `materials.py`, `export.py`…) |
| `renders\sheet.png` | Lámina de referencia con todos los assets |
| `marso_jobs.json` | Diario de todos los trabajos de Marso (ids, prompts, estado) |
| `_superseded_textures\` | Materiales descartados, guardados por si acaso |

En total hay 76 GLB, unos 201 MB.

## Assets (triángulos del LOD0)

| Categoría | Assets |
|---|---|
| Coníferas | Pine_01_ScotsTall 2.6k · Pine_02_SpruceDense 7.5k · Pine_03_FirSparse 2.9k · Pine_04_SpruceCompact 8.1k · Pine_05_FirSpire 7.1k |
| Caducifolios | Tree_01_Birch 2.9k · Tree_02_BroadGreen 2.6k · Tree_03_AutumnSmall 1.8k |
| Plantas | Bush_01_Leafy · Bush_02_Bare · Bush_03_Round · Bush_04_Berry (350–560) · Fern_01 · Grass_01_TallClump · Grass_02_SeedHeads · Grass_03_Tuft · Weed_01_Leafy (36–96) |
| Rocas | Rock_01_BoulderLarge · Rock_02_BoulderFlat · Rock_03_Angular (2.4k) · Rock_04_Small 900 · Rock_05_StoneScatter 2.3k |
| Postes | Pole_01_Transformer 1.5k · Pole_02_Standard 0.9k (poste de 11 m) · PowerLine_Span_40m 1k |
| Señales | Sign_01_WarningCurve · Sign_02_Regulatory · Sign_03_Guide · Sign_04_ObjectMarker · Sign_05_Delineator (100–200) |
| Barreras | Guardrail_01_Section (3.81 m) · Guardrail_02_End · Fence_01_SplitRail · Fence_02_EndPost |

## Convenciones

- **Escala y ejes:** 1 unidad = 1 m. El origen está en la base. Los ejes se exportan con +Y arriba, igual que en el road kit.
- **LOD:** tienen LOD1 y LOD2 los 8 árboles, las 9 plantas y las rocas 01-04 (21 assets). Rock_05, postes, cable, señales y barreras solo tienen LOD0.
  - Árboles y plantas: LOD1 y LOD2 tienen menos tarjetas y ramas.
  - Rocas: LOD1 y LOD2 están diezmadas y sus texturas horneadas a 512 y 256 px.
- **Colisión:** solo la llevan los LOD0 de árboles, rocas y mobiliario, como nodos con sufijo `-convcolonly`. Godot los convierte en formas convexas al importar. Las plantas pequeñas no llevan colisión.
- **Follaje:** tarjetas con recorte alfa (glTF `MASK`, doble cara) y normales orientadas hacia fuera de la copa.
- **Materiales opacos:** usan backface culling.
- **Materiales compartidos:**
  - Cortezas: `M_Bark_*`
  - Follaje: `M_Fol_*`
  - Metal: `M_Steel_*`
  - Madera: `M_Wood_*`
  - Señales: `M_Sign_*`
  - Cada roca tiene su propio material (retexturizado con Marso).
- **Texturas:**
  - Mapas en JPEG, salvo los que llevan alfa, que van en PNG.
  - Se eliminaron los mapas metallic constantes a cero y los de IOR.

## Marso

- **Proyecto de Studio:** "Norwood Environment Pack" (`0c71ddec-49ab-4567-a615-32b90b0bda3d`).
- **Batch de retexturizado de rocas:** `0242b705e5894123`.
- **Diario de trabajos:** el resto está en `marso_jobs.json`.
- **Créditos:** se gastaron unos 1500 en el pack (saldo: 1297), por encima del máximo aprobado de ~1400. El exceso viene de regenerar el pino silvestre, la copa y la corteza del caducifolio y de reintentos tras límites de tasa.
- **Madera de la valla:** después se regeneró con aprobación (`sw_M_Wood_Fence_v2`, 51 créditos; saldo final: 1246). Esa madera la comparten la valla y los postes del guardarraíl. La versión anterior, demasiado clara, está en `_superseded_textures\M_Wood_Fence`.

## Diferencias con la referencia

- Las copas están hechas de tarjetas con alfa, no de geometría por aguja ni por hoja.
- Los tallos de semilla de la hierba son tan finos que a distancia se pierden y las semillas parecen flotar.
- Con el material estándar de Godot, media copa sale oscura: Godot invierte la normal en la cara trasera de las tarjetas. Se corrige con el shader `godot\foliage.gdshader` (ver Prueba en Godot).
- Los postes no llevan cables montados: el cable es un asset aparte (`PowerLine_Span_40m`).

## Retoques locales de color

Hechos con `scripts\fix_textures.py`, sin créditos: óxido del guardarraíl, verde del cartel de dirección y color, brillo y bordes de los arbustos 01, 03 y 04. Los originales están en `_superseded_textures\_before_colour_fix`.

## Prueba en Godot

Godot 4.8 importa los 76 GLB con texturas, recorte alfa y colisiones. En el proyecto HorrorDriveClaude el pack está en `res://assets/norwood_env` y la escena de muestra en `res://scenes/NorwoodEnvShowcase.tscn`.

En ese proyecto, los 11 materiales `M_Fol_*` usan `res://shaders/foliage.gdshader`. Si se vuelve a ejecutar `stage_assets.py`, puede regenerarlos como StandardMaterial3D y se perdería el cambio.

## Versión 2 de la vegetación

`scripts\vegetation2.py` genera hojas, tallos y briznas con polígonos reales; `scripts\grade_palette.py` ajusta los colores a la lámina de referencia sin usar Marso. Los recuentos de triángulos de la tabla de arriba son de la versión 1: ahora los árboles LOD0 tienen decenas de miles. Originales: `_superseded_textures\_v1_foliage` y `NorwoodEnvPack_v1.blend`. Escena de ejemplo en Godot: `scenes/NorwoodRoad.tscn`.
