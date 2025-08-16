use nannou::prelude::*;
use nannou::wgpu;

fn main() {
    nannou::app(model)
        .event(event)
        .update(update)
        .simple_window(view)
        .run();
}

// ============================================================================
// TIMING MODULE - Precision timing for physics simulations
// ============================================================================

mod timing {
    use std::time::Instant;

    #[derive(Debug)]
    pub struct PrecisionTimer {
        start_time: Instant,
        last_frame: Instant,
        frame_count: u32,
        accumulated_time: f32,
    }

    impl PrecisionTimer {
        pub fn new() -> Self {
            let now = Instant::now();
            Self {
                start_time: now,
                last_frame: now,
                frame_count: 0,
                accumulated_time: 0.0,
            }
        }

        pub fn tick(&mut self) -> (f32, f32, u32) {
            let now = Instant::now();
            let delta_time = now.duration_since(self.last_frame).as_secs_f32();
            let total_time = now.duration_since(self.start_time).as_secs_f32();

            self.last_frame = now;
            self.frame_count = self.frame_count.wrapping_add(1);
            self.accumulated_time += delta_time;

            // Cap delta time to prevent large jumps (e.g., window focus loss)
            let capped_delta = delta_time.min(1.0 / 30.0);

            (total_time, capped_delta, self.frame_count)
        }

        pub fn average_fps(&self) -> f32 {
            if self.accumulated_time > 0.0 {
                self.frame_count as f32 / self.accumulated_time
            } else {
                0.0
            }
        }
    }

    impl Default for PrecisionTimer {
        fn default() -> Self {
            Self::new()
        }
    }
}

// ============================================================================
// CAMERA MODULE - Industry-standard orbital camera
// ============================================================================

mod camera {
    use nannou::prelude::*;

    #[derive(Debug, Clone)]
    pub struct OrbitalCamera {
        pub distance: f32,
        pub azimuth: f32,   // Horizontal rotation (around Y axis)
        pub elevation: f32, // Vertical rotation (up/down)
        pub look_at: Vec3,  // Changed from target (reserved in WGSL)
        pub fov: f32,
        pub near_plane: f32,
        pub far_plane: f32,
        // Animation
        pub rotation_speed: f32,
        pub auto_rotate: bool,
        // Mouse interaction
        pub is_dragging: bool,
        pub last_mouse_pos: Vec2,
        // Constraints
        pub min_distance: f32,
        pub max_distance: f32,
        pub max_elevation: f32,
    }

    impl OrbitalCamera {
        pub fn new() -> Self {
            Self {
                distance: 8.0,
                azimuth: 0.0,
                elevation: PI * 0.1,
                look_at: Vec3::ZERO,
                fov: 50.0,
                near_plane: 0.1,
                far_plane: 100.0,
                rotation_speed: 1.0,
                auto_rotate: false,
                is_dragging: false,
                last_mouse_pos: Vec2::ZERO,
                min_distance: 3.0,
                max_distance: 25.0,
                max_elevation: PI * 0.49,
            }
        }

        pub fn position(&self) -> Vec3 {
            let x = self.azimuth.cos() * self.elevation.cos() * self.distance;
            let y = self.elevation.sin() * self.distance;
            let z = self.azimuth.sin() * self.elevation.cos() * self.distance;

            self.look_at + Vec3::new(x, y, z)
        }

        pub fn update(&mut self, dt: f32) {
            if self.auto_rotate {
                self.azimuth += self.rotation_speed * dt;
                if self.azimuth >= TAU {
                    self.azimuth -= TAU;
                }
            }
        }

        pub fn handle_mouse_pressed(&mut self, pos: Vec2) {
            self.is_dragging = true;
            self.last_mouse_pos = pos;
            self.auto_rotate = false;
        }

        pub fn handle_mouse_released(&mut self) {
            self.is_dragging = false;
        }

        pub fn handle_mouse_moved(&mut self, pos: Vec2) {
            if self.is_dragging {
                let delta = pos - self.last_mouse_pos;

                // Adjust sensitivity
                let sensitivity = 0.01;

                // Update camera angles based on mouse delta
                self.azimuth += delta.x * sensitivity;
                self.elevation += delta.y * sensitivity;

                // Clamp elevation
                self.elevation = self
                    .elevation
                    .clamp(-self.max_elevation, self.max_elevation);

                // Normalize azimuth
                self.azimuth = self.azimuth.rem_euclid(TAU);

                self.last_mouse_pos = pos;
            }
        }

        pub fn handle_key(&mut self, key: Key) {
            const ROTATION_STEP: f32 = 0.02;
            const ZOOM_STEP: f32 = 0.2;

            match key {
                Key::Left | Key::A => {
                    self.azimuth -= ROTATION_STEP;
                    self.auto_rotate = false;
                }
                Key::Right | Key::D => {
                    self.azimuth += ROTATION_STEP;
                    self.auto_rotate = false;
                }
                Key::Up => {
                    self.elevation = (self.elevation + ROTATION_STEP).min(self.max_elevation);
                    self.auto_rotate = false;
                }
                Key::Down => {
                    self.elevation = (self.elevation - ROTATION_STEP).max(-self.max_elevation);
                    self.auto_rotate = false;
                }
                Key::W | Key::Plus | Key::Equals => {
                    self.distance = (self.distance - ZOOM_STEP).max(self.min_distance);
                }
                Key::S | Key::Minus => {
                    self.distance = (self.distance + ZOOM_STEP).min(self.max_distance);
                }
                Key::R => {
                    self.auto_rotate = !self.auto_rotate;
                    println!("Auto-rotate: {}", self.auto_rotate);
                }
                Key::Home | Key::H => {
                    self.reset();
                    println!("Camera reset to home position");
                }
                _ => {}
            }

            // Normalize azimuth to [0, TAU)
            self.azimuth = self.azimuth.rem_euclid(TAU);
        }

        pub fn reset(&mut self) {
            self.azimuth = 0.0;
            self.elevation = PI * 0.1;
            self.distance = 8.0;
            self.auto_rotate = false;
            self.is_dragging = false;
        }
    }

    impl Default for OrbitalCamera {
        fn default() -> Self {
            Self::new()
        }
    }
}

// ============================================================================
// UNIFORMS MODULE - GPU data management
// ============================================================================

mod uniforms {
    use crate::camera::OrbitalCamera;
    use nannou::prelude::*;

    /// Global simulation uniforms - time, input, screen data
    #[repr(C)]
    #[derive(Copy, Clone, bytemuck::Pod, bytemuck::Zeroable)]
    pub struct GlobalUniforms {
        pub time: f32,
        pub delta_time: f32,
        pub frame_count: u32,
        pub _padding1: u32,
        pub resolution: [f32; 2],
        pub mouse_position: [f32; 2],
    }

    /// Camera uniforms - view and projection data
    #[repr(C)]
    #[derive(Copy, Clone, bytemuck::Pod, bytemuck::Zeroable)]
    pub struct CameraUniforms {
        pub position: [f32; 3],
        pub _padding1: u32,
        pub look_at: [f32; 3],
        pub _padding2: u32,
        pub fov: f32,
        pub near_plane: f32,
        pub far_plane: f32,
        pub _padding3: u32,
    }

    impl GlobalUniforms {
        pub fn new(window_size: (u32, u32)) -> Self {
            Self {
                time: 0.0,
                delta_time: 0.0,
                frame_count: 0,
                _padding1: 0,
                resolution: [window_size.0 as f32, window_size.1 as f32],
                mouse_position: [0.0, 0.0],
            }
        }

        pub fn update(&mut self, time: f32, delta_time: f32, frame_count: u32, mouse: Vec2) {
            self.time = time;
            self.delta_time = delta_time;
            self.frame_count = frame_count;
            self.mouse_position = [mouse.x, mouse.y];
        }

        pub fn update_resolution(&mut self, size: Vec2) {
            self.resolution = [size.x, size.y];
        }
    }

    impl CameraUniforms {
        pub fn from_camera(camera: &OrbitalCamera) -> Self {
            let pos = camera.position();
            Self {
                position: [pos.x, pos.y, pos.z],
                _padding1: 0,
                look_at: [camera.look_at.x, camera.look_at.y, camera.look_at.z],
                _padding2: 0,
                fov: camera.fov,
                near_plane: camera.near_plane,
                far_plane: camera.far_plane,
                _padding3: 0,
            }
        }
    }
}

// ============================================================================
// RENDERER MODULE - WebGPU abstraction and pipeline management
// ============================================================================

mod renderer {
    use crate::uniforms::{CameraUniforms, GlobalUniforms};
    use nannou::prelude::*;
    use nannou::wgpu;

    #[repr(C)]
    #[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
    struct Vertex {
        position: [f32; 2],
    }

    pub struct Renderer {
        render_pipeline: wgpu::RenderPipeline,
        vertex_buffer: wgpu::Buffer,
        global_uniform_buffer: wgpu::Buffer,
        camera_uniform_buffer: wgpu::Buffer,
        global_bind_group: wgpu::BindGroup,
        camera_bind_group: wgpu::BindGroup,
    }

    impl Renderer {
        pub fn new(device: &wgpu::Device, format: wgpu::TextureFormat, sample_count: u32) -> Self {
            // Create vertex buffer
            let vertex_buffer = Self::create_vertex_buffer(device);

            // Create uniform buffers
            let global_uniform_buffer = Self::create_uniform_buffer::<GlobalUniforms>(
                device,
                "Global Uniform Buffer",
                &GlobalUniforms::new((800, 600)),
            );
            let camera_uniform_buffer = Self::create_uniform_buffer::<CameraUniforms>(
                device,
                "Camera Uniform Buffer",
                &CameraUniforms::from_camera(&crate::camera::OrbitalCamera::new()),
            );

            // Create bind group layouts
            let global_bind_group_layout =
                Self::create_bind_group_layout(device, "Global Bind Group Layout");
            let camera_bind_group_layout =
                Self::create_bind_group_layout(device, "Camera Bind Group Layout");

            // Create bind groups
            let global_bind_group = Self::create_bind_group(
                device,
                "Global Bind Group",
                &global_bind_group_layout,
                &global_uniform_buffer,
            );
            let camera_bind_group = Self::create_bind_group(
                device,
                "Camera Bind Group",
                &camera_bind_group_layout,
                &camera_uniform_buffer,
            );

            // Create shader and pipeline
            let shader = Self::create_shader(device);
            let render_pipeline = Self::create_render_pipeline(
                device,
                &shader,
                &global_bind_group_layout,
                &camera_bind_group_layout,
                format,
                sample_count,
            );

            Self {
                render_pipeline,
                vertex_buffer,
                global_uniform_buffer,
                camera_uniform_buffer,
                global_bind_group,
                camera_bind_group,
            }
        }

        pub fn update_global_uniforms(&self, queue: &wgpu::Queue, uniforms: &GlobalUniforms) {
            queue.write_buffer(
                &self.global_uniform_buffer,
                0,
                bytemuck::cast_slice(&[*uniforms]),
            );
        }

        pub fn update_camera_uniforms(&self, queue: &wgpu::Queue, uniforms: &CameraUniforms) {
            queue.write_buffer(
                &self.camera_uniform_buffer,
                0,
                bytemuck::cast_slice(&[*uniforms]),
            );
        }

        pub fn render<'a>(&'a self, render_pass: &mut wgpu::RenderPass<'a>) {
            render_pass.set_pipeline(&self.render_pipeline);
            render_pass.set_bind_group(0, &self.global_bind_group, &[]);
            render_pass.set_bind_group(1, &self.camera_bind_group, &[]);
            render_pass.set_vertex_buffer(0, self.vertex_buffer.slice(..));
            render_pass.draw(0..4, 0..1);
        }

        fn create_vertex_buffer(device: &wgpu::Device) -> wgpu::Buffer {
            let vertices = [
                Vertex {
                    position: [-1.0, -1.0],
                },
                Vertex {
                    position: [1.0, -1.0],
                },
                Vertex {
                    position: [-1.0, 1.0],
                },
                Vertex {
                    position: [1.0, 1.0],
                },
            ];

            device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("Vertex Buffer"),
                contents: bytemuck::cast_slice(&vertices),
                usage: wgpu::BufferUsages::VERTEX,
            })
        }

        fn create_uniform_buffer<T: bytemuck::Pod>(
            device: &wgpu::Device,
            label: &str,
            data: &T,
        ) -> wgpu::Buffer {
            device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some(label),
                contents: bytemuck::cast_slice(&[*data]),
                usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            })
        }

        fn create_shader(device: &wgpu::Device) -> wgpu::ShaderModule {
            device.create_shader_module(wgpu::ShaderModuleDescriptor {
                label: Some("Ray Marching Shader"),
                source: wgpu::ShaderSource::Wgsl(include_str!("shader.wgsl").into()),
            })
        }

        fn create_bind_group_layout(device: &wgpu::Device, label: &str) -> wgpu::BindGroupLayout {
            device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
                label: Some(label),
                entries: &[wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::VERTEX_FRAGMENT,
                    ty: wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                }],
            })
        }

        fn create_bind_group(
            device: &wgpu::Device,
            label: &str,
            layout: &wgpu::BindGroupLayout,
            buffer: &wgpu::Buffer,
        ) -> wgpu::BindGroup {
            device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some(label),
                layout,
                entries: &[wgpu::BindGroupEntry {
                    binding: 0,
                    resource: buffer.as_entire_binding(),
                }],
            })
        }

        fn create_render_pipeline(
            device: &wgpu::Device,
            shader: &wgpu::ShaderModule,
            global_bind_group_layout: &wgpu::BindGroupLayout,
            camera_bind_group_layout: &wgpu::BindGroupLayout,
            format: wgpu::TextureFormat,
            sample_count: u32,
        ) -> wgpu::RenderPipeline {
            let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
                label: Some("Pipeline Layout"),
                bind_group_layouts: &[global_bind_group_layout, camera_bind_group_layout],
                push_constant_ranges: &[],
            });

            let vertex_buffer_layout = wgpu::VertexBufferLayout {
                array_stride: std::mem::size_of::<Vertex>() as wgpu::BufferAddress,
                step_mode: wgpu::VertexStepMode::Vertex,
                attributes: &[wgpu::VertexAttribute {
                    offset: 0,
                    shader_location: 0,
                    format: wgpu::VertexFormat::Float32x2,
                }],
            };

            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some("Ray Marching Pipeline"),
                layout: Some(&pipeline_layout),
                vertex: wgpu::VertexState {
                    module: shader,
                    entry_point: "vs_main",
                    buffers: &[vertex_buffer_layout],
                },
                fragment: Some(wgpu::FragmentState {
                    module: shader,
                    entry_point: "fs_main",
                    targets: &[Some(wgpu::ColorTargetState {
                        format,
                        blend: Some(wgpu::BlendState::REPLACE),
                        write_mask: wgpu::ColorWrites::ALL,
                    })],
                }),
                primitive: wgpu::PrimitiveState {
                    topology: wgpu::PrimitiveTopology::TriangleStrip,
                    ..Default::default()
                },
                depth_stencil: None,
                multisample: wgpu::MultisampleState {
                    count: sample_count,
                    ..Default::default()
                },
                multiview: None,
            })
        }
    }
}

// ============================================================================
// APPLICATION STATE
// ============================================================================

struct Model {
    renderer: renderer::Renderer,
    camera: camera::OrbitalCamera,
    timer: timing::PrecisionTimer,
    global_uniforms: uniforms::GlobalUniforms,
    camera_uniforms: uniforms::CameraUniforms,
    mouse_position: Vec2,
}

// ============================================================================
// NANNOU CALLBACKS
// ============================================================================

fn model(app: &App) -> Model {
    let window = app.main_window();
    let device = window.device();
    let format = Frame::TEXTURE_FORMAT;
    let sample_count = window.msaa_samples();
    let (w, h) = window.inner_size_pixels();

    let renderer = renderer::Renderer::new(device, format, sample_count);
    let camera = camera::OrbitalCamera::new();
    let timer = timing::PrecisionTimer::new();
    let global_uniforms = uniforms::GlobalUniforms::new((w, h));
    let camera_uniforms = uniforms::CameraUniforms::from_camera(&camera);

    Model {
        renderer,
        camera,
        timer,
        global_uniforms,
        camera_uniforms,
        mouse_position: Vec2::ZERO,
    }
}

fn event(app: &App, model: &mut Model, event: Event) {
    match event {
        Event::WindowEvent {
            simple: Some(event),
            ..
        } => match event {
            WindowEvent::MouseMoved(pos) => {
                // Convert mouse position to centered coordinates
                let window = app.main_window();
                let (w, h) = window.inner_size_pixels();
                let centered_pos = Vec2::new(
                    pos.x - w as f32 / 2.0,
                    h as f32 / 2.0 - pos.y, // Flip Y to match screen coordinates
                );
                model.mouse_position = centered_pos;
                model.camera.handle_mouse_moved(centered_pos);
            }
            WindowEvent::MousePressed(_button) => {
                model.camera.handle_mouse_pressed(model.mouse_position);
            }
            WindowEvent::MouseReleased(_button) => {
                model.camera.handle_mouse_released();
            }
            WindowEvent::Resized(_size) => {
                let (w, h) = app.main_window().inner_size_pixels();
                model
                    .global_uniforms
                    .update_resolution(vec2(w as f32, h as f32));
            }
            WindowEvent::KeyPressed(key) => {
                model.camera.handle_key(key);
            }
            _ => {}
        },
        _ => {}
    }
}

fn update(app: &App, model: &mut Model, _update: Update) {
    // Update timing
    let (total_time, delta_time, frame_count) = model.timer.tick();

    // Update camera animation
    model.camera.update(delta_time);

    // Update uniforms
    model
        .global_uniforms
        .update(total_time, delta_time, frame_count, model.mouse_position);
    model.camera_uniforms = uniforms::CameraUniforms::from_camera(&model.camera);

    // Send to GPU
    let window = app.main_window();
    let queue = window.queue();
    model
        .renderer
        .update_global_uniforms(queue, &model.global_uniforms);
    model
        .renderer
        .update_camera_uniforms(queue, &model.camera_uniforms);

    // Performance logging
    if frame_count % 300 == 0 {
        let avg_fps = model.timer.average_fps();
        println!(
            "Frame {}: {:.1} FPS, DT: {:.3}ms",
            frame_count,
            avg_fps,
            delta_time * 1000.0
        );
    }
}

fn view(_app: &App, model: &Model, frame: Frame) {
    let mut encoder = frame.command_encoder();

    {
        let mut render_pass = wgpu::RenderPassBuilder::new()
            .color_attachment(frame.texture_view(), |color| color)
            .begin(&mut encoder);

        model.renderer.render(&mut render_pass);
    }
}
