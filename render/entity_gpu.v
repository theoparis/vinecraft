module render

import math
import sokol.gfx
import vinecraft.assets

const entity_vs = '#version 330 core\nlayout(location=0) in vec3 a_pos; layout(location=1) in vec2 a_uv; layout(location=2) in vec4 a_color; uniform mat4 u_vp; out vec2 v_uv; out vec4 v_color; out float v_dist; void main(){gl_Position=u_vp*vec4(a_pos,1); v_uv=a_uv; v_color=a_color; v_dist=length(a_pos);}'
const entity_fs = '#version 330 core\nin vec2 v_uv; in vec4 v_color; in float v_dist; uniform sampler2D tex; uniform vec4 u_fog; uniform vec4 u_params; out vec4 frag; void main(){vec4 texel=texture(tex,v_uv); if(texel.a<0.1) discard; float f=clamp((v_dist-u_params.x)/max(u_params.y-u_params.x,0.001),0,1); frag=vec4(mix(texel.rgb*v_color.rgb,u_fog.rgb,f),1.0);}'

const mc_scale = f32(0.9375 / 16.0)

pub struct EntityRenderData {
pub:
	kind              string
	pos               Vec3d
	body_yaw          f32
	head_yaw          f32
	pitch             f32
	limb_swing        f32
	limb_swing_amount f32
	swing_time        f32
	age               f32
	sneaking          bool
	sky_light         f32 = 1.0
	block_light       f32
}

pub struct EntityVertex {
pub mut:
	x f32
	y f32
	z f32
	u f32
	v f32
	r u8
	g u8
	b u8
	a u8
}

pub struct EntityTex {
pub mut:
	img gfx.Image
	w   int
	h   int
}

struct EntityBatch {
	img   gfx.Image
	start int
	count int
}

struct EntityDrawOrder {
	idx    int
	tex    EntityTex
	tex_id u32
}

pub struct EntityGpu {
mut:
	shader         gfx.Shader
	pipeline       gfx.Pipeline
	sampler        gfx.Sampler
	buf            gfx.Buffer
	buf_cap        int
	packs          &assets.PackStack = unsafe { nil }
	textures       map[string]EntityTex
	fallback_steve EntityTex
	white_tex      EntityTex
	vertices       []EntityVertex
	batches        []EntityBatch
	order          []EntityDrawOrder
}

pub fn (c Camera) project_screen(world_pos Vec3d, ui_w f32, ui_h f32) (f32, f32, bool) {
	rx := f32(world_pos.x - c.pos.x)
	ry := f32(world_pos.y - c.pos.y)
	rz := f32(world_pos.z - c.pos.z)
	m := c.view_proj()
	cx := m[0] * rx + m[4] * ry + m[8] * rz + m[12]
	cy := m[1] * rx + m[5] * ry + m[9] * rz + m[13]
	cz := m[2] * rx + m[6] * ry + m[10] * rz + m[14]
	cw := m[3] * rx + m[7] * ry + m[11] * rz + m[15]
	if cw <= 0.05 {
		return 0, 0, false
	}
	ndc_z := cz / cw
	if ndc_z < -1.0 || ndc_z > 1.0 {
		return 0, 0, false
	}
	sx := (cx / cw * 0.5 + 0.5) * ui_w
	sy := (0.5 - cy / cw * 0.5) * ui_h
	return sx, sy, true
}

fn put_px(mut rgba []u8, w int, x int, y int, r u8, g u8, b u8, a u8) {
	if x < 0 || x >= w || y < 0 || y * w + x >= rgba.len / 4 {
		return
	}
	i := (y * w + x) * 4
	rgba[i] = r
	rgba[i + 1] = g
	rgba[i + 2] = b
	rgba[i + 3] = a
}

fn fill_rect(mut rgba []u8, stride int, x0 int, y0 int, w int, h int, r u8, g u8, b u8, a u8) {
	for y in y0 .. y0 + h {
		for x in x0 .. x0 + w {
			put_px(mut rgba, stride, x, y, r, g, b, a)
		}
	}
}

fn build_fallback_steve_rgba() []u8 {
	mut px := []u8{len: 64 * 64 * 4}

	// Head (0, 0) 8x8x8: hair, skin face, eyes, nose, beard
	// Top [8,0,8,8]
	fill_rect(mut px, 64, 8, 0, 8, 8, 56, 36, 20, 255)
	fill_rect(mut px, 64, 9, 1, 6, 5, 64, 42, 24, 255)
	// Bottom [16,0,8,8]
	fill_rect(mut px, 64, 16, 0, 8, 8, 178, 132, 98, 255)
	// Right [0,8,8,8] & Left [16,8,8,8] & Back [24,8,8,8]
	fill_rect(mut px, 64, 0, 8, 8, 8, 196, 148, 112, 255)
	fill_rect(mut px, 64, 0, 8, 8, 3, 56, 36, 20, 255)
	fill_rect(mut px, 64, 0, 11, 4, 2, 56, 36, 20, 255)
	fill_rect(mut px, 64, 16, 8, 8, 8, 196, 148, 112, 255)
	fill_rect(mut px, 64, 16, 8, 8, 3, 56, 36, 20, 255)
	fill_rect(mut px, 64, 20, 11, 4, 2, 56, 36, 20, 255)
	fill_rect(mut px, 64, 24, 8, 8, 8, 56, 36, 20, 255)
	// Front [8,8,8,8]
	fill_rect(mut px, 64, 8, 8, 8, 8, 198, 150, 114, 255)
	fill_rect(mut px, 64, 8, 8, 8, 2, 56, 36, 20, 255)
	put_px(mut px, 64, 8, 10, 56, 36, 20, 255)
	put_px(mut px, 64, 15, 10, 56, 36, 20, 255)
	// Eyes
	put_px(mut px, 64, 9, 12, 242, 242, 242, 255)
	put_px(mut px, 64, 10, 12, 68, 82, 168, 255)
	put_px(mut px, 64, 13, 12, 68, 82, 168, 255)
	put_px(mut px, 64, 14, 12, 242, 242, 242, 255)
	// Nose
	put_px(mut px, 64, 11, 13, 168, 116, 84, 255)
	put_px(mut px, 64, 12, 13, 168, 116, 84, 255)
	// Beard / Mouth
	fill_rect(mut px, 64, 10, 14, 4, 1, 112, 68, 44, 255)
	fill_rect(mut px, 64, 11, 15, 2, 1, 132, 84, 56, 255)

	// Torso (16, 16) 8x12x4 -> cyan shirt with subtle collar & shading
	fill_rect(mut px, 64, 20, 16, 8, 4, 0, 164, 168, 255)
	fill_rect(mut px, 64, 28, 16, 8, 4, 0, 142, 146, 255)
	fill_rect(mut px, 64, 16, 20, 24, 12, 0, 174, 178, 255)
	fill_rect(mut px, 64, 20, 30, 8, 2, 0, 152, 156, 255)
	// Collar neck skin on front top
	fill_rect(mut px, 64, 22, 20, 4, 1, 194, 146, 110, 255)
	fill_rect(mut px, 64, 23, 21, 2, 1, 184, 136, 102, 255)

	// Right Arm (40, 16) 4x12x4 & Left Arm (32, 48) 4x12x4
	for base in [[40, 16]!, [32, 48]!]! {
		bx := base[0]
		by := base[1]
		fill_rect(mut px, 64, bx + 4, by, 4, 4, 0, 174, 178, 255)
		fill_rect(mut px, 64, bx + 8, by, 4, 4, 182, 136, 102, 255)
		fill_rect(mut px, 64, bx, by + 4, 16, 4, 0, 174, 178, 255)
		fill_rect(mut px, 64, bx, by + 8, 16, 8, 196, 148, 112, 255)
		fill_rect(mut px, 64, bx, by + 15, 16, 1, 178, 132, 98, 255)
	}

	// Right Leg (0, 16) 4x12x4 & Left Leg (16, 48) 4x12x4 -> blue pants + shoes
	for base in [[0, 16]!, [16, 48]!]! {
		bx := base[0]
		by := base[1]
		fill_rect(mut px, 64, bx + 4, by, 4, 4, 48, 62, 148, 255)
		fill_rect(mut px, 64, bx + 8, by, 4, 4, 72, 72, 76, 255)
		fill_rect(mut px, 64, bx, by + 4, 16, 10, 48, 62, 148, 255)
		fill_rect(mut px, 64, bx, by + 14, 16, 2, 86, 86, 92, 255)
	}
	return px
}

fn make_rgba_image(w int, h int, rgba []u8) EntityTex {
	mut desc := gfx.ImageDesc{ width: w, height: h, pixel_format: .rgba8 }
	desc.data.subimage[0][0] = gfx.Range{ ptr: rgba.data, size: u32(rgba.len) }
	return EntityTex{ img: gfx.make_image(&desc), w: w, h: h }
}

pub fn new_entity_gpu(packs &assets.PackStack) EntityGpu {
	mut sd := gfx.ShaderDesc{}
	set_stage_source(mut sd.vs, entity_vs, entity_vs_msl)
	set_stage_source(mut sd.fs, entity_fs, entity_fs_msl)
	sd.vs.uniform_blocks[0].size = 64
	sd.vs.uniform_blocks[0].uniforms[0] = gfx.ShaderUniformDesc{ name: c'u_vp', type: .mat4 }
	sd.fs.uniform_blocks[0].size = 32
	sd.fs.uniform_blocks[0].uniforms[0] = gfx.ShaderUniformDesc{ name: c'u_fog', type: .float4 }
	sd.fs.uniform_blocks[0].uniforms[1] = gfx.ShaderUniformDesc{ name: c'u_params', type: .float4 }
	sd.fs.images[0].used = true
	sd.fs.images[0].image_type = ._2d
	sd.fs.samplers[0].used = true
	sd.fs.image_sampler_pairs[0].used = true
	sd.fs.image_sampler_pairs[0].glsl_name = c'tex'
	shader := gfx.make_shader(&sd)

	mut pd := gfx.PipelineDesc{
		shader:    shader
		cull_mode: .none
		depth:     gfx.DepthState{ write_enabled: true, compare: .less_equal }
	}
	pd.layout.buffers[0].stride = int(sizeof(EntityVertex))
	pd.layout.attrs[0].format = .float3
	pd.layout.attrs[1].format = .float2
	pd.layout.attrs[2].format = .ubyte4n
	init_cap := 4096
	buf := gfx.make_buffer(&gfx.BufferDesc{ size: u32(init_cap * int(sizeof(EntityVertex))), usage: .stream })

	steve_px := build_fallback_steve_rgba()
	white_px := [u8(255), 255, 255, 255]!

	return EntityGpu{
		shader:         shader
		pipeline:       gfx.make_pipeline(&pd)
		sampler:        gfx.make_sampler(&gfx.SamplerDesc{ min_filter: .nearest, mag_filter: .nearest })
		buf:            buf
		buf_cap:        init_cap
		packs:          packs
		fallback_steve: make_rgba_image(64, 64, steve_px)
		white_tex:      make_rgba_image(1, 1, white_px[..])
		vertices:       []EntityVertex{cap: init_cap}
	}
}

fn entity_texture_candidates(kind string) []string {
	base := 'assets/minecraft/textures/entity/'
	return match kind {
		'player' {
			['${base}player/wide/steve.png']
		}
		'zombie', 'husk', 'drowned' {
			['${base}zombie/${kind}.png', '${base}zombie/zombie.png']
		}
		'skeleton', 'stray', 'wither_skeleton' {
			['${base}skeleton/${kind}.png', '${base}skeleton/skeleton.png']
		}
		'creeper' {
			['${base}creeper/creeper.png']
		}
		'pig' {
			['${base}pig/pig_temperate.png', '${base}pig/pig.png']
		}
		'cow', 'mooshroom' {
			['${base}cow/cow_temperate.png', '${base}cow/cow.png']
		}
		'sheep' {
			['${base}sheep/sheep.png']
		}
		'chicken' {
			['${base}chicken/chicken_temperate.png', '${base}chicken/chicken.png']
		}
		'villager', 'wandering_trader' {
			['${base}villager/villager.png']
		}
		'spider', 'cave_spider' {
			['${base}spider/spider.png']
		}
		'enderman' {
			['${base}enderman/enderman.png']
		}
		'wolf' {
			['${base}wolf/wolf.png']
		}
		'horse', 'donkey' {
			['${base}horse/horse_brown.png']
		}
		else {
			[]string{}
		}
	}
}

fn (mut gpu EntityGpu) resolve_texture(kind string) EntityTex {
	if kind in gpu.textures {
		return gpu.textures[kind]
	}
	mut tex := EntityTex{}
	if gpu.packs != unsafe { nil } {
		for path in entity_texture_candidates(kind) {
			data := gpu.packs.read(path) or { continue }
			img := assets.decode_png(data) or { continue }
			tex = make_rgba_image(img.w, img.h, img.rgba)
			break
		}
	}
	if tex.img.id == 0 {
		tex = if kind == 'player' { gpu.fallback_steve } else { gpu.white_tex }
	}
	gpu.textures[kind] = tex
	return tex
}

fn kind_fallback_tint(kind string) [3]f32 {
	return match kind {
		'zombie', 'husk', 'drowned' { [f32(0.45), 0.72, 0.42]! }
		'skeleton', 'stray' { [f32(0.86), 0.86, 0.84]! }
		'wither_skeleton' { [f32(0.24), 0.24, 0.26]! }
		'creeper' { [f32(0.32), 0.75, 0.30]! }
		'pig' { [f32(0.95), 0.68, 0.72]! }
		'cow' { [f32(0.42), 0.30, 0.22]! }
		'mooshroom' { [f32(0.76), 0.22, 0.20]! }
		'sheep' { [f32(0.92), 0.90, 0.86]! }
		'chicken' { [f32(0.95), 0.94, 0.90]! }
		'villager', 'wandering_trader' { [f32(0.62), 0.44, 0.30]! }
		'spider', 'cave_spider' { [f32(0.26), 0.22, 0.24]! }
		'enderman' { [f32(0.14), 0.12, 0.16]! }
		'wolf' { [f32(0.72), 0.70, 0.68]! }
		'horse', 'donkey' { [f32(0.58), 0.38, 0.22]! }
		'item' { [f32(0.95), 0.82, 0.42]! }
		else {
			mut h := u32(2166136261)
			for b in kind.bytes() {
				h = (h ^ b) * 16777619
			}
			r := f32(0.45 + f32((h >> 0) & 0xff) / 510.0)
			g := f32(0.45 + f32((h >> 8) & 0xff) / 510.0)
			b := f32(0.45 + f32((h >> 16) & 0xff) / 510.0)
			[r, g, b]!
		}
	}
}

@[inline]
fn rot_x(v Vec3, a f32) Vec3 {
	if a == 0 { return v }
	c := f32(math.cos(a))
	s := f32(math.sin(a))
	return Vec3{v.x, v.y * c - v.z * s, v.y * s + v.z * c}
}

@[inline]
fn rot_y(v Vec3, a f32) Vec3 {
	if a == 0 { return v }
	c := f32(math.cos(a))
	s := f32(math.sin(a))
	return Vec3{v.x * c - v.z * s, v.y, v.x * s + v.z * c}
}

@[inline]
fn rot_z(v Vec3, a f32) Vec3 {
	if a == 0 { return v }
	c := f32(math.cos(a))
	s := f32(math.sin(a))
	return Vec3{v.x * c - v.y * s, v.x * s + v.y * c, v.z}
}

@[inline]
fn clamp_u8(v f32) u8 {
	if v <= 0 { return 0 }
	if v >= 255 { return 255 }
	return u8(v)
}

fn entity_light_rgb(e EntityRenderData, sky SkyState) [3]f32 {
	l_sky := e.sky_light * sky.sky_light
	lr := math.max(l_sky, f32(1.0) * e.block_light)
	lg := math.max(l_sky, f32(0.87) * e.block_light)
	lb := math.max(l_sky, f32(0.70) * e.block_light)
	br := f32(0.035) + f32(0.965) * (lr * lr * (0.35 + 0.65 * lr))
	bg := f32(0.035) + f32(0.965) * (lg * lg * (0.35 + 0.65 * lg))
	bb := f32(0.035) + f32(0.965) * (lb * lb * (0.35 + 0.65 * lb))
	return [br, bg, bb]!
}

struct BoxDesc {
	origin   Vec3
	body_yaw f32
	scale    f32
	pivot    Vec3
	rx       f32
	ry       f32
	rz       f32
	x0       f32
	y0       f32
	z0       f32
	w        f32
	h        f32
	d        f32
	inflate  f32
	tu       int
	tv       int
	uw       int
	uh       int
	ud       int
	tex_w    int
	tex_h    int
	mirror   bool
	tint     [3]f32 = [f32(1), 1, 1]!
	light    [3]f32 = [f32(1), 1, 1]!
}

fn (mut gpu EntityGpu) emit_mc_box(b BoxDesc) {
	px0 := (b.x0 - b.inflate) * b.scale
	py0 := (b.y0 - b.inflate) * b.scale
	pz0 := (b.z0 - b.inflate) * b.scale
	px1 := (b.x0 + b.w + b.inflate) * b.scale
	py1 := (b.y0 + b.h + b.inflate) * b.scale
	pz1 := (b.z0 + b.d + b.inflate) * b.scale
	piv := Vec3{b.pivot.x * b.scale, b.pivot.y * b.scale, b.pivot.z * b.scale}

	xform := fn [b, piv] (lx f32, ly f32, lz f32) Vec3 {
		mut p := Vec3{lx, ly, lz}
		p = rot_z(p, b.rz)
		p = rot_x(p, b.rx)
		p = rot_y(p, b.ry)
		p = Vec3{p.x + piv.x, p.y + piv.y, p.z + piv.z}
		p = rot_y(p, b.body_yaw)
		return Vec3{b.origin.x + p.x, b.origin.y + p.y, b.origin.z + p.z}
	}

	xform_n := fn [b] (nx f32, ny f32, nz f32) Vec3 {
		mut n := Vec3{nx, ny, nz}
		n = rot_z(n, b.rz)
		n = rot_x(n, b.rx)
		n = rot_y(n, b.ry)
		return rot_y(n, b.body_yaw)
	}

	tw := f32(if b.tex_w > 0 { b.tex_w } else { 64 })
	th := f32(if b.tex_h > 0 { b.tex_h } else { 64 })
	fu := f32(b.tu)
	fv := f32(b.tv)
	fw := f32(b.uw)
	fh := f32(b.uh)
	fd := f32(b.ud)

	// 8 corners in part local space
	c000 := xform(px0, py0, pz0)
	c100 := xform(px1, py0, pz0)
	c110 := xform(px1, py1, pz0)
	c010 := xform(px0, py1, pz0)
	c001 := xform(px0, py0, pz1)
	c101 := xform(px1, py0, pz1)
	c111 := xform(px1, py1, pz1)
	c011 := xform(px0, py1, pz1)

	emit_quad := fn [mut gpu, b, xform_n, tw, th] (p0 Vec3, p1 Vec3, p2 Vec3, p3 Vec3, n Vec3, u0 f32, v0 f32, u1 f32, v1 f32) {
		rn := xform_n(n.x, n.y, n.z)
		wy := if rn.y >= 0 { f32(1.0) } else { f32(0.5) }
		shade := rn.x * rn.x * 0.68 + rn.y * rn.y * wy + rn.z * rn.z * 0.82
		cr := clamp_u8(b.tint[0] * b.light[0] * shade * 255.0)
		cg := clamp_u8(b.tint[1] * b.light[1] * shade * 255.0)
		cb := clamp_u8(b.tint[2] * b.light[2] * shade * 255.0)
		su0 := if b.mirror { u1 / tw } else { u0 / tw }
		su1 := if b.mirror { u0 / tw } else { u1 / tw }
		sv0 := v0 / th
		sv1 := v1 / th
		va := EntityVertex{p0.x, p0.y, p0.z, su0, sv0, cr, cg, cb, 255}
		vb := EntityVertex{p1.x, p1.y, p1.z, su0, sv1, cr, cg, cb, 255}
		vc := EntityVertex{p2.x, p2.y, p2.z, su1, sv1, cr, cg, cb, 255}
		vd := EntityVertex{p3.x, p3.y, p3.z, su1, sv0, cr, cg, cb, 255}
		gpu.vertices << va
		gpu.vertices << vb
		gpu.vertices << vc
		gpu.vertices << va
		gpu.vertices << vc
		gpu.vertices << vd
	}

	// Top (+Y): (-X,+Y,-Z), (-X,+Y,+Z), (+X,+Y,+Z), (+X,+Y,-Z)
	emit_quad(c010, c011, c111, c110, Vec3{0, 1, 0}, fu + fd, fv, fu + fd + fw, fv + fd)
	// Bottom (-Y): (-X,-Y,+Z), (-X,-Y,-Z), (+X,-Y,-Z), (+X,-Y,+Z)
	emit_quad(c001, c000, c100, c101, Vec3{0, -1, 0}, fu + fd + fw, fv, fu + fd + fw + fw, fv + fd)
	// Front (+Z): (-X,+Y,+Z), (-X,-Y,+Z), (+X,-Y,+Z), (+X,+Y,+Z)
	emit_quad(c011, c001, c101, c111, Vec3{0, 0, 1}, fu + fd, fv + fd, fu + fd + fw, fv + fd + fh)
	// Back (-Z): (+X,+Y,-Z), (+X,-Y,-Z), (-X,-Y,-Z), (-X,+Y,-Z)
	emit_quad(c110, c100, c000, c010, Vec3{0, 0, -1}, fu + fd + fw + fd, fv + fd, fu + fd + fw + fd + fw, fv + fd + fh)
	if b.mirror {
		// Mirrored swaps Right (-X) and Left (+X) UV rectangles
		emit_quad(c010, c000, c001, c011, Vec3{-1, 0, 0}, fu + fd + fw, fv + fd, fu + fd + fw + fd, fv + fd + fh)
		emit_quad(c111, c101, c100, c110, Vec3{1, 0, 0}, fu, fv + fd, fu + fd, fv + fd + fh)
	} else {
		// Right (-X): (-X,+Y,-Z), (-X,-Y,-Z), (-X,-Y,+Z), (-X,+Y,+Z)
		emit_quad(c010, c000, c001, c011, Vec3{-1, 0, 0}, fu, fv + fd, fu + fd, fv + fd + fh)
		// Left (+X): (+X,+Y,+Z), (+X,-Y,+Z), (+X,-Y,-Z), (+X,+Y,-Z)
		emit_quad(c111, c101, c100, c110, Vec3{1, 0, 0}, fu + fd + fw, fv + fd, fu + fd + fw + fd, fv + fd + fh)
	}
}

fn (mut gpu EntityGpu) emit_player(e EntityRenderData, origin Vec3, tex EntityTex, tint [3]f32, light [3]f32) {
	rel_yaw := e.head_yaw - e.body_yaw
	walk := f32(math.cos(e.limb_swing * 0.6662)) * 1.4 * e.limb_swing_amount
	idle_rx := f32(math.sin(e.age * 0.067)) * 0.05
	idle_rz := f32(math.cos(e.age * 0.09)) * 0.05 + 0.05

	sneak_dy := if e.sneaking { f32(-2.0) } else { f32(0.0) }
	torso_rx := if e.sneaking { f32(0.5) } else { f32(0.0) }
	leg_z := if e.sneaking { f32(-4.0) } else { f32(0.0) }
	sneak_arm_rx := if e.sneaking { f32(-0.4) } else { f32(0.0) }

	mut r_arm_rx := -walk * 0.7 + idle_rx + sneak_arm_rx
	mut r_arm_ry := f32(0.0)
	if e.swing_time > 0 {
		s := f32(math.sin(e.swing_time * math.pi))
		r_arm_rx -= s * 1.7
		r_arm_ry += s * 0.45
	}
	l_arm_rx := walk * 0.7 - idle_rx + sneak_arm_rx

	// Head + Hat overlay
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 24 + sneak_dy, 0}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -4
		y0:       0
		z0:       -4
		w:        8
		h:        8
		d:        8
		tu:       0
		tv:       0
		uw:       8
		uh:       8
		ud:       8
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 24 + sneak_dy, 0}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -4
		y0:       0
		z0:       -4
		w:        8
		h:        8
		d:        8
		inflate:  0.5
		tu:       32
		tv:       0
		uw:       8
		uh:       8
		ud:       8
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})

	// Torso + Jacket overlay
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 24 + sneak_dy, 0}
		rx:       torso_rx
		x0:       -4
		y0:       -12
		z0:       -2
		w:        8
		h:        12
		d:        4
		tu:       16
		tv:       16
		uw:       8
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 24 + sneak_dy, 0}
		rx:       torso_rx
		x0:       -4
		y0:       -12
		z0:       -2
		w:        8
		h:        12
		d:        4
		inflate:  0.25
		tu:       16
		tv:       32
		uw:       8
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})

	// Right Arm + Sleeve
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{-6, 22 + sneak_dy, 0}
		rx:       r_arm_rx
		ry:       r_arm_ry
		rz:       -idle_rz
		x0:       -2
		y0:       -10
		z0:       -2
		w:        4
		h:        12
		d:        4
		tu:       40
		tv:       16
		uw:       4
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{-6, 22 + sneak_dy, 0}
		rx:       r_arm_rx
		ry:       r_arm_ry
		rz:       -idle_rz
		x0:       -2
		y0:       -10
		z0:       -2
		w:        4
		h:        12
		d:        4
		inflate:  0.25
		tu:       40
		tv:       32
		uw:       4
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})

	// Left Arm + Sleeve
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{6, 22 + sneak_dy, 0}
		rx:       l_arm_rx
		rz:       idle_rz
		x0:       -2
		y0:       -10
		z0:       -2
		w:        4
		h:        12
		d:        4
		tu:       32
		tv:       48
		uw:       4
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{6, 22 + sneak_dy, 0}
		rx:       l_arm_rx
		rz:       idle_rz
		x0:       -2
		y0:       -10
		z0:       -2
		w:        4
		h:        12
		d:        4
		inflate:  0.25
		tu:       48
		tv:       48
		uw:       4
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})

	// Right Leg + Pants
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{-2, 12, leg_z}
		rx:       walk
		x0:       -2
		y0:       -12
		z0:       -2
		w:        4
		h:        12
		d:        4
		tu:       0
		tv:       16
		uw:       4
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{-2, 12, leg_z}
		rx:       walk
		x0:       -2
		y0:       -12
		z0:       -2
		w:        4
		h:        12
		d:        4
		inflate:  0.25
		tu:       0
		tv:       32
		uw:       4
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})

	// Left Leg + Pants
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{2, 12, leg_z}
		rx:       -walk
		x0:       -2
		y0:       -12
		z0:       -2
		w:        4
		h:        12
		d:        4
		tu:       16
		tv:       48
		uw:       4
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{2, 12, leg_z}
		rx:       -walk
		x0:       -2
		y0:       -12
		z0:       -2
		w:        4
		h:        12
		d:        4
		inflate:  0.25
		tu:       0
		tv:       48
		uw:       4
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
}

fn (mut gpu EntityGpu) emit_biped(e EntityRenderData, origin Vec3, tex EntityTex, tint [3]f32, light [3]f32, thin bool, zombie_arms bool, scale_mult f32) {
	sc := mc_scale * scale_mult
	rel_yaw := e.head_yaw - e.body_yaw
	walk := f32(math.cos(e.limb_swing * 0.6662)) * 1.4 * e.limb_swing_amount
	idle_rx := f32(math.sin(e.age * 0.067)) * 0.05
	idle_rz := f32(math.cos(e.age * 0.09)) * 0.05 + 0.05
	arm_base := if zombie_arms { f32(-math.pi * 0.5) } else { f32(0) }
	r_arm_rx := arm_base - (if zombie_arms { walk * 0.15 } else { walk * 0.7 }) + idle_rx
	l_arm_rx := arm_base + (if zombie_arms { walk * 0.15 } else { walk * 0.7 }) - idle_rx
	limb_w := if thin { f32(2) } else { f32(4) }
	limb_uw := if thin { 2 } else { 4 }
	limb_half := limb_w * 0.5
	arm_x := if thin { f32(5) } else { f32(6) }
	has_64 := tex.h >= 64

	// Head
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    sc
		pivot:    Vec3{0, 24, 0}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -4
		y0:       0
		z0:       -4
		w:        8
		h:        8
		d:        8
		tu:       0
		tv:       0
		uw:       8
		uh:       8
		ud:       8
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	// Torso
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    sc
		pivot:    Vec3{0, 24, 0}
		x0:       -4
		y0:       -12
		z0:       -2
		w:        8
		h:        12
		d:        4
		tu:       16
		tv:       16
		uw:       8
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	// Right Arm
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    sc
		pivot:    Vec3{-arm_x, 22, 0}
		rx:       r_arm_rx
		rz:       -idle_rz
		x0:       -limb_half
		y0:       -10
		z0:       -limb_half
		w:        limb_w
		h:        12
		d:        limb_w
		tu:       40
		tv:       16
		uw:       limb_uw
		uh:       12
		ud:       limb_uw
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	// Left Arm
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    sc
		pivot:    Vec3{arm_x, 22, 0}
		rx:       l_arm_rx
		rz:       idle_rz
		x0:       -limb_half
		y0:       -10
		z0:       -limb_half
		w:        limb_w
		h:        12
		d:        limb_w
		tu:       if has_64 { 32 } else { 40 }
		tv:       if has_64 { 48 } else { 16 }
		uw:       limb_uw
		uh:       12
		ud:       limb_uw
		tex_w:    tex.w
		tex_h:    tex.h
		mirror:   !has_64
		tint:     tint
		light:    light
	})
	// Right Leg
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    sc
		pivot:    Vec3{-2, 12, 0}
		rx:       walk
		x0:       -limb_half
		y0:       -12
		z0:       -limb_half
		w:        limb_w
		h:        12
		d:        limb_w
		tu:       0
		tv:       16
		uw:       limb_uw
		uh:       12
		ud:       limb_uw
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	// Left Leg
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    sc
		pivot:    Vec3{2, 12, 0}
		rx:       -walk
		x0:       -limb_half
		y0:       -12
		z0:       -limb_half
		w:        limb_w
		h:        12
		d:        limb_w
		tu:       if has_64 { 16 } else { 0 }
		tv:       if has_64 { 48 } else { 16 }
		uw:       limb_uw
		uh:       12
		ud:       limb_uw
		tex_w:    tex.w
		tex_h:    tex.h
		mirror:   !has_64
		tint:     tint
		light:    light
	})
}

fn (mut gpu EntityGpu) emit_villager(e EntityRenderData, origin Vec3, tex EntityTex, tint [3]f32, light [3]f32) {
	rel_yaw := e.head_yaw - e.body_yaw
	walk := f32(math.cos(e.limb_swing * 0.6662)) * 1.4 * e.limb_swing_amount

	// Head + Nose
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 24, 0}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -4
		y0:       0
		z0:       -4
		w:        8
		h:        10
		d:        8
		tu:       0
		tv:       0
		uw:       8
		uh:       10
		ud:       8
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 24, 0}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -1
		y0:       -1
		z0:       4
		w:        2
		h:        4
		d:        2
		tu:       24
		tv:       0
		uw:       2
		uh:       4
		ud:       2
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	// Body & Robe
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 24, 0}
		x0:       -4
		y0:       -12
		z0:       -3
		w:        8
		h:        12
		d:        6
		tu:       16
		tv:       20
		uw:       8
		uh:       12
		ud:       6
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 24, 0}
		x0:       -4
		y0:       -18
		z0:       -3
		w:        8
		h:        18
		d:        6
		inflate:  0.5
		tu:       0
		tv:       38
		uw:       8
		uh:       18
		ud:       6
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	// Crossed arms
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 21, 1}
		rx:       -0.75
		x0:       -8
		y0:       -6
		z0:       -2
		w:        4
		h:        8
		d:        4
		tu:       44
		tv:       22
		uw:       4
		uh:       8
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 21, 1}
		rx:       -0.75
		x0:       4
		y0:       -6
		z0:       -2
		w:        4
		h:        8
		d:        4
		tu:       44
		tv:       22
		uw:       4
		uh:       8
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		mirror:   true
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 21, 1}
		rx:       -0.75
		x0:       -4
		y0:       -6
		z0:       -2
		w:        8
		h:        4
		d:        4
		tu:       40
		tv:       38
		uw:       8
		uh:       4
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	// Legs
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{-2, 12, 0}
		rx:       walk * 0.5
		x0:       -2
		y0:       -12
		z0:       -2
		w:        4
		h:        12
		d:        4
		tu:       0
		tv:       22
		uw:       4
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{2, 12, 0}
		rx:       -walk * 0.5
		x0:       -2
		y0:       -12
		z0:       -2
		w:        4
		h:        12
		d:        4
		tu:       0
		tv:       22
		uw:       4
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		mirror:   true
		tint:     tint
		light:    light
	})
}

fn (mut gpu EntityGpu) emit_enderman(e EntityRenderData, origin Vec3, tex EntityTex, tint [3]f32, light [3]f32) {
	rel_yaw := e.head_yaw - e.body_yaw
	walk := f32(math.cos(e.limb_swing * 0.6662)) * 0.7 * e.limb_swing_amount
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 42, 0}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -4
		y0:       0
		z0:       -4
		w:        8
		h:        8
		d:        8
		tu:       0
		tv:       0
		uw:       8
		uh:       8
		ud:       8
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 42, 0}
		x0:       -4
		y0:       -12
		z0:       -2
		w:        8
		h:        12
		d:        4
		tu:       32
		tv:       16
		uw:       8
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{-5, 40, 0}
		rx:       -walk * 0.5
		x0:       -1
		y0:       -28
		z0:       -1
		w:        2
		h:        30
		d:        2
		tu:       56
		tv:       0
		uw:       2
		uh:       30
		ud:       2
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{5, 40, 0}
		rx:       walk * 0.5
		x0:       -1
		y0:       -28
		z0:       -1
		w:        2
		h:        30
		d:        2
		tu:       56
		tv:       0
		uw:       2
		uh:       30
		ud:       2
		tex_w:    tex.w
		tex_h:    tex.h
		mirror:   true
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{-2, 30, 0}
		rx:       walk
		x0:       -1
		y0:       -30
		z0:       -1
		w:        2
		h:        30
		d:        2
		tu:       56
		tv:       0
		uw:       2
		uh:       30
		ud:       2
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{2, 30, 0}
		rx:       -walk
		x0:       -1
		y0:       -30
		z0:       -1
		w:        2
		h:        30
		d:        2
		tu:       56
		tv:       0
		uw:       2
		uh:       30
		ud:       2
		tex_w:    tex.w
		tex_h:    tex.h
		mirror:   true
		tint:     tint
		light:    light
	})
}

fn (mut gpu EntityGpu) emit_creeper(e EntityRenderData, origin Vec3, tex EntityTex, tint [3]f32, light [3]f32) {
	rel_yaw := e.head_yaw - e.body_yaw
	walk := f32(math.cos(e.limb_swing * 0.6662)) * 1.4 * e.limb_swing_amount
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 18, 0}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -4
		y0:       0
		z0:       -4
		w:        8
		h:        8
		d:        8
		tu:       0
		tv:       0
		uw:       8
		uh:       8
		ud:       8
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 18, 0}
		x0:       -4
		y0:       -12
		z0:       -2
		w:        8
		h:        12
		d:        4
		tu:       16
		tv:       16
		uw:       8
		uh:       12
		ud:       4
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	for leg in [
		[-2, 4, 1]!,
		[2, 4, -1]!,
		[-2, -4, -1]!,
		[2, -4, 1]!,
	]! {
		gpu.emit_mc_box(BoxDesc{
			origin:   origin
			body_yaw: e.body_yaw
			scale:    mc_scale
			pivot:    Vec3{f32(leg[0]), 6, f32(leg[1])}
			rx:       walk * f32(leg[2])
			x0:       -2
			y0:       -6
			z0:       -2
			w:        4
			h:        6
			d:        4
			tu:       0
			tv:       16
			uw:       4
			uh:       6
			ud:       4
			tex_w:    tex.w
			tex_h:    tex.h
			tint:     tint
			light:    light
		})
	}
}

fn (mut gpu EntityGpu) emit_quadruped(e EntityRenderData, origin Vec3, tex EntityTex, tint [3]f32, light [3]f32) {
	rel_yaw := e.head_yaw - e.body_yaw
	walk := f32(math.cos(e.limb_swing * 0.6662)) * 1.4 * e.limb_swing_amount
	half_pi := f32(math.pi * 0.5)

	match e.kind {
		'cow', 'mooshroom' {
			// Head + horns
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 20, 8}
				rx:       e.pitch
				ry:       rel_yaw
				x0:       -4
				y0:       -4
				z0:       -2
				w:        8
				h:        8
				d:        6
				tu:       0
				tv:       0
				uw:       8
				uh:       8
				ud:       6
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			for sx in [-5, 4]! {
				gpu.emit_mc_box(BoxDesc{
					origin:   origin
					body_yaw: e.body_yaw
					scale:    mc_scale
					pivot:    Vec3{0, 20, 8}
					rx:       e.pitch
					ry:       rel_yaw
					x0:       f32(sx)
					y0:       2
					z0:       -1
					w:        1
					h:        3
					d:        1
					tu:       22
					tv:       0
					uw:       1
					uh:       3
					ud:       1
					tex_w:    tex.w
					tex_h:    tex.h
					tint:     tint
					light:    light
				})
			}
			// Body
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 17, 1}
				rx:       half_pi
				x0:       -6
				y0:       -9
				z0:       -5
				w:        12
				h:        18
				d:        10
				tu:       18
				tv:       4
				uw:       12
				uh:       18
				ud:       10
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			// Legs
			for leg in [
				[-4, 7, 1]!,
				[4, 7, -1]!,
				[-4, -5, -1]!,
				[4, -5, 1]!,
			]! {
				gpu.emit_mc_box(BoxDesc{
					origin:   origin
					body_yaw: e.body_yaw
					scale:    mc_scale
					pivot:    Vec3{f32(leg[0]), 12, f32(leg[1])}
					rx:       walk * f32(leg[2])
					x0:       -2
					y0:       -12
					z0:       -2
					w:        4
					h:        12
					d:        4
					tu:       0
					tv:       16
					uw:       4
					uh:       12
					ud:       4
					tex_w:    tex.w
					tex_h:    tex.h
					tint:     tint
					light:    light
				})
			}
		}
		'pig' {
			// Head + snout
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 12, 8}
				rx:       e.pitch
				ry:       rel_yaw
				x0:       -4
				y0:       -4
				z0:       -4
				w:        8
				h:        8
				d:        8
				tu:       0
				tv:       0
				uw:       8
				uh:       8
				ud:       8
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 12, 8}
				rx:       e.pitch
				ry:       rel_yaw
				x0:       -2
				y0:       -3
				z0:       4
				w:        4
				h:        3
				d:        1
				tu:       16
				tv:       16
				uw:       4
				uh:       3
				ud:       1
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			// Body
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 10, -1}
				rx:       half_pi
				x0:       -5
				y0:       -8
				z0:       -4
				w:        10
				h:        16
				d:        8
				tu:       28
				tv:       8
				uw:       10
				uh:       16
				ud:       8
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			// Legs
			for leg in [
				[-3, 5, 1]!,
				[3, 5, -1]!,
				[-3, -7, -1]!,
				[3, -7, 1]!,
			]! {
				gpu.emit_mc_box(BoxDesc{
					origin:   origin
					body_yaw: e.body_yaw
					scale:    mc_scale
					pivot:    Vec3{f32(leg[0]), 6, f32(leg[1])}
					rx:       walk * f32(leg[2])
					x0:       -2
					y0:       -6
					z0:       -2
					w:        4
					h:        6
					d:        4
					tu:       0
					tv:       16
					uw:       4
					uh:       6
					ud:       4
					tex_w:    tex.w
					tex_h:    tex.h
					tint:     tint
					light:    light
				})
			}
		}
		'sheep' {
			// Head
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 18, 8}
				rx:       e.pitch
				ry:       rel_yaw
				x0:       -3
				y0:       -3
				z0:       -4
				w:        6
				h:        6
				d:        8
				tu:       0
				tv:       0
				uw:       6
				uh:       6
				ud:       8
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			// Body
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 15, -1}
				rx:       half_pi
				x0:       -4
				y0:       -8
				z0:       -3
				w:        8
				h:        16
				d:        6
				tu:       28
				tv:       8
				uw:       8
				uh:       16
				ud:       6
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			// Legs
			for leg in [
				[-3, 5, 1]!,
				[3, 5, -1]!,
				[-3, -7, -1]!,
				[3, -7, 1]!,
			]! {
				gpu.emit_mc_box(BoxDesc{
					origin:   origin
					body_yaw: e.body_yaw
					scale:    mc_scale
					pivot:    Vec3{f32(leg[0]), 12, f32(leg[1])}
					rx:       walk * f32(leg[2])
					x0:       -2
					y0:       -12
					z0:       -2
					w:        4
					h:        12
					d:        4
					tu:       0
					tv:       16
					uw:       4
					uh:       12
					ud:       4
					tex_w:    tex.w
					tex_h:    tex.h
					tint:     tint
					light:    light
				})
			}
		}
		'wolf' {
			// Head + snout + ears
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 10.5, 9}
				rx:       e.pitch
				ry:       rel_yaw
				x0:       -3
				y0:       -3
				z0:       -2
				w:        6
				h:        6
				d:        4
				tu:       0
				tv:       0
				uw:       6
				uh:       6
				ud:       4
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 10.5, 9}
				rx:       e.pitch
				ry:       rel_yaw
				x0:       -1.5
				y0:       -3
				z0:       2
				w:        3
				h:        3
				d:        4
				tu:       0
				tv:       10
				uw:       3
				uh:       3
				ud:       4
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			for ex in [-3, 1]! {
				gpu.emit_mc_box(BoxDesc{
					origin:   origin
					body_yaw: e.body_yaw
					scale:    mc_scale
					pivot:    Vec3{0, 10.5, 9}
					rx:       e.pitch
					ry:       rel_yaw
					x0:       f32(ex)
					y0:       3
					z0:       -1
					w:        2
					h:        2
					d:        1
					tu:       16
					tv:       14
					uw:       2
					uh:       2
					ud:       1
					tex_w:    tex.w
					tex_h:    tex.h
					tint:     tint
					light:    light
				})
			}
			// Mane + Body
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 10, 4.5}
				rx:       half_pi
				x0:       -4
				y0:       -3
				z0:       -3.5
				w:        8
				h:        6
				d:        7
				tu:       21
				tv:       0
				uw:       8
				uh:       6
				ud:       7
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 10, -3}
				rx:       half_pi
				x0:       -3
				y0:       -4.5
				z0:       -3
				w:        6
				h:        9
				d:        6
				tu:       18
				tv:       14
				uw:       6
				uh:       9
				ud:       6
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			// Tail
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 12, -8}
				rx:       1.0
				x0:       -1
				y0:       -8
				z0:       -1
				w:        2
				h:        8
				d:        2
				tu:       9
				tv:       18
				uw:       2
				uh:       8
				ud:       2
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			// Legs
			for leg in [
				[-1.5, 4, 1]!,
				[1.5, 4, -1]!,
				[-1.5, -7, -1]!,
				[1.5, -7, 1]!,
			]! {
				gpu.emit_mc_box(BoxDesc{
					origin:   origin
					body_yaw: e.body_yaw
					scale:    mc_scale
					pivot:    Vec3{f32(leg[0]), 8, f32(leg[1])}
					rx:       walk * f32(leg[2])
					x0:       -1
					y0:       -8
					z0:       -1
					w:        2
					h:        8
					d:        2
					tu:       0
					tv:       18
					uw:       2
					uh:       8
					ud:       2
					tex_w:    tex.w
					tex_h:    tex.h
					tint:     tint
					light:    light
				})
			}
		}
		else {
			// horse / donkey
			// Body
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 16, -1}
				x0:       -5
				y0:       -5
				z0:       -11
				w:        10
				h:        10
				d:        22
				tu:       0
				tv:       32
				uw:       10
				uh:       10
				ud:       22
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			// Neck
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 18, 8}
				rx:       0.45
				x0:       -2
				y0:       0
				z0:       -3.5
				w:        4
				h:        12
				d:        7
				tu:       0
				tv:       35
				uw:       4
				uh:       12
				ud:       7
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			// Head + Muzzle + Ears
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 28, 12}
				rx:       e.pitch
				ry:       rel_yaw
				x0:       -3
				y0:       -2
				z0:       -3
				w:        6
				h:        5
				d:        7
				tu:       0
				tv:       13
				uw:       6
				uh:       5
				ud:       7
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 28, 12}
				rx:       e.pitch
				ry:       rel_yaw
				x0:       -2
				y0:       -2
				z0:       4
				w:        4
				h:        5
				d:        5
				tu:       0
				tv:       25
				uw:       4
				uh:       5
				ud:       5
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			for ex in [-2.5, 0.5]! {
				gpu.emit_mc_box(BoxDesc{
					origin:   origin
					body_yaw: e.body_yaw
					scale:    mc_scale
					pivot:    Vec3{0, 28, 12}
					rx:       e.pitch
					ry:       rel_yaw
					x0:       f32(ex)
					y0:       3
					z0:       -2
					w:        2
					h:        3
					d:        1
					tu:       19
					tv:       16
					uw:       2
					uh:       3
					ud:       1
					tex_w:    tex.w
					tex_h:    tex.h
					tint:     tint
					light:    light
				})
			}
			// Tail
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    mc_scale
				pivot:    Vec3{0, 20, -11}
				rx:       -0.5
				x0:       -1.5
				y0:       -14
				z0:       -2
				w:        3
				h:        14
				d:        4
				tu:       42
				tv:       36
				uw:       3
				uh:       14
				ud:       4
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
			// Legs
			for leg in [
				[-3.5, 8, 1]!,
				[3.5, 8, -1]!,
				[-3.5, -9, -1]!,
				[3.5, -9, 1]!,
			]! {
				gpu.emit_mc_box(BoxDesc{
					origin:   origin
					body_yaw: e.body_yaw
					scale:    mc_scale
					pivot:    Vec3{f32(leg[0]), 11, f32(leg[1])}
					rx:       walk * f32(leg[2])
					x0:       -2
					y0:       -11
					z0:       -2
					w:        4
					h:        11
					d:        4
					tu:       48
					tv:       21
					uw:       4
					uh:       11
					ud:       4
					tex_w:    tex.w
					tex_h:    tex.h
					tint:     tint
					light:    light
				})
			}
		}
	}
}

fn (mut gpu EntityGpu) emit_chicken(e EntityRenderData, origin Vec3, tex EntityTex, tint [3]f32, light [3]f32) {
	rel_yaw := e.head_yaw - e.body_yaw
	walk := f32(math.cos(e.limb_swing * 0.6662)) * 1.4 * e.limb_swing_amount
	flap := f32(math.abs(math.sin(e.age * 0.35))) * 0.5 * e.limb_swing_amount

	// Head + Beak + Wattle
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 9, 3.5}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -2
		y0:       0
		z0:       -1.5
		w:        4
		h:        6
		d:        3
		tu:       0
		tv:       0
		uw:       4
		uh:       6
		ud:       3
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 9, 3.5}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -2
		y0:       2
		z0:       1.5
		w:        4
		h:        2
		d:        2
		tu:       14
		tv:       0
		uw:       4
		uh:       2
		ud:       2
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 9, 3.5}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -1
		y0:       0
		z0:       1.5
		w:        2
		h:        2
		d:        2
		tu:       14
		tv:       4
		uw:       2
		uh:       2
		ud:       2
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	// Body
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{0, 8, 0}
		rx:       f32(math.pi * 0.5)
		x0:       -3
		y0:       -4
		z0:       -3
		w:        6
		h:        8
		d:        6
		tu:       0
		tv:       9
		uw:       6
		uh:       8
		ud:       6
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	// Wings
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{-3.5, 11, 0}
		rz:       -flap
		x0:       -0.5
		y0:       -4
		z0:       -3
		w:        1
		h:        4
		d:        6
		tu:       24
		tv:       13
		uw:       1
		uh:       4
		ud:       6
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{3.5, 11, 0}
		rz:       flap
		x0:       -0.5
		y0:       -4
		z0:       -3
		w:        1
		h:        4
		d:        6
		tu:       24
		tv:       13
		uw:       1
		uh:       4
		ud:       6
		tex_w:    tex.w
		tex_h:    tex.h
		mirror:   true
		tint:     tint
		light:    light
	})
	// Legs
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{-1.5, 5, 0}
		rx:       walk
		x0:       -1.5
		y0:       -5
		z0:       -1.5
		w:        3
		h:        5
		d:        3
		tu:       26
		tv:       0
		uw:       3
		uh:       5
		ud:       3
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    mc_scale
		pivot:    Vec3{1.5, 5, 0}
		rx:       -walk
		x0:       -1.5
		y0:       -5
		z0:       -1.5
		w:        3
		h:        5
		d:        3
		tu:       26
		tv:       0
		uw:       3
		uh:       5
		ud:       3
		tex_w:    tex.w
		tex_h:    tex.h
		mirror:   true
		tint:     tint
		light:    light
	})
}

fn (mut gpu EntityGpu) emit_spider(e EntityRenderData, origin Vec3, tex EntityTex, tint [3]f32, light [3]f32, cave bool) {
	sc := if cave { mc_scale * 0.7 } else { mc_scale }
	rel_yaw := e.head_yaw - e.body_yaw
	// Head, thorax, abdomen
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    sc
		pivot:    Vec3{0, 9, 7}
		rx:       e.pitch
		ry:       rel_yaw
		x0:       -4
		y0:       -4
		z0:       -4
		w:        8
		h:        8
		d:        8
		tu:       32
		tv:       4
		uw:       8
		uh:       8
		ud:       8
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    sc
		pivot:    Vec3{0, 9, 0}
		x0:       -3
		y0:       -3
		z0:       -3
		w:        6
		h:        6
		d:        6
		tu:       0
		tv:       0
		uw:       6
		uh:       6
		ud:       6
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	gpu.emit_mc_box(BoxDesc{
		origin:   origin
		body_yaw: e.body_yaw
		scale:    sc
		pivot:    Vec3{0, 9, -9}
		x0:       -5
		y0:       -4
		z0:       -6
		w:        10
		h:        8
		d:        12
		tu:       0
		tv:       12
		uw:       10
		uh:       8
		ud:       12
		tex_w:    tex.w
		tex_h:    tex.h
		tint:     tint
		light:    light
	})
	// 8 legs
	z_offsets := [f32(2.0), 0.5, -1.0, -2.5]!
	base_yaws := [f32(0.785), 0.393, -0.393, -0.785]!
	for i in 0 .. 4 {
		swing := f32(math.cos(e.limb_swing * 0.6662 * 2.0 + f32(i) * f32(math.pi))) * 0.4 * e.limb_swing_amount
		lift := f32(math.abs(math.sin(e.limb_swing * 0.6662 + f32(i) * f32(math.pi * 0.5)))) * 0.25 * e.limb_swing_amount
		// Right leg (-X)
		gpu.emit_mc_box(BoxDesc{
			origin:   origin
			body_yaw: e.body_yaw
			scale:    sc
			pivot:    Vec3{-3, 9, z_offsets[i]}
			ry:       -base_yaws[i] + swing
			rz:       0.45 - lift
			x0:       -16
			y0:       -1
			z0:       -1
			w:        16
			h:        2
			d:        2
			tu:       18
			tv:       0
			uw:       16
			uh:       2
			ud:       2
			tex_w:    tex.w
			tex_h:    tex.h
			tint:     tint
			light:    light
		})
		// Left leg (+X)
		gpu.emit_mc_box(BoxDesc{
			origin:   origin
			body_yaw: e.body_yaw
			scale:    sc
			pivot:    Vec3{3, 9, z_offsets[i]}
			ry:       base_yaws[i] + swing
			rz:       -0.45 + lift
			x0:       0
			y0:       -1
			z0:       -1
			w:        16
			h:        2
			d:        2
			tu:       18
			tv:       0
			uw:       16
			uh:       2
			ud:       2
			tex_w:    tex.w
			tex_h:    tex.h
			mirror:   true
			tint:     tint
			light:    light
		})
	}
}

fn (mut gpu EntityGpu) emit_entity(e EntityRenderData, cam Camera, sky SkyState, tex EntityTex) {
	origin := Vec3{f32(e.pos.x - cam.pos.x), f32(e.pos.y - cam.pos.y), f32(e.pos.z - cam.pos.z)}
	light := entity_light_rgb(e, sky)
	tint := if tex.img.id == gpu.white_tex.img.id {
		kind_fallback_tint(e.kind)
	} else {
		[f32(1), 1, 1]!
	}

	match e.kind {
		'player' {
			gpu.emit_player(e, origin, tex, tint, light)
		}
		'zombie', 'husk', 'drowned' {
			gpu.emit_biped(e, origin, tex, tint, light, false, true, 1.0)
		}
		'skeleton', 'stray', 'wither_skeleton' {
			sc := if e.kind == 'wither_skeleton' { f32(1.2) } else { f32(1.0) }
			gpu.emit_biped(e, origin, tex, tint, light, true, false, sc)
		}
		'villager', 'wandering_trader' {
			gpu.emit_villager(e, origin, tex, tint, light)
		}
		'enderman' {
			gpu.emit_enderman(e, origin, tex, tint, light)
		}
		'creeper' {
			gpu.emit_creeper(e, origin, tex, tint, light)
		}
		'cow', 'mooshroom', 'pig', 'sheep', 'wolf', 'horse', 'donkey' {
			gpu.emit_quadruped(e, origin, tex, tint, light)
		}
		'chicken' {
			gpu.emit_chicken(e, origin, tex, tint, light)
		}
		'spider', 'cave_spider' {
			gpu.emit_spider(e, origin, tex, tint, light, e.kind == 'cave_spider')
		}
		'item' {
			bob := f32(0.1) + f32(math.sin(e.age * 3.0)) * 0.05
			gpu.emit_mc_box(BoxDesc{
				origin:   Vec3{origin.x, origin.y + bob, origin.z}
				body_yaw: e.age * 1.8
				scale:    1.0
				pivot:    Vec3{0, 0.125, 0}
				x0:       -0.125
				y0:       -0.125
				z0:       -0.125
				w:        0.25
				h:        0.25
				d:        0.25
				tu:       0
				tv:       0
				uw:       1
				uh:       1
				ud:       1
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
		}
		else {
			gpu.emit_mc_box(BoxDesc{
				origin:   origin
				body_yaw: e.body_yaw
				scale:    1.0
				pivot:    Vec3{0, 0, 0}
				x0:       -0.3
				y0:       0
				z0:       -0.3
				w:        0.6
				h:        1.0
				d:        0.6
				tu:       0
				tv:       0
				uw:       1
				uh:       1
				ud:       1
				tex_w:    tex.w
				tex_h:    tex.h
				tint:     tint
				light:    light
			})
		}
	}
}

pub fn (mut gpu EntityGpu) draw(cam Camera, sky SkyState, entities []EntityRenderData) {
	if entities.len == 0 {
		return
	}
	gpu.vertices.clear()
	gpu.batches.clear()
	gpu.order.clear()
	for i, e in entities {
		tex := gpu.resolve_texture(e.kind)
		gpu.order << EntityDrawOrder{ idx: i, tex: tex, tex_id: tex.img.id }
	}
	gpu.order.sort(a.tex_id < b.tex_id)

	mut cur_id := u32(0)
	mut cur_img := gfx.Image{}
	mut batch_start := 0
	for item in gpu.order {
		if item.tex_id != cur_id {
			if gpu.vertices.len > batch_start {
				gpu.batches << EntityBatch{ img: cur_img, start: batch_start, count: gpu.vertices.len - batch_start }
				batch_start = gpu.vertices.len
			}
			cur_id = item.tex_id
			cur_img = item.tex.img
		}
		gpu.emit_entity(entities[item.idx], cam, sky, item.tex)
	}
	if gpu.vertices.len > batch_start {
		gpu.batches << EntityBatch{ img: cur_img, start: batch_start, count: gpu.vertices.len - batch_start }
	}
	if gpu.vertices.len == 0 || gpu.batches.len == 0 {
		return
	}

	if gpu.vertices.len > gpu.buf_cap {
		mut new_cap := gpu.buf_cap
		for new_cap < gpu.vertices.len {
			new_cap *= 2
		}
		gfx.destroy_buffer(gpu.buf)
		gpu.buf = gfx.make_buffer(&gfx.BufferDesc{ size: u32(new_cap * int(sizeof(EntityVertex))), usage: .stream })
		gpu.buf_cap = new_cap
	}
	data := gfx.Range{ ptr: gpu.vertices.data, size: u32(gpu.vertices.len * int(sizeof(EntityVertex))) }
	gfx.update_buffer(gpu.buf, &data)

	vp := cam.view_proj()
	fs := [sky.fog_color[0], sky.fog_color[1], sky.fog_color[2], f32(0), sky.fog_start, sky.fog_end,
		f32(0), f32(0)]!
	vs_range := gfx.Range{ ptr: unsafe { &vp[0] }, size: 64 }
	fs_range := gfx.Range{ ptr: unsafe { &fs[0] }, size: 32 }

	mut binding := gfx.Bindings{}
	binding.vertex_buffers[0] = gpu.buf
	binding.fs.samplers[0] = gpu.sampler
	gfx.apply_pipeline(gpu.pipeline)
	for b in gpu.batches {
		binding.fs.images[0] = b.img
		gfx.apply_bindings(&binding)
		gfx.apply_uniforms(.vs, 0, &vs_range)
		gfx.apply_uniforms(.fs, 0, &fs_range)
		gfx.draw(b.start, b.count, 1)
	}
}

pub fn (mut gpu EntityGpu) free() {
	for _, tex in gpu.textures {
		if tex.img.id != 0 && tex.img.id != gpu.fallback_steve.img.id && tex.img.id != gpu.white_tex.img.id {
			gfx.destroy_image(tex.img)
		}
	}
	gpu.textures.clear()
	if gpu.fallback_steve.img.id != 0 {
		gfx.destroy_image(gpu.fallback_steve.img)
		gpu.fallback_steve = EntityTex{}
	}
	if gpu.white_tex.img.id != 0 {
		gfx.destroy_image(gpu.white_tex.img)
		gpu.white_tex = EntityTex{}
	}
	gfx.destroy_buffer(gpu.buf)
	gfx.destroy_pipeline(gpu.pipeline)
	gfx.destroy_shader(gpu.shader)
	gfx.destroy_sampler(gpu.sampler)
}
