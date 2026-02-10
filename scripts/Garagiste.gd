extends CharacterBody2D

@export var speed: float = 300.0
@export var interaction_range: float = 150.0  # Portée d'interaction

@onready var animated_sprite = $AnimatedSprite2D
@onready var interaction_area = $Area2D

var current_direction: String = "idle"
var nearest_interactable = null
var is_repairing: bool = false
var current_car = null

func _ready():
	print("🚶 Garagiste: Prêt")
	print("  📍 Position: ", global_position)
	
	# Configuration de l'Area2D si elle existe
	if interaction_area:
		print("  ✅ InteractionArea trouvée")
		
		# Configurer les layers pour qu'ils correspondent aux slots
		interaction_area.collision_layer = 1  # Layer 1
		interaction_area.collision_mask = 8   # Détecte le layer 8 (des slots)
		
		print("    - Layer: ", interaction_area.collision_layer)
		print("    - Mask: ", interaction_area.collision_mask)
		
		interaction_area.area_entered.connect(_on_area_entered)
		interaction_area.area_exited.connect(_on_area_exited)
		
		# Ajouter un debug visuel
		add_debug_area()
	else:
		print("  ⚠️ InteractionArea non trouvée, utilisation de la détection par distance")

func _physics_process(delta):
	if not is_repairing:
		handle_movement()
		update_animation()
		move_and_slide()
		
		# Détection par distance si Area2D ne fonctionne pas
		if not interaction_area:
			detect_nearby_slots_by_distance()
	else:
		velocity = Vector2.ZERO
		if animated_sprite and animated_sprite.sprite_frames != null:
			animated_sprite.play("idle")

func add_debug_area():
	"""Ajoute un rectangle de debug pour visualiser la zone d'interaction"""
	var shape_node = interaction_area.get_node_or_null("CollisionShape2D")
	if shape_node and shape_node.shape:
		var debug_rect = ColorRect.new()
		debug_rect.name = "DebugArea"
		debug_rect.color = Color(0, 1, 0, 0.2)  # Vert semi-transparent
		
		if shape_node.shape is RectangleShape2D:
			var shape_size = shape_node.shape.size
			debug_rect.size = shape_size
			debug_rect.position = -shape_size / 2
			debug_rect.pivot_offset = shape_size / 2
		
		interaction_area.add_child(debug_rect)
		print("  🟢 Zone de debug ajoutée")

func detect_nearby_slots_by_distance():
	"""Détecte les slots à proximité par distance"""
	var slots = get_tree().get_nodes_in_group("car_slots")
	var closest_slot = null
	var closest_distance = interaction_range
	
	for slot in slots:
		if slot.current_car and not slot.current_car.is_being_repaired:
			var distance = global_position.distance_to(slot.global_position)
			if distance < closest_distance:
				closest_distance = distance
				closest_slot = slot
	
	if closest_slot != nearest_interactable:
		if closest_slot:
			print("📍 Slot détecté à ", int(closest_distance), " pixels")
			nearest_interactable = closest_slot
		elif nearest_interactable:
			print("⬅️ Plus de slot proche")
			nearest_interactable = null

func handle_movement():
	var input_vector = Vector2.ZERO
	input_vector.x = Input.get_action_strength("ui_right") - Input.get_action_strength("ui_left")
	input_vector.y = Input.get_action_strength("ui_down") - Input.get_action_strength("ui_up")
	
	input_vector = input_vector.normalized()
	velocity = input_vector * speed

func update_animation():
	if velocity.length() > 0:
		if abs(velocity.x) > abs(velocity.y):
			if velocity.x > 0:
				current_direction = "right"
			else:
				current_direction = "left"
		else:
			if velocity.y > 0:
				current_direction = "down"
			else:
				current_direction = "back"
		
		if animated_sprite and animated_sprite.sprite_frames != null:
			animated_sprite.play(current_direction)
	else:
		current_direction = "idle"
		if animated_sprite and animated_sprite.sprite_frames != null:
			animated_sprite.play("idle")

func _input(event):
	# Interaction avec Espace/Enter
	if event.is_action_pressed("ui_accept"):
		print("\n🎮 GARAGISTE: Touche ESPACE pressée")
		print("  - nearest_interactable: ", "✓" if nearest_interactable else "❌ NUL")
		print("  - is_repairing: ", is_repairing)
		
		if nearest_interactable and not is_repairing:
			start_repair()
		elif is_repairing:
			print("  ⚠️ Déjà en réparation!")
		else:
			print("  ⚠️ Pas de slot interactable proche")

func _on_area_entered(area):
	"""Appelé quand le garagiste entre dans une zone d'interaction"""
	print("\n👉 GARAGISTE: Area détectée")
	print("  - Area name: ", area.name)
	print("  - Area parent: ", area.get_parent().name if area.get_parent() else "none")
	
	if area.name == "InteractionArea":
		var slot = area.get_parent()
		# CORRECTION: Utiliser "current_car" in slot au lieu de slot.has("current_car")
		if slot and "current_car" in slot and slot.current_car != null:
			nearest_interactable = slot
			print("✅ Voiture détectée dans ", slot.name, " (slot ", slot.slot_id, ")")
			print("   🎮 Appuyez sur ESPACE pour réparer")
		else:
			print("⚠️ Slot vide ou pas de voiture")

func _on_area_exited(area):
	"""Appelé quand le garagiste sort d'une zone d'interaction"""
	if area.name == "InteractionArea" and area.get_parent() == nearest_interactable:
		print("\n⬅️ GARAGISTE: Sorti de la zone d'interaction")
		nearest_interactable = null

func start_repair():
	"""Démarre la réparation de la voiture"""
	if not nearest_interactable:
		print("⚠️ Pas de voiture à proximité")
		return
	
	var slot = nearest_interactable
	if not slot.current_car:
		print("⚠️ Aucune voiture dans le slot")
		return
	
	if slot.current_car.is_being_repaired:
		print("⚠️ Réparation déjà en cours")
		return
	
	# BLOQUER le mouvement du garagiste
	is_repairing = true
	current_car = slot.current_car
	
	print("\n🔧 GARAGISTE: DÉBUT DE LA RÉPARATION")
	print("   🚫 Garagiste BLOQUÉ - Impossible de bouger")
	print("   ⏱️ Durée totale: %.1f minutes" % current_car.get_total_time())
	
	# Connecter au signal de fin de réparation
	current_car.repair_completed.connect(_on_repair_completed)
	
	# Démarrer la réparation sur la voiture
	current_car.start_repair()

func _on_repair_completed():
	"""Appelé quand la réparation est terminée"""
	print("\n✅ GARAGISTE: RÉPARATION TERMINÉE")
	print("   ✅ Garagiste DÉBLOQUÉ - Peut bouger à nouveau")
	
	# DÉBLOQUER le mouvement
	is_repairing = false
	
	# Déconnecter le signal
	if current_car:
		if current_car.repair_completed.is_connected(_on_repair_completed):
			current_car.repair_completed.disconnect(_on_repair_completed)
		current_car = null
	
	# Réinitialiser l'interactable
	nearest_interactable = null
