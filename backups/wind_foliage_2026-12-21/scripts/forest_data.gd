extends Resource
## Plant positions of ForestHighway, written by tools/build_forest_highway_environment.gd, read by forest_streamer.gd.

## Draw tiers: {kind, mesh, block (32 or 64 m), out (m, nothing drawn further away), shadow (0 off, 1 on, 2 only)}
@export var tiers: Array[Dictionary] = []
## kind -> {"buf": 12 floats per plant (MultiMesh layout), "cells": [x, z, first, count] per 32 m cell, sorted by 64 m block}
@export var kinds: Dictionary = {}
## Trees drawn with the full model next to the camera: kind -> mesh
@export var hero: Dictionary = {}
@export var hero_distance := 24.0