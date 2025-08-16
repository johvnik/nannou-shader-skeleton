// shader.wgsl - Glass Ball Physics Simulation with Dynamic Background

// ============================================================================
// UNIFORM STRUCTURES (Unchanged)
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
// VERTEX SHADER (Unchanged)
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
// PHYSICS CONSTANTS & SCENE DEFINITION
// ============================================================================

const IOR_AIR: f32 = 1.0;
const IOR_GLASS: f32 = 1.5;
const SPHERE_RADIUS: f32 = 1.5;

fn sdf_sphere(p: vec3<f32>, radius: f32) -> f32 {
    return length(p) - radius;
}

fn scene_sdf(p: vec3<f32>) -> f32 {
    return sdf_sphere(p, SPHERE_RADIUS);
}

// ============================================================================
// RAY MARCHING & NORMALS
// ============================================================================

struct RayMarchResult {
    hit: bool,
    depth: f32,
}

fn ray_march(ray_origin: vec3<f32>, ray_direction: vec3<f32>, max_dist: f32) -> RayMarchResult {
    var depth = 0.0;
    let max_steps = 128;
    let surface_threshold = 0.001;

    for (var i = 0; i < max_steps; i = i + 1) {
        let current_pos = ray_origin + depth * ray_direction;
        let dist_to_scene = scene_sdf(current_pos);

        if (dist_to_scene < surface_threshold) {
            return RayMarchResult(true, depth);
        }

        depth = depth + dist_to_scene;

        if (depth >= max_dist) {
            break;
        }
    }

    return RayMarchResult(false, -1.0);
}

fn calculate_normal(p: vec3<f32>) -> vec3<f32> {
    let epsilon = 0.001;
    let grad = vec3<f32>(
        scene_sdf(p + vec3<f32>(epsilon, 0.0, 0.0)) - scene_sdf(p - vec3<f32>(epsilon, 0.0, 0.0)),
        scene_sdf(p + vec3<f32>(0.0, epsilon, 0.0)) - scene_sdf(p - vec3<f32>(0.0, epsilon, 0.0)),
        scene_sdf(p + vec3<f32>(0.0, 0.0, epsilon)) - scene_sdf(p - vec3<f32>(0.0, 0.0, epsilon))
    );
    return normalize(grad);
}

// ============================================================================
// CAMERA SYSTEM (Unchanged)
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

// Helper to convert HSV (Hue, Saturation, Value) to RGB color.
// H, S, and V are all in the range [0, 1].
fn hsv2rgb(c: vec3<f32>) -> vec3<f32> {
    let rgb = clamp(abs(fract(c.x + vec3<f32>(0.0, 2.0/3.0, 1.0/3.0)) * 6.0 - 3.0) - 1.0, vec3<f32>(0.0), vec3<f32>(1.0));
    return c.z * mix(vec3<f32>(1.0), rgb, c.y);
}

// Schlick's approximation for the Fresnel effect
fn fresnel(cos_theta: f32, ior: f32) -> f32 {
    var r0 = (1.0 - ior) / (1.0 + ior);
    r0 = r0 * r0;
    return r0 + (1.0 - r0) * pow(1.0 - cos_theta, 5.0);
}

// New background with animated rainbow shapes
fn get_background_color(ray_dir: vec3<f32>) -> vec3<f32> {
    let rd = normalize(ray_dir);
    
    // Start with a dark blue space color
    var color = vec3<f32>(0.01, 0.02, 0.08);

    // Define directions for three glowing shapes in the background
    let shape1_dir = normalize(vec3<f32>(-0.8, 0.4, 0.5));
    let shape2_dir = normalize(vec3<f32>(0.7, 0.0, 0.5));
    let shape3_dir = normalize(vec3<f32>(0.1, -0.6, 0.8));

    // Calculate the influence of each shape based on the ray direction
    let d1 = distance(rd, shape1_dir);
    let d2 = distance(rd, shape2_dir);
    let d3 = distance(rd, shape3_dir);

    // Shape 1: Additive color with animated hue
    let intensity1 = pow(1.0 - smoothstep(0.0, 1.5, d1), 10.0);
    let hue1 = fract(rd.y + global.time * 0.1);
    color += hsv2rgb(vec3<f32>(hue1, 0.8, intensity1));

    // Shape 2
    let intensity2 = pow(1.0 - smoothstep(0.0, 1.5, d2), 15.0);
    let hue2 = fract(rd.x + global.time * 0.08);
    color += hsv2rgb(vec3<f32>(hue2, 0.7, intensity2));

    // Shape 3
    let intensity3 = pow(1.0 - smoothstep(0.0, 1.5, d3), 20.0);
    let hue3 = fract(rd.z - global.time * 0.12);
    color += hsv2rgb(vec3<f32>(hue3, 0.9, intensity3));

    return color;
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

    // 1. Ray march to the front face of the sphere
    let front_hit = ray_march(ray_origin, ray_dir, 50.0);

    if (!front_hit.hit) {
        return vec4<f32>(get_background_color(ray_dir), 1.0);
    }

    // 2. Calculate properties at the front surface
    let hit_pos_front = ray_origin + ray_dir * front_hit.depth;
    let normal_front = calculate_normal(hit_pos_front);
    let cos_theta_in = -dot(ray_dir, normal_front);

    // 3. Calculate reflection and refraction at the front surface
    let reflect_dir_front = reflect(ray_dir, normal_front);
    let refract_dir_in = refract(ray_dir, normal_front, IOR_AIR / IOR_GLASS);

    // 4. Trace the refracted ray inside the sphere to find the exit point
    let inside_ray_origin = hit_pos_front + refract_dir_in * 0.01;
    var inside_dist = 0.0;
    for (var i = 0; i < 16; i = i + 1) {
        inside_dist = inside_dist - scene_sdf(inside_ray_origin + refract_dir_in * inside_dist);
    }
    let hit_pos_back = inside_ray_origin + refract_dir_in * inside_dist;
    let normal_back = -calculate_normal(hit_pos_back);

    // 5. Calculate final exit ray direction
    let refract_dir_out = refract(refract_dir_in, normal_back, IOR_GLASS / IOR_AIR);
    
    var final_color: vec3<f32>;
    if (length(refract_dir_out) < 0.1) { // Handle Total Internal Reflection
        let internal_reflect_dir = reflect(refract_dir_in, normal_back);
        final_color = get_background_color(internal_reflect_dir);
    } else {
        final_color = get_background_color(refract_dir_out);
    }

    // 6. Calculate Fresnel term to blend reflection and refraction
    let fresnel_mix = fresnel(cos_theta_in, IOR_GLASS);
    let reflection_color = get_background_color(reflect_dir_front);
    
    final_color = mix(final_color, reflection_color, fresnel_mix);

    return vec4<f32>(final_color, 1.0);
}
