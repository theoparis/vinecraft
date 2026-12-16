module network

pub struct NoEvent {}

pub struct ChunkEvent {
pub:
	x        int
	z        int
	sections [][]i32
}

pub struct BlockUpdateEvent {
pub:
	x        int
	y        int
	z        int
	state_id i32
}

pub struct SectionBlockUpdate {
pub:
	x        int
	y        int
	z        int
	state_id i32
}

pub struct SectionBlocksEvent {
pub:
	updates []SectionBlockUpdate
}

pub struct ChunkUnloadEvent {
pub:
	x int
	z int
}

pub struct PositionEvent {
pub:
	x              f64
	y              f64
	z              f64
	yaw            f32
	pitch          f32
	teleport_id    i32
	relative_flags i32
}

pub struct ChatEvent {
pub:
	message string
	overlay bool
}

pub struct HealthEvent {
pub:
	health f32
	food   int
}

pub struct TimeEvent {
pub:
	world_age    i64
	time_of_day  i64
	partial_tick f32
	rate         f32  = 1
	has_clock    bool = true
}

pub struct GameModeEvent {
pub:
	mode int
}

pub struct ContainerContentEvent {
pub:
	window_id int
	state_id  int
	items     []NetItemStack
	carried   NetItemStack
}

pub struct ContainerSlotEvent {
pub:
	window_id int
	state_id  int
	slot      int
	item      NetItemStack
}

pub struct SetHeldSlotEvent {
pub:
	slot int
}

pub struct SetCursorItemEvent {
pub:
	item NetItemStack
}

pub struct SetPlayerInventoryEvent {
pub:
	slot int
	item NetItemStack
}

pub struct BlockChangedAckEvent {
pub:
	sequence int
}

pub struct EntitySpawnEvent {
pub:
	entity_id   int
	uuid        string
	entity_type int
	x           f64
	y           f64
	z           f64
	yaw         f32
	pitch       f32
	head_yaw    f32
}

pub struct EntityRemoveEvent {
pub:
	entity_ids []int
}

pub struct EntityMoveEvent {
pub:
	entity_id int
	dx        f64
	dy        f64
	dz        f64
	has_pos   bool
	has_rot   bool
	yaw       f32
	pitch     f32
	on_ground bool
}

pub struct EntityTeleportEvent {
pub:
	entity_id      int
	x              f64
	y              f64
	z              f64
	yaw            f32
	pitch          f32
	on_ground      bool
	relative_flags i32
}

pub struct EntityHeadRotEvent {
pub:
	entity_id int
	head_yaw  f32
}

pub struct EntityAnimateEvent {
pub:
	entity_id int
	animation u8
}

pub struct PlayerInfoEntry {
pub:
	uuid string
	name string
}

pub struct PlayerInfoEvent {
pub:
	players []PlayerInfoEntry
}

pub struct PlayerInfoRemoveEvent {
pub:
	uuids []string
}

pub struct DisconnectEvent {
pub:
	reason string
}

pub type PlayEvent = BlockChangedAckEvent
	| BlockUpdateEvent
	| ChatEvent
	| ChunkEvent
	| ChunkUnloadEvent
	| ContainerContentEvent
	| ContainerSlotEvent
	| DisconnectEvent
	| EntityAnimateEvent
	| EntityHeadRotEvent
	| EntityMoveEvent
	| EntityRemoveEvent
	| EntitySpawnEvent
	| EntityTeleportEvent
	| GameModeEvent
	| HealthEvent
	| NoEvent
	| PlayerInfoEvent
	| PlayerInfoRemoveEvent
	| PositionEvent
	| SectionBlocksEvent
	| SetCursorItemEvent
	| SetHeldSlotEvent
	| SetPlayerInventoryEvent
	| TimeEvent
