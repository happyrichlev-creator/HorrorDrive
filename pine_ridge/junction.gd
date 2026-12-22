extends Node3D
## Ease into the cooler light under the canopy. No changes to the forest streamer or the road system.
@onready var sky:WorldEnvironment = $"../WorldEnvironment"
@onready var sun:DirectionalLight3D = $"../DirectionalLight3D"
var original:Environment
var local:Environment
var energy:float
var occlusion:bool
var last = -1.0

func _ready():
    original=sky.environment
    local=original.duplicate()
    energy=sun.light_energy
    occlusion=get_viewport().use_occlusion_culling

func _process(_delta):
    var cam=get_viewport().get_camera_3d()
    if not cam:return
    var distance=cam.global_position.distance_to(global_position)
    var factor=1.0-smoothstep(55.,185.,distance)
    if factor==last:return
    last=factor
    if factor>0:
        local.adjustment_saturation=lerpf(original.adjustment_saturation,.69,factor)
        local.adjustment_brightness=lerpf(original.adjustment_brightness,.91,factor)
        local.ambient_light_energy=original.ambient_light_energy*lerpf(1.,.69,factor)
        local.background_energy_multiplier=original.background_energy_multiplier*lerpf(1.,.72,factor)
        local.fog_density=lerpf(original.fog_density,.00065,factor)
        if sky.environment!=local:sky.environment=local
    else:
        sky.environment=original
    sun.light_energy=energy*lerpf(1.,.58,factor)
    get_viewport().use_occlusion_culling=occlusion or factor>0.

func _exit_tree():
    if original and is_instance_valid(sky):sky.environment=original
    if is_instance_valid(sun):sun.light_energy=energy
    if original:get_viewport().use_occlusion_culling=occlusion

