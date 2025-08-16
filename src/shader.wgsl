// shader.wgsl - Accurate Black Hole Occlusion Simulation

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
// PHYSICS CONSTANTS & UTILITIES
// ============================================================================

// Physical constants for a Schwarzschild black hole
const SCHWARZSCHILD_RADIUS: f32 = 0.3;
const PHOTON_SPHERE_RADIUS: f32 = 0.45; // 1.5 * SCHWARZSCHILD_RADIUS

// Simulation parameters
const MAX_STEPS: i32 = 128; // Reduced steps as we march more carefully
const MAX_DISTANCE: f32 = 60.0;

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
// SHADING & BACKGROUND SCENE
// ============================================================================

// Helper to convert HSV (Hue, Saturation, Value) to RGB color.
fn hsv2rgb(c: vec3<f32>) -> vec3<f32> {
    let rgb = clamp(abs(fract(c.x + vec3<f32>(0.0, 2.0/3.0, 1.0/3.0)) * 6.0 - 3.0) - 1.0, vec3<f32>(0.0), vec3<f32>(1.0));
    return c.z * mix(vec3<f32>(1.0), rgb, c.y);
}

// SDF for the background scene (a field of spheres)
fn scene_sdf(p: vec3<f32>) -> f32 {
    let p_mod = p;
    let d1 = length(p_mod - vec3<f32>(3.0, 2.0, -8.0)) - 0.5;
    let d2 = length(p_mod - vec3<f32>(-4.0, -1.0, -12.0)) - 1.0;
    let d3 = length(p_mod - vec3<f32>(2.0, -3.0, -15.0)) - 1.5;
    let d4 = length(p_mod - vec3<f32>(0.0, 0.0, -20.0)) - 2.5;

    return min(min(d1, d2), min(d3, d4));
}


// ============================================================================
// UNIFIED RAY TRACER FOR GENERAL RELATIVITY AND SCENE
// ============================================================================

fn trace_ray(ray_origin: vec3<f32>, ray_direction: vec3<f32>) -> vec4<f32> {
    var total_dist = 0.0;
    var rd = ray_direction;
    var min_dist_to_center = 1000.0;

    for (var i = 0; i < MAX_STEPS; i = i + 1) {
        let pos = ray_origin + rd * total_dist;

        // Check distance to both the scene objects and the black hole
        let dist_to_scene = scene_sdf(pos);
        let dist_to_center = length(pos);
        min_dist_to_center = min(min_dist_to_center, dist_to_center);

        // If we hit a planet, the trace is over. It occludes everything.
        if (dist_to_scene < 0.001) {
            let hue = fract(pos.x * 0.1 + pos.y * 0.1);
            return vec4<f32>(hsv2rgb(vec3<f32>(hue, 0.7, 1.0)), 1.0);
        }

        // If we hit the event horizon, the trace is over.
        if (dist_to_center <= SCHWARZSCHILD_RADIUS) {
            return vec4<f32>(0.0, 0.0, 0.0, 1.0);
        }

        // Apply Gravitational Lensing
        let rs = SCHWARZSCHILD_RADIUS;
        let r2 = dot(pos, pos);
        let gravitational_pull = -1.5 * rs / r2;
        
        let perp_pos = pos - dot(pos, rd) * rd;
        let bend_dir = normalize(perp_pos);
        rd = normalize(rd + bend_dir * gravitational_pull * dist_to_scene);

        // The step size is determined by the closest object to ensure we don't miss anything.
        total_dist += dist_to_scene;

        if (total_dist > MAX_DISTANCE) {
            break;
        }
    }

    // If the ray escapes, calculate its final color from the background nebula.
    var final_color = vec3<f32>(0.01, 0.02, 0.08); // Dark space
    let hue1 = fract(rd.y + global.time * 0.05);
    let hue2 = fract(rd.x - global.time * 0.03);
    final_color += hsv2rgb(vec3<f32>(hue1, 0.6, 0.1));
    final_color += hsv2rgb(vec3<f32>(hue2, 0.7, 0.15));

    // Add the Einstein ring effect based on the closest the ray passed to the center.
    let closeness = 1.0 - smoothstep(
        PHOTON_SPHERE_RADIUS,
        PHOTON_SPHERE_RADIUS + 0.5,
        min_dist_to_center
    );
    let ring_intensity = pow(closeness, 2.0) * 1.5;
    final_color += ring_intensity;

    return vec4<f32>(final_color, 1.0);
}

// ============================================================================
// FRAGMENT SHADER
// ============================================================================

@fragment
fn fs_main(@builtin(position) frag_coord: vec4<f32>) -> @location(0) vec4<f32> {
    let aspect = global.resolution.x / global.resolution.y;
    let uv = vec2<f32>(
        (frag_coord.x / global.resolution.x * 2.0 - 1.0) * aspect,
        -(frag_coord.y / global.resolution.y * 2.0 - 1.0)
    );
    let camera_matrix = get_camera_matrix();
    let local_ray_dir = get_camera_ray(uv);
    let world_ray_dir = normalize(camera_matrix * local_ray_dir);

    // Use the new unified tracer
    let final_color_data = trace_ray(camera.position, world_ray_dir);

    return vec4<f32>(final_color_data.rgb, 1.0);
}
