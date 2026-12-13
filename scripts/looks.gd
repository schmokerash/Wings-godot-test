class_name Looks
extends RefCounted
## The five looks from the HD game: LOOKS (sky and fog colours) merged with HD.LOOKS (sun angle,
## light, exposure, clouds). Day uses the city's own sky and haze.

const DATA := {
	"day": {"el": 40, "az": [0.6, 0.35], "sun": 3.0, "col": "#fff0dc", "hemi": 0.4, "exp": 0.43, "cov": 0.25,
		"cloud": ["#fff6ec", "#d8dce6"]},
	"dawn": {"sky": ["#56689c", "#f8c896"], "fog": "#e9c9a6", "el": 8, "az": [-0.93, -0.37], "sun": 2.4, "col": "#ffc490",
		"hemi": 0.36, "exp": 0.5, "cov": 0.3, "cloud": ["#ffd8b8", "#9aa0c0"]},
	"dusk": {"sky": ["#3b3d68", "#f2a66a"], "fog": "#d39a78", "el": 7, "az": [0.93, -0.37], "sun": 2.3, "col": "#ffa462",
		"hemi": 0.32, "exp": 0.5, "cov": 0.3, "cloud": ["#ffc89a", "#8a7a98"]},
	"night": {"sky": ["#070b1e", "#26304e"], "fog": "#1a2036", "el": -14, "az": [0.45, -0.89], "sun": 0.7, "col": "#9fb0ff",
		"hemi": 0.26, "exp": 1.25, "cov": 0.15, "cloud": ["#5a6488", "#262c44"], "night": true, "search": true, "moon": true},
	"storm": {"sky": ["#3e4652", "#8e9696"], "fog": "#7e8686", "el": 24, "az": [0.6, 0.35], "sun": 0.9, "col": "#c8d0d8",
		"hemi": 0.62, "exp": 0.48, "cov": 0.85, "cloud": ["#9aa0a8", "#50565e"], "rain": true, "storm": true},
}
const NAMES := {"day": "Day", "dawn": "Dawn", "dusk": "Dusk", "night": "Night", "storm": "Storm"}


static func get_look(key: String) -> Dictionary:
	var L: Dictionary = DATA.get(key, DATA.day).duplicate()
	L["key"] = key if DATA.has(key) else "day"
	return L
