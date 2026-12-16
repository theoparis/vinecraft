module render

import vinecraft.world
import vinecraft.models
import vinecraft.blocks
import sokol.gfx
import sync
import math
import time

struct MeshJob {
	key      u64
	input    MeshInput
	priority int
}

struct MeshResult {
	key  u64
	data MeshData
}

@[heap]
struct MeshWorkers {
mut:
	mutex    &sync.Mutex         = unsafe { nil }
	wake     &sync.Cond          = unsafe { nil }
	registry &blocks.Registry    = unsafe { nil }
	model    &models.BlockModels = unsafe { nil }
	jobs     []MeshJob
	results  []MeshResult
	active   int
	stopping bool
}

fn meshing_worker(mut state MeshWorkers) {
	mut ctx := new_mesh_context()
	for {
		state.mutex.lock()
		for state.jobs.len == 0 && !state.stopping { state.wake.wait() }
		if state.stopping {
			state.mutex.unlock()
			return
		}
		mut best := 0
		for i in 1 .. state.jobs.len {
			if state.jobs[i].priority < state.jobs[best].priority { best = i }
		}
		job := state.jobs[best]
		last := state.jobs.len - 1
		if best != last {
			state.jobs[best] = state.jobs[last]
		}
		state.jobs.delete_last()
		state.mutex.unlock()
		data := mesh_section_with_context(mut ctx, &job.input, state.registry, mut state.model)
		state.mutex.lock()
		state.results << MeshResult{ key: job.key, data: data }
		state.active--
		state.mutex.unlock()
	}
}

struct RenderSection {
mut:
	key         u64
	x           int
	y           int
	z           int
	min_x       f32
	min_y       f32
	min_z       f32
	max_x       f32 = 16
	max_y       f32 = 16
	max_z       f32 = 16
	opaque      GpuMesh
	translucent GpuMesh
	in_flight   bool
}

struct DrawSection {
	x     int
	y     int
	z     int
	min_x f32
	min_y f32
	min_z f32
	max_x f32
	max_y f32
	max_z f32
	mesh  GpuMesh
}

struct RenderColumn {
	x        int
	z        int
	distance int
	key      u64
}

pub struct RenderStats {
pub mut:
	sections  int
	drawn     int
	quads     int
	pending   int
	in_flight int
	meshed    u64
}

struct DrawItem {
	mesh     GpuMesh
	offset   Vec3
	distance f32
}

@[heap]
pub struct WorldRenderer {
pub mut:
	stats RenderStats
mut:
	gpu                  WorldGpu
	model                &models.BlockModels = unsafe { nil }
	workers              &MeshWorkers        = unsafe { nil }
	threads              []thread
	worker_count         int
	sections             []RenderSection
	section_idx          map[u64]int
	opaque_sections      []DrawSection
	translucent_sections []DrawSection
	lists_dirty          bool
	max_section_quads    int
	pending              map[u64]u32
	positions            map[u64]blocks.ChunkPos
	cols_scratch         []RenderColumn
	draw_items           []DrawItem
	frame                int
	layers               int
	backlog              bool
}

@[inline]
fn column_key(x int, z int) u64 {
	return (u64(u32(x)) << 32) | u64(u32(z))
}

@[inline]
fn section_key(x int, y int, z int) u64 {
	return ((u64(x) & 0x3ffffff) << 32) | ((u64(z) & 0x3ffffff) << 6) | u64(y & 0x3f)
}

pub fn new_world_renderer(mut model models.BlockModels, registry &blocks.Registry, workers int) &WorldRenderer {
	count := if workers > 0 { workers } else { 1 }
	mutex := sync.new_mutex()
	mut state := &MeshWorkers{ mutex: mutex, wake: sync.new_cond(mutex), registry: registry, model: &model }
	anim := model.copy_anim()
	pixels := model.copy_layers(0)
	layers := anim.len / 2
	mut r := &WorldRenderer{
		gpu:          new_world_gpu(model.tile_size(), layers, pixels, anim)
		model:        &model
		workers:      state
		worker_count: count
		layers:       layers
	}
	for _ in 0 .. count { r.threads << spawn meshing_worker(mut state) }
	return r
}

fn (mut r WorldRenderer) remove_section_at(idx int) {
	sec := r.sections[idx]
	sec.opaque.free()
	sec.translucent.free()
	r.section_idx.delete(sec.key)
	last := r.sections.len - 1
	if idx != last {
		moved := r.sections[last]
		r.sections[idx] = moved
		r.section_idx[moved.key] = idx
	}
	r.sections.delete_last()
	r.lists_dirty = true
}

fn (mut r WorldRenderer) rebuild_draw_lists() {
	r.opaque_sections.clear()
	r.translucent_sections.clear()
	mut max_q := 0
	for sec in r.sections {
		if sec.opaque.quads > 0 {
			if sec.opaque.quads > max_q { max_q = sec.opaque.quads }
			r.opaque_sections << DrawSection{
				x:     sec.x
				y:     sec.y
				z:     sec.z
				min_x: sec.min_x
				min_y: sec.min_y
				min_z: sec.min_z
				max_x: sec.max_x
				max_y: sec.max_y
				max_z: sec.max_z
				mesh:  sec.opaque
			}
		}
		if sec.translucent.quads > 0 {
			if sec.translucent.quads > max_q { max_q = sec.translucent.quads }
			r.translucent_sections << DrawSection{
				x:     sec.x
				y:     sec.y
				z:     sec.z
				min_x: sec.min_x
				min_y: sec.min_y
				min_z: sec.min_z
				max_x: sec.max_x
				max_y: sec.max_y
				max_z: sec.max_z
				mesh:  sec.translucent
			}
		}
	}
	r.max_section_quads = max_q
	r.lists_dirty = false
}

pub fn (mut r WorldRenderer) update(mut w world.World, cam Camera, radius int) ! {
	r.frame++
	count := r.model.layer_count()
	if count != r.layers {
		anim := r.model.copy_anim()
		pixels := r.model.copy_layers(0)
		r.gpu.replace_atlas(r.model.tile_size(), count, pixels, anim)
		r.layers = count
	}
	for d in w.take_dirty() {
		key := column_key(d.x, d.z)
		r.pending[key] = (r.pending[key] or { u32(0) }) | d.section_mask
		r.positions[key] = blocks.ChunkPos{ x: d.x, z: d.z }
	}
	pcx := int(math.floor(cam.pos.x / 16))
	pcz := int(math.floor(cam.pos.z / 16))
	r.workers.mutex.lock()
	mut finished := r.workers.results.clone()
	r.workers.results.clear()
	r.workers.mutex.unlock()
	start := time.now().unix_nano()
	mut n := 0
	for result in finished {
		if idx := r.section_idx[result.key] {
			mut sec := r.sections[idx]
			sec.in_flight = false
			opaque := upload_mesh(result.data.opaque, result.data.solid_verts)!
			translucent := upload_mesh(result.data.translucent, 0) or {
				opaque.free()
				return err
			}
			sec.opaque.free()
			sec.translucent.free()
			sec.opaque = opaque
			sec.translucent = translucent
			sec.min_x = result.data.min_x
			sec.min_y = result.data.min_y
			sec.min_z = result.data.min_z
			sec.max_x = result.data.max_x
			sec.max_y = result.data.max_y
			sec.max_z = result.data.max_z
			r.sections[idx] = sec
			r.lists_dirty = true
			r.stats.meshed++
		}
		n++
		if time.now().unix_nano() - start > 4000000 { break }
	}
	if n < finished.len {
		r.workers.mutex.lock()
		r.workers.results.prepend(finished[n..])
		r.workers.mutex.unlock()
	}
	r.cols_scratch.clear()
	for key, _ in r.pending {
		pos := r.positions[key]
		dx := pos.x - pcx
		dz := pos.z - pcz
		r.cols_scratch << RenderColumn{ x: pos.x, z: pos.z, distance: dx * dx + dz * dz, key: key }
	}
	r.cols_scratch.sort(a.distance < b.distance)
	r.backlog = false
	mut submitted := 0
	max_active := r.worker_count * 3 + 4
	max_submit := 96
	for col in r.cols_scratch {
		if col.distance > radius * radius + 2 { continue }
		chunk := w.get_chunk(col.x, col.z) or { continue }
		if !w.neighbourhood_loaded(col.x, col.z) { continue }
		mut mask := r.pending[col.key]
		// Determine which dirty sections need meshing in this column so we can
		// take ONE minimal vertical-range 3x3 snapshot for the whole column.
		mut min_si := blocks.num_subs
		mut max_si := -1
		mut to_mesh := [24]bool{}
		for si in 0 .. blocks.num_subs {
			bit := u32(1) << si
			if mask & bit == 0 { continue }
			skey := section_key(col.x, si, col.z)
			if idx := r.section_idx[skey] {
				if r.sections[idx].in_flight { continue }
			}
			if chunk.subs[si].len == 0 {
				if idx := r.section_idx[skey] {
					mut sec := r.sections[idx]
					if sec.opaque.quads > 0 || sec.translucent.quads > 0 {
						sec.opaque.free()
						sec.translucent.free()
						sec.opaque = GpuMesh{}
						sec.translucent = GpuMesh{}
						r.sections[idx] = sec
						r.lists_dirty = true
					}
				}
				mask &= ~bit
				continue
			}
			to_mesh[si] = true
			if si < min_si { min_si = si }
			if si > max_si { max_si = si }
		}
		if max_si >= min_si {
			r.workers.mutex.lock()
			mut active := r.workers.active
			r.workers.mutex.unlock()
			if active >= max_active || submitted >= max_submit {
				r.backlog = true
			} else {
				// Cap how many sections we snapshot if near the submission budget.
				mut snap_max := max_si
				mut budget := max_active - active
				if max_submit - submitted < budget { budget = max_submit - submitted }
				mut count_sec := 0
				for si := min_si; si <= max_si; si++ {
					if !to_mesh[si] { continue }
					count_sec++
					snap_max = si
					if count_sec >= budget { break }
				}
				snapshots := w.snapshot3x3_range(col.x, col.z, min_si - 1, snap_max + 1) or { continue }
				mut batch_jobs := []MeshJob{cap: count_sec}
				for si := min_si; si <= snap_max; si++ {
					if !to_mesh[si] { continue }
					skey := section_key(col.x, si, col.z)
					if idx := r.section_idx[skey] {
						r.sections[idx].in_flight = true
					} else {
						r.section_idx[skey] = r.sections.len
						r.sections << RenderSection{ key: skey, x: col.x, y: si, z: col.z, in_flight: true }
					}
					mask &= ~(u32(1) << si)
					batch_jobs << MeshJob{ key: skey, input: MeshInput{ chunks: snapshots, section: si }, priority: col.distance }
					submitted++
					if submitted >= max_submit || active + batch_jobs.len >= max_active {
						if si < max_si { r.backlog = true }
						break
					}
				}
				if batch_jobs.len > 0 {
					r.workers.mutex.lock()
					for job in batch_jobs {
						r.workers.jobs << job
					}
					r.workers.active += batch_jobs.len
					r.workers.wake.broadcast()
					r.workers.mutex.unlock()
				}
			}
		}
		if mask == 0 {
			r.pending.delete(col.key)
			r.positions.delete(col.key)
		} else {
			r.pending[col.key] = mask
		}
	}
	if r.frame % 30 == 0 {
		keep := radius + 3
		keep2 := keep * keep
		mut i := 0
		for i < r.sections.len {
			sec := r.sections[i]
			dx := sec.x - pcx
			dz := sec.z - pcz
			if !sec.in_flight && (dx * dx + dz * dz > keep2 || !w.column_loaded(sec.x, sec.z)) {
				r.remove_section_at(i)
				continue
			}
			i++
		}
		mut stale_cols := []u64{}
		for key, pos in r.positions {
			if !w.column_loaded(pos.x, pos.z) {
				stale_cols << key
			}
		}
		for key in stale_cols {
			r.positions.delete(key)
			r.pending.delete(key)
		}
	}
	r.workers.mutex.lock()
	active := r.workers.active
	r.workers.mutex.unlock()
	r.stats.sections = r.sections.len
	r.stats.pending = r.pending.len
	r.stats.in_flight = active
}

pub fn (mut r WorldRenderer) draw(cam Camera, sky SkyState, translucent bool) {
	if r.lists_dirty {
		r.rebuild_draw_lists()
	}
	r.gpu.ensure_index_capacity(r.max_section_quads)
	vp := cam.view_proj()
	fr := frustum_from_vp(vp)
	r.draw_items.clear()
	source := if translucent { r.translucent_sections } else { r.opaque_sections }
	for sec in source {
		off := Vec3{
			x: f32(sec.x * 16 - cam.pos.x)
			y: f32((sec.y + blocks.min_sub) * 16 - cam.pos.y)
			z: f32(sec.z * 16 - cam.pos.z)
		}
		if !fr.intersects(
			Vec3{off.x + sec.min_x, off.y + sec.min_y, off.z + sec.min_z},
			Vec3{off.x + sec.max_x, off.y + sec.max_y, off.z + sec.max_z},
		) {
			continue
		}
		cx := off.x + (sec.min_x + sec.max_x) * f32(0.5)
		cy := off.y + (sec.min_y + sec.max_y) * f32(0.5)
		cz := off.z + (sec.min_z + sec.max_z) * f32(0.5)
		d := cx * cx + cy * cy + cz * cz
		r.draw_items << DrawItem{ mesh: sec.mesh, offset: off, distance: d }
	}
	if r.draw_items.len == 0 {
		if !translucent {
			r.stats.drawn = 0
			r.stats.quads = 0
		}
		return
	}
	mut vs := [20]f32{}
	for i in 0 .. 16 { vs[i] = vp[i] }
	if translucent {
		r.draw_items.sort(a.distance > b.distance)
		mut binding := r.gpu.begin_pass(sky, .translucent)
		for item in r.draw_items {
			binding.vertex_buffers[0] = item.mesh.buffer
			vs[16] = item.offset.x
			vs[17] = item.offset.y
			vs[18] = item.offset.z
			gfx.apply_bindings(&binding)
			gfx.apply_uniforms(.vs, 0, &gfx.Range{ ptr: unsafe { &vs[0] }, size: 80 })
			gfx.draw(0, item.mesh.quads * 6, 1)
		}
		return
	}
	// Front-to-back sort maximizes hardware Early-Z rejection on the solid pass
	// and lets the subsequent cutout pass reject leaves/foliage behind hills.
	r.draw_items.sort(a.distance < b.distance)
	mut has_cutout := false
	mut quads := 0
	mut binding := r.gpu.begin_pass(sky, .solid)
	for item in r.draw_items {
		quads += item.mesh.quads
		if item.mesh.quads > item.mesh.solid_quads { has_cutout = true }
		if item.mesh.solid_quads == 0 { continue }
		binding.vertex_buffers[0] = item.mesh.buffer
		vs[16] = item.offset.x
		vs[17] = item.offset.y
		vs[18] = item.offset.z
		gfx.apply_bindings(&binding)
		gfx.apply_uniforms(.vs, 0, &gfx.Range{ ptr: unsafe { &vs[0] }, size: 80 })
		gfx.draw(0, item.mesh.solid_quads * 6, 1)
	}
	if has_cutout {
		binding = r.gpu.begin_pass(sky, .cutout)
		for item in r.draw_items {
			cutout_quads := item.mesh.quads - item.mesh.solid_quads
			if cutout_quads == 0 { continue }
			binding.vertex_buffers[0] = item.mesh.buffer
			vs[16] = item.offset.x
			vs[17] = item.offset.y
			vs[18] = item.offset.z
			gfx.apply_bindings(&binding)
			gfx.apply_uniforms(.vs, 0, &gfx.Range{ ptr: unsafe { &vs[0] }, size: 80 })
			gfx.draw(item.mesh.solid_quads * 6, cutout_quads * 6, 1)
		}
	}
	r.stats.drawn = r.draw_items.len
	r.stats.quads = quads
}

pub fn (r &WorldRenderer) atlas_image() gfx.Image { return r.gpu.atlas_image() }

pub fn (mut r WorldRenderer) idle() bool {
	r.workers.mutex.lock()
	busy := r.workers.active > 0 || r.workers.results.len > 0
	r.workers.mutex.unlock()
	return !busy && !r.backlog
}

pub fn (mut r WorldRenderer) free() {
	r.workers.mutex.lock()
	r.workers.stopping = true
	r.workers.wake.broadcast()
	r.workers.mutex.unlock()
	for t in r.threads { t.wait() }
	for sec in r.sections {
		sec.opaque.free()
		sec.translucent.free()
	}
	r.gpu.free()
}
