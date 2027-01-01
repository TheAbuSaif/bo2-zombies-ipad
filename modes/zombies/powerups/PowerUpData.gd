class_name PowerUpData
extends RefCounted
## Metadata definitions for the 5+1 classic BO2 Zombies Power-Ups.

enum PowerUpType {
	MAX_AMMO,
	INSTA_KILL,
	DOUBLE_POINTS,
	NUKE,
	CARPENTER,
	FIRE_SALE,
}


static func get_info(type: int) -> Dictionary:
	match type:
		PowerUpType.MAX_AMMO:
			return { "name": "MAX AMMO", "badge": "AMMO", "color": Color(0.95, 0.92, 0.35, 1.0), "duration": 0.0 }
		PowerUpType.INSTA_KILL:
			return { "name": "INSTA-KILL", "badge": "INSTA", "color": Color(1.0, 0.28, 0.26, 1.0), "duration": 30.0 }
		PowerUpType.DOUBLE_POINTS:
			return { "name": "DOUBLE POINTS", "badge": "2X", "color": Color(1.0, 0.80, 0.20, 1.0), "duration": 30.0 }
		PowerUpType.NUKE:
			return { "name": "KABOOM!", "badge": "NUKE", "color": Color(1.0, 0.56, 0.14, 1.0), "duration": 0.0 }
		PowerUpType.CARPENTER:
			return { "name": "CARPENTER", "badge": "CARP", "color": Color(0.45, 0.95, 0.45, 1.0), "duration": 0.0 }
		PowerUpType.FIRE_SALE:
			return { "name": "FIRE SALE", "badge": "SALE", "color": Color(0.32, 0.90, 1.0, 1.0), "duration": 30.0 }
		_:
			return { "name": "POWER-UP", "badge": "PWR", "color": Color(1.0, 1.0, 1.0, 1.0), "duration": 0.0 }
