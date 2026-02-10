extends CanvasLayer

@onready var slot1_info = $Panel/VBoxContainer/Slot1Info
@onready var slot1_progress = $Panel/VBoxContainer/Slot1Progress
@onready var slot1_time = $Panel/VBoxContainer/Slot1TimeLabel

@onready var slot2_info = $Panel/VBoxContainer/Slot2Info
@onready var slot2_progress = $Panel/VBoxContainer/Slot2Progress
@onready var slot2_time = $Panel/VBoxContainer/Slot2TimeLabel

var slots: Array = []

func _ready():
	print("🖥️ UI: Interface prête")

func register_slot(slot_id: int, slot_node):
	"""Enregistre un slot pour le suivi"""
	if slot_id >= slots.size():
		slots.resize(slot_id + 1)
	slots[slot_id] = slot_node
	
	# Connecter les signaux du slot
	slot_node.car_arrived.connect(_on_car_arrived)
	slot_node.repair_started.connect(_on_repair_started)
	slot_node.repair_completed.connect(_on_repair_completed)
	
	update_slot_display(slot_id)
	print("🖥️ UI: Slot ", slot_id, " enregistré")

func _process(_delta):
	"""Mise à jour continue pour tous les slots"""
	for i in range(slots.size()):
		if slots[i]:
			update_slot_display(i)

func update_slot_display(slot_id: int):
	"""Met à jour l'affichage d'un slot spécifique"""
	if slot_id >= slots.size() or not slots[slot_id]:
		return
	
	var slot = slots[slot_id]
	var info_label
	var progress_bar
	var time_label
	
	# Sélectionner les widgets selon le slot
	if slot_id == 0:
		info_label = slot1_info
		progress_bar = slot1_progress
		time_label = slot1_time
	elif slot_id == 1:
		info_label = slot2_info
		progress_bar = slot2_progress
		time_label = slot2_time
	else:
		return
	
	# Vérification de sécurité
	if not info_label or not progress_bar or not time_label:
		return
	
	# Affichage selon l'état du slot
	if not slot.current_car:
		# SLOT VIDE
		info_label.text = "Slot %d: LIBRE" % (slot_id + 1)
		info_label.modulate = Color(0, 1, 0)  # Vert
		progress_bar.value = 0
		time_label.text = "---"
	else:
		var car = slot.current_car
		
		if car.is_being_repaired:
			# EN COURS DE RÉPARATION
			info_label.text = "Slot %d: EN RÉPARATION" % (slot_id + 1)
			info_label.modulate = Color(1, 1, 0)  # Jaune
			progress_bar.value = car.get_progress_percent()
			
			# Temps restant au format MM:SS
			var remaining = car.get_remaining_time()
			var minutes = int(remaining)
			var seconds = int((remaining - minutes) * 60)
			time_label.text = "Reste: %d:%02d" % [minutes, seconds]
		else:
			# VOITURE EN ATTENTE
			info_label.text = "Slot %d: EN ATTENTE" % (slot_id + 1)
			info_label.modulate = Color(1, 0.6, 0)  # Orange
			progress_bar.value = 0
			time_label.text = "Total: %.1f min" % car.get_total_time()

# ================================================================
# GESTION DES SIGNAUX
# ================================================================

func _on_car_arrived(slot_id, car):
	"""Appelé quand une voiture arrive dans un slot"""
	print("🖥️ UI: Voiture arrivée au slot ", slot_id)
	
	# Connecter au signal de progression de la voiture
	if car.has_signal("repair_progress_updated"):
		car.repair_progress_updated.connect(
			func(progress, remaining):
				# La mise à jour est déjà gérée dans _process()
				pass
		)
	
	update_slot_display(slot_id)

func _on_repair_started(slot_id, car):
	"""Appelé quand une réparation démarre"""
	print("🖥️ UI: Réparation démarrée au slot ", slot_id)
	update_slot_display(slot_id)

func _on_repair_completed(slot_id, car):
	"""Appelé quand une réparation est terminée"""
	print("🖥️ UI: Réparation terminée au slot ", slot_id)
	update_slot_display(slot_id)
