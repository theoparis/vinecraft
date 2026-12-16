module render

import vinecraft.blocks
import vinecraft.models

const pad_stride_z = 42
const pad_stride_x = 1764
const pad_volume = 74088
const pad_origin = 13
const dir_steps = [-1, 1, -pad_stride_z, pad_stride_z, -pad_stride_x, pad_stride_x]!
const axis_strides = [pad_stride_x, 1, pad_stride_z]!
const dir_axes = [1, 1, 2, 2, 0, 0]!
const dir_shade = [f32(0.5), 1, 0.8, 0.8, 0.6, 0.6]!
const ao_values = [f32(0.55), 0.72, 0.87, 1]!

pub struct Vertex {
pub mut:
	x     f32
	y     f32
	z     f32
	u     f32
	v     f32
	layer f32
	r     u8
	g     u8
	b     u8
	a     u8
	sky   u8
	blk   u8
	flags u8
	pad   u8
}

pub struct MeshData {
pub mut:
	opaque      []Vertex
	translucent []Vertex
	solid_verts int
	min_x       f32
	min_y       f32
	min_z       f32
	max_x       f32 = 16
	max_y       f32 = 16
	max_z       f32 = 16
}

pub fn (m MeshData) quads() int { return (m.opaque.len + m.translucent.len) / 4 }

pub struct MeshInput {
pub:
	chunks  [9]blocks.ChunkSnapshot
	section int
}

// MeshContext holds reusable scratch arrays and per-worker caches so meshing
// workers do not re-allocate 40^3 volumes or contend on registry/model mutexes.
pub struct MeshContext {
mut:
	ids         []blocks.BlockId
	opaque      []bool
	opacity     []u8
	sky         []u8
	light       []u8
	queue       []int
	seeds       []int
	cutout_tmp  []Vertex
	metas       []blocks.BlockMeta
	baked       []&models.BakedBlock
	light_dirty bool
}

pub fn new_mesh_context() MeshContext {
	return MeshContext{
		ids:        []blocks.BlockId{len: pad_volume}
		opaque:     []bool{len: pad_volume, init: true}
		opacity:    []u8{len: pad_volume, init: u8(15)}
		sky:        []u8{len: pad_volume}
		light:      []u8{len: pad_volume}
		queue:      []int{cap: 4096}
		seeds:      []int{cap: 256}
		cutout_tmp: []Vertex{cap: 1024}
	}
}

@[inline]
fn light_byte(v f32) u8 {
	if v <= 0 { return 0 }
	if v >= 15 { return 255 }
	return u8(v * f32(17.0) + f32(0.5))
}

fn (mut ctx MeshContext) sync_metas(reg &blocks.Registry) {
	reg.copy_metas(mut ctx.metas)
}

fn (mut ctx MeshContext) get_baked(id blocks.BlockId, mut model models.BlockModels) &models.BakedBlock {
	i := int(id)
	if i >= ctx.baked.len {
		new_len := if i + 1 > ctx.baked.len * 2 { i + 1 } else { ctx.baked.len * 2 }
		mut grow := []&models.BakedBlock{len: new_len, init: unsafe { nil }}
		for k, p in ctx.baked {
			unsafe { grow[k] = p }
		}
		ctx.baked = grow
	}
	mut ptr := ctx.baked[i]
	if ptr == unsafe { nil } {
		ptr = model.baked_ref(id)
		ctx.baked[i] = ptr
	}
	return ptr
}

@[direct_array_access]
fn flood(mut levels []u8, opaque []bool, opacity []u8, mut queue []int) {
	mut head := 0
	for head < queue.len {
		i := queue[head]
		head++
		l := levels[i]
		if l <= 1 { continue }
		for step in dir_steps {
			j := i + step
			if opaque[j] { continue }
			op := opacity[j]
			if op >= l { continue }
			nl := l - op
			if levels[j] >= nl { continue }
			levels[j] = nl
			queue << j
		}
	}
}

fn coord_hash(seed u64, x int, y int, z int) u64 {
	mut h := mix64(seed ^ u64(0xa0761d6478bd642f))
	h = mix64(h ^ u64(i64(x)) * u64(0xe7037ed1a0b428db))
	h = mix64(h ^ u64(i64(y)) * u64(0x8ebc6af09c88c6e3))
	return mix64(h ^ u64(i64(z)) * u64(0x589965cc75374cc3))
}

// section_surrounded_opaque checks the 6 adjacent 16x16 faces of an all-opaque
// center section. If all 6 faces are also opaque, no block face can be visible
// and the entire 40^3 lighting + meshing work can be skipped.
@[direct_array_access]
fn section_surrounded_opaque(input &MeshInput, metas []blocks.BlockMeta) bool {
	sec := input.section
	center := input.chunks[4]
	// Below (y = -1)
	if sec == 0 { return false }
	below := center.subs[sec - 1]
	if below.len == 0 { return false }
	for x in 0 .. 16 {
		for z in 0 .. 16 {
			if metas[int(below[(x << 8) | (z << 4) | 15])].flags & blocks.bf_opaque == 0 {
				return false
			}
		}
	}
	// Above (y = 16)
	if sec + 1 >= blocks.num_subs { return false }
	above := center.subs[sec + 1]
	if above.len == 0 { return false }
	for x in 0 .. 16 {
		for z in 0 .. 16 {
			if metas[int(above[(x << 8) | (z << 4)])].flags & blocks.bf_opaque == 0 {
				return false
			}
		}
	}
	// North (z = -1 -> chunks[1], lz = 15)
	north := input.chunks[1].subs[sec]
	if north.len == 0 { return false }
	for x in 0 .. 16 {
		base := (x << 8) | (15 << 4)
		for y in 0 .. 16 {
			if metas[int(north[base | y])].flags & blocks.bf_opaque == 0 { return false }
		}
	}
	// South (z = 16 -> chunks[7], lz = 0)
	south := input.chunks[7].subs[sec]
	if south.len == 0 { return false }
	for x in 0 .. 16 {
		base := x << 8
		for y in 0 .. 16 {
			if metas[int(south[base | y])].flags & blocks.bf_opaque == 0 { return false }
		}
	}
	// West (x = -1 -> chunks[3], lx = 15)
	west := input.chunks[3].subs[sec]
	if west.len == 0 { return false }
	for z in 0 .. 16 {
		base := (15 << 8) | (z << 4)
		for y in 0 .. 16 {
			if metas[int(west[base | y])].flags & blocks.bf_opaque == 0 { return false }
		}
	}
	// East (x = 16 -> chunks[5], lx = 0)
	east := input.chunks[5].subs[sec]
	if east.len == 0 { return false }
	for z in 0 .. 16 {
		base := z << 4
		for y in 0 .. 16 {
			if metas[int(east[base | y])].flags & blocks.bf_opaque == 0 { return false }
		}
	}
	return true
}

@[direct_array_access]
fn fill_strip(mut ctx MeshContext, sub []blocks.BlockId, sub_col int, pad_base int, y_start int, y_count int, wy_start int, h int, lh int) bool {
	mut dark := false
	if sub.len == 0 {
		for k in 0 .. y_count {
			idx := pad_base + k
			ctx.ids[idx] = 0
			ctx.opaque[idx] = false
			ctx.opacity[idx] = 1
			wy := wy_start + k
			sk := if wy >= blocks.max_y || wy >= h {
				u8(15)
			} else if wy >= lh {
				d := 15 - (h - wy)
				if d > 6 { u8(d) } else { u8(6) }
			} else {
				u8(0)
			}
			ctx.sky[idx] = sk
			if sk < 15 { dark = true }
		}
		return dark
	}
	metas := ctx.metas
	for k in 0 .. y_count {
		idx := pad_base + k
		id := sub[sub_col | (y_start + k)]
		ctx.ids[idx] = id
		if id == 0 {
			ctx.opaque[idx] = false
			ctx.opacity[idx] = 1
			wy := wy_start + k
			sk := if wy >= blocks.max_y || wy >= h {
				u8(15)
			} else if wy >= lh {
				d := 15 - (h - wy)
				if d > 6 { u8(d) } else { u8(6) }
			} else {
				u8(0)
			}
			ctx.sky[idx] = sk
			if sk < 15 { dark = true }
			continue
		}
		m := metas[int(id)]
		op := m.flags & blocks.bf_opaque != 0
		ctx.opaque[idx] = op
		ctx.opacity[idx] = m.opacity
		if op {
			ctx.sky[idx] = 0
			continue
		}
		wy := wy_start + k
		sk := if wy >= blocks.max_y || wy >= h {
			u8(15)
		} else if wy >= lh {
			d := 15 - (h - wy)
			if d > 6 { u8(d) } else { u8(6) }
		} else {
			u8(0)
		}
		ctx.sky[idx] = sk
		if sk < 15 { dark = true }
		if m.emit != 0 {
			ctx.light[idx] = m.emit
			ctx.seeds << idx
			ctx.light_dirty = true
		}
	}
	return dark
}

pub fn mesh_section(input &MeshInput, registry &blocks.Registry, mut model models.BlockModels) MeshData {
	mut ctx := new_mesh_context()
	return mesh_section_with_context(mut ctx, input, registry, mut model)
}

@[direct_array_access]
pub fn mesh_section_with_context(mut ctx MeshContext, input &MeshInput, registry &blocks.Registry, mut model models.BlockModels) MeshData {
	sec := input.section
	center := input.chunks[4]
	center_sub := center.subs[sec]
	if center_sub.len == 0 {
		return MeshData{}
	}
	ctx.sync_metas(registry)
	metas := ctx.metas
	// Fast scan: skip all-air sections and completely buried all-opaque sections.
	mut any_nonzero := false
	mut all_opaque := true
	for id in center_sub {
		if id != 0 {
			any_nonzero = true
			if all_opaque && metas[int(id)].flags & blocks.bf_opaque == 0 {
				all_opaque = false
			}
		} else {
			all_opaque = false
		}
		if any_nonzero && !all_opaque { break }
	}
	if !any_nonzero {
		return MeshData{}
	}
	if all_opaque && section_surrounded_opaque(input, metas) {
		return MeshData{}
	}

	ctx.queue.clear()
	ctx.seeds.clear()
	ctx.cutout_tmp.clear()
	if ctx.light_dirty {
		unsafe { vmemset(ctx.light.data, 0, pad_volume) }
		ctx.light_dirty = false
	}

	oy := (sec + blocks.min_sub) * 16
	mut has_dark := false
	empty_sub := []blocks.BlockId{}
	for cdx in -1 .. 2 {
		lx_lo := if cdx == -1 { 4 } else { 0 }
		lx_hi := if cdx == 1 { 12 } else { 16 }
		xi_off := if cdx == -1 {
			-3
		} else if cdx == 0 {
			13
		} else {
			29
		}
		for cdz in -1 .. 2 {
			lz_lo := if cdz == -1 { 4 } else { 0 }
			lz_hi := if cdz == 1 { 12 } else { 16 }
			zi_off := if cdz == -1 {
				-3
			} else if cdz == 0 {
				13
			} else {
				29
			}
			ci := (cdz + 1) * 3 + cdx + 1
			ch := input.chunks[ci]
			sub_below := if sec > 0 { ch.subs[sec - 1] } else { empty_sub }
			sub_mid := ch.subs[sec]
			sub_above := if sec + 1 < blocks.num_subs { ch.subs[sec + 1] } else { empty_sub }
			for lx := lx_lo; lx < lx_hi; lx++ {
				xi := lx + xi_off
				x_pad := xi * pad_stride_x
				for lz := lz_lo; lz < lz_hi; lz++ {
					zi := lz + zi_off
					col := blocks.col_index(lx, lz)
					h := int(ch.height[col])
					lh := int(ch.light_height[col])
					sub_col := lx * 256 + lz * 16
					pad_col := x_pad + zi * pad_stride_z
					if fill_strip(mut ctx, sub_below, sub_col, pad_col + 1, 4, 12, oy - 12, h, lh) {
						has_dark = true
					}
					if fill_strip(mut ctx, sub_mid, sub_col, pad_col + 13, 0, 16, oy, h, lh) {
						has_dark = true
					}
					if fill_strip(mut ctx, sub_above, sub_col, pad_col + 29, 0, 12, oy + 16, h, lh) {
						has_dark = true
					}
				}
			}
		}
	}

	if has_dark {
		// Seed only boundary voxels that can actually improve at least one neighbor.
		for xi in 1 .. 41 {
			x_pad := xi * pad_stride_x
			for zi in 1 .. 41 {
				pad_col := x_pad + zi * pad_stride_z
				for yi in 1 .. 41 {
					idx := pad_col + yi
					l := ctx.sky[idx]
					if l <= 1 { continue }
					if (!ctx.opaque[idx - 1] && ctx.sky[idx - 1] + ctx.opacity[idx - 1] < l)
						|| (!ctx.opaque[idx + 1] && ctx.sky[idx + 1] + ctx.opacity[idx + 1] < l)
						|| (!ctx.opaque[idx - pad_stride_z] && ctx.sky[idx - pad_stride_z] + ctx.opacity[idx - pad_stride_z] < l)
						|| (!ctx.opaque[idx + pad_stride_z] && ctx.sky[idx + pad_stride_z] + ctx.opacity[idx + pad_stride_z] < l)
						|| (!ctx.opaque[idx - pad_stride_x] && ctx.sky[idx - pad_stride_x] + ctx.opacity[idx - pad_stride_x] < l)
						|| (!ctx.opaque[idx + pad_stride_x] && ctx.sky[idx + pad_stride_x] + ctx.opacity[idx + pad_stride_x] < l) {
						ctx.queue << idx
					}
				}
			}
		}
		if ctx.queue.len > 0 {
			flood(mut ctx.sky, ctx.opaque, ctx.opacity, mut ctx.queue)
		}
	}
	if ctx.seeds.len > 0 {
		flood(mut ctx.light, ctx.opaque, ctx.opacity, mut ctx.seeds)
	}

	mut result := MeshData{}
	mut min_bx := 16
	mut min_by := 16
	mut min_bz := 16
	mut max_bx := -1
	mut max_by := -1
	mut max_bz := -1
	wx_base := center.pos.x * 16
	wz_base := center.pos.z * 16

	for x in 0 .. 16 {
		x_pad := (x + pad_origin) * pad_stride_x
		for z in 0 .. 16 {
			biome := center.biome[blocks.col_index(x, z)]
			col_pad := x_pad + (z + pad_origin) * pad_stride_z + pad_origin
			for y in 0 .. 16 {
				cidx := col_pad + y
				id := ctx.ids[cidx]
				if id == 0 { continue }
				m := metas[int(id)]
				is_opaque := m.flags & blocks.bf_opaque != 0
				if is_opaque && ctx.opaque[cidx - 1] && ctx.opaque[cidx + 1]
					&& ctx.opaque[cidx - pad_stride_z] && ctx.opaque[cidx + pad_stride_z]
					&& ctx.opaque[cidx - pad_stride_x] && ctx.opaque[cidx + pad_stride_x] {
					continue
				}
				if m.flags & blocks.bf_liquid != 0 {
					before_o := result.opaque.len
					before_t := result.translucent.len
					fluid_mesh(mut result, ctx, m, model, cidx, x, y, z, biome)
					if result.opaque.len != before_o || result.translucent.len != before_t {
						if x < min_bx { min_bx = x }
						if y < min_by { min_by = y }
						if z < min_bz { min_bz = z }
						if x > max_bx { max_bx = x }
						if y > max_by { max_by = y }
						if z > max_bz { max_bz = z }
					}
					continue
				}
				baked := ctx.get_baked(id, mut model)
				translucent := m.flags & blocks.bf_translucent != 0
				cutout_cull_same := m.flags & blocks.bf_cutout != 0 && m.flags & (blocks.bf_leaves | blocks.bf_plant) == 0
				emissive := m.flags & blocks.bf_emissive != 0 || m.emit != 0
				tint := if m.tint != .none {
					model.tint_color(m.tint, biome)
				} else {
					u32(0xffffff)
				}
				quads := if baked.alts.len == 0 {
					baked.quads
				} else {
					baked.pick(coord_hash(0xa17, wx_base + x, oy + y, wz_base + z))
				}
				mut emitted := false
				fx := f32(x)
				fy := f32(y)
				fz := f32(z)
				for q in quads {
					if q.cull >= 0 {
						ni := cidx + dir_steps[int(q.cull)]
						if ctx.opaque[ni] || ((translucent || cutout_cull_same) && ctx.ids[ni] == id) {
							continue
						}
					}
					emitted = true
					color := if q.tint >= 0 && m.tint != .none { tint } else { u32(0xffffff) }
					shade := if q.shade { dir_shade[int(q.dir)] } else { f32(1) }
					cr := f32((color >> 16) & 255) * shade
					cg := f32((color >> 8) & 255) * shade
					cb := f32(color & 255) * shade
					if q.boundary {
						qdir := int(q.dir)
						axis := dir_axes[qdir]
						t1 := (axis + 1) % 3
						t2 := (axis + 2) % 3
						s1_stride := axis_strides[t1]
						s2_stride := axis_strides[t2]
						base_idx := cidx + dir_steps[qdir]
						o0 := ctx.opaque[base_idx]
						sk0 := if o0 { f32(0) } else { f32(ctx.sky[base_idx]) }
						bk0 := if o0 { f32(0) } else { f32(ctx.light[base_idx]) }
						n0 := if o0 { 0 } else { 1 }
						for v in 0 .. 4 {
							d1 := if q.pos[v][t1] > 0.5 { s1_stride } else { -s1_stride }
							d2 := if q.pos[v][t2] > 0.5 { s2_stride } else { -s2_stride }
							i1 := base_idx + d1
							i2 := base_idx + d2
							i3 := i1 + d2
							o1 := ctx.opaque[i1]
							o2 := ctx.opaque[i2]
							o3 := ctx.opaque[i3]
							count := (if o1 { 1 } else { 0 }) + (if o2 { 1 } else { 0 }) + (if o3 {
								1
							} else {
								0
							})
							ao := ao_values[if o1 && o2 { 0 } else { 3 - count }]
							mut n := n0
							mut sk := sk0
							mut bk := bk0
							if !o1 {
								sk += f32(ctx.sky[i1])
								bk += f32(ctx.light[i1])
								n++
							}
							if !o2 {
								sk += f32(ctx.sky[i2])
								bk += f32(ctx.light[i2])
								n++
							}
							if !o3 {
								sk += f32(ctx.sky[i3])
								bk += f32(ctx.light[i3])
								n++
							}
							if n > 1 {
								inv := f32(1.0) / f32(n)
								sk *= inv
								bk *= inv
							}
							vert := Vertex{
								x:     fx + q.pos[v][0]
								y:     fy + q.pos[v][1]
								z:     fz + q.pos[v][2]
								u:     q.uv[v][0]
								v:     q.uv[v][1]
								layer: f32(q.layer)
								r:     u8(cr * ao + f32(0.5))
								g:     u8(cg * ao + f32(0.5))
								b:     u8(cb * ao + f32(0.5))
								a:     255
								sky:   if emissive { u8(255) } else { light_byte(sk) }
								blk:   if emissive { u8(255) } else { light_byte(bk) }
							}
							if translucent {
								result.translucent << vert
							} else if q.opaque_tex {
								result.opaque << vert
							} else {
								ctx.cutout_tmp << vert
							}
						}
					} else {
						sk_b := if emissive { u8(255) } else { light_byte(f32(ctx.sky[cidx])) }
						bk_b := if emissive { u8(255) } else { light_byte(f32(ctx.light[cidx])) }
						rb := u8(cr + f32(0.5))
						gb := u8(cg + f32(0.5))
						bb := u8(cb + f32(0.5))
						for v in 0 .. 4 {
							vert := Vertex{
								x:     fx + q.pos[v][0]
								y:     fy + q.pos[v][1]
								z:     fz + q.pos[v][2]
								u:     q.uv[v][0]
								v:     q.uv[v][1]
								layer: f32(q.layer)
								r:     rb
								g:     gb
								b:     bb
								a:     255
								sky:   sk_b
								blk:   bk_b
							}
							if translucent {
								result.translucent << vert
							} else if q.opaque_tex {
								result.opaque << vert
							} else {
								ctx.cutout_tmp << vert
							}
						}
					}
				}
				if emitted {
					if x < min_bx { min_bx = x }
					if y < min_by { min_by = y }
					if z < min_bz { min_bz = z }
					if x > max_bx { max_bx = x }
					if y > max_by { max_by = y }
					if z > max_bz { max_bz = z }
				}
			}
		}
	}

	result.solid_verts = result.opaque.len
	if ctx.cutout_tmp.len > 0 {
		result.opaque << ctx.cutout_tmp
	}
	if max_bx >= 0 {
		result.min_x = f32(min_bx)
		result.min_y = f32(min_by)
		result.min_z = f32(min_bz)
		result.max_x = f32(max_bx + 1)
		result.max_y = f32(max_by + 1)
		result.max_z = f32(max_bz + 1)
	}
	return result
}
