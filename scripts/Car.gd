extends Node2D

enum InterventionType {
	VIDANGE,
	FREIN,
	PNEU,
	BATTERIE,
	CLIMATISATION,
	MOTEUR,
	FILTRE,
	AMORTISSEURS
}

class Intervention:
	var type: InterventionType
	var name: String
	var duration_minutes: float
	var is_completed: bool = false
	var id_type_intervention: String = ""
	var intervention_reparation_id: String = ""
	var date_debut: String = ""
	
	func _init(t: InterventionType = InterventionType.VIDANGE, n: String = "", d: float = 0.0):
		type = t
		name = n
		duration_minutes = d

var interventions_list_label: Label
var car_sprite: Sprite2D

var interventions: Array[Intervention] = []
var current_intervention_index: int = 0
var is_being_repaired: bool = false
var repair_timer: float = 0.0
var total_repair_time: float = 0.0

# Données Firebase
var reparation_id: String = ""
var firebase_manager = null
var slot_id: int = -1
var mecanicien_id: int = 1
var is_initialized: bool = false  # IMPORTANT: Cette variable manquait

signal repair_completed
signal intervention_completed(intervention_name)
signal repair_progress_updated(progress_percent, time_remaining)

func _ready():
	interventions_list_label = $InterventionsList
	car_sprite = $CarSprite
	print("🚗 Car: Scène prête, en attente d'initialisation...")
	
	# Si la voiture a déjà été initialisée, afficher les interventions
	if is_initialized:
		update_display()

func _process(delta):
	if is_initialized and interventions_list_label and interventions_list_label.text.is_empty():
		print("⚠️ Car: Interventions chargées mais texte vide!")
		print("   Nombre d'interventions: " + str(interventions.size()))
		for i in range(interventions.size()):
			print("   - " + interventions[i].name)
		update_display()
		return
		
	if is_being_repaired and current_intervention_index < interventions.size():
		repair_timer += delta
		
		var current_intervention = interventions[current_intervention_index]
		var time_needed = current_intervention.duration_minutes * 60.0  # Convertir minutes en secondes
		
		if repair_timer >= time_needed:
			complete_current_intervention()
		
		# Émettre signal de progression pour l'UI
		var progress = get_progress_percent()
		var remaining = get_remaining_time()
		repair_progress_updated.emit(progress, remaining)
		
		update_display()

# ================================================================
# CHARGEMENT DEPUIS FIREBASE
# ================================================================

func load_from_firebase(reparation_data: Dictionary, firebase_mgr, assigned_slot_id: int):
	"""Charge les interventions depuis Firebase"""
	print("🚗 Car: Chargement depuis Firebase")
	print("   Réparation ID: ", reparation_data["id"])
	print("   Slot assigné: ", assigned_slot_id)
	
	reparation_id = reparation_data["id"]
	firebase_manager = firebase_mgr
	slot_id = assigned_slot_id
	interventions.clear()
	current_intervention_index = 0
	is_being_repaired = false
	repair_timer = 0.0
	total_repair_time = 0.0
	
	# Attendre que les types d'interventions soient chargés
	print("⏳ Car: Attente des types d'interventions...")
	if firebase_manager.type_interventions_cache.is_empty():
		print("   Cache vide, attente du signal...")
		await firebase_manager.intervention_types_loaded
		print("✅ Car: Types d'interventions chargés!")
	else:
		print("✅ Car: Types d'interventions déjà dans le cache!")
	
	# Mapping des types d'intervention
	var type_mapping = {
		"1": InterventionType.FREIN,
		"2": InterventionType.VIDANGE,
		"3": InterventionType.FILTRE,
		"4": InterventionType.BATTERIE,
		"5": InterventionType.AMORTISSEURS,
		"6": InterventionType.CLIMATISATION,
		"7": InterventionType.PNEU,
		"8": InterventionType.MOTEUR,
	}
	
	for intervention_data in reparation_data["interventions"]:
		var type_id = intervention_data["id_type_intervention"]
		var intervention_rep_id = intervention_data.get("intervention_reparation_id", "")
		
		if not firebase_manager:
			print("❌ Car: firebase_manager null!")
			break
		
		var type_details = firebase_manager.get_intervention_type_details(type_id)
		var intervention_type = type_mapping.get(type_id, InterventionType.VIDANGE)
		
		var intervention = Intervention.new(
			intervention_type,
			type_details["nom"],
			type_details["duree"]
		)
		intervention.id_type_intervention = type_id
		intervention.intervention_reparation_id = intervention_rep_id
		
		interventions.append(intervention)
		print("  ✅ Intervention: ", type_details["nom"], " (", type_details["duree"], " min)")
	
	calculate_total_time()
	is_initialized = true
	
	# Afficher immédiatement
	if interventions_list_label:
		update_display()
	else:
		print("⚠️ Car: interventions_list_label pas encore prêt, attente de _ready()...")
	
	print("✅ Car: Voiture chargée avec ", interventions.size(), " interventions (Total: ", total_repair_time, " min)")

# ================================================================
# MÉTHODES MANQUANTES
# ================================================================

func set_slot_id(id: int):
	"""Définit le slot_id pour Firebase"""
	slot_id = id
	print("🚗 Car: Slot ID défini: " + str(slot_id))

func generate_test_interventions():
	"""Pour le mode test sans Firebase"""
	print("🧪 Car: Génération d'interventions de test...")
	
	interventions.clear()
	
	var test_interventions = [
		Intervention.new(InterventionType.VIDANGE, "Vidange d'huile", 3.0),
		Intervention.new(InterventionType.FREIN, "Changement plaquettes", 5.0),
		Intervention.new(InterventionType.PNEU, "Gonflage pneus", 2.0)
	]
	
	interventions = test_interventions
	calculate_total_time()
	is_initialized = true
	
	if interventions_list_label:
		update_display()
	else:
		print("⚠️ Car: interventions_list_label pas encore prêt pour test...")
	
	print("✅ Interventions de test créées")

func calculate_total_time():
	total_repair_time = 0.0
	for intervention in interventions:
		total_repair_time += intervention.duration_minutes

# ================================================================
# DÉMARRAGE DE LA RÉPARATION
# ================================================================

func start_repair():
	"""Démarre la réparation (appelé par le garagiste)"""
	if interventions.is_empty():
		print("⚠️ Car: Aucune intervention à faire")
		return
	
	if is_being_repaired:
		print("⚠️ Car: Réparation déjà en cours")
		return
	
	is_being_repaired = true
	repair_timer = 0.0
	current_intervention_index = 0
	
	print("🔧 Car: DÉBUT DES RÉPARATIONS")
	print("   Temps total: ", total_repair_time, " minutes")
	print("   Interventions: ", interventions.size())
	
	# SUPPRIMEZ ces 2 lignes (déjà fait par GameManager):
	# firebase_manager.update_reparation_status(reparation_id, 1, slot_id)
	# firebase_manager.update_slot_status(slot_id, true)
	
	# Créer historique pour la première intervention seulement
	var first_intervention = interventions[0]
	first_intervention.date_debut = Time.get_datetime_string_from_system(true)
	create_historique_intervention(first_intervention)
	
	update_display()
# ================================================================
# COMPLÉTION D'UNE INTERVENTION
# ================================================================

func complete_current_intervention():
	"""Termine l'intervention en cours et passe à la suivante"""
	var intervention = interventions[current_intervention_index]
	intervention.is_completed = true
	intervention_completed.emit(intervention.name)
	
	print("✅ Car: Intervention terminée: ", intervention.name)
	
	# Mise à jour Firebase: historique + intervention_reparation
	if not reparation_id.is_empty() and firebase_manager:
		update_historique_intervention_completed(intervention)
		
		if not intervention.intervention_reparation_id.is_empty():
			firebase_manager.update_intervention_reparation_status(
				intervention.intervention_reparation_id,
				2  # Statut 2 = terminé
			)
	
	current_intervention_index += 1
	repair_timer = 0.0
	
	if current_intervention_index >= interventions.size():
		# TOUTES LES INTERVENTIONS TERMINÉES
		finish_all_repairs()
	else:
		# Prochaine intervention
		var next_intervention = interventions[current_intervention_index]
		next_intervention.date_debut = Time.get_datetime_string_from_system(true)
		
		print("➡️ Car: Prochaine intervention: ", next_intervention.name)
		
		if not reparation_id.is_empty() and firebase_manager:
			create_historique_intervention(next_intervention)
		
		update_display()

# ================================================================
# FIN DE TOUTES LES RÉPARATIONS
# ================================================================

func finish_all_repairs():
	"""Termine toutes les réparations et met à jour Firebase"""
	is_being_repaired = false
	print("🎉 Car: TOUTES LES RÉPARATIONS TERMINÉES!")
	
	# Mise à jour Firebase: statut 2 = terminé
	if not reparation_id.is_empty() and firebase_manager:
		print("📤 Car: Mise à jour Firebase - statut 2")
		firebase_manager.update_reparation_status(reparation_id, 2, slot_id)
		firebase_manager.update_slot_status(slot_id, false)
	
	repair_completed.emit()
	update_display()

# ================================================================
# HISTORIQUE INTERVENTION (Firebase)
# ================================================================

func create_historique_intervention(intervention: Intervention):
	"""Crée une entrée dans historique_intervention"""
	if not firebase_manager:
		return
	
	# CORRECTION: Assurez-vous que la date_debut se termine par "Z"
	var date_debut = intervention.date_debut
	if not date_debut.ends_with("Z"):
		date_debut += "Z"
	
	var historique_data = {
		"id_reparation": reparation_id,
		"id_type_intervention": intervention.id_type_intervention,
		"id_mecanicien": mecanicien_id,
		"id_slot_garage": slot_id + 1,  # Les slots commencent à 1 dans Firebase
		"date_debut": date_debut,  # Utiliser la date formatée
		"unite_travail_utilisee": 0,
		"date_fin": ""  # FirebaseManager utilisera nullValue
	}
	
	firebase_manager.create_historique_intervention(historique_data)
	print("📝 Car: Historique créé pour: ", intervention.name)

func update_historique_intervention_completed(intervention: Intervention):
	"""Met à jour l'historique quand une intervention est terminée"""
	if not firebase_manager:
		return
	
	# CORRECTION: Ajouter "Z" à la date_fin si nécessaire
	var date_fin = Time.get_datetime_string_from_system(true)
	if not date_fin.ends_with("Z"):
		date_fin += "Z"
	
	var unite_utilisee = int(intervention.duration_minutes)
	
	firebase_manager.update_historique_intervention(
		reparation_id,
		intervention.id_type_intervention,
		date_fin,
		unite_utilisee
	)
	
	print("📝 Car: Historique mis à jour pour: ", intervention.name)
# ================================================================
# AFFICHAGE
# ================================================================

func update_display():
	"""Met à jour l'affichage des interventions"""
	var text = ""
	
	for i in range(interventions.size()):
		var intervention = interventions[i]
		var status = ""
		
		if intervention.is_completed:
			status = " ✓"
		elif i == current_intervention_index and is_being_repaired:
			var progress = (repair_timer / (intervention.duration_minutes * 60.0)) * 100.0
			status = " (%.0f%%)" % progress
		elif i < current_intervention_index:
			status = " ✓"
		
		text += intervention.name + " (%.1fmin)%s\n" % [intervention.duration_minutes, status]
	
	if interventions_list_label:
		interventions_list_label.text = text
		print("🚗 Car: Affichage mis à jour - " + str(interventions.size()) + " interventions")

# ================================================================
# GETTERS POUR L'UI
# ================================================================

func get_remaining_time() -> float:
	"""Retourne le temps restant en minutes"""
	if not is_being_repaired:
		return 0.0
	
	var remaining = 0.0
	for i in range(current_intervention_index, interventions.size()):
		remaining += interventions[i].duration_minutes
	
	# Soustraire le temps déjà écoulé sur l'intervention actuelle
	if current_intervention_index < interventions.size():
		var current = interventions[current_intervention_index]
		var elapsed = repair_timer / 60.0
		remaining -= elapsed
	
	return remaining

func get_total_time() -> float:
	"""Retourne le temps total en minutes"""
	return total_repair_time

func get_progress_percent() -> float:
	"""Retourne la progression en pourcentage (0-100)"""
	if interventions.is_empty():
		return 100.0
	
	var completed_time = 0.0
	for i in range(current_intervention_index):
		completed_time += interventions[i].duration_minutes
	
	if is_being_repaired and current_intervention_index < interventions.size():
		completed_time += (repair_timer / 60.0)
	
	return (completed_time / total_repair_time) * 100.0
