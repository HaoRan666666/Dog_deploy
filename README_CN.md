<h1 align="center">Dog_deploy</h1>
<p align="center"><strong>Reinforcement Learning Deployment for Wheel-Legged Robots</strong></p>

<p align="center">
  <img alt="C++17" src="https://img.shields.io/badge/C%2B%2B17-344054?style=flat-square">
  <a href="https://github.com/ros2/ros2_documentation/blob/humble/source/Installation/Ubuntu-Install-Debs.rst"><img alt="ROS 2 Humble" src="https://img.shields.io/badge/ROS%202%20Humble-344054?style=flat-square"></a>
  <a href="https://onnxruntime.ai/"><img alt="ONNX Runtime" src="https://img.shields.io/badge/ONNX%20Runtime-344054?style=flat-square"></a>
  <a href="https://www.kernel.org/"><img alt="Linux" src="https://img.shields.io/badge/Linux-344054?style=flat-square"></a>
  <a href="https://docs.kernel.org/networking/can.html"><img alt="CAN/CAN-FD" src="https://img.shields.io/badge/CAN%2FCAN--FD-344054?style=flat-square"></a>
</p>

<p align="center"><a href="README.md">English</a> · <strong>简体中文</strong></p>

## 项目概览

Dog_deploy 是 Robocon 2026 四轮足机器人的强化学习策略实机部署程序。C++ 节点读取 IMU 和电机反馈，运行 ONNX 策略，并控制 12 个腿部关节和 4 个轮电机。最终部署平台为运行 ROS 2 Humble 的 RDK X5。

<p align="center">
  <img src="https://github.com/HaoRan666666/Robocon_Wheeldog_2026/raw/6e0fded8537a04f4642b0fa38f361ec88cf62bb6/docs/media/wheeled_quadruped_hardware_demo.gif" width="480" alt="WheelDog 四轮足机器人实机运动演示">
</p>
<p align="center"><a href="https://github.com/HaoRan666666/Robocon_Wheeldog_2026/blob/main/README_CN.md#实机演示">WheelDog 实机演示</a></p>

## 核心特性

- **C++ 策略推理**使用 ONNX Runtime 在 CPU 上运行，启动时校验模型输入大小，并将张量绑定到预分配的缓冲区。
- **可配置的策略处理**通过 YAML 定义观测分量、历史帧排列、动作缩放和截断，保持策略、机器人模型和实机接线的关节索引一致。
- **多线程控制**将策略推理与电机更新分开，节点请求 Linux `SCHED_FIFO` 实时调度和内存锁定。
- **硬件抽象**统一 IMU 与电机驱动接口。电机库通过 SocketCAN 实现 CAN 和 CAN-FD 通信。整机使用四路经典 CAN，腿部为 LRO 8462（`LRO_CAN`），轮部为 RS02（`LINGZU`）。
- **ROS 2 操作接口**提供手柄和速度指令输入、状态和动作监控，以及电机和推理管理服务。

## 系统架构

```mermaid
flowchart TB
  Joy["手柄 · /joy"] --> Cmd["选择速度指令来源并限幅"]
  Twist["外部指令 · /cmd_vel"] --> Cmd
  Cmd --> Obs
  subgraph Inference["策略推理线程 · 标称 50 Hz"]
    Obs["构建观测并堆叠历史帧"] --> Policy["ONNX Runtime 策略推理"]
    Policy --> Map["动作截断与缩放 · USD 到 URDF 映射"]
  end
  subgraph Control["电机控制线程 · 标称 400 Hz"]
    Smooth["平滑位置和速度目标"]
  end
  Map --> Smooth
  Smooth -->|腿部位置和轮部速度| HW["RobotInterface · IMUDriver 和 MotorDriver"]
  HW -->|机体坐标系下的 IMU 数据及关节反馈| Obs
  IMU["达妙 IMU · 串口"] --> HW
  HW -->|电机指令| CAN["SocketCAN CAN/CAN-FD 通信层<br/>当前配置为四路经典 CAN"]
  CAN -->|编码器和电机反馈| HW
  CAN <-->|指令与反馈| Legs["12 个 LRO 腿部关节"]
  CAN <-->|指令与反馈| Wheels["4 个 RS02 轮电机"]
```

硬件层并行处理四路总线，在同一路总线内依次操作各电机，并检查电机响应是否丢失。ROS 2 话题提供闭环状态供调试观察。[电机通信实现](src/inference/src/robot_interface.cpp) · [观测实现](src/inference/src/obs_manager.cpp)

## 快速开始

### 克隆仓库

安装 Git 后检出部署分支。

```bash
git clone --branch RDK https://github.com/HaoRan666666/Dog_deploy.git
cd Dog_deploy
```

### 环境要求与依赖安装

在 RDK X5 上准备 Ubuntu 22.04 和 ROS 2 Humble。构建使用 C++17、CMake 3.16 或以上版本、Python 3 开发头文件和 colcon。仓库内置两种 CPU 架构的 ONNX Runtime 1.21.0 和 yaml-cpp 0.9.0。[ROS 2 Humble 安装说明](https://github.com/ros2/ros2_documentation/blob/humble/source/Installation/Ubuntu-Install-Debs.rst)

配置 ROS 2 apt 软件源后，安装构建依赖和手柄驱动。

```bash
sudo apt update
sudo apt install -y git build-essential cmake ccache python3-dev \
  python3-colcon-common-extensions libeigen3-dev libfmt-dev \
  libboost-system-dev libspdlog-dev pybind11-dev iproute2 \
  ros-humble-ros-base ros-humble-joy
```

### 编译工作空间

在仓库根目录执行。colcon 会先构建 `damiao_imu` 和 `motors`，再构建 `inference`。

```bash
source /opt/ros/humble/setup.bash
colcon build --packages-up-to inference
source install/setup.bash
```

如果在包改名前编译过此仓库，请在新的工作空间构建，或给 colcon 指定新的构建和安装目录，然后加载新的环境脚本。

### 准备策略

从 [Dog_train](https://github.com/HaoRan666666/Dog_train) 导出单输入 ONNX 策略，放入 `src/inference/robots/wheel_quad/models/`。在 [`configs/default.yaml`](src/inference/robots/wheel_quad/configs/default.yaml) 的 `model_names` 中填写模型文件名，也可以在同一 `configs/` 目录创建独立策略 YAML，再用 `policy:=<名称>` 选择。仓库默认配置指向 `policy_flat_092243.onnx`。替换模型或 YAML 后重新执行编译命令，使 launch 从安装目录读取更新后的文件。

### 硬件准备

[硬件配置](src/inference/robots/wheel_quad/robot.yaml) 将 `can0` 到 `can3` 依次分配给左前、右前、左后和右后腿。每路使用 ID 1–4，依次对应三个腿部关节和轮电机。达妙 IMU 默认使用 `/dev/ttyACM0`。先核对板端实际枚举结果，再按需修改 `motor_interface` 和 `imu_interface`。

```bash
ip -details link show type can
ls -l /dev/ttyACM0
```

如果适配器尚未配置，先核实实际接线、接口名和波特率，再按仓库参考值 1 Mbit/s 启用四路经典 CAN。

```bash
for iface in can0 can1 can2 can3; do
  sudo ip link set dev "$iface" down
  sudo ip link set dev "$iface" type can bitrate 1000000
  sudo ip link set dev "$iface" up
done
```

若串口设备归 `dialout` 组所有且当前用户缺少访问权限，可执行 `sudo usermod -aG dialout "$USER"`，然后重新登录。启动推理节点前按[实时控制](#实时控制)一节核对实时权限。

**首次使能电机前**

1. 稳固架空机身，使四条腿和四个轮子离地，并准备可立即切断电机供电的实物急停。
2. 逐个核对电机所在总线、ID 和型号，检查关节转向和编码器零位。设置软件偏移时应计入已有的硬件标零。
3. 核对 IMU 安装方向、轴正负和 IMU 到机体系的外参，并确认投影重力与直立姿态一致。
4. 核对所选策略的默认姿态、关节软限位、速度指令限幅和动作缩放及截断。架空时先用小指令观察目标和反馈。

分阶段测试顺序见[实机测试流程](DEPLOYMENT_TEST.md)。板端参数和控制映射以本 README 与当前 YAML 为准。

### 启动部署

在仓库根目录打开各终端，分别加载 `/opt/ros/humble/setup.bash` 和 `install/setup.bash`。使用手柄时，在独立终端运行 `ros2 run joy joy_node`，并通过 `/joy` 核对映射。

```bash
ros2 launch inference inference.launch.py robot:=wheel_quad policy:=default
```

启动时节点会打开硬件接口，策略推理处于暂停状态。保持机器人架空，按 **B** 使能电机，按 **A** 平滑过渡到站立姿态，再按 **X** 启动推理。落地前观察 `/action`、`/joint_states` 和 `/imu`。

## 配置

### 硬件配置

配置文件为 [`src/inference/robots/wheel_quad/robot.yaml`](src/inference/robots/wheel_quad/robot.yaml)。

| YAML 字段 | 作用 |
| --- | --- |
| `imu.imu_type`、`imu_interface_type`、`imu_interface`、`imu_id` | 达妙 IMU 型号、串口通信、设备路径及配置 ID |
| `motors.motor_interface_type`、`motor_interface`、`motor_num`、`motor_id` | CAN 类型、Linux 接口名称、各路电机数量和 ID |
| `motors.motor_type`、`motor_model`、`master_id_offset` | 驱动选择、型号索引和主机 ID 参数 |
| `motors.motor_zero_offset`、`robot.motor_sign` | 编码器软件零点偏移和旋转方向 |
| `robot.urdf2motor` | URDF 关节索引到电机数组索引 |
| `robot.kp`、`kd` | 电机 PD 增益。轮电机的位置增益为零。 |
| `robot.extrinsic_R` | 按行存储的 IMU 到机体坐标系旋转矩阵，用于对齐 IMU 反馈 |

### 策略配置

以下模型和观测参数摘自 [`default.yaml`](src/inference/robots/wheel_quad/configs/default.yaml)。

```yaml
inference_node:
    ros__parameters:
        model_names: ["policy_flat_092243.onnx"]
        obs_layouts:
          - "ang_vel:3, gravity_b:3, cmd_vel:3, dof_pos:12, dof_vel:16, last_action:16"
        frame_stacks: [3]
        obs_stack_orders: ["obs_major"]
```

| YAML 字段 | 作用与当前值 |
| --- | --- |
| `model_names` | ONNX 模型文件名。launch 根据 `wheel_quad/models/` 解析路径。 |
| `obs_layouts`、`obs_scales_*`、`clip_observations` | 有序观测分量、缩放和截断 |
| `frame_stacks`、`obs_stack_orders` | 3 帧 `obs_major`。每个观测分量的历史相邻排列，从旧到新。 |
| `usd2urdf`、`joint_default_angle`、`wheel_joint_indices` | 训练关节索引到 URDF 的映射、腿部默认姿态和轮电机输出索引（USD 索引 12–15） |
| `action_scales`、`clip_actions`、`act_alpha`、`clip_cmd` | 原始动作截断、逐关节缩放、目标平滑和速度指令限幅 |
| `dt`、`decimation` | 电机控制周期 2.5 ms，每 8 个控制周期对应一个策略步 |
| `joint_limits`、`gravity_z_upper` | 关节位置或投影重力超过配置阈值时触发节点停机 |

默认观测**每帧 53 维**，包含机体角速度（3）、投影重力（3）、速度指令（3）、腿部关节相对位置（12）、全部关节速度（16）和上一帧策略动作（16）。默认 ONNX 模型的输入 `obs` 为 `[1, 159]`，输出 `actions` 为 `[1, 16]`。输出经截断和缩放后，腿部动作作为默认姿态上的位置偏移，轮部动作作为速度目标。

替换模型时，核对训练与部署的关节顺序、观测维度和坐标系、归一化、历史帧排列、动作缩放和控制频率。即使张量大小一致，也要逐项确认输入输出索引的含义。默认模型包含归一化算子，配置观测缩放时需计入模型内的预处理。

## 实时控制

| 执行单元 | 配置周期 | 源码中的调度 |
| --- | --- | --- |
| ROS 2 执行器 | 事件驱动 | 主线程请求 `SCHED_FIFO` 优先级 50，并运行双线程执行器。 |
| 策略推理线程 | `dt × decimation = 2.5 ms × 8 = 20 ms` · **50 Hz** | 请求 `SCHED_FIFO` 优先级 70，构建观测、运行策略并更新目标。 |
| 电机控制线程 | `dt = 2.5 ms` · **400 Hz** | 请求 `SCHED_FIFO` 优先级 70，平滑目标并发送电机指令。 |

以上是 `default.yaml` 的配置频率，RDK X5 实测时序尚无记录。进程调用 `mlockall(MCL_CURRENT | MCL_FUTURE)` 锁定内存页，失败时记录警告。主线程设置实时调度失败时退出，工作线程设置失败时请求 ROS 2 停机。启动前用 `ulimit -r` 和 `ulimit -l` 检查当前会话。对于没有 `CAP_SYS_NICE` 的普通用户进程，将 `rtprio` 上限设为至少 70，并为进程配置足够的 `memlock` 上限。[线程实现](src/inference/src/inference_node.cpp)

## ROS 2 接口

### 手柄

按键和摇杆映射依据 `/joy` 中的数组下标。连接手柄后用 `ros2 topic echo /joy` 核对。

| 输入 | 下标 | 功能 |
| --- | --- | --- |
| B | `buttons[1]` | 切换电机使能与失能。推理运行时先暂停。 |
| A | `buttons[0]` | 电机已使能时，平滑过渡到默认站立姿态。 |
| X | `buttons[3]` | 启动推理，或暂停推理并回到站立姿态。 |
| Y | `buttons[4]` | 在手柄和 `/cmd_vel` 之间切换速度指令来源。 |
| 左摇杆上下 | `axes[1]` | 前后速度 |
| 左摇杆左右 | `axes[0]` | 横向速度 |
| 右摇杆左右 | `axes[2]` | 转向角速度 |

只有策略声明 `interrupt` 观测时，`LB`（`buttons[6]`）与 `/joint_ref_states` 的中断控制才生效。默认策略下该模式处于禁用状态。

### 话题

| 话题 | ROS 2 类型 | 方向与作用 |
| --- | --- | --- |
| `/joy` | `sensor_msgs/msg/Joy` | 推理节点输入。手柄操作和速度指令。 |
| `/cmd_vel` | `geometry_msgs/msg/Twist` | 推理节点输入。切换到外部指令后读取 `linear.x`、`linear.y` 和 `angular.z`。 |
| `/joint_ref_states` | `sensor_msgs/msg/JointState` | 推理节点输入，用于可选的中断模式。 |
| `/action` | `sensor_msgs/msg/JointState` | 推理节点输出。`position` 用于监控位置目标，轮速目标通过节点内部路径下发。 |
| `/joint_states` | `sensor_msgs/msg/JointState` | 推理节点输出。关节位置、速度，`effort` 字段填入驱动返回的电机电流反馈。 |
| `/imu` | `sensor_msgs/msg/Imu` | 推理节点输出。对齐至机体坐标系的姿态和角速度。 |
| `/imu/data` | `sensor_msgs/msg/Imu` | 独立 IMU 节点输出。 |
| `/imu/data_raw` | `damiao_imu/msg/DamiaoImuData` | 独立 IMU 节点输出的传感器字段。 |

### 服务

服务类型均为 `std_srvs/srv/Trigger`。例如 `ros2 service call /read_imu std_srvs/srv/Trigger`。

| 服务 | 功能 |
| --- | --- |
| `/init_motors`、`/deinit_motors` | 使能或失能电机。 |
| `/stand_up`、`/reset_joints` | 插值过渡到站立姿态，或复位到默认关节角。 |
| `/start_inference`、`/stop_inference` | 启动或停止策略更新。电机使能和失能由独立服务负责。 |
| `/refresh_joints`、`/read_joints` | 主动请求电机反馈，或发布当前关节状态。 |
| `/read_imu` | 读取并发布 IMU 姿态和角速度。 |
| `/clear_errors` | 清除电机故障。 |
| `/set_zeros` | 在推理停止时设置电机编码器零点。 |

[ROS 2 回调与发布实现](src/inference/src/ros_interface.cpp) · [服务注册](src/inference/src/inference_node.hpp)

### IMU 独立调试

先停止推理节点，将串口交给独立 IMU 节点。在两个已加载工作空间的终端分别启动节点和查看数据。

```bash
ros2 launch damiao_imu damiao_imu.launch.py device:=/dev/ttyACM0
ros2 topic echo /imu/data
```

用 `ros2 topic echo /imu/data_raw` 查看解码后的传感器字段。[IMU 驱动与消息说明](src/damiao_imu/README.md)

## 仓库结构

```text
Dog_deploy/
├── src/
│   ├── damiao_imu/                    # 达妙 IMU 驱动和独立 ROS 2 节点
│   ├── motors/                        # LRO/RS02 电机驱动和 CAN/CAN-FD 通信
│   └── inference/                     # 策略推理与机器人控制
│       ├── include/                   # 硬件抽象接口
│       ├── src/                       # 控制循环、观测构建和 ROS 2 接口
│       ├── launch/                    # 推理启动入口
│       ├── robots/wheel_quad/
│       │   ├── robot.yaml             # 硬件配置
│       │   ├── configs/default.yaml  # 默认策略参数
│       │   └── models/               # 实机部署用 ONNX 模型
│       └── thirdparty/                # ONNX Runtime 和 yaml-cpp 压缩包
├── description/RP_wd/                # 机器人模型及资源（URDF、MJCF、USD）
└── scripts/                          # 辅助工具和示例
```

## 平台兼容性

| 环境 | 验证状态 |
| --- | --- |
| Ubuntu 22.04 · ROS 2 Humble · x86_64 | 已进行本地构建和 launch 参数检查。 |
| RDK X5 · Ubuntu 22.04 · ROS 2 Humble · ARM64 | 最终部署目标。整机闭环与时序仍待板端验证。 |
| Ubuntu 24.04 · ROS 2 Jazzy · x86_64 | 历史开发环境。当前部署版本尚未在 Jazzy 上重新验证。 |

CMake 根据构建架构选择仓库内的 `x64` 或 `aarch64` ONNX Runtime 包。迁移 x86_64 和 ARM64 时使用各自独立的检出目录，使构建能解压对应架构的库。切换 ROS 2 发行版时重新构建工作空间，包括目标环境的 Python 绑定。启动前在板端核对 CAN 接口名、波特率、串口访问和实时调度权限。[架构选择逻辑](src/inference/thirdparty/CMakeLists.txt) · [整机项目验证状态](https://github.com/HaoRan666666/Robocon_Wheeldog_2026#performance)

## 关联项目

**Isaac Lab 训练 → Sim2Sim → ONNX 导出 → Dog_deploy → 实机**

| 仓库 | 说明 |
| --- | --- |
| [Robocon_Wheeldog_2026](https://github.com/HaoRan666666/Robocon_Wheeldog_2026) | 四轮足机器人完整项目、硬件设计及演示验证状态。 |
| [Dog_train](https://github.com/HaoRan666666/Dog_train) | 基于 Isaac Lab 的强化学习策略训练、Sim2Sim 验证及模型导出。 |
