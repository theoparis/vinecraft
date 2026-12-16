module models

import vinecraft.blocks

fn matches(props []blocks.JavaProp, key string, values []string) bool {
	for p in props { if p.key == key { return p.value in values } }
	return false
}

fn select_refs(bs BlockState, props []blocks.JavaProp) ([]ModelRef, int) {
	mut refs := []ModelRef{}
	mut choices := 0
	if bs.valid {
		if bs.variants.len > 0 {
			mut best := -1
			mut best_score := -1
			for i, variant in bs.variants {
				mut ok := true
				for k, v in variant.key {
					if !matches(props, k, [v]) {
						ok = false
						break
					}
				}
				if ok && variant.key.len > best_score {
					best_score = variant.key.len
					best = i
				}
			}
			if best < 0 { best = 0 }
			refs << bs.variants[best].models
			choices = refs.len
		}
		for part in bs.parts {
			mut matched := !part.has_when
			for conj in part.when {
				mut all := true
				for k, vals in conj {
					if !matches(props, k, vals) {
						all = false
						break
					}
				}
				if all {
					matched = true
					break
				}
			}
			if matched { refs << part.models[0] }
		}
	}
	return refs, choices
}

fn (mut bm BlockModels) bake_refs(refs []ModelRef, choices int, mut baked BakedBlock) {
	if choices > 1 && refs.len == choices {
		for ref in refs {
			mut one := BakedBlock{}
			bm.bake_model(ref, mut one)
			baked.alts << Alt{ quads: one.quads, weight: ref.weight }
			baked.total_weight += ref.weight
			if one.missing { baked.missing = true }
		}
		baked.quads = baked.alts[0].quads
	} else {
		for ref in refs { bm.bake_model(ref, mut baked) }
	}
}

fn (mut bm BlockModels) bake_locked(id blocks.BlockId) {
	bi := bm.registry.info(id)
	mut baked := BakedBlock{}
	if bi.def.kind == .air || bi.def.kind == .liquid {
		if bi.def.kind == .liquid {
			bm.water = bm.add_layer('block/water_still')
			bm.lava = bm.add_layer('block/lava_still')
		}
	} else {
		name := if bi.java_override != '' {
			bi.java_override
		} else if bi.flags & blocks.bf_unknown == 0 {
			bi.def.java_name()
		} else {
			bi.name.all_after(':')
		}
		bs := bm.load_state(name)
		refs, choices := select_refs(bs, bi.java_props)
		intentionally_empty := bs.valid && refs.len == 0
		if refs.len == 0 && !bs.valid { baked.missing = true }
		bm.bake_refs(refs, choices, mut baked)
		if baked.quads.len == 0 && !intentionally_empty {
			// Entity-rendered blocks (banners, skulls, chests...) have placeholder
			// models in the Java pack. Fall back to the built-in block model.
			fb := bm.load_fallback_state(name)
			if fb.valid {
				frefs, fchoices := select_refs(fb, bi.java_props)
				if frefs.len > 0 {
					mut fbaked := BakedBlock{}
					bm.bake_refs(frefs, fchoices, mut fbaked)
					if fbaked.quads.len > 0 || !fbaked.missing {
						baked = fbaked
					}
				}
			}
		}
		if baked.quads.len == 0 && !intentionally_empty {
			baked.missing = true
			for d in 0 .. 6 {
				mut q := BakedQuad{ cull: i8(d), dir: i8(d), boundary: true, opaque_tex: true }
				for v in 0 .. 4 {
					fv := face_verts[d][v]
					for a in 0 .. 3 { q.pos[v][a] = f32(fv[a]) }
					q.uv[v][0] = if fv[3] == 2 || fv[3] == 3 { f32(1) } else { f32(0) }
					q.uv[v][1] = if fv[3] == 1 || fv[3] == 2 { f32(1) } else { f32(0) }
				}
				baked.quads << q
			}
		}
	}
	idx := int(id)
	if idx >= bm.baked_list.len {
		new_len := if idx + 1 > bm.baked_list.len * 2 { idx + 1 } else { bm.baked_list.len * 2 }
		mut grown := []&BakedBlock{len: new_len, init: unsafe { nil }}
		for k, p in bm.baked_list {
			unsafe { grown[k] = p }
		}
		bm.baked_list = grown
	}
	bm.baked_list[idx] = &BakedBlock{
		quads:        baked.quads
		alts:         baked.alts
		total_weight: baked.total_weight
		missing:      baked.missing
	}
}

pub fn (mut bm BlockModels) bake(id blocks.BlockId) {
	bm.mutex.@lock()
	defer { bm.mutex.unlock() }
	idx := int(id)
	if idx >= bm.baked_list.len || bm.baked_list[idx] == unsafe { nil } {
		bm.bake_locked(id)
	}
}

pub fn (mut bm BlockModels) build() {
	bm.mutex.@lock()
	defer { bm.mutex.unlock() }
	for id in 0 .. bm.registry.count() {
		if id >= bm.baked_list.len || bm.baked_list[id] == unsafe { nil } {
			bm.bake_locked(blocks.BlockId(id))
		}
	}
	bm.water = bm.add_layer('block/water_still')
	bm.lava = bm.add_layer('block/lava_still')
}

pub fn (mut bm BlockModels) baked(id blocks.BlockId) ?BakedBlock {
	bm.mutex.@lock()
	defer { bm.mutex.unlock() }
	idx := int(id)
	if idx >= bm.baked_list.len || bm.baked_list[idx] == unsafe { nil } {
		return none
	}
	return *bm.baked_list[idx]
}

// baked_ref returns a stable, immutable pointer to the baked model for id,
// baking it on demand. Callers can cache this pointer per BlockId without
// re-acquiring the mutex.
pub fn (mut bm BlockModels) baked_ref(id blocks.BlockId) &BakedBlock {
	bm.mutex.@lock()
	idx := int(id)
	if idx >= bm.baked_list.len || bm.baked_list[idx] == unsafe { nil } {
		bm.bake_locked(id)
	}
	res := bm.baked_list[idx]
	bm.mutex.unlock()
	return res
}

pub fn (mut bm BlockModels) icon(id blocks.BlockId) Icon {
	idx := int(id)
	bm.mutex.@lock()
	if idx < bm.has_icon.len && bm.has_icon[idx] {
		ic := bm.icon_cache[idx]
		bm.mutex.unlock()
		return ic
	}
	mut baked_ptr := &BakedBlock(unsafe { nil })
	if idx < bm.baked_list.len {
		baked_ptr = bm.baked_list[idx]
	}
	bm.mutex.unlock()

	mut icon := Icon{}
	if baked_ptr == unsafe { nil } || baked_ptr.quads.len == 0 {
		m := bm.registry.meta(id)
		if m.liquid() {
			l := if m.is_lava { bm.lava } else { bm.water }
			icon.top = l
			icon.left = l
			icon.right = l
		}
	} else {
		mut boundaries := 0
		for q in baked_ptr.quads { if q.boundary { boundaries++ } }
		cubeish := boundaries >= 3
		mut top := false
		mut left := false
		mut right := false
		for q in baked_ptr.quads {
			if cubeish && !q.boundary { continue }
			if q.dir == 1 && !top {
				icon.top = q.layer
				top = true
			} else if q.dir == 3 && !left {
				icon.left = q.layer
				left = true
			} else if q.dir == 5 && !right {
				icon.right = q.layer
				right = true
			}
		}
		if !cubeish {
			icon.flat = true
			icon.top = baked_ptr.quads[0].layer
			icon.left = icon.top
			icon.right = icon.top
		} else {
			if !top { icon.top = icon.left }
			if !left { icon.left = icon.top }
			if !right { icon.right = icon.left }
		}
	}

	bm.mutex.@lock()
	if idx >= bm.has_icon.len {
		new_len := if idx + 1 > bm.has_icon.len * 2 { idx + 1 } else { bm.has_icon.len * 2 }
		mut g_icons := []Icon{len: new_len}
		mut g_has := []bool{len: new_len}
		for k in 0 .. bm.has_icon.len {
			g_icons[k] = bm.icon_cache[k]
			g_has[k] = bm.has_icon[k]
		}
		bm.icon_cache = g_icons
		bm.has_icon = g_has
	}
	bm.icon_cache[idx] = icon
	bm.has_icon[idx] = true
	bm.mutex.unlock()
	return icon
}
