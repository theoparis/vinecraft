module blocks

import math

fn synthetic_color_word(word string) u32 {
	return match word {
		'white' { u32(0xf0f0f0) }
		'light_gray' { u32(0x9d9d97) }
		'gray' { u32(0x474f52) }
		'black' { u32(0x1d1d21) }
		'brown' { u32(0x835432) }
		'red' { u32(0xb02e26) }
		'orange' { u32(0xf9801d) }
		'yellow' { u32(0xfed83d) }
		'lime' { u32(0x80c71f) }
		'green' { u32(0x5e7c16) }
		'cyan' { u32(0x169c9c) }
		'light_blue' { u32(0x3ab3da) }
		'blue' { u32(0x3c44aa) }
		'purple' { u32(0x8932b8) }
		'magenta' { u32(0xbd44b3) }
		'pink' { u32(0xf38baa) }
		else { u32(0) }
	}
}

fn synthetic_wood_word(word string) u32 {
	return match word {
		'dark_oak' { u32(0x48341f) }
		'pale_oak' { u32(0x9d9d8d) }
		'mangrove' { u32(0x6b3b33) }
		'spruce' { u32(0x73563a) }
		'birch' { u32(0xd4c88f) }
		'jungle' { u32(0x9b6b4a) }
		'acacia' { u32(0xa95b34) }
		'cherry' { u32(0xc99aa4) }
		'bamboo' { u32(0x7fa35a) }
		'crimson' { u32(0x7d2f4b) }
		'warped' { u32(0x2b8b8b) }
		'oak' { u32(0x9c7f4f) }
		else { u32(0) }
	}
}

fn synthetic_lighten(c u32, factor f64) u32 {
	r := int(math.min(255.0, f64((c >> 16) & 255) * factor))
	g := int(math.min(255.0, f64((c >> 8) & 255) * factor))
	b := int(math.min(255.0, f64(c & 255) * factor))
	return u32(r) << 16 | u32(g) << 8 | u32(b)
}

fn synthetic_hash_color(name string) u32 {
	mut h := u64(1469598103934665603)
	for b in name.bytes() {
		h ^= u64(b)
		h *= u64(1099511628211)
	}
	r := 88 + int((h >> 8) & 63)
	g := 88 + int((h >> 16) & 63)
	b := 88 + int((h >> 24) & 63)
	return u32(r) << 16 | u32(g) << 8 | u32(b)
}

pub fn synthetic_color(name string) u32 {
	if name == '' {
		return 0x808080
	}
	for word in ['light_gray', 'light_blue', 'white', 'orange', 'magenta', 'yellow', 'lime', 'pink',
		'gray', 'cyan', 'purple', 'blue', 'brown', 'green', 'red', 'black'] {
		if name.starts_with(word + '_') {
			return synthetic_color_word(word)
		}
	}
	for word in ['dark_oak', 'pale_oak', 'mangrove', 'spruce', 'birch', 'jungle', 'acacia', 'cherry',
		'bamboo', 'crimson', 'warped', 'oak'] {
		if name.starts_with(word + '_') || name == word {
			c := synthetic_wood_word(word)
			if name.contains('leaves') {
				return 0x5f8f3a
			}
			return c
		}
	}
	if name.contains('oxidized') {
		return 0x4f9c86
	}
	if name.contains('weathered') {
		return 0x6a9c8e
	}
	if name.contains('exposed') {
		return 0x9b6a4f
	}
	if name.contains('copper') {
		return 0xc06a4e
	}
	if name.contains('deepslate') {
		return 0x4a4a50
	}
	if name.contains('blackstone') {
		return 0x2c242c
	}
	if name.contains('netherrack') {
		return 0x6f2b2b
	}
	if name.contains('nether_') {
		return 0x7a2d36
	}
	if name.contains('quartz') {
		return 0xe8e0d8
	}
	if name.contains('prismarine') {
		return 0x5f9c94
	}
	if name.contains('amethyst') {
		return 0x8b5fc9
	}
	if name.contains('lapis') {
		return 0x2649b8
	}
	if name.contains('emerald') {
		return 0x2ecc71
	}
	if name.contains('diamond') {
		return 0x62d7e0
	}
	if name.contains('gold') {
		return 0xf3d23f
	}
	if name.contains('iron') {
		return 0xd6d6d6
	}
	if name.contains('redstone') {
		return 0xb01e1e
	}
	if name.contains('obsidian') {
		return 0x1a1326
	}
	if name.contains('end_stone') {
		return 0xdee0a4
	}
	if name.contains('purpur') {
		return 0xa97aa9
	}
	if name.contains('terracotta') {
		return 0x9a6a55
	}
	if name.contains('sand') {
		return 0xdcd2a0
	}
	if name.contains('dirt') || name.contains('mud') || name.contains('soil')
		|| name.contains('podzol') || name.contains('mycelium') {
		return 0x7a553a
	}
	if name.contains('gravel') {
		return 0x8a8a8a
	}
	if name.contains('grass') || name.contains('moss') || name.contains('fern')
		|| name.contains('vine') || name.contains('leaves') {
		return 0x5f8f3a
	}
	if name.contains('snow') {
		return 0xdfeef5
	}
	if name.contains('ice') {
		return 0x9fbfff
	}
	if name.contains('water') {
		return 0x3f76e4
	}
	if name.contains('lava') || name.contains('magma') || name.contains('fire') {
		return 0xf06a1a
	}
	if name.contains('sculk') {
		return 0x0d2a2e
	}
	if name.contains('coral') {
		return 0xd85c78
	}
	if name.contains('clay') {
		return 0x9da4b0
	}
	if name.contains('glass') || name.contains('pane') {
		return 0xcfe6ef
	}
	if name.contains('glowstone') || name.contains('shroomlight') || name.contains('froglight') {
		return 0xf0c860
	}
	if name.contains('brick') {
		return 0x9a4b3c
	}
	if name.contains('tuff') {
		return 0x6b6d5a
	}
	if name.contains('basalt') {
		return 0x4a4a52
	}
	if name.contains('calcite') {
		return 0xdcdcd2
	}
	if name.contains('dripstone') {
		return 0x9b7c68
	}
	if name.contains('granite') {
		return 0x9a6b5a
	}
	if name.contains('diorite') {
		return 0xbdbdbd
	}
	if name.contains('andesite') {
		return 0x888888
	}
	if name.contains('cobble') || name.contains('stone') || name.contains('rock') {
		return 0x7f7f7f
	}
	if name.contains('wood') || name.contains('log') || name.contains('stem')
		|| name.contains('hyphae') {
		return 0x8a6a44
	}
	return synthetic_hash_color(name)
}

fn synthetic_kind(name string) Kind {
	if name.ends_with('_slab') {
		return .slab
	}
	if name.ends_with('_stairs') {
		return .stairs
	}
	if name == 'cactus' {
		return .cactus
	}
	if name == 'water' || name == 'lava' {
		return .liquid
	}
	if name.ends_with('_torch') || name == 'torch' {
		return .torch
	}
	if name.ends_with('_log') || name.ends_with('_wood') || name.ends_with('_stem')
		|| name.ends_with('_hyphae') || name.contains('pillar') || name.contains('basalt')
		|| name == 'bone_block' || name == 'bamboo_block' || name.contains('froglight') {
		return .column
	}
	if name.contains('wart_block') || name.ends_with('_block') && name != 'dead_bush' {
		return .cube_all
	}
	for word in ['flower', 'grass', 'fern', 'dead_bush', 'sapling', 'mushroom', 'bush', 'vine',
		'kelp', 'seagrass', 'crop', 'wheat', 'carrots', 'potatoes', 'beetroots', 'coral', 'orchid',
		'allium', 'bluet', 'daisy', 'cornflower', 'lily', 'petals', 'tulip', 'dandelion', 'poppy',
		'spore_blossom', 'hanging_roots', 'sweet_berry', 'sugar_cane', 'cocoa', 'potted_', 'torchflower',
		'pitcher_plant', 'amethyst_bud'] {
		if name.contains(word) {
			return .cross
		}
	}
	return .cube_all
}

fn synthetic_style(name string, kind Kind) TexStyle {
	if kind == .cross {
		if name.contains('flower') || name.contains('tulip') || name.contains('daisy')
			|| name.contains('allium') || name.contains('orchid') || name.contains('blossom')
			|| name.contains('poppy') || name.contains('cornflower') || name.contains('lily')
			|| name.contains('petals') || name.contains('dandelion') {
			return .flower
		}
		if name.contains('mushroom') {
			return .mushroom
		}
		if name.contains('dead') {
			return .dead_bush
		}
		if name.contains('fern') {
			return .fern
		}
		if name.contains('cane') {
			return .reeds
		}
		return .plant
	}
	if kind == .torch {
		return .torch
	}
	if kind == .liquid {
		return if name.contains('lava') { .lava } else { .water }
	}
	if name.contains('leaves') {
		return .leaves
	}
	if name.contains('glass') || name.contains('pane') {
		return .glass
	}
	if name.contains('ice') {
		return .ice
	}
	if name.contains('ore') {
		return .ore
	}
	if name.contains('planks')
		|| (name.contains('slab') || name.contains('stairs') || name.contains('fence')
			|| name.contains('door') || name.contains('trapdoor')) && synthetic_is_wood(name) {
		return .planks
	}
	if name.contains('log') || name.contains('wood') || name.contains('stem')
		|| name.contains('hyphae') || name.contains('pillar') {
		return .log_side
	}
	if name.contains('sandstone') {
		return .sandstone
	}
	if name.contains('sand') {
		return .sand
	}
	if name.contains('gravel') {
		return .gravel
	}
	if name.contains('dirt') || name.contains('soil') || name.contains('mud') {
		return .dirt
	}
	if name.contains('brick') {
		return .bricks
	}
	if name.contains('deepslate') {
		return .deepslate
	}
	if name.contains('tuff') {
		return .tuff
	}
	if name.contains('obsidian') {
		return .obsidian
	}
	if name.contains('glow') || name.contains('shroomlight') {
		return .glowstone
	}
	if name.contains('snow') {
		return .snow
	}
	if name.contains('bedrock') {
		return .bedrock
	}
	if name.contains('stone') || name.contains('cobble') || name.contains('rock') {
		return .stone
	}
	if name.contains('cactus') {
		return .cactus
	}
	return .noise
}

fn synthetic_is_wood(name string) bool {
	for word in ['dark_oak', 'pale_oak', 'mangrove', 'spruce', 'birch', 'jungle', 'acacia', 'cherry',
		'bamboo', 'crimson', 'warped', 'oak'] {
		if name.contains(word) {
			return true
		}
	}
	return false
}

fn synthetic_ore_color(name string) u32 {
	if name.contains('coal') {
		return 0x262626
	}
	if name.contains('iron') {
		return 0xd8af93
	}
	if name.contains('copper') {
		return 0xd8794a
	}
	if name.contains('gold') {
		return 0xfcee4b
	}
	if name.contains('redstone') {
		return 0xd42020
	}
	if name.contains('lapis') {
		return 0x2a4bb5
	}
	if name.contains('diamond') {
		return 0x4aedd9
	}
	if name.contains('emerald') {
		return 0x17dd62
	}
	if name.contains('quartz') {
		return 0xe8e4dc
	}
	if name.contains('ancient_debris') {
		return 0x6b4b3b
	}
	return synthetic_color(name)
}

fn synthetic_emit(name string) u8 {
	if name.contains('glowstone') || name.contains('sea_lantern') || name.contains('shroomlight')
		|| name.contains('froglight') || name.contains('lantern') || name.contains('torch')
		|| name.contains('lava') || name.contains('fire') || name.contains('glow_')
		|| name.ends_with('_light') || name == 'light' {
		return 15
	}
	if name.contains('magma') || name.contains('crying_obsidian')
		|| name.contains('respawn_anchor') {
		return 10
	}
	return 0
}

fn synthetic_tint(name string, kind Kind, flags u32) Tint {
	if flags & bf_leaves != 0 {
		return .foliage
	}
	if kind == .cross && (name.contains('grass') || name.contains('fern')
		|| name.contains('vine') || name.contains('seagrass') || name.contains('kelp')) {
		return .grass
	}
	return .none
}

fn synthetic_display(name string) string {
	mut out := []string{}
	for part in name.split('_') {
		if part == '' {
			continue
		}
		out << part[..1].to_upper() + part[1..]
	}
	return out.join(' ')
}

pub fn synthetic_java_def(name string) BlockDef {
	kind := synthetic_kind(name)
	mut flags := guess_flags(name)
	if name == 'cactus' {
		flags = bf_solid | bf_cutout | bf_unknown
	}
	tint := synthetic_tint(name, kind, flags)
	color := synthetic_color(name)
	style := synthetic_style(name, kind)
	mut c1 := color
	mut c2 := u32(0)
	if style == .ore {
		c1 = if name.contains('deepslate') { 0x4a4a50 } else { 0x7f7f7f }
		c2 = synthetic_ore_color(name)
	} else if style == .bricks {
		c2 = synthetic_lighten(c1, 0.62)
	} else if style == .log_side {
		c2 = synthetic_lighten(c1, 1.45)
	} else if style == .flower || style == .mushroom {
		c2 = c1
	} else if style == .noise {
		c2 = 1
	} else if style == .leaves {
		c1 = 0xa0a0a0
	}
	mut tex := [name, name, name]!
	mut recipes := []TexRecipe{}
	if kind == .column {
		base := 'synthetic_${int(style)}_${c1}'
		top_name := base + '_top'
		side_name := base + '_side'
		tex = [top_name, side_name, top_name]!
		recipes << TexRecipe{
			name:  top_name
			style: .log_top
			c1:    c1
			c2:    c2
		}
		recipes << TexRecipe{
			name:  side_name
			style: .log_side
			c1:    c1
			c2:    0
		}
	} else {
		base := 'synthetic_${int(style)}_${c1}_${c2}'
		tex = [base, base, base]!
		recipes << TexRecipe{
			name:  base
			style: style
			c1:    c1
			c2:    c2
		}
	}
	return BlockDef{
		name:     name
		display:  synthetic_display(name)
		kind:     kind
		tint:     tint
		flags:    flags
		emit:     synthetic_emit(name)
		color:    color
		java:     ''
		tex:      tex
		overlay:  ''
		creative: false
		recipes:  recipes
	}
}

pub fn pack_defs() []BlockDef {
	mut defs := builtin_defs()
	mut covered := map[string]bool{}
	for d in defs {
		covered[d.java_name()] = true
		covered[d.name] = true
	}
	for name in all_java_block_names() {
		if name !in covered {
			defs << synthetic_java_def(name)
			covered[name] = true
		}
	}
	return defs
}
