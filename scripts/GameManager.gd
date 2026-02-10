extends Node

@export var car_scene: PackedScene
@export var spawn_interval_min: float = 10.0
@export var spawn_interval_max: float = 30.0
@export var use_firebase: bool = true
@export var firebase_manager: Node = null  # AJOUTEZ CETTE LIGNE!

var slots: Array = []
var spawn_timer: float = 0.0
var next_spawn_time: float = 0.0
# var firebase_manager = null  # RETIREZ CETTE LIGNE (déjà dans @export)

signal game_started
signal car_spawned(car, slot_id)

func _ready():
	print("🎮 GameManager: Début de l'initialisation")
	initialize_game()

func initialize_game():
	randomize()
	next_spawn_time = randf_range(spawn_interval_min, spawn_interval_max)
	
	# Vérifier que la scène de voiture est chargée
	if car_scene == null:
		print("⚠️ GameManager: Aucune scène de voiture définie!")
		car_scene = ResourceLoader.load("res://scenes/car.tscn") as PackedScene
		if car_scene == null:
			print("❌ GameManager: ERREUR CRITIQUE - Impossible de charger car.tscn!")
			print("   Vérifiez que la scène existe à: res://scenes/car.tscn")
			return
		else:
			print("✅ GameManager: Scène de voiture chargée: car.tscn")
	else:
		print("✅ GameManager: Scène de voiture déjà assignée")
	
	print("✅ GameManager initialisé")
	
	if use_firebase:
		setup_firebase()
	else:
		print("Mode sans Firebase - spawn aléatoire activé")

func setup_firebase():
	"""Initialise la connexion Firebase"""
	print("🔄 GameManager: Configuration de Firebase...")
	
	# Si firebase_manager est assigné via @export, l'utiliser
	if firebase_manager == null:
		# Chercher le FirebaseManager dans l'arbre
		firebase_manager = get_tree().root.find_child("FirebaseManager", true, false)
	
	if firebase_manager == null:
		print("❌ GameManager: ERREUR - FirebaseManager introuvable!")
		print("   Options:")
		print("   1. Assignez le FirebaseManager dans l'inspecteur")
		print("   2. Assurez-vous qu'il est dans la scène principale")
		use_firebase = false
		return
	
	print("✅ GameManager: FirebaseManager trouvé")
	print("   Nom: " + firebase_manager.name)
	#print("   Chemin: " + firebase_manager.get_path())
	
	# Connecter au signal des nouvelles réparations
	if firebase_manager.has_signal("reparation_received"):
		firebase_manager.reparation_received.connect(_on_reparation_received)
	else:
		print("❌ GameManager: Signal 'reparation_received' introuvable sur FirebaseManager")
	
	if firebase_manager.has_signal("firebase_error"):
		firebase_manager.firebase_error.connect(_on_firebase_error)
	else:
		print("⚠️ GameManager: Signal 'firebase_error' introuvable sur FirebaseManager")
	
	print("✅ Firebase initialisé - en écoute des réparations...")
	
func _on_reparation_received(reparation_data: Dictionary):
	"""Appelé quand une nouvelle réparation arrive depuis Firebase"""
	print("\n📥 GameManager: Nouvelle réparation reçue")
	print("   ID: " + reparation_data["id"])
	print("   Véhicule: " + reparation_data["id_vehicule"])
	print("   Interventions: " + str(reparation_data["interventions"].size()))
	print("   Slots disponibles: " + str(count_available_slots()))
	
	# Trouver un slot libre
	var available_slot = null
	for slot in slots:
		if not slot.is_occupied:
			available_slot = slot
			print("   ✅ Slot libre trouvé: " + str(slot.slot_id))
			break
	
	if not available_slot:
		print("   ⚠️ Aucun slot disponible pour la réparation " + reparation_data["id"])
		return
	
	# Créer la voiture avec les données Firebase
	spawn_car_in_slot_from_firebase(available_slot, reparation_data)

func _on_firebase_error(error_message: String):
	"""Appelé en cas d'erreur Firebase"""
	print("❌ GameManager: Erreur Firebase: " + error_message)

func _process(delta):
	# Auto-spawn de voitures (seulement si Firebase est désactivé)
	if not use_firebase:
		spawn_timer += delta
		if spawn_timer >= next_spawn_time:
			try_spawn_car()
			spawn_timer = 0.0
			next_spawn_time = randf_range(spawn_interval_min, spawn_interval_max)

func register_slot(slot: Node2D):
	"""Enregistre un slot auprès du GameManager"""
	if not slot in slots:
		slots.append(slot)
		print("✅ GameManager: Slot enregistré: " + str(slot.slot_id))
	else:
		print("⚠️ GameManager: Slot déjà enregistré: " + str(slot.slot_id))

func count_available_slots() -> int:
	var count = 0
	for slot in slots:
		if not slot.is_occupied:
			count += 1
	return count

func try_spawn_car():
	# Trouver un slot libre
	var available_slots = []
	for slot in slots:
		if not slot.is_occupied:
			available_slots.append(slot)
	
	if available_slots.is_empty():
		print("Aucun slot disponible pour une nouvelle voiture")
		return
	
	# Choisir un slot aléatoire parmi les slots libres
	var random_slot = available_slots[randi() % available_slots.size()]
	spawn_car_in_slot(random_slot)

func spawn_car_in_slot(slot):
	if not car_scene:
		print("❌ GameManager: Erreur - Aucune scène de voiture définie!")
		return
	
	if slot.assign_car(car_scene):
		print("✅ GameManager: Nouvelle voiture assignée au slot " + str(slot.slot_id))
		car_spawned.emit(slot.current_car, slot.slot_id)
	else:
		print("❌ GameManager: Impossible d'assigner une voiture au slot " + str(slot.slot_id))

func spawn_car_in_slot_from_firebase(slot, reparation_data: Dictionary):
	"""Crée une voiture depuis les données Firebase"""
	print("🚗 GameManager: Création d'une voiture depuis Firebase...")
	
	if not car_scene:
		print("❌ GameManager: Erreur - Aucune scène de voiture définie!")
		return
	
	# Vérifier que firebase_manager existe
	if not firebase_manager:
		print("❌ GameManager: firebase_manager est null!")
		return
	
	# Créer l'instance de voiture
	var car_instance = car_scene.instantiate()
	if not car_instance:
		print("❌ GameManager: Impossible d'instancier la voiture!")
		return
	
	# Initialiser la voiture avec Firebase
	if car_instance.has_method("load_from_firebase"):
		print("✅ GameManager: Initialisation de la voiture avec Firebase...")
		car_instance.load_from_firebase(reparation_data, firebase_manager, slot.slot_id)
	else:
		print("❌ GameManager: La voiture n'a pas de méthode 'load_from_firebase'!")
		car_instance.queue_free()
		return
	
	# Assigner au slot
	if slot.assign_car_instance(car_instance):
		print("✅ GameManager: Voiture Firebase assignée au slot " + str(slot.slot_id))
		car_spawned.emit(car_instance, slot.slot_id)
		
		# Mettre à jour IMMÉDIATEMENT le statut dans Firebase
		if firebase_manager.has_method("update_reparation_status"):
			print("🔄 GameManager: Mise à jour du statut de la réparation en 1 (en cours)")
			firebase_manager.update_reparation_status(reparation_data["id"], 1, slot.slot_id)
		else:
			print("⚠️ GameManager: FirebaseManager n'a pas de méthode 'update_reparation_status'")
		
		# SUPPRIMEZ cette partie - La gestion du cache se fait maintenant dans update_reparation_status
		# if firebase_manager.has_method("mark_reparation_as_processed"):
		#     firebase_manager.mark_reparation_as_processed(reparation_data["id"])
		# else:
		#     print("⚠️ GameManager: FirebaseManager n'a pas de méthode 'mark_reparation_as_processed'")
	else:
		print("❌ GameManager: Impossible d'assigner la voiture au slot " + str(slot.slot_id))
		car_instance.queue_free()
#func test_spawn_car():
	#"""Fonction de test pour créer une voiture manuellement"""
	#print("\n🧪 GameManager: Test de création manuelle d'une voiture...")
	#
	#var donnees_test = {
		#"id": "TEST-001",
		#"id_vehicule": "TEST-VEH",
		#"interventions": [
			#{"id_type_intervention": "1", "unite_travail_requise": 3, "statut": 1},
			#{"id_type_intervention": "2", "unite_travail_requise": 2, "statut": 1}
		#]
	#}
	
	#_on_reparation_received(donnees_test)
