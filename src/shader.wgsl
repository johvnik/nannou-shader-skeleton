// shader.wgsl - Ray Marching Shader for Nannou Application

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
    look_at: vec3<f32>,  // Changed from 'target' which is reserved in WGSL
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
    let y = position.y * 1.0;
    output.position = vec4<f32>(position.x, y, 0.8, 1.0);
    return output;
}

// @vertex
// fn vs_main(
//     @builtin(vertex_index) in_vertex_index: u32,
// ) -> VertexOutput {
//     var out: VertexOutput;
//     let x = f32(1 - i32(in_vertex_index)) * 0.5;
//     let y = f32(i32(in_vertex_index & 1u) * 2 - 1) * 0.5;
//     out.position = vec4<f32>(x, y, 0.0, 1.0);
//     return out;
// }

// ============================================================================
// DISTANCE FUNCTIONS
// ============================================================================

fn sdf_box(p: vec3<f32>, size: vec3<f32>) -> f32 {
    let d = abs(p) - size;
    return length(max(d, vec3<f32>(0.0))) + min(max(d.x, max(d.y, d.z)), 0.0);
}

fn sdf_sphere(p: vec3<f32>, radius: f32) -> f32 {
    return length(p) - radius;
}

fn sdf_torus(p: vec3<f32>, t: vec2<f32>) -> f32 {
    let q = vec2<f32>(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

// Smooth minimum for blending shapes
fn smooth_min(a: f32, b: f32, k: f32) -> f32 {
    let h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

// ============================================================================
// SCENE DEFINITION
// ============================================================================

fn scene_sdf(p: vec3<f32>) -> f32 {
    // Animated rotation
    let rotation_angle = global.time * 0.5;
    let cos_a = cos(rotation_angle);
    let sin_a = sin(rotation_angle);
    
    // Rotate around Y axis
    let rotated_p = vec3<f32>(
        p.x * cos_a + p.z * sin_a,
        p.y,
        -p.x * sin_a + p.z * cos_a
    );
    
    // Main cube
    let cube = sdf_box(rotated_p, vec3<f32>(1.2, 1.2, 1.2));
    
    let sphere = sdf_sphere(p + vec3<f32>(0.0, 0.0, sin(global.time) * 2.0), 0.8);
    return smooth_min(cube, sphere, 0.3);
   
}

// ============================================================================
// RAY MARCHING
// ============================================================================

struct RayMarchResult {
    hit: bool,
    depth: f32,
    steps: i32,
}

fn ray_march(ray_origin: vec3<f32>, ray_direction: vec3<f32>) -> RayMarchResult {
    var depth = 0.0;
    let max_steps = 128;
    let max_distance = 50.0;
    let surface_threshold = 0.001;
    
    for (var i = 0; i < max_steps; i = i + 1) {
        let current_pos = ray_origin + depth * ray_direction;
        let dist_to_scene = scene_sdf(current_pos);
        
        if dist_to_scene < surface_threshold {
            return RayMarchResult(true, depth, i);
        }
        
        depth = depth + dist_to_scene;
        
        if depth >= max_distance {
            break;
        }
    }
    
    return RayMarchResult(false, -1.0, max_steps);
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
    
    // Camera looks toward the center (look_at) from its position
    let forward = normalize(camera.look_at - camera.position);
    let right = normalize(cross(forward, up));
    let camera_up = cross(right, forward);
    
    return mat3x3<f32>(right, camera_up, forward);
}

// ============================================================================
// LIGHTING & SHADING
// ============================================================================

fn calculate_normal(p: vec3<f32>) -> vec3<f32> {
    let epsilon = 0.001;
    let grad = vec3<f32>(
        scene_sdf(p + vec3<f32>(epsilon, 0.0, 0.0)) - scene_sdf(p - vec3<f32>(epsilon, 0.0, 0.0)),
        scene_sdf(p + vec3<f32>(0.0, epsilon, 0.0)) - scene_sdf(p - vec3<f32>(0.0, epsilon, 0.0)),
        scene_sdf(p + vec3<f32>(0.0, 0.0, epsilon)) - scene_sdf(p - vec3<f32>(0.0, 0.0, epsilon))
    );
    return normalize(grad);
}

fn apply_lighting(p: vec3<f32>, normal: vec3<f32>, view_dir: vec3<f32>) -> vec3<f32> {
    // Rainbow base color
    let time_offset = global.time * 0.5;
    let color_freq = 2.0;
    let r = sin(p.x * color_freq + time_offset) * 0.5 + 0.5;
    let g = sin(p.y * color_freq + time_offset + 2.094) * 0.5 + 0.5;
    let b = sin(p.z * color_freq + time_offset + 4.188) * 0.5 + 0.5;
    let base_color = vec3<f32>(r, g, b);
    
    // Lighting
    let light_dir = normalize(vec3<f32>(1.0, 1.0, 1.0));
    let ambient = 0.3;
    let diffuse = max(dot(normal, light_dir), 0.0);
    
    // Specular
    let reflect_dir = reflect(-light_dir, normal);
    let spec = pow(max(dot(view_dir, reflect_dir), 0.0), 32.0) * 0.5;
    
    let light_intensity = ambient + diffuse + spec;
    
    return base_color * light_intensity;
}

// ============================================================================
// BACKGROUND
// ============================================================================

fn get_background_color(uv: vec2<f32>) -> vec3<f32> {
    let gradient = uv.y * 0.5 + 0.5;
    return mix(
        vec3<f32>(0.1, 0.1, 0.2),  // Dark blue bottom
        vec3<f32>(0.3, 0.4, 0.6),  // Lighter blue top
        gradient
    );
}

// ============================================================================
// FRAGMENT SHADER
// ============================================================================

@fragment
fn fs_main(@builtin(position) frag_coord: vec4<f32>) -> @location(0) vec4<f32> {
    // Convert to normalized device coordinates [-1, 1] with correct aspect ratio
    let aspect = global.resolution.x / global.resolution.y;
    let uv = vec2<f32>(
        (frag_coord.x / global.resolution.x * 2.0 - 1.0) * aspect,
        -(frag_coord.y / global.resolution.y * 2.0 - 1.0)  // Flip Y for correct orientation
    );
    
    // Setup camera
    let camera_matrix = get_camera_matrix();
    let local_ray_dir = get_camera_ray(uv);
    let world_ray_dir = normalize(camera_matrix * local_ray_dir);
    
    // Ray march the scene
    let result = ray_march(camera.position, world_ray_dir);
    
    if result.hit {
        // Calculate hit point and normal
        let hit_pos = camera.position + result.depth * world_ray_dir;
        let normal = calculate_normal(hit_pos);
        
        // Apply lighting
        let view_dir = -world_ray_dir;
        let color = apply_lighting(hit_pos, normal, view_dir);
        
        // Add fog for depth
        let fog_distance = 20.0;
        let fog_factor = exp(-result.depth / fog_distance);
        let final_color = mix(get_background_color(uv), color, fog_factor);
        
        return vec4<f32>(final_color, 1.0);
    } else {
        // Background
        return vec4<f32>(get_background_color(uv), 1.0);
    }
}
