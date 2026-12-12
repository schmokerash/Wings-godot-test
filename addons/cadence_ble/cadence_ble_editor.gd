@tool
extends EditorPlugin
# Adds the CadenceBLE Android library (built by CI into bin/) to Android exports.

var _export_plugin: CadenceBLEExport


func _enter_tree() -> void:
	_export_plugin = CadenceBLEExport.new()
	add_export_plugin(_export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null


class CadenceBLEExport extends EditorExportPlugin:
	const AAR := "cadence_ble/bin/cadenceble-release.aar"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		if not FileAccess.file_exists("res://addons/" + AAR):
			push_warning("CadenceBLE: %s is missing - build android/plugin first (CI does this)" % AAR)
			return PackedStringArray()
		return PackedStringArray([AAR])

	func _get_name() -> String:
		return "CadenceBLE"
