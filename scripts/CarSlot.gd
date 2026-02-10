extends Node2D

@export var slot_id: int = 0

@onready var status_label = $StatusLabel
@onready var car_container = $CarContainer
@onready var interaction_area = $InteractionArea

var current_car = null
var is_occupied: bool = false

signal car_arrived(slot_id, car)
signal repair_started(slot_id, car)
signal repair_completed(slot_id, car)

func _ready():
	print("🔧 CarSlot " + str(slot_id) + ": Initialisation...")
	
	# DEBUG: Vérifier tous les nœuds
	print("  📍 Position globale: ", global_position)
	print("  📍 Position locale: ", position)
	
	if status_label:
		print("  ✅ StatusLabel trouvé")
	else:
		print("  ❌ StatusLabel non trouvé!")
	
	if car_container:
		print("  ✅ CarContainer trouvé à position: ", car_container.position)
	else:
		print("  ❌ CarContainer non trouvé!")
	
	if interaction_area:
		print("  ✅ InteractionArea trouvé")
		# Vérifier les layers de collision
		print("    - Layer: ", interaction_area.collision_layer)
		print("    - Mask: ", interaction_area.collision_mask)
		
		# Vérifier la shape
		var shape_node = interaction_area.get_node_or_null("CollisionShape2D")
		if shape_node:
			print("    ✅ CollisionShape2D trouvé")
			print("    📏 Position shape: ", shape_node.position)
			if shape_node.shape:
				print("    📏 Taille shape: ", shape_node.shape.size)
		else:
			print("    ❌ Pas de CollisionShape2D dans InteractionArea!")
	else:
		print("  ❌ InteractionArea non trouvé!")
	
	# Ajouter au groupe pour détection par distance
	add_to_group("car_slots")
	
	update_status()
	print("✅ CarSlot " + str(slot_id) + ": Prêt")

func can_interact():
	return true

func interact():
	if current_car:
		# Commencer la réparation
		if not current_car.is_being_repaired:
			start_repair()
		else:
			print("Réparation déjà en cours...")
	else:
		print("Aucune voiture dans ce slot")

func assign_car(car_scene):
	if is_occupied:
		print("Slot " + str(slot_id) + " déjà occupé!")
		return false
	
	var car_instance = car_scene.instantiate()
	car_container.add_child(car_instance)
	current_car = car_instance
	is_occupied = true
	
	current_car.repair_completed.connect(_on_repair_completed)
	
	update_status()
	car_arrived.emit(slot_id, current_car)
	
	print("🚗 Voiture assignée au slot " + str(slot_id))
	return true

func assign_car_instance(car_instance):
	"""Assigne une instance de voiture déjà créée (pour Firebase)"""
	if is_occupied:
		print("Slot " + str(slot_id) + " déjà occupé!")
		return false
	
	car_container.add_child(car_instance)
	current_car = car_instance
	is_occupied = true
	
	# Passer le slot_id à la voiture
	if car_instance.has_method("set_slot_id"):
		car_instance.set_slot_id(slot_id)
	elif "slot_id" in car_instance:
		car_instance.slot_id = slot_id
	
	current_car.repair_completed.connect(_on_repair_completed)
	
	update_status()
	car_arrived.emit(slot_id, current_car)
	
	print("🚗 Voiture (Firebase) assignée au slot " + str(slot_id))
	return true

func start_repair():
	if current_car and not current_car.is_being_repaired:
		print("🔧 Début réparation au slot " + str(slot_id))
		current_car.start_repair()
		repair_started.emit(slot_id, current_car)
		update_status()
	else:
		print("❌ Impossible de démarrer la réparation au slot " + str(slot_id))

func _on_repair_completed():
	print("✅ Réparation terminée au slot " + str(slot_id))
	repair_completed.emit(slot_id, current_car)
	# Attendre un peu avant de retirer la voiture
	await get_tree().create_timer(2.0).timeout
	remove_car()

func remove_car():
	if current_car:
		current_car.queue_free()
		current_car = null
		is_occupied = false
		update_status()
		print("🗑️ Voiture retirée du slot " + str(slot_id))

func update_status():
	if not current_car:
		status_label.text = "LIBRE"
		status_label.modulate = Color.GREEN
	elif current_car.is_being_repaired:
		status_label.text = "EN RÉPARATION"
		status_label.modulate = Color.YELLOW
	else:
		status_label.text = "OCCUPÉ"
		status_label.modulate = Color.ORANGE
