// SPDX-License-Identifier: GPL-3.0-or-later
// Skin, faces and hair for the drivers and the crowd. `p` is metres from the
// middle of the head, facing -Z, as PersonShape sculpts it. `soft` is about a
// pixel in metres: lines fade out before they can shimmer.

float person_spot(vec2 at, vec2 size, float soft) {
	// Smaller than a pixel, it's a share of one.
	vec2 real = max(size, vec2(soft * 0.4));
	float blur = clamp(soft * 0.4 / min(real.x, real.y), 0.02, 0.9);
	return (1.0 - smoothstep(1.0 - blur, 1.0 + blur, length(at / real))) * clamp(size.x * size.y / (real.x * real.y), 0.0, 1.0);
}

// `stubble` 0-1, `age` 0-1, `shout` 0-1 opens the mouth.
vec3 person_face(vec3 p, vec3 skin, vec3 hair, float stubble, float age, float shout, float blink, float soft) {
	vec2 at = vec2(abs(p.x), p.y);
	float front = smoothstep(-0.03, -0.055, p.z);
	float fine = clamp(1.4 - soft * 420.0, 0.0, 1.0);
	// Blood under the skin: nose, cheeks, ears; more of it on the sunburnt.
	float flush = exp(-dot((at - vec2(0.044, -0.03)) * 48.0, (at - vec2(0.044, -0.03)) * 48.0)) * 0.7 + exp(-dot((at - vec2(0.0, -0.042)) * 62.0, (at - vec2(0.0, -0.042)) * 62.0))
		+ smoothstep(0.07, 0.078, at.x) * 0.7;
	vec3 color = skin * mix(vec3(1.0), vec3(1.12, 0.8, 0.74), clamp(flush, 0.0, 1.0) * front + smoothstep(0.07, 0.078, at.x) * 0.5);
	// Shade in the sockets, beside the nose and under the lip.
	color *= 1.0 - 0.3 * front * exp(-dot((at - vec2(0.03, 0.006)) * vec2(52.0, 85.0), (at - vec2(0.03, 0.006)) * vec2(52.0, 85.0)));
	color *= 1.0 - 0.25 * front * exp(-dot((at - vec2(0.0, -0.0865)) * vec2(60.0, 220.0), (at - vec2(0.0, -0.0865)) * vec2(60.0, 220.0)));
	// Lines: from the nose past the mouth, on the brow, at the eyes.
	float fold = abs(at.x - mix(0.019, 0.034, clamp((-0.045 - at.y) / 0.03, 0.0, 1.0)));
	color *= 1.0 - (0.12 + 0.3 * age) * fine * front * (1.0 - smoothstep(0.0, 0.004, fold)) * step(at.y, -0.043) * step(-0.08, at.y);
	float brow_lines = smoothstep(0.6, 1.0, sin(at.y * 760.0 + at.x * 14.0));
	color *= 1.0 - 0.28 * age * fine * front * brow_lines * step(0.035, at.y) * step(at.y, 0.068) * step(at.x, 0.045);
	// Beard shadow.
	float jaw = smoothstep(-0.036, -0.054, at.y + 0.4 * max(0.0, 0.03 - at.x) - 0.9 * max(0.0, at.x - 0.05)) * smoothstep(0.045, 0.0, p.z) * smoothstep(-0.14, -0.118, at.y);
	float lips_clear = 1.0 - person_spot(at - vec2(0.0, -0.0705), vec2(0.027, 0.011), 0.003);
	color = mix(color, mix(hair, skin * 0.45, 0.35), jaw * lips_clear * stubble);
	// Lips and the line between them.
	float bow = at.y + 0.0708 + 0.0016 * cos(min(at.x * 190.0, 3.1));
	float lips = person_spot(vec2(at.x, bow), vec2(0.0245, 0.0072 * (1.0 - at.x * 12.0)), soft + 0.0012) * front;
	color = mix(color, skin * vec3(0.92, 0.55, 0.5), lips * 0.75);
	float open = mix(0.0011, 0.0125, shout);
	color = mix(color, vec3(0.05, 0.012, 0.01), front * person_spot(vec2(at.x, bow + 0.004 * shout), vec2(0.0225 - 0.005 * shout, max(open, soft * 0.5)), soft) * mix(0.75, 1.0, shout));
	color = mix(color, vec3(0.62, 0.6, 0.54), front * shout * fine * step(abs(bow - 0.0045), 0.0024) * step(at.x, 0.013));
	color = mix(color, skin * 0.16, 0.85 * fine * front * person_spot(at - vec2(0.0068, -0.0515), vec2(0.0036, 0.0022), soft));
	// Eyes.
	vec2 eye = at - vec2(0.0318, 0.0035);
	float lid = mix(0.0062, 0.0042, age) * (1.0 - blink);
	float white = person_spot(eye - vec2(0.0, -0.0004), vec2(0.0142, max(lid, 0.0004)), soft) * front;
	color = mix(color, vec3(0.62, 0.58, 0.54), white);
	vec2 pupil = eye + vec2(0.0008, -0.0003);
	color = mix(color, mix(vec3(0.07, 0.035, 0.015), vec3(0.06, 0.13, 0.19), step(0.5, fract(age * 7.3))), white * person_spot(pupil, vec2(0.0062), soft));
	color = mix(color, vec3(0.004), white * person_spot(pupil, vec2(0.0028), soft));
	color = mix(color, vec3(0.9), white * fine * person_spot(pupil - vec2(0.0018, 0.0022), vec2(0.0011), soft));
	float lash = abs(eye.y - lid * sqrt(max(0.0, 1.0 - eye.x * eye.x / 0.00021)));
	color = mix(color, vec3(0.03, 0.018, 0.012), front * 0.85 * step(abs(eye.x), 0.0145) * (1.0 - smoothstep(0.0008, 0.0018 + soft, lash)));
	// Brows.
	float arch = 0.0205 + 0.0035 * sin((at.x - 0.012) * 75.0);
	float bristle = 1.0 - smoothstep(0.0022, 0.0042 + soft, abs(at.y - arch));
	return mix(color, hair * 0.8, front * 0.85 * bristle * step(0.012, at.x) * step(at.x, 0.05));
}

// Strands running down from the crown.
vec3 person_hair(vec3 p, vec3 hair, float soft) {
	float around = atan(p.x, p.z);
	float strands = sin(around * 74.0 + p.y * 38.0 + sin(p.y * 90.0) * 1.3) * 0.5 + sin(around * 31.0 - p.y * 55.0) * 0.5;
	float fine = clamp(1.5 - soft * 260.0, 0.15, 1.0);
	float ends = mix(1.0, 1.35, smoothstep(-0.05, -0.2, p.y));  // bleached by the sun
	return hair * (1.0 + 0.55 * strands * fine) * ends;
}

// What people wear, painted on. `p` is metres from the hips. Cuts: 0 T-shirt,
// 1 flannel, 2 flannel open over a T-shirt, 3 printed T-shirt, 4 tank top,
// 5 denim waistcoat, 6 dungarees, 7 striped T-shirt.
float person_plaid(vec2 at, float soft) {
	vec2 wide = smoothstep(vec2(0.42), vec2(0.5), abs(fract(at * 13.0) - 0.5) * 2.0);
	vec2 thin = 1.0 - smoothstep(vec2(0.05), vec2(0.1), abs(fract(at * 13.0 + 0.5) - 0.5) * 2.0);
	return mix(0.5, (wide.x + wide.y) * 0.5, clamp(1.6 - soft * 40.0, 0.0, 1.0)) + 0.35 * (thin.x + thin.y) * clamp(1.3 - soft * 110.0, 0.0, 1.0);
}

vec3 person_shirt(int cut, vec3 p, vec3 cloth, vec3 second, vec3 skin, float soft) {
	float x = abs(p.x);
	bool front = p.z < 0.02;
	float fine = clamp(1.4 - soft * 200.0, 0.0, 1.0);
	vec3 color = cloth;
	vec3 denim = vec3(0.045, 0.085, 0.17) * (0.8 + 0.5 * second.r);
	if (cut == 1 || cut == 2) {
		color = mix(cloth, second * 0.6 + cloth * 0.1, clamp(person_plaid(p.xy + vec2(0.0, p.z * 0.3), soft), 0.0, 1.0));
		if (front && cut == 1) {
			color *= 1.0 - 0.35 * fine * (1.0 - smoothstep(0.001, 0.003, abs(x - 0.014)));
			color = mix(color, vec3(0.6), fine * person_spot(vec2(p.x, mod(p.y, 0.075) - 0.037), vec2(0.005), soft));
		} else if (front) {
			float gap = 0.035 + 0.06 * p.y + 0.008 * sin(p.y * 40.0);
			vec3 under = vec3(0.5, 0.49, 0.46) * mix(0.75, 1.0, smoothstep(0.0, 0.03, gap - x));
			color = mix(under, color, smoothstep(gap - soft, gap + soft, x));
		}
	} else if (cut == 3 && front) {
		// A car number in a ring, or lettering nobody can read.
		vec2 at = (p.xy - vec2(0.0, 0.35)) / 0.075;
		float ring = 1.0 - smoothstep(0.07, 0.13, abs(length(at * vec2(0.8, 1.0)) - 0.8));
		float word = step(abs(at.y), 0.24) * step(abs(at.x), 1.25) * step(0.32, fract(at.x * 2.7 + 0.1 * floor(at.y * 5.0)));
		color = mix(color, second, 0.85 * clamp(max(ring, word), 0.0, 1.0));
	} else if (cut == 4) {
		float strap = step(0.052, x) * step(x, 0.1);
		float covered = max(strap, step(p.y, x < 0.076 ? 0.405 - 0.03 * (1.0 - x / 0.076) * (front ? 1.0 : 0.3) : 0.37 - 0.5 * (x - 0.1)));
		color = mix(skin, cloth, covered);
	} else if (cut == 5) {
		float gap = 0.05 + 0.05 * p.y;
		float vest = front ? smoothstep(gap - soft, gap + soft, x) : 1.0;
		float seam = fine * (1.0 - smoothstep(0.001, 0.003, min(abs(p.y - 0.385), abs(x - gap - 0.012))));
		float patch_ = front ? step(max(abs(x - 0.115), abs(p.y - 0.34)), 0.026) : 1.0 - smoothstep(0.08, 0.083, length(p.xy - vec2(0.0, 0.33)));
		vec3 jean = mix(denim, vec3(0.4, 0.26, 0.09), seam * 0.6);
		color = mix(cloth, mix(jean, second, patch_ * 0.8), vest);
	} else if (cut == 6) {
		float bib = front ? step(x, 0.105 - 0.05 * max(0.0, p.y - 0.25)) * step(p.y, 0.375) : step(p.y, 0.2 + max(0.0, 0.08 - x));
		float strap = (1.0 - smoothstep(0.018, 0.02, abs(x - 0.08))) * step(0.15, p.y);
		float buckle = front ? fine * step(max(abs(x - 0.08), abs(p.y - 0.37)), 0.014) : 0.0;
		float pocket = front ? fine * (1.0 - smoothstep(0.0015, 0.0035, abs(max(x - 0.055, abs(p.y - 0.27) - 0.045)))) : 0.0;
		color = mix(color, mix(denim, vec3(0.4, 0.26, 0.09), pocket * 0.6), max(max(bib, strap), step(p.y, 0.05)));
		color = mix(color, vec3(0.45, 0.4, 0.28), buckle);
	} else if (cut == 7) {
		color = mix(cloth, second, step(0.55, fract(p.y * 16.0)) * clamp(1.6 - soft * 40.0, 0.4, 1.0));
	}
	// Creases, deeper toward the waist.
	float crease = sin(p.y * 70.0 + p.x * 38.0 + 3.0 * sin(p.x * 21.0 + p.z * 17.0)) * sin(p.y * 23.0 - p.x * 31.0 + p.z * 13.0);
	return color * (1.0 + 0.13 * crease * mix(1.0, 0.45, smoothstep(0.1, 0.4, p.y)));
}

// An arm, `along` from shoulder 0 to wrist 1; the sleeve ends at `sleeve`.
vec3 person_arm(int cut, vec3 p, float along, float sleeve, vec3 cloth, vec3 second, vec3 skin, float ink, float soft) {
	vec3 color = skin;
	// Tattoos gone green, and forearms that saw more sun than shoulders.
	vec2 skin_at = vec2(p.x + p.z * 0.7, along * 0.55) * 60.0;
	vec2 swirl = skin_at + 1.6 * vec2(sin(skin_at.y * 1.7 + 1.0), sin(skin_at.x * 1.3 + skin_at.y));
	// Outlines with a little shading in them, in patches.
	float form = sin(swirl.x * 1.4) * sin(swirl.y * 1.1);
	float lines = (1.0 - smoothstep(0.05, 0.2 + soft * 30.0, abs(form))) + 0.35 * step(0.35, form);
	lines *= smoothstep(-0.25, 0.15, sin(skin_at.y * 0.33 + 1.2) + 0.4 * sin(skin_at.x * 0.8));
	color = mix(color, skin * vec3(0.22, 0.32, 0.34), ink * clamp(lines, 0.0, 1.0) * step(0.12, along) * step(along, 0.92) * 0.75);
	color *= mix(vec3(1.04, 1.02, 1.0), vec3(0.94, 0.86, 0.82), smoothstep(0.25, 0.45, along));
	float worn = 1.0 - smoothstep(sleeve - 0.004, sleeve + 0.004, along);
	vec3 stuff_color = cloth;
	if (cut == 1 || cut == 2) {
		stuff_color = mix(cloth, second * 0.6 + cloth * 0.1, clamp(person_plaid(vec2(p.x + p.z * 0.6, along * 0.55), soft), 0.0, 1.0));
	} else if (cut == 7) {
		stuff_color = mix(cloth, second, step(0.55, fract(along * 9.0)));
	}
	stuff_color *= 1.0 + 0.08 * sin(along * 120.0 + p.z * 60.0) * sin(along * 47.0 + p.x * 50.0);
	stuff_color *= 1.0 - 0.3 * smoothstep(0.02, 0.0, abs(along - sleeve + 0.025) - 0.002);
	color *= 1.0 - 0.45 * smoothstep(0.035, 0.0, along - sleeve) * step(0.02, sleeve);
	return mix(color, stuff_color, worn);
}

// Jeans faded on the thighs, or work trousers.
vec3 person_trousers(vec3 cloth, vec3 p, float along, float soft) {
	float fade = smoothstep(0.1, 0.3, along) * smoothstep(0.62, 0.4, along);
	// Bunched at the hip, knee and ankle, smooth between.
	float bunched = exp(-pow((along - 0.5) * 11.0, 2.0)) + exp(-pow((along - 0.97) * 9.0, 2.0)) + 0.6 * exp(-pow(along * 7.0, 2.0));
	float crease = sin(along * 95.0 + p.x * 70.0 + 2.5 * sin(p.x * 45.0 + along * 13.0)) * bunched + 0.35 * sin(p.x * 60.0 + p.z * 35.0 + along * 20.0);
	return (cloth + vec3(0.05, 0.06, 0.075) * fade) * (1.0 + 0.15 * crease);
}

// Where the cars nearest the stand are (world), and in w: 0 nobody's looking,
// 1 they're there, up to 2 they're going flat out. CrowdAudio sets it.
global uniform vec4 dh_watched;

// 0-1: how close to someone in the stand the cars are roaring past.
float person_rush(mat4 model) {
	return smoothstep(36.0, 14.0, distance(model[3].xz, dh_watched.xz)) * clamp(dh_watched.w - 1.0, 0.0, 1.0);
}

// Which way someone in the stand is looking, radians off the track: they all
// follow the cars, each a little out of step.
float person_gaze(float time, float who, mat4 model) {
	vec3 toward = transpose(mat3(model)) * (dh_watched.xyz - model[3].xyz);
	float cars = clamp(atan(toward.x, -toward.z), -1.2, 1.2);
	float own = fract(sin(who * 91.7 + 14.0 * 17.3) * 4375.85);
	float idle = 0.4 * sin(time * 0.45 + who * 1.5) + 0.35 * sin(time * mix(0.2, 0.6, own) + who * 70.0);
	// One in six is busy with something else.
	return mix(idle, cars + idle * 0.2, min(dh_watched.w, 1.0) * step(0.17, own));
}
