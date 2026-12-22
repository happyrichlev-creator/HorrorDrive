# Kit de carretera Norwood (2 carriles, asfalto americano)

Unidades en metros. Cada pieza empieza en el origen y avanza hacia -Z en Godot (+Y en Blender).

## Medidas
- Calzada: 7 m (2 carriles de 3,5 m). Las líneas blancas quedan justo fuera de los 7 m.
- Arcén asfaltado: 0,35 m por lado. Grava y hierba: 1,5 m con caída de 0,15 m. Base de tierra hasta 0,45 m bajo la calzada.
- Ancho total: 10,7 m (la hierba sobresale unos centímetros).

## Piezas (glb/)
| Archivo | Uso |
|---|---|
| Road_Straight_14m / 28m | Recta con doble línea amarilla |
| Road_Straight_14m_Passing | Recta con amarilla discontinua |
| Road_Straight_14m_NoCenter | Recta sin línea central |
| Road_Straight_14m_OneLane | Un carril de 3,5 m |
| Road_Curve_R20_90 / R35_90 / R80_22 | Curvas a la derecha: radio (m) y ángulo (grados) |
| Road_S_Curve | Curva en S: 30 grados a la derecha y 30 a la izquierda, radio 35 m |
| Road_Embankment_L / R | Talud de 8 m que se estrecha, para rematar un arcén |
| Road_T_Junction | Cruce en T; bocas Oeste, Este y Sur a 17,5 m del centro |
| Road_Shoulder_7m / 14m | Arcén suelto (lado derecho; gíralo 180 grados para el izquierdo) |
| Prop_GrassTuft | Mata de hierba sin colisión, para esparcir |

Para una curva a la izquierda, usa la misma curva entrando por su extremo final.
Cada pieza trae nodos `_Conn_*` en sus extremos para encajarlas. El sufijo `-col` hace que Godot cree la colisión al importar.

## Godot Road Generator
1. Copia `textures/`, `glb/` y `godot/M_RoadTrim.tres` a `res://norwood_road_kit/` (el .tres va en la raíz de esa carpeta o donde quieras; sus texturas apuntan a `res://norwood_road_kit/textures/`).
2. En el RoadContainer, asigna `M_RoadTrim.tres` a `material_resource`.
3. En cada RoadPoint (con Shift se cambian todos):
   - `traffic_dir` = [REVERSE, FORWARD], `auto_lanes` activado (sale la doble amarilla)
   - `lane_width` = 3.5
   - `shoulder_width_l` y `shoulder_width_r` = 0.35
   - `gutter_profile` = (1.5, -0.15)
4. Amarilla discontinua: desactiva `auto_lanes` y pon `lanes` = [SINGLE_LINE, SINGLE_LINE].
5. Para usar una pieza GLB dentro de la red (por ejemplo el cruce): crea un RoadContainer con RoadPoints en sus bocas (mismos valores), desmarca `create_geo` y añade el GLB como hijo.

El complemento no genera las matas de hierba. Se verificó contra el código de la rama `main` del complemento; no se ha probado dentro de Godot.

Al usar el complemento tampoco se generan la base de tierra ni las piedras sueltas; eso solo lo tienen las piezas GLB.

## Comparación con la referencia
`renders/sheet.png` reproduce la disposición de tu lámina. Diferencias:
- Las UV van en tiras rectas (también las curvas), no en arcos: es lo que exige el complemento y mantiene una densidad de píxel uniforme.
- Las texturas son procedurales, no fotográficas. El bosque, el coche y la figura son maquetas solo para el render.

## Texturas (textures/)
- `T_RoadTrim_*` (4096x1024): 8 columnas con la disposición del complemento; V = 14 m. BaseColor, Normal (OpenGL), ORM, Roughness y CrackMask.
- `T_Asphalt_*`, `T_Gravel_*`: cuadradas y repetibles en ambos ejes (3,5 m y 2 m).
- `T_GrassTuft`: con alfa.

## Fuentes
`NorwoodRoadKit.blend` y `scripts/` (ejecutar en Blender, en orden: make_textures, build_kit, reference_sheet, verify_kit).
`build_kit.py` borra el contenido de la escena abierta: úsalo en un archivo nuevo.
Hecho sin Marso en la nube (sin créditos gastados).
