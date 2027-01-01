class_name DialogueLine
extends Resource
## One line of a DialogueData: who says it, the words, and what the character on screen does meanwhile.

@export var id: StringName
@export var speaker: StringName            ## Picks the sound of the letters, DialogueRunner.VOICES.
@export_multiline var text := ""
@export_group("Character")
@export var clip: StringName               ## Animation of the character from this line on. Empty = stands idle.
@export var clip_start := 0.0              ## Where in the clip to begin, seconds.
@export var keep_clip := false             ## Goes on after the text is out, and into the next line with the same clip.
@export_range(0.0, 1.0) var look := 1.0    ## How much the head turns to the player.
@export_group("Sound")
@export var sound: AudioStream             ## Something heard at the character during the line.
@export var sound_delay := 0.0
