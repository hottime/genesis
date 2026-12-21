#[compute]
#version 450

layout(local_size_x = 128, local_size_y = 1, local_size_z = 1) in;

struct Particle {
	vec2 pos;
	vec2 vel;
	vec2 force;
	float temp;
	float energy;
	int type_id;
	int lineage_id;
	int polarity;
	float potential;
	float mass;
	float radius;
	float melt_point;
	float boil_point;
};

layout(set = 0, binding = 0, std430) buffer BufferA {
	Particle in_p[];
};

layout(set = 0, binding = 1, std430) buffer BufferB {
	Particle out_p[];
};

layout(set = 0, binding = 2, std140) uniform SimParams {
	vec4 com_mass_grav;
	vec4 solar_dt_count;
} params;

layout(set = 0, binding = 3, std430) buffer GridCounts {
	uint cell_counts[];
};

layout(set = 0, binding = 4, std430) buffer GridIndices {
	uint cell_indices[];
};

float decode_metabolism(int dna) {
	int gene = dna & 0xFF;
	return mix(0.55, 1.45, float(gene) / 255.0);
}

float decode_heat_tolerance(int dna) {
	int gene = (dna >> 16) & 0xFF;
	return mix(-100.0, 280.0, float(gene) / 255.0);
}

float decode_absorption(int dna) {
	int gene = (dna >> 24) & 0x7F;
	return mix(0.65, 1.45, float(gene) / 127.0);
}

void main() {
	uint i = gl_GlobalInvocationID.x;
	uint total_count = uint(params.solar_dt_count.w + 0.5);
	if (i >= total_count) {
		return;
	}

	Particle p = out_p[i];
	if (p.potential < -500.0) {
		in_p[i] = p;
		return;
	}

	vec2 com = params.com_mass_grav.xy;
	float solar_angle = params.solar_dt_count.x;
	float solar_intensity = params.solar_dt_count.y;
	float dt = params.solar_dt_count.z;

	float dist_com = distance(p.pos, com);

	if (p.type_id == 7) {
		p.temp = min(4200.0, p.temp + 35.0 * dt);
	}

	// 행성 충돌 후에도 지각이 적정 온도로 빠르게 안정화되도록 복사 냉각 보정
	if (dist_com > 80.0) {
		float alt_ratio = clamp((dist_com - 80.0) / 420.0, 0.15, 1.0);
		p.temp = max(255.0, p.temp - (22.0 * alt_ratio) * dt);
	}

	if (p.type_id == 3 || p.type_id == 1) {
		float depth_factor = clamp((dist_com - 40.0) / 280.0, 0.25, 1.0);
		vec2 solar_dir = vec2(cos(solar_angle), sin(solar_angle));
		vec2 radial = (dist_com > 0.01) ? ((p.pos - com) / dist_com) : vec2(0.0, -1.0);
		float angle_factor = max(0.0, dot(radial, solar_dir));
		float flux = solar_intensity * depth_factor * (0.55 + 0.45 * angle_factor);

		p.potential += flux * 2.5 * dt;
		float abs_mult = (p.lineage_id > 0) ? decode_absorption(p.lineage_id) : 1.0;
		p.energy = min(60.0, p.energy + flux * 3.0 * abs_mult * dt);
	}
	p.potential *= pow(0.2, dt);

	if (p.lineage_id > 0) {
		float meta_rate = decode_metabolism(p.lineage_id);
		float heat_tol = decode_heat_tolerance(p.lineage_id);
		p.energy -= (0.022 * meta_rate) * dt;
		p.temp += (0.012 * meta_rate) * dt;

		if (p.temp >= 270.0 && p.temp <= 520.0) {
			p.energy = min(45.0, p.energy + 0.65 * dt);
		}

		if (p.energy <= 0.0 || p.temp > (p.melt_point + heat_tol)) {
			p.energy = max(0.0, p.energy);
			p.lineage_id = 0;
			p.polarity = 0;
		}
	} else {
		if (p.temp >= 260.0 && p.temp <= 620.0) {
			p.energy = min(35.0, p.energy + 1.5 * dt);
		}
	}

	float safe_dt = clamp(dt, 0.001, 0.033);
	p.vel += (p.force / max(p.mass, 0.2)) * safe_dt;
	p.vel *= pow(0.82, safe_dt);

	float speed = length(p.vel);
	if (speed > 280.0) {
		p.vel = (p.vel / speed) * 280.0;
	}

	p.pos += p.vel * safe_dt;

	float dist_after = distance(p.pos, com);
	if (isnan(p.pos.x) || isnan(p.pos.y) || dist_after > 850.0) {
		if (isnan(p.pos.x) || isnan(p.pos.y)) {
			p.pos = com;
			p.vel = vec2(0.0);
		} else {
			p.potential = -999.0;
			p.lineage_id = 0;
			p.polarity = 0;
			p.vel = vec2(0.0);
		}
	}

	in_p[i] = p;
}
