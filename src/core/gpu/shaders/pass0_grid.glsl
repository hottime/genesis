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

const int GRID_DIM = 128;
const float CELL_SIZE = 36.0;
const uint MAX_PER_CELL = 64u;

uint get_cell_hash(vec2 pos) {
	int cx = clamp(int(floor(pos.x / CELL_SIZE)) + 64, 0, GRID_DIM - 1);
	int cy = clamp(int(floor(pos.y / CELL_SIZE)) + 64, 0, GRID_DIM - 1);
	return uint(cy * GRID_DIM + cx);
}

void main() {
	uint i = gl_GlobalInvocationID.x;
	uint total_count = uint(params.solar_dt_count.w + 0.5);
	if (i >= total_count) {
		return;
	}

	uint cell_id = get_cell_hash(in_p[i].pos);
	uint slot = atomicAdd(cell_counts[cell_id], 1u);
	if (slot < MAX_PER_CELL) {
		cell_indices[cell_id * MAX_PER_CELL + slot] = i;
	}
}
