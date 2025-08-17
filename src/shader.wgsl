// shader.wgsl - Complex Glass Scene with Multiple Shapes and Light Sources

// ============================================================================
// UNIFORM STRUCTURES
// ============================================================================

struct GlobalUniforms {
    time: f32,
    delta_time: f32,
    frame_count: u32,
    _padding1: u32,
    resolution: vec2<f32>,
    mouse_position: vec2<f32>,
}

struct CameraUniforms {
    position: vec3<f32>,
    _padding1: u32,
    look_at: vec3<f32>,
    _padding2: u32,
    fov: f32,
    near_plane: f32,
    far_plane: f32,
    _padding3: u32,
}

@group(0) @binding(0) var<uniform> global: GlobalUniforms;
@group(1) @binding(0) var<uniform> camera: CameraUniforms;

// ============================================================================
// VERTEX SHADER
// ============================================================================

struct VertexOutput {
    @builtin(position) position: vec4<f32>,
}

@vertex
fn vs_main(@location(0) position: vec2<f32>) -> VertexOutput {
    var output: VertexOutput;
    output.position = vec4<f32>(position, 0.0, 1.0);
    return output;
}

// ============================================================================
// PHYSICS CONSTANTS & MATERIAL PROPERTIES
// ============================================================================

const IOR_AIR: f32 = 1.0;
const IOR_GLASS: f32 = 1.52;
const IOR_CRYSTAL: f32 = 1.76;
const IOR_DIAMOND: f32 = 2.42;
const PI: f32 = 3.14159265359;

struct Light {
    position: vec3<f32>,
    color: vec3<f32>,
    intensity: f32,
}

struct Material {
    ior: f32,
    absorption: vec3<f32>,
    roughness: f32,
}

// ============================================================================
// SDF PRIMITIVES & OPERATIONS
// ============================================================================

fn sdf_sphere(p: vec3<f32>, radius: f32) -> f32 {
    return length(p) - radius;
}

fn sdf_box(p: vec3<f32>, b: vec3<f32>) -> f32 {
    let q = abs(p) - b;
    return length(max(q, vec3<f32>(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0);
}

fn sdf_torus(p: vec3<f32>, t: vec2<f32>) -> f32 {
    let q = vec2<f32>(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

fn sdf_octahedron(p: vec3<f32>, s: f32) -> f32 {
    let abs_p = abs(p);
    return (abs_p.x + abs_p.y + abs_p.z - s) * 0.57735027;
}

// SDF operations
fn sdf_union(d1: f32, d2: f32) -> f32 {
    return min(d1, d2);
}

fn sdf_smooth_union(d1: f32, d2: f32, k: f32) -> f32 {
    let h = clamp(0.5 + 0.5 * (d2 - d1) / k, 0.0, 1.0);
    return mix(d2, d1, h) - k * h * (1.0 - h);
}

// Rotation matrices
fn rot_x(a: f32) -> mat3x3<f32> {
    let c = cos(a);
    let s = sin(a);
    return mat3x3<f32>(
        vec3<f32>(1.0, 0.0, 0.0),
        vec3<f32>(0.0, c, -s),
        vec3<f32>(0.0, s, c)
    );
}

fn rot_y(a: f32) -> mat3x3<f32> {
    let c = cos(a);
    let s = sin(a);
    return mat3x3<f32>(
        vec3<f32>(c, 0.0, s),
        vec3<f32>(0.0, 1.0, 0.0),
        vec3<f32>(-s, 0.0, c)
    );
}

fn rot_z(a: f32) -> mat3x3<f32> {
    let c = cos(a);
    let s = sin(a);
    return mat3x3<f32>(
        vec3<f32>(c, -s, 0.0),
        vec3<f32>(s, c, 0.0),
        vec3<f32>(0.0, 0.0, 1.0)
    );
}

// ============================================================================
// COMPLEX SCENE DEFINITION
// ============================================================================

struct SceneResult {
    distance: f32,
    material_id: i32,
}

fn scene_sdf_detailed(p: vec3<f32>) -> SceneResult {
    var result = SceneResult(1000.0, -1);
    
    // Much slower animated rotations only
    let t = global.time;
    
    // Central glass sphere (stationary)
    let sphere1_dist = sdf_sphere(p, 1.5);
    if (sphere1_dist < result.distance) {
        result.distance = sphere1_dist;
        result.material_id = 0; // Standard glass
    }
    
    // Crystal sphere with gentle rotation (no orbit movement)
    let sphere_pos1 = vec3<f32>(4.0, 0.0, 0.0);
    let rotated_p_sphere = rot_y(t * 0.05) * (p - sphere_pos1);
    let sphere2_dist = sdf_sphere(rotated_p_sphere, 0.8);
    if (sphere2_dist < result.distance) {
        result.distance = sphere2_dist;
        result.material_id = 1; // Crystal
    }
    
    // Glass cube with slow rotation
    let cube_pos = vec3<f32>(-3.5, 0.0, 1.5);
    let rotated_p1 = rot_y(t * 0.08) * rot_x(t * 0.06) * (p - cube_pos);
    let cube_dist = sdf_box(rotated_p1, vec3<f32>(0.7));
    if (cube_dist < result.distance) {
        result.distance = cube_dist;
        result.material_id = 0; // Standard glass
    }
    
    // Diamond octahedron with gentle rotation
    let oct_pos = vec3<f32>(3.0, -1.0, -3.0);
    let rotated_p2 = rot_z(t * 0.07) * rot_y(t * 0.04) * (p - oct_pos);
    let oct_dist = sdf_octahedron(rotated_p2, 1.0);
    if (oct_dist < result.distance) {
        result.distance = oct_dist;
        result.material_id = 2; // Diamond
    }
    
    // Glass torus with slow rotation
    let torus_pos = vec3<f32>(0.0, 4.0, 0.0);
    let rotated_p3 = rot_x(PI * 0.5 + t * 0.03) * rot_z(t * 0.02) * (p - torus_pos);
    let torus_dist = sdf_torus(rotated_p3, vec2<f32>(1.2, 0.4));
    if (torus_dist < result.distance) {
        result.distance = torus_dist;
        result.material_id = 1; // Crystal
    }
    
    // Secondary diamond sphere with gentle rotation
    let sphere_pos2 = vec3<f32>(-3.0, 0.5, 3.0);
    let rotated_p_sphere2 = rot_x(t * 0.04) * (p - sphere_pos2);
    let sphere3_dist = sdf_sphere(rotated_p_sphere2, 0.6);
    if (sphere3_dist < result.distance) {
        result.distance = sphere3_dist;
        result.material_id = 2; // Diamond
    }
    
    return result;
}

fn scene_sdf(p: vec3<f32>) -> f32 {
    return scene_sdf_detailed(p).distance;
}

fn get_material(material_id: i32) -> Material {
    switch (material_id) {
        case 0: { // Standard glass
            return Material(IOR_GLASS, vec3<f32>(0.01, 0.02, 0.03), 0.0);
        }
        case 1: { // Crystal
            return Material(IOR_CRYSTAL, vec3<f32>(0.02, 0.01, 0.04), 0.1);
        }
        case 2: { // Diamond
            return Material(IOR_DIAMOND, vec3<f32>(0.005, 0.01, 0.02), 0.0);
        }
        default: {
            return Material(IOR_GLASS, vec3<f32>(0.01), 0.0);
        }
    }
}

// ============================================================================
// LIGHTING SYSTEM
// ============================================================================

// Helper to convert HSV (Hue, Saturation, Value) to RGB color.
fn hsv2rgb(c: vec3<f32>) -> vec3<f32> {
    let rgb = clamp(abs(fract(c.x + vec3<f32>(0.0, 2.0/3.0, 1.0/3.0)) * 6.0 - 3.0) - 1.0, vec3<f32>(0.0), vec3<f32>(1.0));
    return c.z * mix(vec3<f32>(1.0), rgb, c.y);
}

fn get_lights() -> array<Light, 7> {
    let t = global.time;
    
    var lights: array<Light, 7>;
    
    // Primary warm light - much slower movement
    lights[0] = Light(
        vec3<f32>(6.0 * cos(t * 0.08), 4.0, 6.0 * sin(t * 0.08)),
        vec3<f32>(1.0, 0.9, 0.7),
        12.0
    );
    
    // Cool blue light - gentle movement
    lights[1] = Light(
        vec3<f32>(-4.0, 5.0 * sin(t * 0.05), -4.0),
        vec3<f32>(0.6, 0.8, 1.0),
        10.0
    );
    
    // Rainbow caterpillar light - spatial rainbow based on position
    let caterpillar_pos = vec3<f32>(2.0, -3.0, 5.0);
    let spatial_hue = fract((caterpillar_pos.x + caterpillar_pos.y + caterpillar_pos.z) * 0.3 + t * 0.02);
    lights[2] = Light(
        caterpillar_pos,
        hsv2rgb(vec3<f32>(spatial_hue, 0.9, 1.0)),
        11.0
    );
    
    // Rainbow light 2 - offset rainbow cycle (time-based)
    lights[3] = Light(
        vec3<f32>(-5.0, 2.0, 2.0),
        hsv2rgb(vec3<f32>(fract(t * 0.12 + 0.33), 0.85, 1.0)),
        9.0
    );
    
    // Rainbow light 3 - third rainbow with different speed (time-based)
    lights[4] = Light(
        vec3<f32>(3.0 * sin(t * 0.04), 6.0, -4.0),
        hsv2rgb(vec3<f32>(fract(t * 0.08 + 0.66), 0.8, 1.0)),
        13.0
    );
    
    // Warm orange light - very slow orbit
    lights[5] = Light(
        vec3<f32>(4.0 * cos(t * 0.03), 3.0, 4.0 * sin(t * 0.03)),
        vec3<f32>(1.0, 0.6, 0.2),
        8.0
    );
    
    // Distant bright fill light
    lights[6] = Light(
        vec3<f32>(12.0, 12.0, 12.0),
        vec3<f32>(0.9, 0.9, 1.0),
        7.0
    );
    
    return lights;
}

// ============================================================================
// RAY MARCHING & NORMALS
// ============================================================================

struct RayMarchResult {
    hit: bool,
    depth: f32,
    material_id: i32,
}

fn ray_march(ray_origin: vec3<f32>, ray_direction: vec3<f32>, max_dist: f32) -> RayMarchResult {
    var depth = 0.0005; // Start extremely close to surface
    let max_steps = 2048; // Doubled again for ultra-ultra-high quality
    let surface_threshold = 0.00001; // Even tighter threshold for perfect edges

    for (var i = 0; i < max_steps; i = i + 1) {
        let current_pos = ray_origin + depth * ray_direction;
        let scene_result = scene_sdf_detailed(current_pos);

        if (scene_result.distance < surface_threshold) {
            return RayMarchResult(true, depth, scene_result.material_id);
        }

        depth = depth + scene_result.distance * 0.6; // Even more conservative stepping

        if (depth >= max_dist) {
            break;
        }
    }

    return RayMarchResult(false, -1.0, -1);
}

fn calculate_normal(p: vec3<f32>) -> vec3<f32> {
    let epsilon = 0.0001; // Even smaller epsilon for maximum precision normals
    let grad = vec3<f32>(
        scene_sdf(p + vec3<f32>(epsilon, 0.0, 0.0)) - scene_sdf(p - vec3<f32>(epsilon, 0.0, 0.0)),
        scene_sdf(p + vec3<f32>(0.0, epsilon, 0.0)) - scene_sdf(p - vec3<f32>(0.0, epsilon, 0.0)),
        scene_sdf(p + vec3<f32>(0.0, 0.0, epsilon)) - scene_sdf(p - vec3<f32>(0.0, 0.0, epsilon))
    );
    return normalize(grad);
}

// ============================================================================
// CAMERA SYSTEM
// ============================================================================

fn get_camera_ray(uv: vec2<f32>) -> vec3<f32> {
    let fov_rad = radians(camera.fov);
    let focal_length = 1.0 / tan(fov_rad * 0.5);
    return normalize(vec3<f32>(uv.x, uv.y, focal_length));
}

fn get_camera_matrix() -> mat3x3<f32> {
    let up = vec3<f32>(0.0, 1.0, 0.0);
    let forward = normalize(camera.look_at - camera.position);
    let right = normalize(cross(forward, up));
    let camera_up = cross(right, forward);
    return mat3x3<f32>(right, camera_up, forward);
}

// ============================================================================
// SHADING & BACKGROUND
// ============================================================================

// Schlick's approximation for the Fresnel effect
fn fresnel(cos_theta: f32, ior: f32) -> f32 {
    var r0 = (1.0 - ior) / (1.0 + ior);
    r0 = r0 * r0;
    return r0 + (1.0 - r0) * pow(1.0 - cos_theta, 5.0);
}

// Enhanced background with light-influenced coloring
fn get_background_color(ray_dir: vec3<f32>) -> vec3<f32> {
    let rd = normalize(ray_dir);
    var color = vec3<f32>(0.05, 0.06, 0.12); // Much brighter base to eliminate black dots
    
    let lights = get_lights();
    
    // Add light halos to background (unrolled loop for 7 lights)
    let light_dir0 = normalize(lights[0].position);
    let light_influence0 = max(0.0, dot(rd, light_dir0));
    let halo_intensity0 = pow(light_influence0, 12.0) * lights[0].intensity * 0.2;
    color += lights[0].color * halo_intensity0;
    
    let light_dir1 = normalize(lights[1].position);
    let light_influence1 = max(0.0, dot(rd, light_dir1));
    let halo_intensity1 = pow(light_influence1, 12.0) * lights[1].intensity * 0.2;
    color += lights[1].color * halo_intensity1;
    
    let light_dir2 = normalize(lights[2].position);
    let light_influence2 = max(0.0, dot(rd, light_dir2));
    let halo_intensity2 = pow(light_influence2, 12.0) * lights[2].intensity * 0.2;
    color += lights[2].color * halo_intensity2;
    
    let light_dir3 = normalize(lights[3].position);
    let light_influence3 = max(0.0, dot(rd, light_dir3));
    let halo_intensity3 = pow(light_influence3, 12.0) * lights[3].intensity * 0.2;
    color += lights[3].color * halo_intensity3;
    
    let light_dir4 = normalize(lights[4].position);
    let light_influence4 = max(0.0, dot(rd, light_dir4));
    let halo_intensity4 = pow(light_influence4, 12.0) * lights[4].intensity * 0.2;
    color += lights[4].color * halo_intensity4;
    
    let light_dir5 = normalize(lights[5].position);
    let light_influence5 = max(0.0, dot(rd, light_dir5));
    let halo_intensity5 = pow(light_influence5, 12.0) * lights[5].intensity * 0.2;
    color += lights[5].color * halo_intensity5;
    
    let light_dir6 = normalize(lights[6].position);
    let light_influence6 = max(0.0, dot(rd, light_dir6));
    let halo_intensity6 = pow(light_influence6, 12.0) * lights[6].intensity * 0.2;
    color += lights[6].color * halo_intensity6;
    
    // Add omnidirectional ambient glow to fill in dark areas
    let ambient_intensity = 0.15;
    color += vec3<f32>(ambient_intensity, ambient_intensity * 1.1, ambient_intensity * 1.3);
    
    // Original animated shapes - much slower
    let shape1_dir = normalize(vec3<f32>(-0.8, 0.4, 0.5));
    let shape2_dir = normalize(vec3<f32>(0.7, 0.0, 0.5));
    let shape3_dir = normalize(vec3<f32>(0.1, -0.6, 0.8));

    let d1 = distance(rd, shape1_dir);
    let d2 = distance(rd, shape2_dir);
    let d3 = distance(rd, shape3_dir);

    let intensity1 = pow(1.0 - smoothstep(0.0, 1.5, d1), 8.0);
    let hue1 = fract(rd.y + global.time * 0.02);
    color += hsv2rgb(vec3<f32>(hue1, 0.8, intensity1)) * 0.4;

    let intensity2 = pow(1.0 - smoothstep(0.0, 1.5, d2), 12.0);
    let hue2 = fract(rd.x + global.time * 0.015);
    color += hsv2rgb(vec3<f32>(hue2, 0.7, intensity2)) * 0.4;

    let intensity3 = pow(1.0 - smoothstep(0.0, 1.5, d3), 16.0);
    let hue3 = fract(rd.z - global.time * 0.025);
    color += hsv2rgb(vec3<f32>(hue3, 0.9, intensity3)) * 0.4;

    return color;
}

// Calculate direct lighting contribution
fn calculate_direct_lighting(pos: vec3<f32>, normal: vec3<f32>, view_dir: vec3<f32>, material: Material) -> vec3<f32> {
    let lights = get_lights();
    var total_light = vec3<f32>(0.0);
    
    // Light 0
    let light_dir0 = normalize(lights[0].position - pos);
    let distance_to_light0 = length(lights[0].position - pos);
    let attenuation0 = lights[0].intensity / (1.0 + 0.05 * distance_to_light0 + 0.005 * distance_to_light0 * distance_to_light0);
    let shadow_ray0 = ray_march(pos + normal * 0.005, light_dir0, distance_to_light0);
    let shadow_factor0 = select(1.0, 0.2, shadow_ray0.hit);
    let ndotl0 = max(0.0, dot(normal, light_dir0));
    total_light += lights[0].color * attenuation0 * ndotl0 * shadow_factor0;
    
    // Light 1
    let light_dir1 = normalize(lights[1].position - pos);
    let distance_to_light1 = length(lights[1].position - pos);
    let attenuation1 = lights[1].intensity / (1.0 + 0.05 * distance_to_light1 + 0.005 * distance_to_light1 * distance_to_light1);
    let shadow_ray1 = ray_march(pos + normal * 0.005, light_dir1, distance_to_light1);
    let shadow_factor1 = select(1.0, 0.2, shadow_ray1.hit);
    let ndotl1 = max(0.0, dot(normal, light_dir1));
    total_light += lights[1].color * attenuation1 * ndotl1 * shadow_factor1;
    
    // Light 2
    let light_dir2 = normalize(lights[2].position - pos);
    let distance_to_light2 = length(lights[2].position - pos);
    let attenuation2 = lights[2].intensity / (1.0 + 0.05 * distance_to_light2 + 0.005 * distance_to_light2 * distance_to_light2);
    let shadow_ray2 = ray_march(pos + normal * 0.005, light_dir2, distance_to_light2);
    let shadow_factor2 = select(1.0, 0.2, shadow_ray2.hit);
    let ndotl2 = max(0.0, dot(normal, light_dir2));
    total_light += lights[2].color * attenuation2 * ndotl2 * shadow_factor2;
    
    // Light 3
    let light_dir3 = normalize(lights[3].position - pos);
    let distance_to_light3 = length(lights[3].position - pos);
    let attenuation3 = lights[3].intensity / (1.0 + 0.05 * distance_to_light3 + 0.005 * distance_to_light3 * distance_to_light3);
    let shadow_ray3 = ray_march(pos + normal * 0.005, light_dir3, distance_to_light3);
    let shadow_factor3 = select(1.0, 0.2, shadow_ray3.hit);
    let ndotl3 = max(0.0, dot(normal, light_dir3));
    total_light += lights[3].color * attenuation3 * ndotl3 * shadow_factor3;
    
    // Light 4
    let light_dir4 = normalize(lights[4].position - pos);
    let distance_to_light4 = length(lights[4].position - pos);
    let attenuation4 = lights[4].intensity / (1.0 + 0.05 * distance_to_light4 + 0.005 * distance_to_light4 * distance_to_light4);
    let shadow_ray4 = ray_march(pos + normal * 0.005, light_dir4, distance_to_light4);
    let shadow_factor4 = select(1.0, 0.2, shadow_ray4.hit);
    let ndotl4 = max(0.0, dot(normal, light_dir4));
    total_light += lights[4].color * attenuation4 * ndotl4 * shadow_factor4;
    
    // Light 5
    let light_dir5 = normalize(lights[5].position - pos);
    let distance_to_light5 = length(lights[5].position - pos);
    let attenuation5 = lights[5].intensity / (1.0 + 0.05 * distance_to_light5 + 0.005 * distance_to_light5 * distance_to_light5);
    let shadow_ray5 = ray_march(pos + normal * 0.005, light_dir5, distance_to_light5);
    let shadow_factor5 = select(1.0, 0.2, shadow_ray5.hit);
    let ndotl5 = max(0.0, dot(normal, light_dir5));
    total_light += lights[5].color * attenuation5 * ndotl5 * shadow_factor5;
    
    // Light 6
    let light_dir6 = normalize(lights[6].position - pos);
    let distance_to_light6 = length(lights[6].position - pos);
    let attenuation6 = lights[6].intensity / (1.0 + 0.05 * distance_to_light6 + 0.005 * distance_to_light6 * distance_to_light6);
    let shadow_ray6 = ray_march(pos + normal * 0.005, light_dir6, distance_to_light6);
    let shadow_factor6 = select(1.0, 0.2, shadow_ray6.hit);
    let ndotl6 = max(0.0, dot(normal, light_dir6));
    total_light += lights[6].color * attenuation6 * ndotl6 * shadow_factor6;
    
    return total_light;
}

// ============================================================================
// FRAGMENT SHADER
// ============================================================================

@fragment
fn fs_main(@builtin(position) frag_coord: vec4<f32>) -> @location(0) vec4<f32> {
    // Setup camera ray
    let aspect = global.resolution.x / global.resolution.y;
    let uv = vec2<f32>(
        (frag_coord.x / global.resolution.x * 2.0 - 1.0) * aspect,
        -(frag_coord.y / global.resolution.y * 2.0 - 1.0)
    );
    let camera_matrix = get_camera_matrix();
    let local_ray_dir = get_camera_ray(uv);
    let ray_dir = normalize(camera_matrix * local_ray_dir);
    let ray_origin = camera.position;

    // Multi-bounce ray tracing for incredible glass quality
    var current_ray_origin = ray_origin;
    var current_ray_dir = ray_dir;
    var accumulated_color = vec3<f32>(0.0);
    var accumulated_attenuation = vec3<f32>(1.0);
    
    for (var bounce = 0; bounce < 15; bounce = bounce + 1) {
        let hit = ray_march(current_ray_origin, current_ray_dir, 50.0);
        
        if (!hit.hit) {
            accumulated_color += accumulated_attenuation * get_background_color(current_ray_dir);
            break;
        }
        
        let hit_pos = current_ray_origin + current_ray_dir * hit.depth;
        let normal = calculate_normal(hit_pos);
        let material = get_material(hit.material_id);
        
        // Calculate view direction
        let view_dir = -current_ray_dir;
        let cos_theta_in = max(0.0, dot(view_dir, normal));
        
        // Minimal direct lighting to avoid mat look
        let direct_light = calculate_direct_lighting(hit_pos, normal, view_dir, material);
        accumulated_color += accumulated_attenuation * direct_light * 0.01;
        
        // Calculate reflection and refraction
        let reflect_dir = reflect(current_ray_dir, normal);
        let refract_dir = refract(current_ray_dir, normal, IOR_AIR / material.ior);
        
        // Apply minimal material absorption for clear glass
        let absorption_factor = exp(-material.absorption * hit.depth * 0.5);
        accumulated_attenuation *= absorption_factor;
        
        if (length(refract_dir) < 0.1) {
            // Total internal reflection
            current_ray_origin = hit_pos + normal * 0.0005;
            current_ray_dir = reflect_dir;
        } else {
            // Mix reflection and refraction based on Fresnel
            let fresnel_factor = fresnel(cos_theta_in, material.ior);
            
            // Use probabilistic path selection for better quality
            let rand_val = fract(sin(dot(uv + vec2<f32>(f32(bounce)), vec2<f32>(12.9898, 78.233))) * 43758.5453);
            
            if (rand_val < fresnel_factor) {
                // Take reflection path
                current_ray_origin = hit_pos + normal * 0.0005;
                current_ray_dir = reflect_dir;
                accumulated_attenuation *= fresnel_factor;
            } else {
                // Take refraction path - trace through the object
                let inside_origin = hit_pos - normal * 0.0005;
                var inside_dist = 0.005;
                
                // Find exit point with maximum precision
                for (var i = 0; i < 128; i = i + 1) {
                    let inside_pos = inside_origin + refract_dir * inside_dist;
                    let dist_to_surface = -scene_sdf(inside_pos);
                    if (dist_to_surface < 0.00005) {
                        break;
                    }
                    inside_dist += dist_to_surface * 0.85;
                }
                
                let exit_pos = inside_origin + refract_dir * inside_dist;
                let exit_normal = -calculate_normal(exit_pos);
                let exit_refract = refract(refract_dir, exit_normal, material.ior / IOR_AIR);
                
                if (length(exit_refract) < 0.1) {
                    // Handle TIR at exit
                    current_ray_origin = exit_pos - exit_normal * 0.0005;
                    current_ray_dir = reflect(refract_dir, exit_normal);
                } else {
                    current_ray_origin = exit_pos - exit_normal * 0.0005;
                    current_ray_dir = exit_refract;
                }
                
                accumulated_attenuation *= (1.0 - fresnel_factor);
                // Apply minimal absorption inside glass
                let inside_absorption = exp(-material.absorption * inside_dist * 0.3);
                accumulated_attenuation *= inside_absorption;
            }
        }
        
        // Preserve maximum energy and add minimum brightness floor
        accumulated_attenuation *= 0.995;
        if (length(accumulated_attenuation) < 0.01) {
            // Add minimum ambient when energy gets too low
            accumulated_color += vec3<f32>(0.02, 0.025, 0.04);
            break;
        }
    }

    // Ensure no pixel is completely black - add final ambient floor
    accumulated_color = max(accumulated_color, vec3<f32>(0.01, 0.012, 0.02));

    return vec4<f32>(accumulated_color, 1.0);
}
