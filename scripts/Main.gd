extends Node2D

@onready var firebase_manager = $FirebaseManager
@onready var game_manager = $GameManager
@onready var slot1 = $CarSlot1
@onready var slot2 = $CarSlot2
@onready var slot3 = $CarSlot3

func _ready():
	print("=== INITIALISATION DU JEU ===")
	
	# Vérifier que FirebaseManager est prêt
	if firebase_manager:
		print("✅ FirebaseManager trouvé")
	else:
		print("❌ FirebaseManager introuvable!")
		return
	
	# Attendre que FirebaseManager ait chargé les types d'interventions
	print("⏳ Attente des types d'interventions...")
	await firebase_manager.intervention_types_loaded
	print("✅ Types d'interventions chargés!")
	
	# Vérifier que GameManager est prêt
	if game_manager:
		print("✅ GameManager trouvé")
		
		# Enregistrer les slots
		game_manager.register_slot(slot1)
		game_manager.register_slot(slot2)
		game_manager.register_slot(slot3)
	else:
		print("❌ ERREUR: GameManager introuvable!")
		return
	
	# Donner une petite pause pour que tout s'initialise
	await get_tree().create_timer(0.5).timeout
	
	# Tester avec une voiture manuelle
	#print("\n🧪 Test: Création d'une voiture de test...")
	#game_manager.test_spawn_car()
	
	print("\nJeu initialisé!")
	print("Appuyez sur Espace/Enter près d'une voiture pour démarrer la réparation")
