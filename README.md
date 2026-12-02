<h1 align="center">Dog_deploy</h1>
<p align="center"><strong>Reinforcement Learning Deployment for Wheel-Legged Robots</strong></p>

<p align="center">
  <img alt="C++17" src="https://img.shields.io/badge/C%2B%2B17-344054?style=flat-square">
  <a href="https://github.com/ros2/ros2_documentation/blob/humble/source/Installation/Ubuntu-Install-Debs.rst"><img alt="ROS 2 Humble" src="https://img.shields.io/badge/ROS%202%20Humble-344054?style=flat-square"></a>
  <a href="https://onnxruntime.ai/"><img alt="ONNX Runtime" src="https://img.shields.io/badge/ONNX%20Runtime-344054?style=flat-square"></a>
  <a href="https://www.kernel.org/"><img alt="Linux" src="https://img.shields.io/badge/Linux-344054?style=flat-square"></a>
  <a href="https://docs.kernel.org/networking/can.html"><img alt="CAN/CAN-FD" src="https://img.shields.io/badge/CAN%2FCAN--FD-344054?style=flat-square"></a>
</p>

<p align="center"><strong>English</strong> · <a href="README_CN.md">简体中文</a></p>

## Project Overview

Dog_deploy runs the Robocon 2026 four-wheel legged robot's reinforcement learning policy on physical hardware. The C++ node reads the IMU and motor feedback, runs the ONNX policy, and commands 12 leg joints and four wheel motors. The deployment target is the RDK X5 with ROS 2 Humble.

<p align="center">
  <img src="https://github.com/HaoRan666666/Robocon_Wheeldog_2026/raw/6e0fded8537a04f4642b0fa38f361ec88cf62bb6/docs/media/wheeled_quadruped_hardware_demo.gif" width="480" alt="Motion demo on the physical WheelDog robot">
</p>
<p align="center"><a href="https://github.com/HaoRan666666/Robocon_Wheeldog_2026#hardware-demo">WheelDog hardware demonstration</a></p>

## Features

- **C++ policy inference** uses ONNX Runtime on the CPU, checks the model input size at startup, and binds tensors to preallocated buffers.
- **Configurable policy processing** uses YAML for observation components, history layout, action scaling and clipping. Joint mapping stays consistent across the policy, robot model and motor wiring.
- **Multithreaded control** separates policy inference from motor updates. The node requests Linux `SCHED_FIFO` scheduling and memory locking.
- **Hardware abstraction** exposes IMU and motor drivers through common interfaces. The motor library implements SocketCAN for CAN and CAN-FD. The robot uses four Classical CAN buses with LRO 8462 leg motors (`LRO_CAN`) and RS02 wheel motors (`LINGZU`).
- **ROS 2 operation** provides joystick and velocity commands, state and action telemetry, and services for motor and inference management.

## System Architecture

```mermaid
flowchart TB
  Joy["Joystick · /joy"] --> Cmd["Select and limit velocity command"]
  Twist["External command · /cmd_vel"] --> Cmd
  Cmd --> Obs
  subgraph Inference["Policy inference thread · 50 Hz nominal"]
    Obs["Build observation and stack history"] --> Policy["ONNX Runtime policy"]
    Policy --> Map["Clip and scale actions · map USD to URDF"]
  end
  subgraph Control["Motor control thread · 400 Hz nominal"]
    Smooth["Smooth position and velocity targets"]
  end
  Map --> Smooth
  Smooth -->|Leg position and wheel velocity| HW["RobotInterface · IMUDriver and MotorDriver"]
  HW -->|Body-frame IMU and joint feedback| Obs
  IMU["DAMIAO IMU · serial"] --> HW
  HW -->|Motor commands| CAN["SocketCAN CAN/CAN-FD transport<br/>Four Classical CAN buses configured"]
  CAN -->|Encoder and motor feedback| HW
  CAN <-->|Commands and feedback| Legs["12 LRO leg joints"]
  CAN <-->|Commands and feedback| Wheels["4 RS02 wheel motors"]
```

The hardware layer runs the four buses in parallel, processes motors on each bus sequentially, and checks for missing motor responses. ROS 2 telemetry exposes the closed-loop state for inspection. [Motor I/O implementation](src/inference/src/robot_interface.cpp) · [Observation implementation](src/inference/src/obs_manager.cpp)

## Quick Start

### Clone Repository

With Git installed, check out the deployment branch.

```bash
git clone --branch RDK https://github.com/HaoRan666666/Dog_deploy.git
cd Dog_deploy
```

### Environment Requirements and Installation

Use Ubuntu 22.04 on the RDK X5 with ROS 2 Humble configured. The build uses C++17, CMake 3.16 or newer, Python 3 development headers and colcon. The repository includes ONNX Runtime 1.21.0 for both CPU architectures and yaml-cpp 0.9.0. [ROS 2 Humble installation](https://github.com/ros2/ros2_documentation/blob/humble/source/Installation/Ubuntu-Install-Debs.rst)

After configuring the ROS 2 apt repository, install the build dependencies and the joystick driver.

```bash
sudo apt update
sudo apt install -y git build-essential cmake ccache python3-dev \
  python3-colcon-common-extensions libeigen3-dev libfmt-dev \
  libboost-system-dev libspdlog-dev pybind11-dev iproute2 \
  ros-humble-ros-base ros-humble-joy
```

### Build

Run from the repository root. Colcon builds `damiao_imu` and `motors` before `inference`.

```bash
source /opt/ros/humble/setup.bash
colcon build --packages-up-to inference
source install/setup.bash
```

If this checkout was built before the package rename, build in a fresh workspace or use new colcon build and install directories, then source the new setup file.

### Policy Preparation

Export a single-input ONNX policy from [Dog_train](https://github.com/HaoRan666666/Dog_train) and place it under `src/inference/robots/wheel_quad/models/`. Set `model_names` in [`configs/default.yaml`](src/inference/robots/wheel_quad/configs/default.yaml) to the model filename, or create a separate strategy YAML in the same `configs/` directory and select it with `policy:=<name>`. The checked-in default points to `policy_flat_092243.onnx`. Rerun the Build command after changing models or YAML files so the launch file sees the updated assets in the installed package.

### Hardware Setup

The [hardware configuration](src/inference/robots/wheel_quad/robot.yaml) assigns `can0` through `can3` to the front-left, front-right, rear-left and rear-right legs, respectively. Each bus uses IDs 1–4 for the three leg joints and the wheel. The default DAMIAO IMU device is `/dev/ttyACM0`. Check the detected interfaces and update `motor_interface` and `imu_interface` if the board enumerates them differently.

```bash
ip -details link show type can
ls -l /dev/ttyACM0
```

If the adapters have not been configured, bring up the four interfaces as Classical CAN at the repository's reference bitrate of 1 Mbit/s. Confirm the bitrate and interface names against the actual wiring first.

```bash
for iface in can0 can1 can2 can3; do
  sudo ip link set dev "$iface" down
  sudo ip link set dev "$iface" type can bitrate 1000000
  sudo ip link set dev "$iface" up
done
```

For a serial device owned by `dialout`, add the running user to that group if needed with `sudo usermod -aG dialout "$USER"` and sign in again. Check the real-time permissions in [Real-time Control](#real-time-control) before launching the inference node.

**Before enabling the motors**

1. Support the chassis securely with all legs and wheels clear of the ground. Keep a tested physical motor-power cutoff within reach.
2. Verify one motor at a time against the bus, ID and type in `robot.yaml`. Check joint direction and encoder zero. Account for any hardware zeroing when setting software offsets.
3. Verify IMU orientation, axis signs and the IMU-to-body transform. Confirm that the projected gravity is consistent with the upright pose.
4. Check default pose, joint soft limits, command limits and action scaling/clipping for the selected policy. Start with low commands and observe targets and feedback while the robot is supported.

See the [staged hardware test guide](DEPLOYMENT_TEST.md) for the test sequence. Use this README and the current YAML for board settings and control mappings.

### Deployment

From the repository root in each terminal, source `/opt/ros/humble/setup.bash` and `install/setup.bash`. For gamepad operation, run `ros2 run joy joy_node` in a separate terminal and verify the mapping on `/joy`.

```bash
ros2 launch inference inference.launch.py robot:=wheel_quad policy:=default
```

Launch opens the hardware interfaces with policy inference paused. With the robot supported, press **B** to enable the motors, **A** for the standing transition, then **X** to start inference. Observe `/action`, `/joint_states` and `/imu` before testing on the ground.

## Configuration

### Hardware Configuration

Source file: [`src/inference/robots/wheel_quad/robot.yaml`](src/inference/robots/wheel_quad/robot.yaml).

| YAML fields | Purpose |
| --- | --- |
| `imu.imu_type`, `imu_interface_type`, `imu_interface`, `imu_id` | DAMIAO IMU, serial transport, device path and configured device ID |
| `motors.motor_interface_type`, `motor_interface`, `motor_num`, `motor_id` | CAN mode, Linux interface names, motor count and ID per bus |
| `motors.motor_type`, `motor_model`, `master_id_offset` | Driver selection, model index and host-ID parameter |
| `motors.motor_zero_offset`, `robot.motor_sign` | Software encoder zero offsets and rotation signs |
| `robot.urdf2motor` | URDF joint index to motor-array index |
| `robot.kp`, `kd` | Motor PD gains. The wheel position gains are zero. |
| `robot.extrinsic_R` | Row-major IMU-to-body rotation matrix used to align IMU feedback |

### Policy Configuration

The following excerpt shows the model and observation settings in [`default.yaml`](src/inference/robots/wheel_quad/configs/default.yaml).

```yaml
inference_node:
    ros__parameters:
        model_names: ["policy_flat_092243.onnx"]
        obs_layouts:
          - "ang_vel:3, gravity_b:3, cmd_vel:3, dof_pos:12, dof_vel:16, last_action:16"
        frame_stacks: [3]
        obs_stack_orders: ["obs_major"]
```

| YAML fields | Purpose and current configuration |
| --- | --- |
| `model_names` | Model filenames resolved from `wheel_quad/models/` by the launch configuration |
| `obs_layouts`, `obs_scales_*`, `clip_observations` | Ordered observation components, scaling and clipping |
| `frame_stacks`, `obs_stack_orders` | Three frames in `obs_major` order. Each component's history is contiguous, oldest to newest. |
| `usd2urdf`, `joint_default_angle`, `wheel_joint_indices` | Map training joint indices to URDF, define the neutral leg pose, and select wheel outputs (USD indices 12–15). |
| `action_scales`, `clip_actions`, `act_alpha`, `clip_cmd` | Raw action clipping, per-joint scale, target smoothing and command limits |
| `dt`, `decimation` | 2.5 ms motor-control period and eight control periods per policy step |
| `joint_limits`, `gravity_z_upper` | Joint position and projected-gravity thresholds used to stop the node on an unsafe state |

The default observation is **53 values per frame**: body angular velocity (3), projected gravity (3), velocity command (3), relative leg joint positions (12), all joint velocities (16), and previous policy action (16). The default ONNX model input `obs` is `[1, 159]` and output `actions` is `[1, 16]`. After clipping and scaling, the leg outputs are offsets from the default pose and the wheel outputs are velocity targets.

When replacing a model, match the training and deployment joint order, observation dimensions and coordinate frames, normalization, history order, action scales and control rates. Verify each input and output index even when tensor sizes match. The default model contains normalization operations, so account for embedded preprocessing when configuring observation scales.

## Real-time Control

| Execution context | Configured period | Scheduling in the source |
| --- | --- | --- |
| ROS 2 executor | Event-driven | Main thread requests `SCHED_FIFO` priority 50 and spins a two-thread executor. |
| Policy inference thread | `dt × decimation = 2.5 ms × 8 = 20 ms` · **50 Hz** | Requests `SCHED_FIFO` priority 70. Builds observations, runs the policy and updates targets. |
| Motor control thread | `dt = 2.5 ms` · **400 Hz** | Requests `SCHED_FIFO` priority 70. Smooths targets and sends motor commands. |

The frequencies come from `default.yaml` and represent configured rates. RDK X5 timing measurements have not been recorded here. The process calls `mlockall(MCL_CURRENT | MCL_FUTURE)` and logs a warning if it fails. Real-time scheduling failure prevents startup on the main thread or requests ROS 2 shutdown on a worker thread. Check the launching session with `ulimit -r` and `ulimit -l`. For an unprivileged process without `CAP_SYS_NICE`, configure an `rtprio` limit of at least 70 and a `memlock` limit sufficient for the process. [Thread implementation](src/inference/src/inference_node.cpp)

## ROS 2 Interfaces

### Joystick

The mapping uses the indices received on `/joy`. Check them with `ros2 topic echo /joy` for the attached controller.

| Input | Index | Function |
| --- | --- | --- |
| B | `buttons[1]` | Toggle motor enable and disable. Pauses inference first if active. |
| A | `buttons[0]` | Transition to the default standing pose with motors enabled. |
| X | `buttons[3]` | Start inference or pause and return to the standing pose. |
| Y | `buttons[4]` | Switch between joystick and `/cmd_vel` velocity inputs. |
| Left stick vertical | `axes[1]` | Forward and reverse velocity |
| Left stick horizontal | `axes[0]` | Lateral velocity |
| Right stick horizontal | `axes[2]` | Yaw rate |

`LB` (`buttons[6]`) and the `/joint_ref_states` input activate only when the loaded policy declares an `interrupt` observation. The default policy leaves this mode inactive.

### Topics

| Topic | ROS 2 type | Direction and purpose |
| --- | --- | --- |
| `/joy` | `sensor_msgs/msg/Joy` | Inference input. Button commands and joystick velocity. |
| `/cmd_vel` | `geometry_msgs/msg/Twist` | Inference input. Uses `linear.x`, `linear.y` and `angular.z` when external commands are selected. |
| `/joint_ref_states` | `sensor_msgs/msg/JointState` | Inference input used by the optional interrupt mode. |
| `/action` | `sensor_msgs/msg/JointState` | Inference output. Position target telemetry in `position`; wheel velocity targets are sent through the internal control path. |
| `/joint_states` | `sensor_msgs/msg/JointState` | Inference output. Joint position and velocity; `effort` holds the motor current feedback returned by the driver. |
| `/imu` | `sensor_msgs/msg/Imu` | Inference output. Orientation and angular velocity aligned to the body frame. |
| `/imu/data` | `sensor_msgs/msg/Imu` | Standalone IMU node output. |
| `/imu/data_raw` | `damiao_imu/msg/DamiaoImuData` | Standalone IMU node output with sensor fields. |

### Services

All services use `std_srvs/srv/Trigger` (for example, `ros2 service call /read_imu std_srvs/srv/Trigger`).

| Service | Function |
| --- | --- |
| `/init_motors`, `/deinit_motors` | Enable or disable the motors. |
| `/stand_up`, `/reset_joints` | Interpolate to the standing pose or reset to the default joint angles. |
| `/start_inference`, `/stop_inference` | Start or stop policy updates. Motor enable and disable have separate services. |
| `/refresh_joints`, `/read_joints` | Request fresh motor feedback or publish the current joint state. |
| `/read_imu` | Read and publish IMU orientation and angular velocity. |
| `/clear_errors` | Clear motor faults. |
| `/set_zeros` | Set the motor encoder zeros while inference is stopped. |

[ROS 2 callbacks and publishers](src/inference/src/ros_interface.cpp) · [Service registration](src/inference/src/inference_node.hpp)

### IMU Debugging

Use the standalone node with the inference node stopped so the serial device has a single owner. In separate terminals with the workspace sourced, run the launch and echo commands.

```bash
ros2 launch damiao_imu damiao_imu.launch.py device:=/dev/ttyACM0
ros2 topic echo /imu/data
```

Use `ros2 topic echo /imu/data_raw` to inspect the decoded sensor fields. [IMU driver and message details](src/damiao_imu/README.md)

## Repository Structure

```text
Dog_deploy/
├── src/
│   ├── damiao_imu/                    # DAMIAO IMU driver and standalone ROS 2 node
│   ├── motors/                        # LRO/RS02 drivers and CAN/CAN-FD transports
│   └── inference/                     # Policy inference and robot control
│       ├── include/                   # Hardware abstraction interface
│       ├── src/                       # Control loops, observations and ROS 2 interfaces
│       ├── launch/                    # Inference launch entry point
│       ├── robots/wheel_quad/
│       │   ├── robot.yaml             # Hardware configuration
│       │   ├── configs/default.yaml  # Default policy parameters
│       │   └── models/               # ONNX model files for deployment
│       └── thirdparty/                # ONNX Runtime and yaml-cpp archives
├── description/RP_wd/                # Robot models and assets (URDF, MJCF, USD)
└── scripts/                          # Auxiliary tools and examples
```

## Platform Compatibility

| Environment | Verification status |
| --- | --- |
| Ubuntu 22.04 · ROS 2 Humble · x86_64 | Local build and launch argument checks. |
| RDK X5 · Ubuntu 22.04 · ROS 2 Humble · ARM64 | Deployment target. End-to-end hardware and timing verification remain pending. |
| Ubuntu 24.04 · ROS 2 Jazzy · x86_64 | Historical development environment. The current deployment revision has not been revalidated on Jazzy. |

CMake selects the bundled `x64` or `aarch64` ONNX Runtime archive based on the build architecture. Use separate checkouts when moving between x86_64 and ARM64 so each build extracts the library for its own architecture. Rebuild the workspace for the target ROS 2 distribution, including the Python bindings for that environment. On the board, verify the Linux CAN interface names, bitrate, serial access and real-time scheduling limits before starting the node. [Architecture selection](src/inference/thirdparty/CMakeLists.txt) · [Project hardware verification status](https://github.com/HaoRan666666/Robocon_Wheeldog_2026#performance)

## Related Projects

**Isaac Lab Training → Sim2Sim → ONNX Export → Dog_deploy → Real Robot**

| Repository | Description |
| --- | --- |
| [Robocon_Wheeldog_2026](https://github.com/HaoRan666666/Robocon_Wheeldog_2026) | Complete four-wheel legged robot project, hardware design and demonstration status. |
| [Dog_train](https://github.com/HaoRan666666/Dog_train) | Isaac Lab reinforcement learning training, Sim2Sim validation and policy export. |
