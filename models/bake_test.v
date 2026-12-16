module models

import vinecraft.assets
import vinecraft.blocks

fn test_stone_model_resolves_builtin_texture() {
	mut packs := &assets.PackStack{}
	packs.add_builtin_fallback()
	reg := blocks.new_registry()
	mut bm := new_block_models(packs, reg, 256)
	id := reg.find('stone')
	bm.bake(id)
	stone := bm.baked(id) or { panic('stone model not baked') }
	assert !stone.missing
	assert stone.quads.len == 6
	for quad in stone.quads {
		assert quad.layer != 0
	}
}

fn test_synthetic_java_blocks_bake() {
	mut packs := &assets.PackStack{}
	packs.add_builtin_fallback()
	reg := blocks.new_registry()
	mut bm := new_block_models(packs, reg, 256)
	cases := [
		blocks.JavaBlockState{
			name:  'mangrove_log'
			props: [blocks.JavaProp{ key: 'axis', value: 'x' }]
		},
		blocks.JavaBlockState{
			name:  'mangrove_slab'
			props: [blocks.JavaProp{ key: 'type', value: 'top' }]
		},
		blocks.JavaBlockState{
			name:  'mangrove_stairs'
			props: [blocks.JavaProp{ key: 'facing', value: 'east' }]
		},
		blocks.JavaBlockState{
			name:  'mangrove_leaves'
			props: [blocks.JavaProp{ key: 'persistent', value: 'true' }]
		},
		blocks.JavaBlockState{ name: 'pink_petals' },
		blocks.JavaBlockState{ name: 'mud_bricks' },
		blocks.JavaBlockState{ name: 'cherry_door' },
		blocks.JavaBlockState{
			name:  'soul_wall_torch'
			props: [blocks.JavaProp{ key: 'facing', value: 'east' }]
		},
	]
	for state in cases {
		id := reg.lookup_or_register_java('minecraft:${state.name}', state.props)
		assert id != 0
		bm.bake(id)
		baked := bm.baked(id) or { panic('${state.name} not baked') }
		assert !baked.missing, state.name
		assert baked.quads.len > 0, state.name
		for q in baked.quads {
			assert q.layer != 0, state.name
		}
	}
}

fn test_model_texture_variable_without_hash() {
	mut files := map[string][]u8{}
	files['assets/minecraft/blockstates/stone.json'] = '{"variants":{"":{"model":"minecraft:block/stone"}}}'.bytes()
	files['assets/minecraft/models/block/stone.json'] = '{"textures":{"all":"minecraft:block/stone"},"elements":[{"from":[0,0,0],"to":[16,16,16],"faces":{"up":{"texture":"all"}}}]}'.bytes()
	mut packs := &assets.PackStack{}
	packs.add(assets.PackSource{ name: 'custom', files: files })
	packs.add_builtin_fallback()
	reg := blocks.new_registry()
	mut bm := new_block_models(packs, reg, 256)
	id := reg.find('stone')
	bm.bake(id)
	stone := bm.baked(id) or { panic('stone not baked') }
	assert !stone.missing && stone.quads.len == 1
	assert stone.quads[0].layer != 0
}

fn test_entity_placeholder_uses_builtin_fallback() {
	mut files := map[string][]u8{}
	files['assets/minecraft/blockstates/chest.json'] = '{"variants":{"":{"model":"minecraft:block/chest"}}}'.bytes()
	files['assets/minecraft/models/block/chest.json'] = '{"textures":{"particle":"minecraft:block/oak_planks"}}'.bytes()
	files['assets/minecraft/blockstates/white_banner.json'] = '{"variants":{"":{"model":"minecraft:block/banner"}}}'.bytes()
	files['assets/minecraft/models/block/banner.json'] = '{"textures":{"particle":"minecraft:block/oak_planks"}}'.bytes()
	mut packs := &assets.PackStack{}
	packs.add(assets.PackSource{ name: 'custom', files: files })
	packs.add_builtin_fallback()
	reg := blocks.new_registry()
	mut bm := new_block_models(packs, reg, 256)
	for name in ['chest', 'white_banner'] {
		id := reg.lookup_or_register_java('minecraft:${name}', [])
		assert id != 0
		bm.bake(id)
		baked := bm.baked(id) or { panic('${name} not baked') }
		assert !baked.missing, name
		assert baked.quads.len > 0, name
		assert baked.quads[0].layer != 0, name
	}
}
