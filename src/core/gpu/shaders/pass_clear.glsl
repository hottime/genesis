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

void main() {
	uint idx = gl_GlobalInvocationID.x;
	if (idx < 16384u) {
		cell_counts[idx] = 0u;
	}
}
