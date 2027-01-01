class_name DialogueData
extends Resource
## A conversation, played line by line by the DialogueRunner autoload.

@export var id: StringName                 ## Also the SaveManager.story flag that says it has taken place.
@export var lines: Array[DialogueLine] = []
