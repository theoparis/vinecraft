module render

import vinecraft.blocks
import vinecraft.models

@[inline]
fn fluid_height(depth u8) f32 {
	return if depth >= 8 { f32(1) } else { f32(0.889) - f32(0.111) * f32(depth) }
}

@[inline]
fn fluid_same(metas []blocks.BlockMeta, id blocks.BlockId, lava bool) bool {
	if id == 0 { return false }
	m := metas[int(id)]
	return m.flags & blocks.bf_liquid != 0 && m.is_lava == lava
}

@[direct_array_access]
fn fluid_mesh(mut out MeshData, ctx MeshContext, meta blocks.BlockMeta, model &models.BlockModels, cidx int, x int, y int, z int, biome u8) {
	metas := ctx.metas
	lava := meta.is_lava
	layer := f32(if lava { model.lava_layer() } else { model.water_layer() })
	tint := if lava { u32(0xffffff) } else { model.tint_color(.water, biome) }
	tr := f32((tint >> 16) & 255)
	tg := f32((tint >> 8) & 255)
	tb := f32(tint & 255)
	top := if fluid_same(metas, ctx.ids[cidx + 1], lava) {
		f32(1)
	} else {
		fluid_height(meta.fluid_depth)
	}
	x0 := f32(x)
	x1 := x0 + 1
	z0 := f32(z)
	z1 := z0 + 1
	for d in 0 .. 6 {
		ni := cidx + dir_steps[d]
		if ctx.opaque[ni] { continue }
		nid := ctx.ids[ni]
		mut bottom := f32(0)
		if fluid_same(metas, nid, lava) {
			if d < 2 { continue }
			nh := if fluid_same(metas, ctx.ids[ni + 1], lava) {
				f32(1)
			} else {
				fluid_height(metas[int(nid)].fluid_depth)
			}
			if nh >= top { continue }
			bottom = nh
		}
		yb := f32(y) + bottom
		yt := f32(y) + top
		y0 := f32(y)
		points := match d {
			0 { [[x0, y0, z1]!, [x0, y0, z0]!, [x1, y0, z0]!, [x1, y0, z1]!]! }
			1 { [[x0, yt, z0]!, [x0, yt, z1]!, [x1, yt, z1]!, [x1, yt, z0]!]! }
			2 { [[x1, yt, z0]!, [x1, yb, z0]!, [x0, yb, z0]!, [x0, yt, z0]!]! }
			3 { [[x0, yt, z1]!, [x0, yb, z1]!, [x1, yb, z1]!, [x1, yt, z1]!]! }
			4 { [[x0, yt, z0]!, [x0, yb, z0]!, [x0, yb, z1]!, [x0, yt, z1]!]! }
			else { [[x1, yt, z1]!, [x1, yb, z1]!, [x1, yb, z0]!, [x1, yt, z0]!]! }
		}
		vt := if d >= 2 { 1 - top } else { f32(0) }
		vb := if d >= 2 { 1 - bottom } else { f32(1) }
		uvs := [[f32(0), vt]!, [f32(0), vb]!, [f32(1), vb]!, [f32(1), vt]!]!
		shade := if lava { f32(1) } else { dir_shade[d] }
		rb := u8(tr * shade + f32(0.5))
		gb := u8(tg * shade + f32(0.5))
		bb := u8(tb * shade + f32(0.5))
		ab := if lava { u8(255) } else { u8(200) }
		sk_b := if lava { u8(255) } else { light_byte(f32(ctx.sky[ni])) }
		bk_b := if lava { u8(255) } else { light_byte(f32(ctx.light[ni])) }
		for k in 0 .. 4 {
			v := Vertex{
				x:     points[k][0]
				y:     points[k][1]
				z:     points[k][2]
				u:     uvs[k][0]
				v:     uvs[k][1]
				layer: layer
				r:     rb
				g:     gb
				b:     bb
				a:     ab
				sky:   sk_b
				blk:   bk_b
			}
			if lava { out.opaque << v } else { out.translucent << v }
		}
	}
}
