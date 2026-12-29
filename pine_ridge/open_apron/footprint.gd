@tool
extends Node3D
## Local Pine Ridge footprint. Filter the original cells before the streamer builds
## its block index. Source data, wind materials, LODs and all other blocks stay shared.
const ORIGIN = Vector2(413,-999.2)
const FOOTPRINT = [Vector2(-15.0000,-12.8000), Vector2(15.0000,-12.8000), Vector2(15.0000,7.2000), Vector2(16.6880,9.0494), Vector2(16.2620,9.9897), Vector2(15.8463,10.9338), Vector2(15.4395,11.8820), Vector2(15.0426,12.8351), Vector2(14.6556,13.7911), Vector2(14.2775,14.7523), Vector2(13.9102,15.7169), Vector2(13.5522,16.6851), Vector2(13.2043,17.6580), Vector2(12.8668,18.6331), Vector2(12.5386,19.6130), Vector2(12.2215,20.5962), Vector2(11.9140,21.5823), Vector2(11.6173,22.5724), Vector2(11.3311,23.5645), Vector2(5.0000,15.0000), Vector2(-4.2000,15.0000), Vector2(-5.9606,21.3997), Vector2(-6.5288,20.5532), Vector2(-7.1052,19.7126), Vector2(-7.6897,18.8779), Vector2(-8.2823,18.0491), Vector2(-8.8826,17.2263), Vector2(-9.4907,16.4094), Vector2(-10.1063,15.5984), Vector2(-10.7293,14.7934), Vector2(-11.3596,13.9943), Vector2(-11.9970,13.2010), Vector2(-12.6414,12.4137), Vector2(-13.2927,11.6324), Vector2(-13.9506,10.8569), Vector2(-14.6148,10.0880), Vector2(-15.2830,9.3264), Vector2(-15.9545,8.5700), Vector2(-16.6303,7.8178), Vector2(-17.3102,7.0696), Vector2(-17.9942,6.3254), Vector2(-18.6822,5.5851), Vector2(-19.3738,4.8488), Vector2(-15.0000,3.7600)]
var filtered := false

func intersects(x:float,z:float,r:float) -> bool:
    if x<393 or x>434 or z< -1016 or z> -974: return false
    var p := Vector2(x,z)-ORIGIN
    # Allow for low branches over the approach lanes.
    if is_equal_approx(r,.38):r=1.8
    var poly := PackedVector2Array(FOOTPRINT)
    if Geometry2D.is_point_in_polygon(p,poly): return true
    for i in poly.size():
        if Geometry2D.get_closest_point_to_segment(p,poly[i-1],poly[i]).distance_squared_to(p)<r*r: return true
    return false

func _enter_tree():
    if filtered or not has_node("Forest"):return
    filtered=true
    var forest=get_node("Forest")
    var src=forest.data
    var updated=src.duplicate(false)
    updated.kinds=src.kinds.duplicate()
    var cut={}
    for kind in src.kinds:
        var old=src.kinds[kind]
        var b:PackedFloat32Array=old.buf
        var cells:PackedInt32Array=old.cells
        var gone=[]
        var new_cells=cells.duplicate()
        var tree=src.hero.has(kind)
        var r=.38 if tree else (2.3 if kind.begins_with("Bush") else (.92 if kind.begins_with("Rock") else 1.15))
        for i in range(0,cells.size(),4):
            new_cells[i+2]-=gone.size()
            if cells[i]!=12 and cells[i]!=13:continue
            if cells[i+1]!=-32 and cells[i+1]!=-31:continue
            for j in range(cells[i+2],cells[i+2]+cells[i+3]):
                if intersects(b[j*12+3],b[j*12+11],r):
                    new_cells[i+3]-=1
                    gone.append(j)
        if gone.is_empty():continue
        var buf=PackedFloat32Array()
        var first=0
        for j in gone:
            buf.append_array(b.slice(first,j*12))
            first=(j+1)*12
        buf.append_array(b.slice(first))
        var kept=PackedInt32Array()
        for i in range(0,new_cells.size(),4):
            if new_cells[i+3]>0:kept.append_array(new_cells.slice(i,i+4))
        updated.kinds[kind]={"buf":buf,"cells":kept}
        cut[kind]=gone.size()
    forest.data=updated
    var col=get_node("Collision")
    var trunks:PackedVector3Array=col.trunks
    for i in range(trunks.size()-1,-1,-1):
        if intersects(trunks[i].x,trunks[i].z,.38):trunks.remove_at(i)
    col.trunks=trunks
    var rocks:PackedVector3Array=col.rocks
    var radii:PackedFloat32Array=col.rock_radii
    for i in range(rocks.size()-1,-1,-1):
        if intersects(rocks[i].x,rocks[i].z,maxf(.92,radii[i])):
            rocks.remove_at(i)
            radii.remove_at(i)
    col.rocks=rocks
    col.rock_radii=radii
    if DisplayServer.get_name()!="headless":
        var node=get_node("FarForest/F_1_-4")
        var mm:MultiMesh=node.multimesh
        var data=mm.buffer
        var clean=PackedFloat32Array()
        for i in range(0,data.size(),16):
            if not intersects(data[i+3],data[i+11],.38):clean.append_array(data.slice(i,i+16))
        if clean.size()!=data.size():
            var replacement=MultiMesh.new()
            replacement.transform_format=MultiMesh.TRANSFORM_3D
            replacement.use_custom_data=true
            replacement.mesh=mm.mesh
            replacement.instance_count=clean.size()/16
            replacement.buffer=clean
            node.multimesh=replacement
    set_meta("pine_ridge_clearance",cut)

