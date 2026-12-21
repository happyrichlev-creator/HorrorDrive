@tool
extends Node3D
## Local Pine Ridge footprint. Filter the original cells before the streamer builds
## its block index. Source data, wind materials, LODs and all other blocks stay shared.
const ORIGIN = Vector2(413,-999.2)
const FOOTPRINT = [Vector2(-13.0000,-8.0000), Vector2(13.0000,-8.0000), Vector2(13.0000,0.0000), Vector2(14.7800,0.0000), Vector2(14.7800,8.0000), Vector2(15.6822,9.7307), Vector2(15.2639,10.6807), Vector2(14.8546,11.6348), Vector2(14.4552,12.5939), Vector2(14.0658,13.5558), Vector2(13.6854,14.5231), Vector2(13.3157,15.4938), Vector2(12.9554,16.4681), Vector2(12.6053,17.4473), Vector2(12.2657,18.4285), Vector2(11.9354,19.4147), Vector2(11.6162,20.4042), Vector2(11.3068,21.3966), Vector2(7.0000,15.0000), Vector2(-6.0000,15.0000), Vector2(-7.1052,19.7126), Vector2(-7.6897,18.8779), Vector2(-8.2823,18.0491), Vector2(-8.8826,17.2264), Vector2(-9.4907,16.4094), Vector2(-10.1063,15.5984), Vector2(-10.7293,14.7934), Vector2(-11.3596,13.9943), Vector2(-11.9970,13.2010), Vector2(-12.6414,12.4137), Vector2(-13.2927,11.6325), Vector2(-13.9506,10.8570), Vector2(-14.6148,10.0880), Vector2(-15.2830,9.3264), Vector2(-15.9545,8.5701), Vector2(-16.6303,7.8178), Vector2(-17.3102,7.0696), Vector2(-17.9942,6.3254), Vector2(-18.6822,5.5851), Vector2(-13.0000,8.0000)]
var filtered := false

func intersects(x:float,z:float,r:float) -> bool:
    if x<393 or x>434 or z< -1011 or z> -974: return false
    var p := Vector2(x,z)-ORIGIN
    # The low branches over the front kerb extend farther than the trunk.
    if is_equal_approx(r,.38) and p.y>15. and p.y<16.25 and absf(p.x)<6.:r=1.26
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
        var r=.38 if tree else (.62 if kind.begins_with("Bush") else (.92 if kind.begins_with("Rock") else .23))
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

