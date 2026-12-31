extends RefCounted
## The plan of the story map: every place, trail, clearing and border of the walkable forest at the lake, in world
## metres (x, z). Used by build_story_map.gd and tests/story_map_test.gd. Change a number here, then run the builder.

const WATER := 17.8
## The rectangle whose heights and ground textures the builder may change.
const RECT := Rect2i(-640, -1720, 710, 530)

# ------------------------------------------------------------------- creek, bridge, cabin hill

const CREEK := [Vector2(-606, -1604), Vector2(-570, -1598), Vector2(-520, -1606), Vector2(-470, -1594), Vector2(-425, -1589),
	Vector2(-385, -1579), Vector2(-345, -1577), Vector2(-296, -1586), Vector2(-250, -1590), Vector2(-205, -1583),
	Vector2(-172, -1589), Vector2(-146, -1592)]
const CREEK_BED := 17.05
const CREEK_FLAT := 1.5            # half width of the bed
const CREEK_BANK := 5.0            # the steep bank ends here at BANK_TOP, then a shallow dip up to CREEK_WIDE
const BANK_TOP := 19.4
const CREEK_WIDE := 16.0
const CREEK_WALL := 1.95           # invisible border at the water's edge, metres from the middle

const BRIDGE := Vector2(-296, -1586)
const BRIDGE_HALF := 6.2           # half length
const BRIDGE_Y := 19.6             # top of the planks

const CABIN := Vector2(-345, -1623)
const HILL_TOP := 26.0
const HILL_FLAT := 14.5
const HILL_FOOT := 34.0
const YARD_R := 17.0               # fence around the cabin's yard
## Room for the basement inside the hill: [lowest floor, highest ceiling]. Everything stays above the water plane.
const BASEMENT_Y := [18.6, 25.4]

# ------------------------------------------------------------------- relief: [centre, radius, height]

const HILLS := [[Vector2(-508, -1452), 30.0, 3.4], [Vector2(-436, -1484), 24.0, 2.6], [Vector2(-515, -1535), 26.0, 2.8],
	[Vector2(-430, -1342), 28.0, 2.4], [Vector2(-520, -1398), 22.0, 2.0], [Vector2(-155, -1335), 22.0, 1.6],
	[Vector2(-98, -1392), 22.0, 1.4], [Vector2(-270, -1535), 20.0, 1.5], [Vector2(-300, -1330), 22.0, 1.3],
	[Vector2(-400, -1505), 18.0, 1.6]]
## Places for the hunting towers: [centre, height of the ground, id]
const TOWERS := [[Vector2(-376, -1380), 22.4, "meadow"], [Vector2(-484, -1408), 22.6, "deep"], [Vector2(-60, -1342), 21.4, "shore"],
	[Vector2(-360, -1472), 22.2, "middle"]]

# ------------------------------------------------------------------- clearings: [centre, half sizes, turn, id]

const CLEARINGS := [
	[Vector2(-336, -1398), Vector2(31, 21), 0.25, "meadow"],
	[Vector2(-306, -1414), Vector2(15, 12), 0.0, "meadow_bay"],
	[Vector2(-376, -1380), Vector2(10, 10), 0.0, "tower_meadow"],
	[Vector2(-484, -1408), Vector2(13, 11), 0.4, "tower_deep"],
	[Vector2(-60, -1342), Vector2(13, 11), 0.0, "tower_shore"],
	[Vector2(-360, -1472), Vector2(14, 12), 0.2, "tower_middle"],
	[Vector2(-168, -1503), Vector2(16, 12), 0.5, "camp"],
	[Vector2(-201, -1540), Vector2(17, 17), 0.0, "parking"],
	[Vector2(-375, -1550), Vector2(11, 8), 0.2, "reveal"],
	[Vector2(-457, -1478), Vector2(9, 7), 0.0, "landmark"],
	[Vector2(-345, -1623), Vector2(17, 17), 0.0, "cabin"],
	[Vector2(-28, -1398), Vector2(8, 10), 0.0, "shore_tracks"],
	[Vector2(-250, -1562), Vector2(8, 5), 0.0, "river_rest"],
	[Vector2(-522, -1470), Vector2(12, 9), 1.0, "west_glade"],
]
const DEEP := [Vector2(-490, -1475), Vector2(105, 125)]      # deep forest: more trees, more shade

# ------------------------------------------------------------------- trails

const TRAILS := {
	"main": [Vector2(-213, -1538), Vector2(-240, -1520), Vector2(-268, -1490), Vector2(-288, -1455), Vector2(-306, -1424),
		Vector2(-334, -1402), Vector2(-364, -1391), Vector2(-398, -1396), Vector2(-430, -1420), Vector2(-452, -1448),
		Vector2(-464, -1474), Vector2(-456, -1508), Vector2(-424, -1534), Vector2(-378, -1549), Vector2(-338, -1557),
		Vector2(-303, -1567), Vector2(-296, -1576), Vector2(-296, -1579)],
	"river": [Vector2(-303, -1567), Vector2(-276, -1566), Vector2(-250, -1565), Vector2(-230, -1555), Vector2(-214, -1545)],
	"meadow_road": [Vector2(-109, -1300), Vector2(-122, -1298), Vector2(-150, -1306), Vector2(-192, -1331), Vector2(-240, -1354),
		Vector2(-286, -1376), Vector2(-318, -1394)],
	"tower_meadow": [Vector2(-362, -1391), Vector2(-370, -1385), Vector2(-375, -1381)],
	"west_loop": [Vector2(-430, -1420), Vector2(-456, -1402), Vector2(-484, -1396), Vector2(-512, -1408), Vector2(-534, -1440),
		Vector2(-530, -1478), Vector2(-520, -1508), Vector2(-490, -1524), Vector2(-456, -1508)],
	"shore": [Vector2(-186, -1524), Vector2(-172, -1507), Vector2(-152, -1482), Vector2(-120, -1463), Vector2(-80, -1448),
		Vector2(-42, -1428), Vector2(-22, -1398), Vector2(-24, -1355), Vector2(-34, -1314), Vector2(-56, -1284), Vector2(-74, -1264)],
	"tower_shore": [Vector2(-24, -1355), Vector2(-42, -1350), Vector2(-56, -1343)],
	"tower_middle": [Vector2(-288, -1455), Vector2(-306, -1456), Vector2(-328, -1466), Vector2(-346, -1467), Vector2(-356, -1471)],
	"cabin": [Vector2(-296, -1592), Vector2(-296.5, -1597), Vector2(-301, -1607), Vector2(-312, -1616), Vector2(-328, -1621)],
}
const TRAIL_HALF := 1.05

# ------------------------------------------------------------------- borders

const ROAD_WALL := 10.0            # along the gravel road, metres from its middle
const ROAD_END := 552.0            # metres along the gravel road where the forest opens
## South, west: from the gravel road around the hunting ground and over the creek. North of it the creek is the border.
const WEST_LINE := [Vector2(-110, -1224), Vector2(-190, -1268), Vector2(-270, -1290), Vector2(-370, -1300), Vector2(-460, -1326),
	Vector2(-540, -1386), Vector2(-575, -1470), Vector2(-576, -1550), Vector2(-570, -1596), Vector2(-568, -1614)]
## East: from the gravel road into the lake.
const EAST_LINE := [Vector2(-6, -1250), Vector2(-1, -1290), Vector2(8, -1325), Vector2(22, -1345), Vector2(38, -1354)]

## Zones of the design document: [id, centre, radius]
const ZONES := [
	["zone.lake_arrival", Vector2(-201, -1536), 18.0], ["zone.camp", Vector2(-168, -1503), 17.0],
	["zone.shore_woods", Vector2(-75, -1395), 60.0], ["zone.meadow", Vector2(-334, -1400), 34.0],
	["zone.deep_forest", Vector2(-490, -1475), 85.0], ["zone.reveal", Vector2(-375, -1550), 12.0],
	["zone.cabin_entry", Vector2(-345, -1623), 18.0],
]
const HUNT := [
	["hunt.shore", Vector2(-85, -1410), 45.0], ["hunt.river", Vector2(-270, -1550), 40.0],
	["hunt.meadow", Vector2(-336, -1398), 45.0], ["hunt.deep", Vector2(-490, -1475), 80.0],
]
const POIS := [
	["poi.camp_shore", Vector2(-160, -1496)], ["poi.shore_tracks", Vector2(-28, -1398)], ["poi.river_crossing", Vector2(-296, -1574)],
	["poi.river_rest", Vector2(-250, -1562)], ["poi.bridge_entry_a", Vector2(-296, -1578)], ["poi.bridge_entry_b", Vector2(-296, -1594)],
	["poi.open_meadow", Vector2(-336, -1398)], ["poi.lookout", Vector2(-376, -1380)], ["poi.fallen_tree", Vector2(-457, -1482)],
	["poi.deep_grove", Vector2(-522, -1470)], ["poi.reveal", Vector2(-375, -1550)], ["poi.cabin", Vector2(-345, -1623)],
]
const TRIGGERS := [
	["event.reveal_photo", Vector2(-375, -1550)], ["event.reveal_gate", Vector2(-296, -1595)],
	["zone.final_exit", Vector2(60, -1160)],
]
const CHECKPOINTS := [
	["spawn.lake_car", Vector2(-201, -1532)], ["checkpoint.chase_walk", Vector2(-318, -1619)], ["checkpoint.chase_drive", Vector2(-201, -1532)],
]


## A smooth line through the points, one point every `step` metres.
static func smooth(pts: Array, step: float) -> PackedVector2Array:
	var c := Curve2D.new()
	c.bake_interval = 0.5
	for i in pts.size():
		var a: Vector2 = pts[maxi(i - 1, 0)]
		var b: Vector2 = pts[mini(i + 1, pts.size() - 1)]
		var p: Vector2 = pts[i]
		var t := (b - a).normalized()
		c.add_point(p, -t * p.distance_to(a) * 0.33, t * p.distance_to(b) * 0.33)
	var l := c.get_baked_length()
	var n := maxi(roundi(l / step), 1)
	var out := PackedVector2Array()
	for i in n + 1:
		out.append(c.sample_baked(l * i / n))
	return out


## 0 in the middle of an ellipse, 1 at its edge.
static func ellipse(p: Vector2, centre: Vector2, half: Vector2, turn: float) -> float:
	var q := (p - centre).rotated(-turn)
	return Vector2(q.x / half.x, q.y / half.y).length()


## Points beside a line: + is the left hand of someone walking along it.
static func beside(line: PackedVector2Array, lat: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in line.size():
		var t := (line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]).normalized()
		out.append(line[i] + Vector2(t.y, -t.x) * lat)
	return out


static func along_road(c: Curve3D, from: float, to: float, step: float, lat: float) -> PackedVector2Array:
	var line := PackedVector2Array()
	var n := maxi(ceili((to - from) / step), 1)
	for i in n + 1:
		var p := c.sample_baked(lerpf(from, to, float(i) / n))
		line.append(Vector2(p.x, p.z))
	return beside(line, lat)


static func gap(c: Curve3D, p: Vector2) -> float:
	var q := c.get_closest_point(Vector3(p.x, 21.0, p.y))
	return Vector2(q.x, q.z).distance_to(p)


## All invisible borders as plain lines: {"road": [lines], "water": [lines], "wire": [lines]}.
## "wire" are the lines of the barbed wire: there the wire itself is the border (see build_story_map.gd).
static func borders(highway: Curve3D, gravel: Curve3D) -> Dictionary:
	var road: Array[PackedVector2Array] = []
	var water: Array[PackedVector2Array] = []
	var wire: Array[PackedVector2Array] = []
	var junction := highway.get_closest_offset(gravel.sample_baked(0.0))
	# west side: along the highway from where the older border ends, then along the gravel road, then around the forest
	var west := PackedVector2Array()
	for p in along_road(highway, junction - 110.0, junction + 30.0, 8.0, 13.85):
		if gap(gravel, p) < ROAD_WALL + 1.0:
			break
		west.append(p)
	for p in along_road(gravel, 0.0, ROAD_END, 9.0, ROAD_WALL):
		if gap(highway, p) > 13.0:
			west.append(p)
	var round_west := smooth([west[west.size() - 1]] + WEST_LINE, 6.0)
	road.append(west)
	wire.append(round_west)
	# east side: from the station's border along the gravel road, then into the lake
	var east := PackedVector2Array([Vector2(368.0, -1024.7)])
	var from := gravel.get_closest_offset(Vector3(368.0, 21.0, -1024.7)) + 4.0
	east.append_array(along_road(gravel, from, ROAD_END - 6.0, 9.0, -ROAD_WALL))
	var round_east := smooth([east[east.size() - 1]] + EAST_LINE, 6.0)
	road.append(east)
	wire.append(round_east)
	# the creek: both edges of the water, open under the bridge
	var creek := smooth(CREEK, 4.0)
	for side: float in [1.0, -1.0]:
		var part := PackedVector2Array()
		for p in beside(creek, CREEK_WALL * side):
			if absf(p.x - BRIDGE.x) < 1.5:
				continue
			if not part.is_empty() and part[part.size() - 1].x < BRIDGE.x and p.x > BRIDGE.x:
				part.append(_at_x(part[part.size() - 1], p, BRIDGE.x - 1.5))
				water.append(part)
				part = PackedVector2Array([_at_x(part[part.size() - 1], p, BRIDGE.x + 1.5)])
			part.append(p)
		water.append(part)
	# the way to the cabin: both sides of the bridge, the trail and the yard
	var trail := smooth(TRAILS.cabin, 3.0)
	var path := PackedVector2Array()
	for p in trail:
		if p.distance_to(CABIN) > YARD_R + 0.3:
			path.append(p)
	var ends: Array[Vector2] = []
	for side: float in [1.0, -1.0]:
		var x := BRIDGE.x + (1.5 if side < 0.0 else -1.5)      # walking north (-z): the left hand is west
		var l := beside(path, 2.9 * side)
		water.append(PackedVector2Array([Vector2(x, BRIDGE.y + 2.8), Vector2(x, BRIDGE.y), Vector2(x, l[0].y), l[0]]))
		ends.append(CABIN + (l[l.size() - 1] - CABIN).normalized() * (YARD_R + 0.3))
		l.append(ends[ends.size() - 1])
		road.append(l)
	road.append(arc(CABIN, YARD_R + 0.3, ends[0], ends[1], 4.0))
	return {"road": road, "water": water, "wire": wire}


static func _at_x(a: Vector2, b: Vector2, x: float) -> Vector2:
	return a.lerp(b, clampf((x - a.x) / (b.x - a.x), 0.0, 1.0))


## The long way round a circle from a to b.
static func arc(c: Vector2, r: float, a: Vector2, b: Vector2, step: float) -> PackedVector2Array:
	var from := (a - c).angle()
	var by := wrapf((b - c).angle() - from, -PI, PI)
	by -= signf(by) * TAU
	var n := ceili(absf(by) * r / step)
	var out := PackedVector2Array()
	for i in n + 1:
		out.append(c + Vector2.from_angle(from + by * i / n) * r)
	return out


## The walkable forest as one polygon (without the cabin side of the creek).
static func core(gravel: Curve3D) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.append_array(smooth([along_road(gravel, ROAD_END - 1.0, ROAD_END, 1.0, ROAD_WALL)[1]] + WEST_LINE, 8.0))
	var creek := smooth(CREEK, 8.0)
	for p in creek:
		if p.x > -566.0:
			out.append(p)
	out.append_array(PackedVector2Array([Vector2(-150, -1530), Vector2(-120, -1485), Vector2(-40, -1455), Vector2(10, -1410),
		Vector2(20, -1370)]))
	var e := EAST_LINE.duplicate()
	e.reverse()
	out.append_array(PackedVector2Array(e))
	return out
