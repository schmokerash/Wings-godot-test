extends Node
## Cadence input: a Bluetooth LE sensor through the CadenceBLE Android plugin,
## or a simulated cadence from the keyboard / on-screen buttons. Also keeps the settings.

signal device_found(name: String, address: String, is_csc: bool)
signal sensor_changed
signal status_changed(text: String)

const SETTINGS := "user://settings.cfg"

# settings (the HD defaults)
var low := 50.0           # cadence at the bottom of the sky
var high := 110.0         # cadence at the top of the sky
var minutes := 10
var sprint := 100.0       # HIIT sprint target
var recover := 65.0       # HIIT recovery target
var mission_mins := 10    # story & campaign flight length
var film := "color"       # color, tinted, silent
var grain := false
var gfx := "hd"           # "hd" or "fast"
var music := true
var sound := true
var last_address := ""
var last_name := ""

var sim := 0.0            # simulated cadence (keys / buttons)
var raw := 0.0            # latest sensor cadence
var connected := false
var device_name := ""
var status := ""
var devices := {}         # address -> {name, csc}

var _ble: Object = null
var _last_change := 0


func _ready() -> void:
	load_settings()
	if Engine.has_singleton("CadenceBLE"):
		_ble = Engine.get_singleton("CadenceBLE")
		_ble.connect("device_found", _on_device_found)
		_ble.connect("connected", _on_connected)
		_ble.connect("disconnected", _on_disconnected)
		_ble.connect("cadence", _on_cadence)
		_ble.connect("status", _on_status)
		_ble.connect("permissions", _on_permissions)
		if last_address != "":
			# reconnect to the last sensor straight away
			_ble.connectDevice(last_address)
	else:
		status = "No Bluetooth here: use ↑/↓ or the + / − buttons"


func has_ble() -> bool:
	return _ble != null


func scan() -> void:
	devices.clear()
	if _ble:
		_ble.startScan()


func stop_scan() -> void:
	if _ble:
		_ble.stopScan()


func connect_sensor(address: String) -> void:
	if not _ble:
		return
	last_address = address
	last_name = devices.get(address, {}).get("name", "Sensor")
	save_settings()
	_ble.connectDevice(address)


func disconnect_sensor() -> void:
	if _ble:
		_ble.disconnectDevice()
	last_address = ""
	save_settings()


## Keep the cadence settings consistent, as the HD settings screen does.
func clamp_settings() -> void:
	low = clampf(low, 20, 100)
	high = clampf(high, low + 30, 160)
	sprint = clampf(sprint, low + 10, high - 5)
	recover = clampf(recover, low + 5, sprint - 15)


func adjust_sim(delta: float) -> void:
	sim = clampf(sim + delta, 0.0, 150.0)


## The cadence the game should use right now.
func input_rpm() -> float:
	if connected:
		if Time.get_ticks_msec() - _last_change > 3000:
			raw = 0.0
		return raw
	return sim


# ---------------------------------------------------------------- plugin signals
func _on_device_found(n: String, address: String, is_csc: bool) -> void:
	devices[address] = {"name": n, "csc": is_csc}
	device_found.emit(n, address, is_csc)


func _on_connected(n: String) -> void:
	connected = true
	device_name = n
	_last_change = Time.get_ticks_msec()
	sensor_changed.emit()


func _on_disconnected() -> void:
	connected = false
	raw = 0.0
	sensor_changed.emit()


func _on_cadence(rpm: float) -> void:
	raw = rpm
	_last_change = Time.get_ticks_msec()


func _on_status(text: String) -> void:
	status = text
	status_changed.emit(text)


func _on_permissions(granted: bool) -> void:
	if not granted:
		_on_status("Bluetooth permission denied - allow it in Android settings")


# ---------------------------------------------------------------- settings
func load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(SETTINGS) != OK:
		return
	low = c.get_value("ride", "low", low)
	high = c.get_value("ride", "high", high)
	minutes = c.get_value("ride", "minutes", minutes)
	sprint = c.get_value("ride", "sprint", sprint)
	recover = c.get_value("ride", "recover", recover)
	mission_mins = c.get_value("ride", "mission_mins", mission_mins)
	film = c.get_value("video", "film_look", film)
	grain = c.get_value("video", "film_grain", grain)
	gfx = c.get_value("video", "gfx", gfx)
	music = c.get_value("audio", "music", music)
	sound = c.get_value("audio", "sound", sound)
	last_address = c.get_value("sensor", "address", "")
	last_name = c.get_value("sensor", "name", "")


func save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("ride", "low", low)
	c.set_value("ride", "high", high)
	c.set_value("ride", "minutes", minutes)
	c.set_value("ride", "sprint", sprint)
	c.set_value("ride", "recover", recover)
	c.set_value("ride", "mission_mins", mission_mins)
	c.set_value("video", "film_look", film)
	c.set_value("video", "film_grain", grain)
	c.set_value("video", "gfx", gfx)
	c.set_value("audio", "music", music)
	c.set_value("audio", "sound", sound)
	c.set_value("sensor", "address", last_address)
	c.set_value("sensor", "name", last_name)
	c.save(SETTINGS)
