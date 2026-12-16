module render

import sokol.gfx

const world_vs = '#version 330 core\nlayout(location=0) in vec3 a_pos; layout(location=1) in vec2 a_uv; layout(location=2) in float a_layer; layout(location=3) in vec4 a_color; layout(location=4) in vec4 a_light; uniform mat4 u_vp; uniform vec4 u_offset; out vec2 uv; flat out float layer; out vec4 color; out vec2 light; out float dist; void main(){vec3 p=a_pos+u_offset.xyz; gl_Position=u_vp*vec4(p,1); uv=a_uv; layer=a_layer; color=a_color; light=a_light.xy; dist=length(p);}'
const world_fs = '#version 330 core\nin vec2 uv; flat in float layer; in vec4 color; in vec2 light; in float dist; uniform sampler2DArray atlas; uniform sampler2D anim; uniform vec4 u_fog; uniform vec4 u_params; out vec4 frag; void main(){vec2 an=texelFetch(anim,ivec2(int(layer+0.5),0),0).rg; float frame=floor(mod(u_params.z/max(an.y,1.0),max(an.x,1.0))); vec4 texel=texture(atlas,vec3(uv,layer+frame)); if(texel.a<u_params.w) discard; vec3 l=max(vec3(light.x*u_fog.w),vec3(1,0.87,0.70)*light.y); vec3 b=mix(vec3(0.035),vec3(1),l*l*(0.35+0.65*l)); float f=clamp((dist-u_params.x)/max(u_params.y-u_params.x,0.001),0,1); frag=vec4(mix(texel.rgb*color.rgb*b,u_fog.rgb,f),texel.a*color.a);}'
const world_solid_fs = '#version 330 core\nin vec2 uv; flat in float layer; in vec4 color; in vec2 light; in float dist; uniform sampler2DArray atlas; uniform sampler2D anim; uniform vec4 u_fog; uniform vec4 u_params; out vec4 frag; void main(){vec2 an=texelFetch(anim,ivec2(int(layer+0.5),0),0).rg; float frame=floor(mod(u_params.z/max(an.y,1.0),max(an.x,1.0))); vec4 texel=texture(atlas,vec3(uv,layer+frame)); vec3 l=max(vec3(light.x*u_fog.w),vec3(1,0.87,0.70)*light.y); vec3 b=mix(vec3(0.035),vec3(1),l*l*(0.35+0.65*l)); float f=clamp((dist-u_params.x)/max(u_params.y-u_params.x,0.001),0,1); frag=vec4(mix(texel.rgb*color.rgb*b,u_fog.rgb,f),1.0);}'

const initial_index_quads = 16384

pub enum WorldPassMode {
	solid
	cutout
	translucent
}

pub struct GpuMesh {
pub:
	buffer      gfx.Buffer
	quads       int
	solid_quads int
}

pub struct WorldGpu {
mut:
	solid_shader   gfx.Shader
	shader         gfx.Shader
	solid          gfx.Pipeline
	cutout         gfx.Pipeline
	translucent    gfx.Pipeline
	index_buf      gfx.Buffer
	index_quad_cap int
	atlas          gfx.Image
	animation      gfx.Image
	sampler        gfx.Sampler
}

fn make_world_shader(fs_glsl string, fs_msl string) gfx.Shader {
	mut desc := gfx.ShaderDesc{}
	set_stage_source(mut desc.vs, world_vs, world_vs_msl)
	set_stage_source(mut desc.fs, fs_glsl, fs_msl)
	desc.vs.uniform_blocks[0].size = 80
	desc.vs.uniform_blocks[0].uniforms[0] = gfx.ShaderUniformDesc{ name: c'u_vp', type: .mat4 }
	desc.vs.uniform_blocks[0].uniforms[1] = gfx.ShaderUniformDesc{ name: c'u_offset', type: .float4 }
	desc.fs.uniform_blocks[0].size = 32
	desc.fs.uniform_blocks[0].uniforms[0] = gfx.ShaderUniformDesc{ name: c'u_fog', type: .float4 }
	desc.fs.uniform_blocks[0].uniforms[1] = gfx.ShaderUniformDesc{ name: c'u_params', type: .float4 }
	for i in 0 .. 2 {
		desc.fs.images[i].used = true
		desc.fs.images[i].image_type = if i == 0 { .array } else { ._2d }
		desc.fs.samplers[i].used = true
		desc.fs.image_sampler_pairs[i].used = true
		desc.fs.image_sampler_pairs[i].image_slot = i
		desc.fs.image_sampler_pairs[i].sampler_slot = i
	}
	desc.fs.image_sampler_pairs[0].glsl_name = c'atlas'
	desc.fs.image_sampler_pairs[1].glsl_name = c'anim'
	return gfx.make_shader(&desc)
}

fn make_quad_index_buffer(quads int) gfx.Buffer {
	mut idx := []u32{len: quads * 6}
	for q in 0 .. quads {
		v := u32(q * 4)
		o := q * 6
		idx[o] = v
		idx[o + 1] = v + 1
		idx[o + 2] = v + 2
		idx[o + 3] = v
		idx[o + 4] = v + 2
		idx[o + 5] = v + 3
	}
	data := gfx.Range{ ptr: idx.data, size: u32(idx.len * int(sizeof(u32))) }
	return gfx.make_buffer(&gfx.BufferDesc{ type: .indexbuffer, size: data.size, data: data })
}

pub fn new_world_gpu(tile int, layers int, pixels []u8, animation []f32) WorldGpu {
	solid_shader := make_world_shader(world_solid_fs, world_solid_fs_msl)
	shader := make_world_shader(world_fs, world_fs_msl)
	mut pd := gfx.PipelineDesc{
		shader:       solid_shader
		index_type:   .uint32
		cull_mode:    .back
		face_winding: .ccw
		depth:        gfx.DepthState{ write_enabled: true, compare: .less_equal }
	}
	pd.layout.buffers[0].stride = int(sizeof(Vertex))
	pd.layout.attrs[0].format = .float3
	pd.layout.attrs[1].format = .float2
	pd.layout.attrs[2].format = .float
	pd.layout.attrs[3].format = .ubyte4n
	pd.layout.attrs[4].format = .ubyte4n
	solid := gfx.make_pipeline(&pd)
	pd.shader = shader
	cutout := gfx.make_pipeline(&pd)
	pd.depth.write_enabled = false
	pd.cull_mode = .none
	pd.colors[0].blend = gfx.BlendState{
		enabled:          true
		src_factor_rgb:   .src_alpha
		dst_factor_rgb:   .one_minus_src_alpha
		src_factor_alpha: .one
		dst_factor_alpha: .one_minus_src_alpha
	}
	translucent := gfx.make_pipeline(&pd)
	mut atlas_desc := gfx.ImageDesc{ type: .array, width: tile, height: tile, num_slices: layers, pixel_format: .rgba8 }
	atlas_desc.data.subimage[0][0] = gfx.Range{ ptr: pixels.data, size: u32(pixels.len) }
	mut anim_desc := gfx.ImageDesc{ width: layers, height: 1, pixel_format: .rg32f }
	anim_desc.data.subimage[0][0] = gfx.Range{ ptr: animation.data, size: u32(animation.len * int(sizeof(f32))) }
	return WorldGpu{
		solid_shader:   solid_shader
		shader:         shader
		solid:          solid
		cutout:         cutout
		translucent:    translucent
		index_buf:      make_quad_index_buffer(initial_index_quads)
		index_quad_cap: initial_index_quads
		atlas:          gfx.make_image(&atlas_desc)
		animation:      gfx.make_image(&anim_desc)
		sampler:        gfx.make_sampler(&gfx.SamplerDesc{ min_filter: .nearest, mag_filter: .nearest })
	}
}

pub fn (mut gpu WorldGpu) replace_atlas(tile int, layers int, pixels []u8, animation []f32) {
	gfx.destroy_image(gpu.atlas)
	gfx.destroy_image(gpu.animation)
	mut atlas_desc := gfx.ImageDesc{ type: .array, width: tile, height: tile, num_slices: layers, pixel_format: .rgba8 }
	atlas_desc.data.subimage[0][0] = gfx.Range{ ptr: pixels.data, size: u32(pixels.len) }
	mut anim_desc := gfx.ImageDesc{ width: layers, height: 1, pixel_format: .rg32f }
	anim_desc.data.subimage[0][0] = gfx.Range{ ptr: animation.data, size: u32(animation.len * int(sizeof(f32))) }
	gpu.atlas = gfx.make_image(&atlas_desc)
	gpu.animation = gfx.make_image(&anim_desc)
}

pub fn (mut gpu WorldGpu) ensure_index_capacity(quads int) {
	if quads <= gpu.index_quad_cap { return }
	mut new_cap := gpu.index_quad_cap
	for new_cap < quads {
		new_cap *= 2
	}
	gfx.destroy_buffer(gpu.index_buf)
	gpu.index_buf = make_quad_index_buffer(new_cap)
	gpu.index_quad_cap = new_cap
}

pub fn upload_mesh(vertices []Vertex, solid_verts int) !GpuMesh {
	quads := vertices.len / 4
	if quads == 0 { return GpuMesh{} }
	vert_count := quads * 4
	data := gfx.Range{ ptr: vertices.data, size: u32(vert_count * int(sizeof(Vertex))) }
	buffer := gfx.make_buffer(&gfx.BufferDesc{ size: data.size, data: data })
	state := gfx.query_buffer_state(buffer)
	if state != .valid {
		if state != .invalid { gfx.destroy_buffer(buffer) }
		return error('could not allocate chunk vertex buffer (${state})')
	}
	solid_quads := if solid_verts > vert_count {
		quads
	} else if solid_verts < 0 {
		0
	} else {
		solid_verts / 4
	}
	return GpuMesh{ buffer: buffer, quads: quads, solid_quads: solid_quads }
}

pub fn (m &GpuMesh) free() { if m.quads > 0 { gfx.destroy_buffer(m.buffer) } }

pub fn (gpu &WorldGpu) begin_pass(sky SkyState, mode WorldPassMode) gfx.Bindings {
	pip := match mode {
		.solid { gpu.solid }
		.cutout { gpu.cutout }
		.translucent { gpu.translucent }
	}
	gfx.apply_pipeline(pip)
	cutoff := if mode == .translucent { f32(0.02) } else { f32(0.12) }
	fs := [sky.fog_color[0], sky.fog_color[1], sky.fog_color[2], sky.sky_light, sky.fog_start,
		sky.fog_end, sky.anim_tick, cutoff]!
	gfx.apply_uniforms(.fs, 0, &gfx.Range{ ptr: unsafe { &fs[0] }, size: 32 })
	mut binding := gfx.Bindings{}
	binding.index_buffer = gpu.index_buf
	binding.fs.images[0] = gpu.atlas
	binding.fs.images[1] = gpu.animation
	binding.fs.samplers[0] = gpu.sampler
	binding.fs.samplers[1] = gpu.sampler
	return binding
}

pub fn (mut gpu WorldGpu) free() {
	gfx.destroy_pipeline(gpu.solid)
	gfx.destroy_pipeline(gpu.cutout)
	gfx.destroy_pipeline(gpu.translucent)
	gfx.destroy_shader(gpu.solid_shader)
	gfx.destroy_shader(gpu.shader)
	gfx.destroy_buffer(gpu.index_buf)
	gfx.destroy_image(gpu.atlas)
	gfx.destroy_image(gpu.animation)
	gfx.destroy_sampler(gpu.sampler)
}

pub fn (gpu &WorldGpu) atlas_image() gfx.Image { return gpu.atlas }
