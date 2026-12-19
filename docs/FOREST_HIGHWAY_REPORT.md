# ForestHighway: importación de assets y terreno Terrain3D

Fecha: 16-12-2026. Godot 4.8 (Steam), Terrain3D 1.1.0.

## Escenas que no se tocaron
`maps/test_map.tscn` (escena principal), `road_demos/` y `addons/road-generator/` siguen igual.
`project.godot` solo recibió la sección `[editor_plugins]` (Road Generator + Terrain3D).

## Assets importados (originales intactos en `D:\Загрузки`)
| Carpeta | Contenido |
|---|---|
| `assets/norwood_road_kit/glb/` | 14 piezas de carretera + `Prop_GrassTuft` (colisión `-col`) |
| `assets/norwood_road_kit/M_RoadTrim_RoadGenerator.tres` | Material para el RoadContainer del Road Generator (rutas ya corregidas) |
| `assets/norwood_env/glb/<Categoría>/` | 34 assets LOD0 (colisión `-convcolonly`) + `LOD/` con LOD1-2: 76 GLB |
| `assets/*/materials/` | 40 materiales compartidos `.tres` (3 del kit de carretera, 37 del pack de entorno) |
| `assets/*/textures/` | Texturas sueltas usadas por esos materiales (una sola copia) |
| `assets/vehicles/fairheaven/` | `Fairheaven_Dashboard.glb`, `Fairheaven_LT80_Dynamic.glb` |

Sin texturas duplicadas: cada `.glb.import` usa `gltf/embedded_image_handling=0` (descarta las
texturas embebidas) y reasigna sus materiales a los `.tres` compartidos. Cada escena importada
ocupa 0,1-0,5 MB. Los dos GLB del Fairheaven se importaron tal cual: Godot extrajo sus texturas
junto al archivo, y puede que repitan las de `Car Assets/`.

## Terreno (`scenes/ForestHighway.tscn`)
Nodos: WorldEnvironment, Terrain3D, DirectionalLight3D, LakeWater (plano de agua), Camera3D.

- 2048 × 4096 m a 1 m/vértice (zona jugable de 2 × 4 km), alturas 8-256 m.
  Datos en `terrain/forest_highway/` (128 regiones de 256 m).
- Origen: X -1024..1024, Z -2048..2048. El norte es -Z.
- **Montañas** alrededor de todo el mapa (hasta 256 m), con un paso al sur por donde entra la
  carretera y un desfiladero al este por donde sale el río.
- **Colinas** en la mitad sur (inicio a ~65 m), que bajan hacia el valle.
- **Plataforma de la gasolinera**: 90 × 140 m, totalmente plana (desviación 0,00001 m), a 51,85 m,
  al este del trazado. Centro en (122, 51.85, 600), girada -9,9° para seguir la carretera.
- **Valle forestal plano** al final de la carretera, a 20,5 m.
- **Lago** al norte, con orilla irregular. Centro en (230, 17.8, -1470), agua a 17,8 m y fondo de
  hasta 9 m de profundidad.
- **Río** desde la orilla sureste del lago hacia el desfiladero del este, con una franja llana de
  bosque a cada lado.
- **Trazado de la carretera**: el terreno tiene una franja suavizada (pendiente ≤ 7 %) por donde
  irá. No hay carretera, vegetación ni edificios. La línea central está en
  `terrain/forest_highway_layout.json` (`road_centerline_godot`).

### Texturas PBR (CC0, 2048 px, `textures/terrain/`, créditos en `CREDITS.md`)
| ID | Nombre | Fuente | Uso |
|---|---|---|---|
| 0 | Grass | ambientCG Grass004 | claros y praderas del valle y el río |
| 1 | ForestGround | Poly Haven forest_ground_04 | base de todo el bosque |
| 2 | Soil | Poly Haven brown_mud_dry | pendientes medias, orillas, mezcla en montaña |
| 3 | Gravel | ambientCG Gravel043 | plataforma, fondos del lago y del río |
| 4 | Rock | Poly Haven rock_face_03 | montañas y pendientes > 33° |

Empaquetadas para Terrain3D: albedo + altura y normal OpenGL + rugosidad.

## Capturas
`docs/forest_highway_renders/`: `00_layout_map` (mapa en planta, la línea amarilla es solo la
guía del trazado), `01_road_start_fp`, `02_aerial_pad_lake`, `03_overview_south`, `04_pad_close`,
`05_lake_river`, `06_top_down`.

## Diferencias con la referencia
- Hasta que no se planten los árboles, se ve mucha tierra de bosque. En las referencias todo está cubierto de pinos.
- Las montañas son más bajas y uniformes que en las imágenes: el tope de 256 m sobre 2 km de ancho
  da crestas tipo muralla. No hay nieve en las cumbres porque no había textura de nieve.
- La roca sale rojiza con el sol de atardecer. Se puede enfriar con `albedo_color` de la textura 4.
- Fuera de los 2 × 4 km no hay terreno: desde el aire se ve el borde del mapa (`world_background` = ninguno).
- Las regiones son de 256 m (Terrain3D eligió ese tamaño). El total sí es 2048 × 4096 como en la referencia.
- El agua es un plano simple, sin shader de agua.

## Verificación
- Importación headless: sin errores.
- El editor abre `ForestHighway.tscn` sin errores de carga. Al cerrar el editor en modo headless
  aparecen avisos de memoria no liberada (RID y ObjectDB), que vienen de un plugin al salir. No
  afectan al proyecto. Falta comprobarlo con el editor normal abierto.

## Regenerar
1. `scripts/tools/python/gen_forest_highway.py <carpeta>`: genera el mapa de alturas y el de
   control (con el Python de Blender: `-I`).
2. `godot --headless --path . --script res://scripts/tools/build_forest_highway.gd -- <carpeta>`
3. `godot --path . --script res://scripts/tools/capture_forest_highway.gd -- <carpeta de salida>`

## Actualización 2026-12-16: día, agua, río y orillas

- Cielo: HDRI CC0 de Poly Haven `kloofendal_48d_partly_cloudy_puresky` (azul con nubes), en `shaders/sky_hdri.gdshader`. El sol (`DirectionalLight3D`) está alineado con el sol del HDRI: suroeste, 47,9° de elevación.
- Sombras: 4 cascadas que se funden entre sí, hasta 1200 m. La mancha negra era la sombra de las montañas con el sol del atardecer (14°) y ya no aparece.
- Agua: `shaders/water.gdshader` (en `terrain/forest_highway_water.tres`). Absorción por profundidad: transparente y turquesa en lo poco profundo, verde azulado en lo hondo. Tiene refracción, reflejos en espacio de pantalla con el cielo como respaldo, y ondulaciones de ruido animadas. El plano ahora cubre el lago y el río completos.
- Río: cauce con meandros. Más hondo en la orilla exterior, que es de piedra. Bancos de arena bajos en el lado interior de las curvas. Se ensancha al salir del lago.
- Lago: playa de arena al noreste, con una franja poco profunda y clara; orilla de canto rodado al suroeste; el resto, hierba húmeda. Fondo de arena y piedras.
- Texturas nuevas (CC0, Poly Haven): Sand `coast_sand_01` (id 5) y Pebbles `ganges_river_pebbles` (id 6).
- Nodo `ShoreRocks`: 270 rocas Norwood en las orillas de piedra, tomadas de `shore_rocks_godot` en `terrain/forest_highway_layout.json`.
- Capturas nuevas: 07_lake_rocky_shore, 08_lake_beach, 09_river_bend, 10_lake_from_meadow.
- Limitaciones: de lejos y con ángulo rasante, el lago refleja sobre todo el cielo y se ve azul claro. Todavía no hay árboles que reflejar, como en la foto de referencia.
