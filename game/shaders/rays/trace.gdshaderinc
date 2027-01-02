// SPDX-License-Identifier: GPL-3.0-or-later
// Traces a reflected ray per pixel and a bounced one for every other pixel,
// taking turns: bounced light is soft, and averaged over many of both. The
// results are what the ray saw less the sky light Godot already put there, so
// a ray that reaches the sky changes nothing. Alpha is 1 where one was sent.
//
// To send fewer, it's run three times: shiny things' surfaces and sharp mirrors
// for every pixel, matt surfaces and dull mirrors for every other one, bounced
// light for one in four; fewer still when RayPace asks. The last two are smaller runs rather than full ones that skip pixels: the card
// does pixels in blocks, and a block takes as long as its slowest.
layout(set = 0, binding = 1) uniform accelerationStructureEXT scene;

struct Thing {
	vec4 surface; // rgb colour, w metal
	vec4 glow;    // rgb emitted light, w first triangle (uint bits)
};
layout(set = 0, binding = 2, std430) restrict readonly buffer Things { Thing things[]; };
layout(set = 0, binding = 3, std430) restrict readonly buffer Triangles { uvec2 triangles[]; };
layout(set = 0, binding = 4) uniform sampler2D screen;
layout(set = 0, binding = 5) uniform sampler2D screen_depth;
layout(set = 0, binding = 6) uniform sampler2D screen_normal;
layout(set = 0, binding = 7) uniform sampler2D sky_panorama;
layout(set = 0, binding = 8, rgba16f) uniform restrict writeonly image2D mirror_out;
layout(set = 0, binding = 9, rgba16f) uniform restrict writeonly image2D bounce_out;
layout(set = 0, binding = 10, rgba8) uniform restrict writeonly image2D surface_out;
layout(push_constant) uniform Part { ivec4 part; }; // x: one of these

const int ALL = 0; // in one go
const int SHARP = 1;
const int HALF = 2;
const int BOUNCED = 3;

const float MIRROR_REACH = 160.0;
const float BOUNCE_REACH = 14.0;
const float MIRROR_CAP = 24.0; // stray bright rays would sparkle
const float BOUNCE_CAP = 6.0;
const float SKY_CAP = 2.5; // times the sky's energy: 0.5 at night
const float SUN_REACH = 120.0; // the grandstand is the tallest thing about

const uint SOLID = 0x01; // as in ray_scene.gd

uint state;

float random() {
	state = state * 747796405u + 2891336453u;
	uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
	return float((word >> 22u) ^ word) * (1.0 / 4294967296.0);
}

vec3 sky_light(vec3 dir) {
	vec2 uv = vec2(atan(dir.x, -dir.z) / (2.0 * PI), acos(clamp(dir.y, -1.0, 1.0)) / PI);
	// The moon in the picture is far brighter than anything a stray ray should
	// add or take away; the scene has a light of its own for it.
	// All channels alike, or a bright blue sky would leave blue behind.
	vec3 light = textureLod(sky_panorama, vec2(fract(uv.x), uv.y), 0.0).rgb;
	light *= min(1.0, SKY_CAP / max(max(light.r, max(light.g, light.b)), 1e-4)) * frame.sky.x;
	return mix(light, frame.ground.rgb, frame.ground.w * smoothstep(0.0, -0.06, dir.y)); // as lowered_sky
}

// Roughly the sky's light on a surface facing `n`: a few directions, weighed
// as a matt surface does.
vec3 open_sky(vec3 n) {
	vec3 side = normalize(abs(n.y) < 0.9 ? cross(n, vec3(0.0, 1.0, 0.0)) : cross(n, vec3(1.0, 0.0, 0.0)));
	vec3 up = cross(side, n);
	vec3 light = sky_light(n) + sky_light(normalize(n + side)) + sky_light(normalize(n - side));
	return (light + sky_light(normalize(n + up)) + sky_light(normalize(n - up))) * 0.2;
}

vec3 unfold(uint bits) {
	vec2 f = unpackSnorm2x16(bits);
	vec3 n = vec3(f, 1.0 - abs(f.x) - abs(f.y));
	if (n.z < 0.0) {
		n.xy = (1.0 - abs(n.yx)) * vec2(n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
	}
	return normalize(n);
}

bool blocked(vec3 from, vec3 dir, float reach) {
	rayQueryEXT q;
	rayQueryInitializeEXT(q, scene, gl_RayFlagsOpaqueEXT | gl_RayFlagsTerminateOnFirstHitEXT, SOLID, from, 0.02, dir, reach);
	while (rayQueryProceedEXT(q)) {}
	return rayQueryGetIntersectionTypeEXT(q, true) != gl_RayQueryCommittedIntersectionNoneEXT;
}

// Light from one lamp on a surface at `at`, shadows aside (as Godot's
// SpotLight3D works it out).
vec3 lamp_light(int i, vec3 at, vec3 normal) {
	Light lamp = frame.lights[i];
	vec3 away = lamp.place.xyz - at;
	float d = length(away);
	vec3 dir = away / max(d, 0.001);
	float edge = d / lamp.place.w;
	edge *= edge;
	float near = max(1.0 - edge * edge, 0.0);
	float fall = near * near * pow(max(d, 0.0001), -lamp.color.w);
	float off = max((1.0 - max(dot(-dir, lamp.beam.xyz), lamp.beam.w)) / (1.0 - lamp.beam.w), 0.0001);
	return lamp.color.rgb * fall * (1.0 - off) * max(dot(normal, dir), 0.0);
}

// Sunlight or moonlight at a point, through one shadow ray.
vec3 sunlit(vec3 at, vec3 normal) {
	float facing = dot(normal, frame.sun.xyz);
	if (facing <= 0.0 || luminance(frame.sunlight.rgb) <= 0.0 || blocked(at + normal * 0.03, frame.sun.xyz, SUN_REACH)) {
		return vec3(0.0);
	}
	return frame.sunlight.rgb * facing;
}

// Lamplight at a point: one lamp, picked by how much each would give, and one
// shadow ray to it. Averages out to all of them.
vec3 lamplit(vec3 at, vec3 normal) {
	int lamps = int(frame.depth.w);
	float total = 0.0;
	float picked_weight = 0.0;
	vec3 picked = vec3(0.0);
	int index = -1;
	for (int i = 0; i < lamps; i++) {
		vec3 light = lamp_light(i, at, normal);
		float w = luminance(light);
		if (w <= 0.0) {
			continue;
		}
		total += w;
		if (random() * total < w) {
			index = i;
			picked = light;
			picked_weight = w;
		}
	}
	if (index < 0) {
		return vec3(0.0);
	}
	vec3 away = frame.lights[index].place.xyz - at;
	float d = length(away);
	if (blocked(at + normal * 0.03, away / d, d - 1.2)) { // short of the lamp's own housing
		return vec3(0.0);
	}
	return picked * total / picked_weight;
}

// What a ray sees. `found` is false if that's only the sky.
vec3 look(vec3 from, vec3 dir, float reach, out bool found) {
	rayQueryEXT q;
	rayQueryInitializeEXT(q, scene, gl_RayFlagsOpaqueEXT, SOLID, from, 0.0, dir, reach);
	while (rayQueryProceedEXT(q)) {}
	found = rayQueryGetIntersectionTypeEXT(q, true) != gl_RayQueryCommittedIntersectionNoneEXT;
	if (!found) {
		return vec3(0.0);
	}
	Thing thing = things[rayQueryGetIntersectionInstanceCustomIndexEXT(q, true)];
	uvec2 triangle = triangles[floatBitsToUint(thing.glow.w) + rayQueryGetIntersectionPrimitiveIndexEXT(q, true)];
	vec3 at = from + dir * rayQueryGetIntersectionTEXT(q, true);
	vec3 normal = normalize(mat3(rayQueryGetIntersectionObjectToWorldEXT(q, true)) * unfold(triangle.x));
	if (dot(normal, dir) > 0.0) {
		normal = -normal;
	}
	// On screen already? Then that's exactly how it looks.
	vec3 v = (frame.to_view * vec4(at, 1.0)).xyz;
	if (v.z < -0.1) {
		vec2 uv = (v.xy * frame.lens.xy / -v.z - frame.lens.zw) * 0.5 + 0.5;
		if (all(greaterThan(uv, vec2(0.002))) && all(lessThan(uv, vec2(0.998)))) {
			float seen = distance_ahead(textureLod(screen_depth, uv, 0.0).r);
			vec3 facing = mat3(frame.to_world) * unpack_normal(textureLod(screen_normal, uv, 0.0));
			if (abs(seen + v.z) < 0.06 - v.z * 0.006 && dot(facing, normal) > 0.3) {
				return textureLod(screen, uv, 0.0).rgb;
			}
		}
	}
	vec4 paint = unpackUnorm4x8(triangle.y);
	vec3 color = thing.surface.rgb * paint.rgb;
	return thing.glow.rgb * paint.rgb * paint.a + color * (sunlit(at, normal) + lamplit(at, normal) + sky_light(normal) * frame.sky.y);
}

// A microfacet that a surface this rough could show to `v` (GGX, visible
// normals only; tangent space).
vec3 facet(vec3 v, float a) {
	vec3 h = normalize(vec3(a * v.xy, v.z));
	float side = dot(h.xy, h.xy);
	vec3 t1 = side > 0.0 ? vec3(-h.y, h.x, 0.0) / sqrt(side) : vec3(1.0, 0.0, 0.0);
	vec3 t2 = cross(h, t1);
	float r = sqrt(random() * 0.85); // the long tail is mostly noise
	float phi = 2.0 * PI * random();
	float p1 = r * cos(phi);
	float s = 0.5 * (1.0 + h.z);
	float p2 = mix(sqrt(1.0 - p1 * p1), r * sin(phi), s);
	vec3 n = p1 * t1 + p2 * t2 + sqrt(max(0.0, 1.0 - p1 * p1 - p2 * p2)) * h;
	return normalize(vec3(a * n.xy, max(n.z, 0.0)));
}

mat3 basis_round(vec3 n) {
	float s = n.z >= 0.0 ? 1.0 : -1.0;
	float a = -1.0 / (s + n.z);
	float b = n.x * n.y * a;
	return mat3(vec3(1.0 + s * n.x * n.x * a, s * b, -s * n.x), vec3(b, s + n.y * n.y * a, -n.y), n);
}

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(mirror_out);
	int now = int(frame.depth.z);
	if (part.x == HALF) {
		pixel = frame.sky.w > QUARTER ? pixel * 2 + turn_of_four(now) : ivec2(pixel.x * 2 + turn_of_row(pixel.y), pixel.y);
	} else if (part.x == BOUNCED) {
		if (frame.sky.w > EIGHTH) {
			pixel.y = pixel.y * 2 + ((pixel.x + (now >> 2)) & 1); // every other 2x2
		}
		pixel = pixel * 2 + turn_of_four(now);
	}
	if (any(greaterThanEqual(pixel, size))) {
		return;
	}
	state = uint(pixel.x) * 1973u + uint(pixel.y) * 9277u + uint(frame.depth.z) * 26699u + uint(part.x) * 7919u;
	random();
	vec4 mirror = vec4(0.0);
	vec4 bounce = vec4(0.0);
	vec4 surface = vec4(0.3, 0.3, 0.3, 0.0);
	bool shiny = false;
	bool dull = false;
	float raw = texelFetch(screen_depth, pixel, 0).r;
	if (raw > 0.0) {
		vec2 uv = (vec2(pixel) + 0.5) / vec2(size);
		vec4 packed = texelFetch(screen_normal, pixel, 0);
		float roughness = unpack_roughness(packed);
		vec3 eye = frame.to_world[3].xyz;
		vec3 at = (frame.to_world * vec4(view_position(uv, distance_ahead(raw)), 1.0)).xyz;
		vec3 n = normalize(mat3(frame.to_world) * unpack_normal(packed));
		float far = length(at - eye);
		vec3 dir = (at - eye) / far;

		shiny = mirror_share(roughness) > 0.0;
		dull = shiny && roughness >= SHARP_MIRROR;
		if (part.x == ALL || (part.x == SHARP && shiny) || (part.x == HALF && !shiny)) {
			// What is this pixel made of? Ask with a short ray through it.
			rayQueryEXT q;
			float slack = 0.05 + far * 0.004;
			rayQueryInitializeEXT(q, scene, gl_RayFlagsOpaqueEXT, 0xff, eye, max(far - slack, 0.0), dir, far + slack);
			while (rayQueryProceedEXT(q)) {}
			if (rayQueryGetIntersectionTypeEXT(q, true) != gl_RayQueryCommittedIntersectionNoneEXT) {
				Thing thing = things[rayQueryGetIntersectionInstanceCustomIndexEXT(q, true)];
				uint first = floatBitsToUint(thing.glow.w);
				vec4 paint = unpackUnorm4x8(triangles[first + rayQueryGetIntersectionPrimitiveIndexEXT(q, true)].y);
				surface = vec4(thing.surface.rgb * paint.rgb, thing.surface.w);
			}
			// That's the thing's average. A pixel in the shade shows how much of the
			// sky it really gives back; taking away more would leave it blue-black.
			vec3 most = texelFetch(screen, pixel, 0).rgb / max(open_sky(n) * frame.sky.y, vec3(1e-3));
			surface.rgb *= mix(min(luminance(most) / max(luminance(surface.rgb), 1e-3), 1.0), 1.0, surface.a);
		}

		vec3 from = at + n * (0.012 + far * 0.0008);
		mat3 around = basis_round(n);
		bool found;
		mirror.a = part.x == SHARP && dull ? 0.0 : 1.0;
		if (shiny && mirror.a > 0.0 && (part.x <= SHARP || (part.x == HALF && dull))) {
			vec3 v = -dir * around;
			v.z = max(v.z, 0.02);
			vec3 h = around * facet(normalize(v), max(roughness * roughness, 0.0005));
			vec3 out_dir = reflect(dir, h);
			if (dot(out_dir, n) < 0.01) {
				out_dir = normalize(out_dir + n * (0.02 - dot(out_dir, n)));
			}
			vec3 seen = look(from, out_dir, MIRROR_REACH, found);
			if (found) {
				mirror.rgb = min(seen, vec3(MIRROR_CAP)) - sky_light(out_dir);
			}
		}
		if (part.x == BOUNCED || (part.x == ALL && ((pixel.x + pixel.y + now) & 1) == 0)) {
			bounce.a = 1.0;
			float r = sqrt(random());
			float phi = 2.0 * PI * random();
			vec3 up = around * vec3(r * cos(phi), r * sin(phi), sqrt(max(1.0 - r * r, 0.0)));
			vec3 seen = look(from, up, BOUNCE_REACH, found);
			if (found) {
				bounce.rgb = min(seen, vec3(BOUNCE_CAP)) - sky_light(up) * frame.sky.y;
			}
		}
	}
	// Each of the three only writes what it found out.
	if (part.x <= SHARP || (part.x == HALF && dull)) {
		imageStore(mirror_out, pixel, vec4(sound(mirror.rgb), mirror.a));
	}
	if (part.x != HALF) {
		imageStore(bounce_out, pixel, vec4(sound(bounce.rgb), bounce.a));
	}
	if (part.x <= SHARP || (part.x == HALF && !shiny)) {
		imageStore(surface_out, pixel, surface);
	}
}
