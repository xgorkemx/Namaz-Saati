class_name PhysicsLayers
extends RefCounted
## Collision layer bit values shared by every system.

const WORLD := 1 # static city geometry: roads, buildings, props
const PLAYER := 2
const VEHICLE := 4
const NPC := 8 # reserved: pedestrians (Phase 3)
const BOUNDARY := 16 # invisible map-edge walls
const INTERACTION := 32 # Area3D triggers (vehicle doors, pickups)
const HITBOX := 64 # Area3D damage zones on characters (bullets only)
## Everything a bullet can hit.
const BULLET_MASK := WORLD | VEHICLE | HITBOX

const CHARACTER_MASK := WORLD | VEHICLE | NPC | BOUNDARY
const VEHICLE_MASK := WORLD | PLAYER | VEHICLE | NPC | BOUNDARY
