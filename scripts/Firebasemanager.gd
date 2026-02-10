extends Node

# Configuration Firebase
var firebase_config = {
	"apiKey": "AIzaSyDJFv_DjSCJ1xRwbPWSLvRILXg4DG-GDxo", # À remplacer
	"projectId": "jeu-garage", # À remplacer
	"databaseURL": "https://jeu-garage.firebaseapp.com" # À remplacer
}

var base_url: String = ""
var http_request: HTTPRequest

# Cache des données
var interventions_cache = {}
var type_interventions_cache = {}
var current_reparations = {}

# Signaux
signal reparation_received(reparation_data)
signal intervention_types_loaded
signal firebase_error(error_message)

# Mode debug
var debug_mode: bool = true

# func _process(delta):
# 	if OS.get_ticks_msec() % 60000 < 100:  # Toutes les 60 secondes
# 		var to_remove = []
# 		for reparation_id in current_reparations:
# 			# Supprimer les réparations traitées il y a plus de 5 minutes
# 			# Note: Vous pourriez vouloir stocker un timestamp avec chaque entrée
# 			to_remove.append(reparation_id)
		
# 		for reparation_id in to_remove:
# 			current_reparations.erase(reparation_id)
# 			debug_print("🧹 Réparation " + reparation_id + " retirée du cache")

func _ready():
	base_url = "https://firestore.googleapis.com/v1/projects/%s/databases/(default)/documents" % firebase_config["projectId"]
	
	# Créer HTTPRequest
	http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.request_completed.connect(_on_request_completed)
	
	debug_print("=== FirebaseManager initialisé ===")
	debug_print("Base URL: " + base_url)
	
	# Charger les types d'interventions au démarrage
	load_type_interventions()
	
	# Commencer à écouter les réparations
	start_listening_reparations()

func debug_print(message: String):
	"""Affiche un message de debug avec timestamp"""
	if debug_mode:
		var time = Time.get_time_dict_from_system()
		print("[Firebase %02d:%02d:%02d] %s" % [time.hour, time.minute, time.second, message])

# ============================================================
# HELPER FUNCTION - Extraction sécurisée des valeurs Firestore
# ============================================================

func get_field_value(fields: Dictionary, field_name: String, default_value):
	"""Extrait une valeur d'un champ Firestore de manière sécurisée"""
	if not fields.has(field_name):
		debug_print("  ⚠️ Champ '%s' non trouvé, utilisation de la valeur par défaut" % field_name)
		return default_value
	
	var field = fields[field_name]
	
	# Debug: afficher la structure du champ
	if debug_mode:
		debug_print("  📦 Champ '%s': %s" % [field_name, JSON.stringify(field)])
	
	# Vérifier le type de valeur
	if field.has("stringValue"):
		return field["stringValue"]
	elif field.has("integerValue"):
		return field["integerValue"]
	elif field.has("doubleValue"):
		return field["doubleValue"]
	elif field.has("booleanValue"):
		return field["booleanValue"]
	elif field.has("timestampValue"):
		return field["timestampValue"]
	elif field.has("nullValue"):
		return default_value
	
	debug_print("  ❌ Type de valeur non reconnu pour '%s', utilisation valeur par défaut" % field_name)
	return default_value

# ============================================================
# CHARGEMENT DES TYPES D'INTERVENTIONS
# ============================================================

func load_type_interventions():
	debug_print("📥 Chargement des types d'interventions depuis Firebase...")
	var url = base_url + "/type_intervention"
	var error = http_request.request(url)
	
	if error != OK:
		debug_print("❌ Erreur lors de la requête HTTP: " + str(error))
		firebase_error.emit("Erreur de connexion Firebase")

# ============================================================
# ÉCOUTE DES RÉPARATIONS
# ============================================================

func start_listening_reparations():
	debug_print("👂 Démarrage de l'écoute des réparations...")
	# Timer pour vérifier les nouvelles réparations toutes les 5 secondes
	var timer = Timer.new()
	add_child(timer)
	timer.wait_time = 5.0
	timer.autostart = true
	timer.timeout.connect(_check_new_reparations)
	timer.start()
	debug_print("⏰ Timer configuré: vérification toutes les 5 secondes")

func _check_new_reparations():
	debug_print("🔍 Vérification des nouvelles réparations...")
	# Récupérer les réparations avec statut = 1 (en attente)
	var url = base_url + "/reparation"
	
	# Créer une nouvelle requête pour ne pas interférer avec les autres
	var request = HTTPRequest.new()
	add_child(request)
	request.request_completed.connect(_on_reparations_loaded)
	
	var error = request.request(url)
	if error != OK:
		debug_print("❌ Erreur lors de la vérification des réparations: " + str(error))
		request.queue_free()

func _on_reparations_loaded(result, response_code, headers, body):
	var request = get_tree().get_nodes_in_group("http_requests").back() if get_tree().get_nodes_in_group("http_requests").size() > 0 else null
	
	debug_print("📨 Réponse reçue: code " + str(response_code))
	
	if response_code != 200:
		debug_print("❌ Erreur de réponse Firebase: " + str(response_code))
		if request:
			request.queue_free()
		return
	
	var json = JSON.new()
	var parse_result = json.parse(body.get_string_from_utf8())
	
	if parse_result != OK:
		debug_print("❌ Erreur de parsing JSON")
		if request:
			request.queue_free()
		return
	
	var data = json.get_data()
	
	if data.has("documents"):
		debug_print("📋 Nombre de documents reparation: " + str(data["documents"].size()))
		
		for doc in data["documents"]:
			var reparation_id = doc["name"].split("/")[-1]
			var fields = doc["fields"]
			
			debug_print("  🔎 Examen réparation: " + reparation_id)
			
			# Vérifier le statut en utilisant la fonction helper
			var statut = int(get_field_value(fields, "statut", 0))
			debug_print("    Statut: " + str(statut))
			
			# Si statut = 0 (en attente) et pas encore traité
			if statut == 0 and not current_reparations.has(reparation_id):
				debug_print("  ✅ Nouvelle réparation détectée: " + reparation_id)
				current_reparations[reparation_id] = true
				load_interventions_for_reparation(reparation_id, fields)
			elif statut == 0:
				debug_print("    ℹ️ Réparation déjà en cours de traitement")
			else:
				debug_print("    ⏭️ Réparation ignorée (statut != 0)")
	else:
		debug_print("ℹ️ Aucun document reparation trouvé")
	
	if request:
		request.queue_free()

# ============================================================
# CHARGEMENT DES INTERVENTIONS POUR UNE RÉPARATION
# ============================================================

func load_interventions_for_reparation(reparation_id: String, reparation_fields: Dictionary):
	debug_print("📥 Chargement des interventions pour: " + reparation_id)
	
	# Requête pour récupérer les interventions de cette réparation
	var url = base_url + "/intervention_reparation"
	
	var request = HTTPRequest.new()
	add_child(request)
	request.request_completed.connect(
		func(result, response_code, headers, body):
			_on_interventions_loaded(result, response_code, headers, body, reparation_id, reparation_fields)
	)
	
	var error = request.request(url)
	if error != OK:
		debug_print("❌ Erreur lors du chargement des interventions: " + str(error))
		request.queue_free()

func _on_interventions_loaded(result, response_code, headers, body, reparation_id: String, reparation_fields: Dictionary):
	var request_node = null
	for child in get_children():
		if child is HTTPRequest and child != http_request:
			request_node = child
			break
	
	debug_print("📨 Réponse interventions reçue: code " + str(response_code))
	
	if response_code != 200:
		debug_print("❌ Erreur lors du chargement des interventions: " + str(response_code))
		if request_node:
			request_node.queue_free()
		return
	
	var json = JSON.new()
	var parse_result = json.parse(body.get_string_from_utf8())
	
	if parse_result != OK:
		debug_print("❌ Erreur de parsing JSON des interventions")
		return
	
	var data = json.get_data()
	var interventions_data = []
	
	if data.has("documents"):
		debug_print("📋 Nombre d'interventions trouvées: " + str(data["documents"].size()))
		
		for doc in data["documents"]:
			var fields = doc["fields"]
			
			# Debug: afficher tous les champs
			debug_print("  Champs intervention: " + str(fields.keys()))
			
			# Extraire l'ID de réparation
			var id_reparation_field = get_field_value(fields, "id_reparation", "")
			var doc_reparation_id = ""
			
			if id_reparation_field and "/" in id_reparation_field:
				# C'est une référence Firestore complète
				var parts = id_reparation_field.split("/")
				doc_reparation_id = parts[-1] if parts.size() > 0 else ""
			else:
				doc_reparation_id = id_reparation_field
			
			debug_print("  Comparaison: %s vs %s" % [doc_reparation_id, reparation_id])
			
			if doc_reparation_id == reparation_id:
				var intervention_info = {
					"id_type_intervention": get_field_value(fields, "id_type_intervention", ""),
					"unite_travail_requise": int(get_field_value(fields, "unite_travail_requise", 1)),
					"statut": int(get_field_value(fields, "statut", 0))
				}
				
				interventions_data.append(intervention_info)
	
	# Construire les données complètes
	var id_vehicule_ref = get_field_value(reparation_fields, "id_vehicule", "")
	var id_vehicule = id_vehicule_ref
	if id_vehicule_ref and "/" in id_vehicule_ref:
		id_vehicule = id_vehicule_ref.split("/")[-1]
	
	var reparation_data = {
		"id": reparation_id,
		"id_vehicule": id_vehicule,
		"interventions": interventions_data,
		"raw_fields": reparation_fields # Pour debug
	}
	
	debug_print("🚗 Données réparation prêtes:")
	debug_print("  - ID: " + reparation_data["id"])
	debug_print("  - Véhicule: " + reparation_data["id_vehicule"])
	debug_print("  - Nombre d'interventions: " + str(reparation_data["interventions"].size()))
	
	# Émettre le signal
	if reparation_data["interventions"].size() > 0:
		debug_print("📡 Émission du signal reparation_received")
		reparation_received.emit(reparation_data)
	else:
		debug_print("⚠️ Aucune intervention valide, signal non émis")

# ============================================================
# OBTENIR LES DÉTAILS D'UN TYPE D'INTERVENTION
# ============================================================

func get_intervention_type_details(type_id: String) -> Dictionary:
	if type_interventions_cache.has(type_id):
		debug_print("💾 Type d'intervention trouvé dans le cache: " + type_id)
		return type_interventions_cache[type_id]
	
	debug_print("⚠️ Type d'intervention non trouvé: " + type_id + " (utilisation valeurs par défaut)")
	
	# Valeurs par défaut si non trouvé
	return {
		"nom": "Intervention #" + type_id,
		"duree": 3.0,
		"description": "Intervention standard"
	}

# ============================================================
# MISE À JOUR DU STATUT D'UNE RÉPARATION
# ============================================================
func update_reparation_status(reparation_id: String, new_status: int, slot_id: int = -1):
	debug_print("📤 Mise à jour SIMPLE statut: " + reparation_id + " → " + str(new_status))
	
	# Marquer immédiatement
	if new_status == 1:
		if current_reparations.has(reparation_id):
			debug_print("⚠️ Déjà en traitement")
			return
		current_reparations[reparation_id] = true
	
	var url = base_url + "/reparation/" + reparation_id
	
	# Préparer les données
	var update_data = {
		"fields": {
			"statut": {"integerValue": str(new_status)}
		}
	}
	
	# Ajouter les champs conditionnels
	if new_status == 1:
		update_data["fields"]["date_debut"] = {"timestampValue": Time.get_datetime_string_from_system(true) + "Z"}
		if slot_id >= 0:
			update_data["fields"]["id_slot_garage"] = {"integerValue": str(slot_id + 1)}
	elif new_status == 2:
		update_data["fields"]["date_fin"] = {"timestampValue": Time.get_datetime_string_from_system(true) + "Z"}
	
	var json_string = JSON.stringify(update_data)
	var headers = ["Content-Type: application/json"]
	
	# Liste des champs à mettre à jour
	var fields_to_update = ["statut"]
	if new_status == 1:
		fields_to_update.append("date_debut")
		if slot_id >= 0:
			fields_to_update.append("id_slot_garage")
	elif new_status == 2:
		fields_to_update.append("date_fin")
	
	# Construire l'URL avec updateMask
	var patch_url = url + "?"
	for i in range(fields_to_update.size()):
		if i > 0:
			patch_url += "&"
		patch_url += "updateMask.fieldPaths=" + fields_to_update[i]
	
	debug_print("  🔗 URL: " + patch_url)
	
	var request = HTTPRequest.new()
	add_child(request)
	request.request_completed.connect(
		func(result, response_code, headers, body):
			_on_update_response(result, response_code, headers, body, reparation_id, new_status)
	)
	
	var error = request.request(patch_url, headers, HTTPClient.METHOD_PATCH, json_string)
	if error != OK:
		debug_print("❌ Erreur requête: " + str(error))
		request.queue_free()

func _on_update_response(result, response_code, headers, body, reparation_id: String, new_status: int):
	debug_print("📨 Réponse mise à jour: code " + str(response_code))
	
	if response_code == 200:
		debug_print("✅ Succès - statut " + str(new_status) + " pour " + reparation_id)
	elif response_code == 404:
		debug_print("⚠️ Document non trouvé - création nécessaire")
		# Vous pourriez créer le document ici si nécessaire
	elif response_code == 400:
		debug_print("❌ Erreur 400: " + body.get_string_from_utf8().substr(0, 200))
		# Essayer sans updateMask
		_try_simple_patch(reparation_id, new_status)
	else:
		debug_print("⚠️ Erreur " + str(response_code) + ": " + body.get_string_from_utf8().substr(0, 200))

func _try_simple_patch(reparation_id: String, new_status: int):
	"""Essayer un PATCH simple sans updateMask"""
	debug_print("🔄 Tentative PATCH simple...")
	
	var url = base_url + "/reparation/" + reparation_id
	
	var update_data = {
		"fields": {
			"statut": {"integerValue": str(new_status)}
		}
	}
	
	if new_status == 1:
		update_data["fields"]["date_debut"] = {"timestampValue": Time.get_datetime_string_from_system(true) + "Z"}
	elif new_status == 2:
		update_data["fields"]["date_fin"] = {"timestampValue": Time.get_datetime_string_from_system(true) + "Z"}
	
	var json_string = JSON.stringify(update_data)
	var headers = ["Content-Type: application/json"]
	
	var request = HTTPRequest.new()
	add_child(request)
	request.request_completed.connect(
		func(result, response_code, headers, body):
			debug_print("📨 Réponse PATCH simple: " + str(response_code))
			request.queue_free()
	)
	
	# PATCH sans updateMask
	var error = request.request(url, headers, HTTPClient.METHOD_PATCH, json_string)
	if error != OK:
		debug_print("❌ Erreur PATCH simple: " + str(error))
		request.queue_free()

func _create_reparation_document(reparation_id: String, fields: Dictionary):
	"""Crée un document reparation s'il n'existe pas"""
	debug_print("📝 Création du document reparation " + reparation_id)
	
	var url = base_url + "/reparation/" + reparation_id
	
	var document_data = {
		"fields": fields
	}
	
	# Ajouter id_vehicule si manquant (valeur par défaut)
	if not fields.has("id_vehicule"):
		document_data["fields"]["id_vehicule"] = {
			"stringValue": "vehicule-inconnu"
		}
	
	var json_string = JSON.stringify(document_data)
	var headers = ["Content-Type: application/json"]
	
	var request = HTTPRequest.new()
	add_child(request)
	request.request_completed.connect(
		func(result, response_code, headers, body):
			debug_print("✅ Création document, code: " + str(response_code))
			if response_code != 200:
				debug_print("⚠️ Contenu réponse: " + body.get_string_from_utf8())
			request.queue_free()
	)
	
	var error = request.request(url, headers, HTTPClient.METHOD_POST, json_string)
	if error != OK:
		debug_print("❌ Erreur lors de la requête POST: " + str(error))
		request.queue_free()

func _on_reparation_loaded_for_update(result, response_code, headers, body, reparation_id: String, new_status: int, slot_id: int):
	debug_print("📨 Réponse GET reçue: code " + str(response_code))
	if response_code != 200:
		debug_print("❌ Erreur lors du chargement de la réparation: " + str(response_code))
		return
		
	var json = JSON.new()
	var parse_result = json.parse(body.get_string_from_utf8())
	
	if parse_result != OK:
		debug_print("❌ Erreur de parsing JSON")
		return
		
	var existing_data = json.get_data()
	var existing_fields = existing_data.get("fields", {})
	
	var update_data = {
		"fields": {}
	}
	update_data["fields"]["statut"] = {
		"integerValue": str(new_status)
	}
	
	if new_status == 1:
		var timestamp = Time.get_datetime_string_from_system(true) + "Z"
		update_data["fields"]["date_debut"] = {
			"timestampValue": timestamp
		}
		debug_print("  ⏰ Date début: " + timestamp)
		if slot_id >= 0:
			update_data["fields"]["id_slot_garage"] = {
				"integerValue": str(slot_id + 1)
			}
			debug_print("  🅿️ Slot: " + str(slot_id + 1))
			
		if existing_fields.has("id_vehicule"):
			update_data["fields"]["id_vehicule"] = existing_fields["id_vehicule"]
			
	if new_status == 2:
		var timestamp = Time.get_datetime_string_from_system(true) + "Z"
		update_data["fields"]["date_fin"] = {
			"timestampValue": timestamp
		}
		debug_print("  ⏰ Date fin: " + timestamp)
	
	var json_string = JSON.stringify(update_data)
	# var headers = ["Content-Type: application/json"]
	var update_mask_parts = []
	update_mask_parts.append("statut")
	if new_status == 1:
		update_mask_parts.append("date_debut")
		if slot_id >= 0:
			update_mask_parts.append("id_slot_garage")
		if existing_fields.has("id_vehicule"):
			update_mask_parts.append("id_vehicule")
	elif new_status == 2:
		update_mask_parts.append("date_fin")
	
	var patch_url = base_url + "/reparation/" + reparation_id + "?"
	for i in range(update_mask_parts.size()):
		if i > 0:
			patch_url += "&"
		patch_url += "updateMask.fieldPaths=" + update_mask_parts[i]
	debug_print("  🔧 UpdateMask: " + ", ".join(update_mask_parts))
	debug_print("  🔗 URL: " + patch_url)
	var patch_request = HTTPRequest.new()
	add_child(patch_request)
	patch_request.request_completed.connect(
		func(result, response_code, headers, body):
			debug_print("✅ Mise à jour effectuée, code: " + str(response_code))
			if response_code != 200:
				debug_print("⚠️ Contenu réponse: " + body.get_string_from_utf8())
				if response_code == 400:
					debug_print("🔄 Tentative avec méthode PUT...")
					_try_put_update(reparation_id, update_data, update_mask_parts)
			patch_request.queue_free()
	)
	var error = patch_request.request(patch_url, headers, HTTPClient.METHOD_PATCH, json_string)
	if error != OK:
		debug_print("❌ Erreur lors de la requête PATCH: " + str(error))
		patch_request.queue_free()

func _try_put_update(reparation_id: String, update_data: Dictionary, update_mask_parts: Array):
	var url = base_url + "/reparation/" + reparation_id
	
	var put_data = {
		"fields": update_data["fields"]
	}
	
	var json_string = JSON.stringify(put_data)
	var headers = ["Content-Type: application/json"]
	
	var put_request = HTTPRequest.new()
	add_child(put_request)
	put_request.request_completed.connect(
		func(result, response_code, headers, body):
			debug_print("✅ PUT effectué, code: " + str(response_code))
			if response_code != 200:
				debug_print("⚠️ Contenu réponse PUT: " + body.get_string_from_utf8())
			put_request.queue_free()
	)
	
	var error = put_request.request(url, headers, HTTPClient.METHOD_PUT, json_string)
	if error != OK:
		debug_print("❌ Erreur lors de la requête PUT: " + str(error))
		put_request.queue_free()
# ============================================================
# TRAITEMENT DES RÉPONSES HTTP
# ============================================================

func _on_request_completed(result, response_code, headers, body):
	debug_print("📨 Requête principale terminée: code " + str(response_code))
	
	if response_code != 200:
		debug_print("❌ Erreur Firebase: " + str(response_code))
		return
	
	var json = JSON.new()
	var parse_result = json.parse(body.get_string_from_utf8())
	
	if parse_result != OK:
		debug_print("❌ Erreur de parsing JSON")
		return
	
	var data = json.get_data()
	
	# Si c'est la réponse des types d'interventions
	if data.has("documents"):
		var first_doc_name = data["documents"][0]["name"] if data["documents"].size() > 0 else ""
		if "type_intervention" in first_doc_name:
			debug_print("📥 Traitement des types d'interventions...")
			_process_type_interventions(data["documents"])

func _process_type_interventions(documents: Array):
	debug_print("📊 Nombre de types d'interventions: " + str(documents.size()))
	
	for doc in documents:
		var type_id = doc["name"].split("/")[-1]
		var fields = doc["fields"]
		
		type_interventions_cache[type_id] = {
			"nom": get_field_value(fields, "nom", "Intervention"),
			"duree": float(get_field_value(fields, "duree", 3)),
			"description": get_field_value(fields, "description", "")
		}
		
		debug_print("  ✅ Type %s: %s (%.0f min)" % [
			type_id,
			type_interventions_cache[type_id]["nom"],
			type_interventions_cache[type_id]["duree"]
		])
	
	debug_print("✅ Types d'interventions chargés: " + str(type_interventions_cache.size()))
	intervention_types_loaded.emit()

# ============================================================
# MARQUER UNE RÉPARATION COMME TRAITÉE
# ============================================================

func mark_reparation_as_processed(reparation_id: String):
	if current_reparations.has(reparation_id):
		current_reparations.erase(reparation_id)
		debug_print("✅ Réparation marquée comme traitée: " + reparation_id)

# ============================================================
# MISE À JOUR DU STATUT D'UN SLOT
# ============================================================

func update_slot_status(slot_id: int, is_occupied: bool):
	debug_print("🅿️ Mise à jour statut slot: " + str(slot_id) + " → occupé: " + str(is_occupied))
	
	# Note: Cette méthode pourrait être utilisée si vous avez une collection "slots" dans Firebase
	# Pour l'instant, on va simplement log l'action
	debug_print("ℹ️ Slot status mise à jour localement (non sauvegardé sur Firebase)")

# ============================================================
# CRÉATION D'UN HISTORIQUE D'INTERVENTION
# ============================================================

func create_historique_intervention(historique_data: Dictionary):
	debug_print("📝 Création d'un historique d'intervention...")
	
	var url = base_url + "/historique_intervention"
	
	# CORRECTION: date_fin doit être un timestampValue null au lieu d'une string vide
	var document_data = {
		"fields": {
			"id_reparation": {"stringValue": historique_data["id_reparation"]},
			"id_type_intervention": {"stringValue": historique_data["id_type_intervention"]},
			"id_mecanicien": {"integerValue": str(historique_data["id_mecanicien"])},
			"id_slot_garage": {"integerValue": str(historique_data["id_slot_garage"])},
			"date_debut": {"timestampValue": historique_data["date_debut"]},
			"unite_travail_utilisee": {"integerValue": str(historique_data["unite_travail_utilisee"])},
			"date_fin": {"nullValue": null}  # CORRECTION: Utiliser nullValue au lieu d'un timestamp vide
		}
	}
	
	var json_string = JSON.stringify(document_data)
	var headers = ["Content-Type: application/json"]
	
	debug_print("📤 Envoi des données historiques...")
	debug_print("  date_debut: " + historique_data["date_debut"])
	debug_print("  date_fin: null (pas encore défini)")
	
	var request = HTTPRequest.new()
	add_child(request)
	request.request_completed.connect(
		func(result, response_code, headers, body):
			debug_print("✅ Historique créé, code: " + str(response_code))
			if response_code != 200:
				debug_print("⚠️ Contenu réponse: " + body.get_string_from_utf8())
			request.queue_free()
	)
	
	var error = request.request(url, headers, HTTPClient.METHOD_POST, json_string)
	if error != OK:
		debug_print("❌ Erreur lors de la requête POST historique: " + str(error))
		request.queue_free()
# ============================================================
# MISE À JOUR D'UN HISTORIQUE D'INTERVENTION
# ============================================================

func update_historique_intervention(reparation_id: String, type_intervention_id: String, date_fin: String, unite_utilisee: int):
	debug_print("📝 Mise à jour historique pour réparation " + reparation_id)
	
	# D'abord, il faut trouver l'ID du document historique
	# Cette implémentation est simplifiée - dans la réalité, vous devriez stocker l'ID du document
	var url = base_url + "/historique_intervention"
	
	var request = HTTPRequest.new()
	add_child(request)
	request.request_completed.connect(
		func(result, response_code, headers, body):
			_on_historique_loaded_for_update(result, response_code, headers, body, reparation_id, type_intervention_id, date_fin, unite_utilisee)
	)
	
	# Correction: utiliser un filtre correct pour Firestore
	var filter_query = "?where=id_reparation%3D%22" + reparation_id + "%22%20AND%20id_type_intervention%3D%22" + type_intervention_id + "%22"
	debug_print("  🔍 Filtre: " + filter_query)
	
	var error = request.request(url + filter_query)
	if error != OK:
		debug_print("❌ Erreur lors de la requête historique: " + str(error))
		request.queue_free()

func _on_historique_loaded_for_update(result, response_code, headers, body, reparation_id: String, type_intervention_id: String, date_fin: String, unite_utilisee: int):
	var request_node = null
	for child in get_children():
		if child is HTTPRequest and child != http_request:
			request_node = child
			break
	
	debug_print("📨 Réponse historique reçue: code " + str(response_code))
	
	if response_code != 200:
		debug_print("❌ Erreur lors du chargement de l'historique: " + str(response_code))
		if request_node:
			request_node.queue_free()
		return
	
	var json = JSON.new()
	var parse_result = json.parse(body.get_string_from_utf8())
	
	if parse_result != OK:
		debug_print("❌ Erreur de parsing JSON historique")
		return
	
	var data = json.get_data()
	
	if data.has("documents") and data["documents"].size() > 0:
		var doc_id = data["documents"][0]["name"].split("/")[-1]
		_update_historique_document(doc_id, date_fin, unite_utilisee)
	else:
		debug_print("⚠️ Aucun document historique trouvé pour la mise à jour")
		debug_print("  Contenu réponse: " + str(data))
	
	if request_node:
		request_node.queue_free()

func _update_historique_document(doc_id: String, date_fin: String, unite_utilisee: int):
	debug_print("✏️ Mise à jour du document historique: " + doc_id)
	
	var url = base_url + "/historique_intervention/" + doc_id
	
	var update_data = {
		"fields": {
			"date_fin": {"timestampValue": date_fin + "Z"},
			"unite_travail_utilisee": {"integerValue": str(unite_utilisee)}
		}
	}
	
	var json_string = JSON.stringify(update_data)
	var headers = ["Content-Type: application/json"]
	
	var request = HTTPRequest.new()
	add_child(request)
	request.request_completed.connect(
		func(result, response_code, headers, body):
			debug_print("✅ Historique mis à jour, code: " + str(response_code))
			if response_code != 200:
				debug_print("⚠️ Contenu réponse: " + body.get_string_from_utf8())
			request.queue_free()
	)
	
	# Correction: utiliser le format correct pour updateMask
	var update_mask_url = url + "?updateMask.fieldPaths=date_fin&updateMask.fieldPaths=unite_travail_utilisee"
	
	var error = request.request(update_mask_url, headers, HTTPClient.METHOD_PATCH, json_string)
	if error != OK:
		debug_print("❌ Erreur lors de la requête de mise à jour historique: " + str(error))
		request.queue_free()

# ============================================================
# MISE À JOUR DU STATUT D'UNE INTERVENTION_RÉPARATION
# ============================================================

func update_intervention_reparation_status(intervention_reparation_id: String, new_status: int):
	debug_print("📤 Mise à jour statut intervention_reparation: " + intervention_reparation_id + " → statut " + str(new_status))
	
	var url = base_url + "/intervention_reparation/" + intervention_reparation_id
	
	var update_data = {
		"fields": {
			"statut": {
				"integerValue": str(new_status)
			}
		}
	}
	
	var json_string = JSON.stringify(update_data)
	var headers = ["Content-Type: application/json"]
	
	var request = HTTPRequest.new()
	add_child(request)
	request.request_completed.connect(
		func(result, response_code, headers, body):
			debug_print("✅ Intervention_reparation mise à jour, code: " + str(response_code))
			if response_code != 200:
				debug_print("⚠️ Contenu réponse: " + body.get_string_from_utf8())
			request.queue_free()
	)
	
	var update_mask_url = url + "?updateMask.fieldPaths=statut"
	var error = request.request(update_mask_url, headers, HTTPClient.METHOD_PATCH, json_string)
	if error != OK:
		debug_print("❌ Erreur lors de la requête intervention_reparation: " + str(error))
		request.queue_free()

# ============================================================
# VÉRIFICATION SI UNE MÉTHODE EXISTE (POUR LES TESTS)
# ============================================================

# Note: has_method() est une méthode Godot standard, pas besoin de l'implémenter
# Mais vous pourriez vouloir ajouter une méthode pour vérifier si vous pouvez appeler certaines méthodes
func can_update_historique() -> bool:
	debug_print("🔍 Vérification des capacités d'historique...")
	return true # Pour l'instant, retourne toujours vrai
